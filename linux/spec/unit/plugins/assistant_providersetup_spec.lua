describe("assistant.koplugin provider setup", function()
  local DataStorage, NetworkMgr, ProviderSetup, Request, Settings, T, UIManager, gettext, json, logger
  local settings_file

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
    local s = Settings:new()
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

  local function top_titled_widget()
    for i = #UIManager._window_stack, 1, -1 do
      local w = UIManager._window_stack[i].widget
      if w.title ~= nil then
        return w
      end
    end
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    DataStorage = require("datastorage")
    NetworkMgr = require("ui/network/manager")
    ProviderSetup = require("plugins/assistant.koplugin/providersetup")
    Request = require("plugins/assistant.koplugin/request")
    Settings = require("plugins/assistant.koplugin/settings")
    T = require("ffi/util").template
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    json = require("rapidjson")
    logger = require("logger")
    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
  end)

  teardown(function()
    close_all_widgets()
    os.remove(settings_file)
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    close_all_widgets()
    os.remove(settings_file)
  end)

  after_each(function()
    close_all_widgets()
    os.remove(settings_file)
  end)

  it(
    "drives Providers menu -> preset -> editor -> Fetch models -> Save and drops models_url when Base URL changes",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local info_spy = spy.on(logger, "info")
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
        local assistant = make_assistant()
        local menu = ProviderSetup.showMenu(assistant)
        assert.are.equal(1, #menu.item_table)
        assert.are.equal(gettext("Add provider"), menu.item_table[1].text)

        -- Open preset menu via Menu:onMenuSelect.
        menu:onMenuSelect(menu.item_table[1])
        local preset_menu = UIManager:getTopmostVisibleWidget()
        assert.are.equal(gettext("Add provider"), preset_menu.title)

        -- Select OpenRouter preset (which carries a custom models_url).
        local openrouter_item
        for _, item in ipairs(preset_menu.item_table) do
          if item.text == "OpenRouter" then
            openrouter_item = item
            break
          end
        end
        assert.is_not_nil(openrouter_item)
        preset_menu:onMenuSelect(openrouter_item)

        local editor = top_titled_widget()
        assert.are.equal(gettext("Add provider"), editor.title)
        assert.is_true(editor:isKeyboardVisible())
        editor.input_fields[4]:setText("sk-or-1")
        -- Clearing Model still allows Fetch models via require_model = false.
        editor.input_fields[5]:setText("")

        find_button(editor, gettext("Fetch models")).callback()
        assert.are.equal("https://openrouter.ai/api/v1/models/user", sent_req.url)
        assert.are.equal(
          gettext("Fetching models…"),
          UIManager:getTopmostVisibleWidget().text
        )

        finish_cb(
          200,
          json.encode({ data = { { id = "openai/gpt-5" }, { id = "openai/gpt-5-mini" } } })
        )
        local picker = UIManager:getTopmostVisibleWidget()
        assert.are.equal(gettext("Select model"), picker.title)
        picker:onMenuSelect(picker.item_table[1])
        assert.are.equal(editor, top_titled_widget())
        assert.are.equal("openai/gpt-5", editor:getFields()[5])

        -- Changing Base URL must drop the OpenRouter models_url so API keys are not sent there.
        editor.input_fields[3]:setText("https://my-proxy.example/v1")
        find_button(editor, gettext("Save")).callback()

        assert.are.equal(menu, top_titled_widget())
        local active = assistant:getSettings():getActiveProvider()
        assert.are.equal("OpenRouter", active.name)
        assert.are.equal("https://my-proxy.example/v1", active.base_url)
        assert.are.equal("openai/gpt-5", active.model)
        assert.is_nil(active.models_url)

        -- Selecting the saved provider keeps the Providers menu open underneath.
        menu:onMenuSelect(menu.item_table[1])
        local actions_dialog = top_titled_widget()
        assert.are.equal("OpenRouter", actions_dialog.title)
        UIManager:close(actions_dialog)
        assert.are.equal(menu, top_titled_widget())
      end)

      local logged_double_close = false
      for _, call in ipairs(info_spy.calls) do
        if
          type(call.vals[1]) == "string"
          and call.vals[1]:find("has been closed already")
        then
          logged_double_close = true
        end
      end
      info_spy:revert()
      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
      assert.is_false(logged_double_close)
    end
  )

  it(
    "tests connection asynchronously through the unified callback and handles success, HTTP errors, and runner errors",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local finish_cb
      local cancel_count = 0

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(_, cb)
        finish_cb = cb
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end

      local ok, err = pcall(function()
        local provider = {
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-ant",
          model = "claude-sonnet-4-5",
        }

        -- Successful reply closes wait_dialog cleanly without calling handle.cancel().
        ProviderSetup.testConnection(provider)
        assert.are.equal(
          gettext("Testing connection…"),
          UIManager:getTopmostVisibleWidget().text
        )
        finish_cb(
          200,
          json.encode({ content = { { type = "text", text = "OK" } } })
        )
        assert.are.equal(0, cancel_count)
        assert.are.equal(
          T(gettext("Connection succeeded:\n%1"), "OK"),
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())

        -- HTTP error
        ProviderSetup.testConnection(provider)
        finish_cb(401, json.encode({ error = { message = "Bad key" } }))
        assert.are.equal(
          T(gettext("Connection failed:\n%1"), "[401] Bad key"),
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())

        -- Runner/transport non-numeric code (timeout)
        ProviderSetup.testConnection(provider)
        finish_cb(gettext("Request timed out."), "")
        assert.are.equal(
          T(gettext("Connection failed:\n%1"), gettext("Request timed out.")),
          UIManager:getTopmostVisibleWidget().text
        )
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "cancels an in-flight probe when the wait dialog is dismissed and skips offline probes dismissed early",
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
        local provider = {
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-1",
          model = "gpt-5-mini",
        }
        ProviderSetup.testConnection(provider)
        assert.are.equal(1, send_count)

        local wait_dialog = UIManager:getTopmostVisibleWidget()
        assert.are.equal(gettext("Testing connection…"), wait_dialog.text)
        UIManager:close(wait_dialog)
        assert.are.equal(1, cancel_count)

        -- Late completion after dismissal must not show a result dialog.
        assert.is_nil(UIManager:getTopmostVisibleWidget())
        late_cb(200, json.encode({ choices = { { message = { content = "OK" } } } }))
        assert.is_nil(UIManager:getTopmostVisibleWidget())

        -- Offline dismissal before NetworkOnline must never start Request.send.
        NetworkMgr.runWhenOnline = function(_, cb)
          pending_online_cb = cb
          return false
        end
        ProviderSetup.testConnection(provider)
        assert.are.equal(1, send_count)
        UIManager:close(UIManager:getTopmostVisibleWidget())
        pending_online_cb()
        assert.are.equal(1, send_count)
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )
end)
