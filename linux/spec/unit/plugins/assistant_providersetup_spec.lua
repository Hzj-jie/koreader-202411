describe("assistant.koplugin provider setup", function()
  local DataStorage, NetworkMgr, Notification, ProviderSetup, Request, Settings, T, UIManager, gettext, json, lfs, logger, util
  local keys_dir, settings_file

  local function clean_keys_dir()
    if lfs.attributes(keys_dir, "mode") == "directory" then
      for entry in lfs.dir(keys_dir) do
        if entry ~= "." and entry ~= ".." then
          os.remove(keys_dir .. "/" .. entry)
        end
      end
      lfs.rmdir(keys_dir)
    end
  end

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
    Notification = require("ui/widget/notification")
    ProviderSetup = require("plugins/assistant.koplugin/providersetup")
    Request = require("plugins/assistant.koplugin/request")
    Settings = require("plugins/assistant.koplugin/settings")
    T = require("ffi/util").template
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    json = require("rapidjson")
    lfs = require("libs/libkoreader-lfs")
    logger = require("logger")
    util = require("util")
    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
    keys_dir = DataStorage:getFullDataDir() .. "/assistant_keys"
  end)

  teardown(function()
    close_all_widgets()
    os.remove(settings_file)
    clean_keys_dir()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    close_all_widgets()
    os.remove(settings_file)
    clean_keys_dir()
  end)

  after_each(function()
    close_all_widgets()
    os.remove(settings_file)
    clean_keys_dir()
  end)

  it(
    "drives Providers menu -> preset -> editor -> Fetch models -> Save with key files and leaves key file on Delete",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local warn_spy = spy.on(logger, "warn")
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

        local openrouter_key_path = assert(Settings.getKeyFilePath("OpenRouter"))
        local editor = top_titled_widget()
        assert.are.equal(gettext("Add provider"), editor.title)
        assert.is_true(editor:isKeyboardVisible())
        assert.are.equal("", editor:getFields()[4])
        assert.are.equal(
          T(gettext("API key (%1 — missing)"), "assistant_keys/openrouter.txt"),
          editor.fields[4].description
        )
        editor.input_fields[4]:setText("sk-or-1")
        -- Clearing Model still allows Fetch models via require_model = false without writing to disk.
        editor.input_fields[5]:setText("")

        find_button(editor, gettext("Fetch models")).callback()
        assert.are.equal("https://openrouter.ai/api/v1/models/user", sent_req.url)
        assert.are.equal("Bearer sk-or-1", sent_req.headers["Authorization"])
        assert.is_nil(Settings.readKeyFile(openrouter_key_path))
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

        -- Test button inside editor also sends the typed key in memory without touching disk.
        sent_req = nil
        find_button(editor, gettext("Test")).callback()
        assert.are.equal("Bearer sk-or-1", sent_req.headers["Authorization"])
        assert.is_nil(Settings.readKeyFile(openrouter_key_path))
        finish_cb(
          200,
          json.encode({ choices = { { message = { content = "OK" } } } })
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())
        assert.are.equal(editor, top_titled_widget())

        -- Changing Base URL drops OpenRouter models_url; Save writes the key file and keeps settings free of secrets.
        editor.input_fields[3]:setText("https://my-proxy.example/v1")
        find_button(editor, gettext("Save")).callback()

        assert.are.equal(menu, top_titled_widget())
        local active = assistant:getSettings():getActiveProvider()
        assert.are.equal("OpenRouter", active.name)
        assert.are.equal("https://my-proxy.example/v1", active.base_url)
        assert.are.equal("openai/gpt-5", active.model)
        assert.is_nil(active.models_url)
        assert.is_nil(active.api_key)
        assert.are.equal("sk-or-1", Settings.readKeyFile(openrouter_key_path))
        assert.are.equal(
          "sk-or-1",
          assert(Settings.resolveProvider(active)).api_key
        )
        local raw_settings = assert(util.readFromFile(settings_file, "rb"))
        assert.is_nil(raw_settings:find("sk-or-1", 1, true))
        assert.is_nil(raw_settings:find("api_key", 1, true))

        -- Menu action Fetch models deep-copies provider before saving (no LuaSettings FixMe logs).
        menu:onMenuSelect(menu.item_table[1])
        local actions_dialog = top_titled_widget()
        assert.are.equal("OpenRouter", actions_dialog.title)
        find_button(actions_dialog, gettext("Fetch models")).callback()
        finish_cb(
          200,
          json.encode({ data = { { id = "openai/gpt-5-mini" } } })
        )
        local menu_picker = UIManager:getTopmostVisibleWidget()
        menu_picker:onMenuSelect(menu_picker.item_table[1])
        assert.are.equal(
          "openai/gpt-5-mini",
          assistant:getSettings():getActiveProvider().model
        )

        -- Reopening Edit shows found status, starts blank, whitespace-only field reads disk key, and Cancel preserves key file.
        menu:onMenuSelect(menu.item_table[1])
        actions_dialog = top_titled_widget()
        find_button(actions_dialog, gettext("Edit")).callback()
        local edit_dialog = top_titled_widget()
        assert.are.equal(gettext("Edit provider"), edit_dialog.title)
        assert.are.equal("", edit_dialog:getFields()[4])
        assert.are.equal(
          T(
            gettext("API key (%1 — found; leave blank to keep)"),
            "assistant_keys/openrouter.txt"
          ),
          edit_dialog.fields[4].description
        )
        sent_req = nil
        edit_dialog.input_fields[4]:setText("   ")
        find_button(edit_dialog, gettext("Test")).callback()
        assert.are.equal("Bearer sk-or-1", sent_req.headers["Authorization"])
        finish_cb(
          200,
          json.encode({ choices = { { message = { content = "OK" } } } })
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())

        edit_dialog.input_fields[4]:setText("sk-cancelled")
        find_button(edit_dialog, gettext("Cancel")).callback()
        assert.are.equal(menu, top_titled_widget())
        assert.are.equal("sk-or-1", Settings.readKeyFile(openrouter_key_path))

        -- Deleting the provider removes it from settings but leaves its key file on disk.
        menu:onMenuSelect(menu.item_table[1])
        actions_dialog = top_titled_widget()
        find_button(actions_dialog, gettext("Delete")).callback()
        local confirm = UIManager:getTopmostVisibleWidget()
        confirm.ok_callback()
        UIManager:close(confirm)
        assert.is_nil(assistant:getSettings():getActiveProvider())
        assert.are.equal("sk-or-1", Settings.readKeyFile(openrouter_key_path))
      end)

      local logged_double_close = false
      for _, call in ipairs(warn_spy.calls) do
        if
          type(call.vals[1]) == "string"
          and call.vals[1]:find("has been closed already")
        then
          logged_double_close = true
        end
      end
      local logged_fixme = false
      for _, call in ipairs(info_spy.calls) do
        if type(call.vals[1]) == "string" and call.vals[1]:find("FixMe:") then
          logged_fixme = true
        end
      end
      info_spy:revert()
      warn_spy:revert()
      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
      assert.is_false(logged_double_close)
      assert.is_false(logged_fixme)
    end
  )

  it(
    "handles missing key Save notices, HTTP providers without keys, key conflicts, and disk write failures safely",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local orig_write = util.writeToFile
      local notify_spy = spy.on(Notification, "notify")
      local send_count = 0

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function()
        send_count = send_count + 1
        return { cancel = function() end }
      end

      local ok, err = pcall(function()
        local assistant = make_assistant()
        local saved_records = {}

        -- 1. Saving an HTTPS provider without a key file succeeds and shows missing-key InfoMessage;
        --    Fetch models / Test with blank key and no key file also show InfoMessage without sending.
        local editor = ProviderSetup.showEditor(
          assistant,
          Settings.PRESETS[1],
          function(rec)
            table.insert(saved_records, rec)
          end
        )
        local expected_missing = T(
          gettext(
            "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant settings -> Providers, otherwise Ask will not work."
          ),
          Settings.getKeyFilePath("OpenAI")
        )
        for _, label in ipairs({ gettext("Fetch models"), gettext("Test") }) do
          find_button(editor, label).callback()
          assert.are.equal(0, send_count)
          assert.are.equal(
            expected_missing,
            UIManager:getTopmostVisibleWidget().text
          )
          UIManager:close(UIManager:getTopmostVisibleWidget())
        end

        find_button(editor, gettext("Save")).callback()
        assert.are.equal(1, #saved_records)
        assert.are.equal("OpenAI", saved_records[1].name)
        assert.are.equal(
          T(gettext("Saved provider: %1"), "OpenAI")
            .. "\n\n"
            .. expected_missing,
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())

        -- 2. Saving an HTTP provider (Ollama) without a key file notifies Saved with no missing-key InfoMessage.
        local ollama_preset
        for _, p in ipairs(Settings.PRESETS) do
          if p.name == "Ollama" then
            ollama_preset = p
            break
          end
        end
        local ollama_editor = ProviderSetup.showEditor(
          assistant,
          ollama_preset,
          function(rec)
            table.insert(saved_records, rec)
          end
        )
        find_button(ollama_editor, gettext("Save")).callback()
        assert.are.equal(2, #saved_records)
        assert.is_nil(top_titled_widget())
        assert.are.equal(
          T(gettext("Saved provider: %1"), "Ollama"),
          notify_spy.calls[#notify_spy.calls].vals[2]
        )

        -- 3. Exact duplicate and colliding spellings are rejected by Fetch models, Test, and Save without sending or overwriting the existing key.
        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-original"))
        local openai_key_path = assert(Settings.getKeyFilePath("OpenAI"))
        local expected_exact = T(
          gettext(
            'A provider named "%1" already exists. Choose a different name.'
          ),
          "OpenAI"
        )
        local expected_conflict = T(
          gettext(
            'Provider name conflicts with "%1" (both use %2). Choose a different name.'
          ),
          "OpenAI",
          "assistant_keys/openai.txt"
        )
        local conflict_editor = ProviderSetup.showEditor(
          assistant,
          Settings.PRESETS[1],
          function(rec)
            table.insert(saved_records, rec)
          end
        )
        conflict_editor.input_fields[3]:setText("https://other.example/v1")
        find_button(conflict_editor, gettext("Save")).callback()
        assert.are.equal(
          expected_exact,
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())

        conflict_editor.input_fields[1]:setText("openai")
        for _, label in ipairs({ gettext("Fetch models"), gettext("Test") }) do
          find_button(conflict_editor, label).callback()
          assert.are.equal(0, send_count)
          assert.are.equal(
            expected_conflict,
            UIManager:getTopmostVisibleWidget().text
          )
          UIManager:close(UIManager:getTopmostVisibleWidget())
          assert.are.equal(conflict_editor, top_titled_widget())
        end

        conflict_editor.input_fields[4]:setText("sk-overwrite-attempt")
        find_button(conflict_editor, gettext("Save")).callback()
        assert.are.equal(
          expected_conflict,
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())
        assert.are.equal(conflict_editor, top_titled_widget())
        assert.are.equal(2, #saved_records)
        assert.are.equal("sk-original", Settings.readKeyFile(openai_key_path))
        UIManager:close(conflict_editor)

        -- 4. Typing a key with spaces rejects Save cleanly without overwriting disk.
        local edit_openai = ProviderSetup.showEditor(
          assistant,
          saved_records[1],
          function(rec)
            table.insert(saved_records, rec)
          end
        )
        edit_openai.input_fields[4]:setText("sk bad key")
        find_button(edit_openai, gettext("Save")).callback()
        assert.are.equal(
          gettext("API key must not contain spaces."),
          UIManager:getTopmostVisibleWidget().text
        )
        UIManager:close(UIManager:getTopmostVisibleWidget())
        assert.are.equal(edit_openai, top_titled_widget())
        assert.are.equal("sk-original", Settings.readKeyFile(openai_key_path))

        -- 5. Disk write failure notifies, preserves existing key file, keeps editor open, and does not save.
        util.writeToFile = function()
          return false, "disk full"
        end
        edit_openai.input_fields[4]:setText("sk-new-key")
        edit_openai.input_fields[5]:setText("gpt-5")
        find_button(edit_openai, gettext("Save")).callback()
        util.writeToFile = orig_write
        assert.are.equal(edit_openai, top_titled_widget())
        assert.are.equal(2, #saved_records)
        assert.are.equal(
          T(gettext("Failed to write API key file: %1"), "disk full"),
          notify_spy.calls[#notify_spy.calls].vals[2]
        )
        assert.are.equal("sk-original", Settings.readKeyFile(openai_key_path))
        assert.are.equal(
          "gpt-5-mini",
          assistant:getSettings():getProvider(saved_records[1].id).model
        )
        UIManager:close(edit_openai)

        -- 6. Opening the editor on a corrupted stored name ("!!!") falls back to plain "API key" label and allows renaming.
        local corrupt_editor = ProviderSetup.showEditor(
          assistant,
          {
            id = "provider_corrupt",
            name = "!!!",
            protocol = "openai",
            base_url = "http://localhost:11434/v1",
            model = "llama3.2",
          },
          function(rec)
            table.insert(saved_records, rec)
          end
        )
        assert.are.equal(gettext("API key"), corrupt_editor.fields[4].description)
        corrupt_editor.input_fields[1]:setText("Recovered")
        find_button(corrupt_editor, gettext("Save")).callback()
        assert.are.equal(3, #saved_records)
        assert.are.equal("Recovered", saved_records[3].name)
      end)

      util.writeToFile = orig_write
      notify_spy:revert()
      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "tests connection asynchronously through the unified callback and reads key from file while ignoring stray inline api_key",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local sent_req, finish_cb
      local cancel_count = 0

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req, cb)
        sent_req = req
        finish_cb = cb
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end

      local ok, err = pcall(function()
        assert.is_true(Settings.writeKeyFile("Anthropic", "sk-ant-from-file"))
        local provider = {
          name = "Anthropic",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-stale-inline",
          model = "claude-sonnet-4-5",
        }

        -- Successful reply closes wait_dialog cleanly without calling handle.cancel() and sends key from disk.
        ProviderSetup.testConnection(provider)
        assert.are.equal("sk-ant-from-file", sent_req.headers["x-api-key"])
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

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function()
        send_count = send_count + 1
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end

      local ok, err = pcall(function()
        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-1"))
        local provider = {
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          model = "gpt-5-mini",
        }
        ProviderSetup.testConnection(provider)
        assert.are.equal(1, send_count)

        local wait_dialog = UIManager:getTopmostVisibleWidget()
        assert.are.equal(gettext("Testing connection…"), wait_dialog.text)
        UIManager:close(wait_dialog)
        assert.are.equal(1, cancel_count)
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

  it(
    "renders ProviderSetup.showMenu safely when assistant.lua contains corrupted providers",
    function()
      local LuaSettings = require("frontend/luasettings")
      local store = LuaSettings:open(settings_file)
      store:save("active_provider", 123)
      store:save("providers", {
        bad_num = 123,
        bad_partial = {
          id = "bad_partial",
          protocol = "openai",
          base_url = "https://partial.example/v1",
        },
        p_ok = {
          id = "p_ok",
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          model = "gpt-5",
        },
      })
      store:flush()

      local assistant = make_assistant()
      local menu = ProviderSetup.showMenu(assistant)
      assert.are.equal(2, #menu.item_table)
      assert.are.equal("OpenAI (gpt-5)", menu.item_table[1].text)
      assert.are.equal("openai", menu.item_table[1].mandatory)
      assert.are.equal(gettext("Add provider"), menu.item_table[2].text)
    end
  )
end)
