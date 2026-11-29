describe("assistant.koplugin provider setup", function()
  local NetworkMgr, ProviderSetup, Request, Settings, T, UIManager, gettext, json
  local settings_path

  local function close_all_widgets()
    local top = UIManager:getTopmostVisibleWidget()
    while top do
      UIManager:close(top)
      local next_top = UIManager:getTopmostVisibleWidget()
      if next_top == top then
        break
      end
      top = next_top
    end
    UIManager:quit()
  end

  local function make_assistant()
    local s = Settings:new(settings_path)
    return {
      _settings = s,
      getSettings = function(self)
        return self._settings
      end,
      onFlushSettings = function(self)
        self._settings:flush()
      end,
    }
  end

  local function find_button(dialog, label)
    for _, row in ipairs(dialog.buttons) do
      for _, btn in ipairs(row) do
        if btn.text == label then
          return btn
        end
      end
    end
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    NetworkMgr = require("ui/network/manager")
    ProviderSetup = require("plugins/assistant.koplugin/providersetup")
    Request = require("plugins/assistant.koplugin/request")
    Settings = require("plugins/assistant.koplugin/settings")
    T = require("ffi/util").template
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    json = require("rapidjson")
  end)

  teardown(function()
    close_all_widgets()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    close_all_widgets()
    settings_path = string.format(
      "/tmp/ko_assistant_psetup_%d_%d.lua",
      os.time(),
      math.random(100000)
    )
    os.remove(settings_path)
  end)

  after_each(function()
    close_all_widgets()
    os.remove(settings_path)
  end)

  it("saves a provider via the editor and lists it in the menu", function()
    local assistant = make_assistant()
    local saved_record
    local dialog = ProviderSetup.showEditor(assistant, {
      name = "OpenAI",
      protocol = "openai",
      base_url = "https://api.openai.com/v1",
      api_key = "sk-key-1",
      model = "gpt-5-mini",
    }, function(rec)
      saved_record = rec
    end)

    local save_btn = find_button(dialog, gettext("Save"))
    assert.is_not_nil(save_btn)
    save_btn.callback()

    assert.is_table(saved_record)
    assert.are.equal("OpenAI", saved_record.name)
    assert.are.equal("gpt-5-mini", assistant:getSettings():getActiveProvider().model)

    local menu = ProviderSetup.showMenu(assistant)
    assert.are.equal(2, #menu.item_table)
    assert.are.equal("OpenAI (gpt-5-mini)", menu.item_table[1].text)
    assert.are.equal(gettext("Active"), menu.item_table[1].mandatory)
    assert.are.equal(gettext("Add provider"), menu.item_table[2].text)

    -- Selecting an item via Menu:onMenuSelect keeps the Providers menu open underneath.
    menu:onMenuSelect(menu.item_table[1])
    local actions_dialog = UIManager:getTopmostVisibleWidget()
    assert.are.equal("OpenAI", actions_dialog.title)
    UIManager:close(actions_dialog)
    assert.are.equal(menu, UIManager:getTopmostVisibleWidget())
  end)

  it(
    "fetches models asynchronously through NetworkMgr and Request and updates selection",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local sent_req, finish_cb

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req, cb)
        sent_req = req
        finish_cb = cb
        return { cancel = function() end }
      end

      local ok, err = pcall(function()
        local selected
        ProviderSetup.fetchModels({
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-m",
          model = "gpt-5-mini",
        }, function(id)
          selected = id
        end)

        assert.are.equal("https://api.openai.com/v1/models", sent_req.url)
        assert.are.equal(
          gettext("Fetching models…"),
          UIManager:getTopmostVisibleWidget().text
        )

        finish_cb(
          200,
          json.encode({ data = { { id = "gpt-5" }, { id = "gpt-5-mini" } } })
        )
        local picker = UIManager:getTopmostVisibleWidget()
        assert.are.equal(gettext("Select model"), picker.title)
        assert.are.equal("gpt-5", picker.item_table[1].text)
        assert.are.equal("gpt-5-mini", picker.item_table[2].text)
        assert.are.equal(gettext("Current"), picker.item_table[2].mandatory)

        picker.item_table[1].callback()
        assert.are.equal("gpt-5", selected)
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "tests connection asynchronously and reports both success and failure",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local finish_cb

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(_, cb)
        finish_cb = cb
        return { cancel = function() end }
      end

      local ok, err = pcall(function()
        local provider = {
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-ant",
          model = "claude-sonnet-4-5",
        }

        ProviderSetup.testConnection(provider)
        assert.are.equal(
          gettext("Testing connection…"),
          UIManager:getTopmostVisibleWidget().text
        )
        finish_cb(
          200,
          json.encode({ content = { { type = "text", text = "OK" } } })
        )
        assert.are.equal(
          T(gettext("Connection succeeded:\n%1"), "OK"),
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())

        ProviderSetup.testConnection(provider)
        finish_cb(
          401,
          json.encode({ error = { message = "Bad key" } })
        )
        assert.are.equal(
          T(gettext("Connection failed:\n%1"), "[401] Bad key"),
          UIManager:getTopmostVisibleWidget().text
        )
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "cancels an in-flight probe when the editor closes and skips offline probes dismissed early",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local cancel_count = 0
      local send_count = 0
      local pending_online_cb
      local late_cb

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(_, cb)
        send_count = send_count + 1
        late_cb = cb
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end

      local ok, err = pcall(function()
        local assistant = make_assistant()
        local dialog = ProviderSetup.showEditor(assistant, {
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-1",
          model = "gpt-5-mini",
        })
        find_button(dialog, gettext("Test")).callback()
        assert.are.equal(1, send_count)

        UIManager:close(dialog)
        assert.are.equal(1, cancel_count)

        -- Late completion after cancel must not show a result dialog.
        assert.is_nil(UIManager:getTopmostVisibleWidget())
        late_cb(200, json.encode({ choices = { { message = { content = "OK" } } } }))
        assert.is_nil(UIManager:getTopmostVisibleWidget())

        -- Offline dismissal before NetworkOnline must never start Request.send.
        NetworkMgr.runWhenOnline = function(_, cb)
          pending_online_cb = cb
          return false
        end
        local probe = ProviderSetup.testConnection({
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-1",
          model = "gpt-5-mini",
        })
        assert.are.equal(1, send_count)
        probe.cancel()
        pending_online_cb()
        assert.are.equal(1, send_count)
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )
end)
