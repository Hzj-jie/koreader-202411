describe("assistant.koplugin main and registration", function()
  local DataStorage, Notification, PluginLoader, UIManager, filemanager_menu_order, reader_menu_order, ffiUtil, gettext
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
    Notification = require("ui/widget/notification")
    PluginLoader = require("pluginloader")
    UIManager = require("ui/uimanager")
    filemanager_menu_order = require("ui/elements/filemanager_menu_order")
    reader_menu_order = require("ui/elements/reader_menu_order")
    ffiUtil = require("ffi/util")
    gettext = require("gettext")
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
    "loads main.lua lazily without pulling settings, sockets, or spawning subprocesses",
    function()
      package.loaded["plugins/assistant.koplugin/main"] = nil
      package.loaded["plugins/assistant.koplugin/settings"] = nil
      package.loaded["plugins/assistant.koplugin/request"] = nil
      package.loaded["plugins/assistant.koplugin/providersetup"] = nil
      package.loaded["plugins/assistant.koplugin/conversation"] = nil
      package.loaded["plugins/assistant.koplugin/resultviewer"] = nil
      package.loaded["socket.http"] = nil
      package.loaded["ssl.https"] = nil
      package.loaded["rapidjson"] = nil

      local before_procs = 0
      for _ in pairs(ffiUtil.subprocesses) do
        before_procs = before_procs + 1
      end

      local Assistant = require("plugins/assistant.koplugin/main")
      assert.is_table(Assistant)
      assert.is_nil(package.loaded["plugins/assistant.koplugin/settings"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/request"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/providersetup"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/conversation"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/resultviewer"])
      assert.is_nil(package.loaded["socket.http"])
      assert.is_nil(package.loaded["ssl.https"])
      assert.is_nil(package.loaded["rapidjson"])

      local after_procs = 0
      for _ in pairs(ffiUtil.subprocesses) do
        after_procs = after_procs + 1
      end
      assert.are.equal(before_procs, after_procs)
    end
  )

  it("returns disabled when Device:hasNetwork() is false", function()
    local Device = require("device")
    local orig_has_network = Device.hasNetwork
    finally(function()
      Device.hasNetwork = orig_has_network
      package.loaded["plugins/assistant.koplugin/main"] = nil
    end)

    Device.hasNetwork = function()
      return false
    end
    package.loaded["plugins/assistant.koplugin/main"] = nil
    local mod = require("plugins/assistant.koplugin/main")
    assert.are.same({ disabled = true }, mod)
  end)

  it("is disabled by default in PluginLoader and ordered in Search menu", function()
    PluginLoader.enabled_plugins = nil
    PluginLoader.disabled_plugins = nil
    PluginLoader.plugins_disabled = nil

    local enabled, disabled = PluginLoader:loadPlugins()
    local in_enabled, in_disabled = false, false
    for _, p in ipairs(enabled) do
      if p.code_name == "assistant" then
        in_enabled = true
      end
    end
    for _, p in ipairs(disabled) do
      if p.code_name == "assistant" then
        in_disabled = true
      end
    end
    assert.is_false(in_enabled)
    assert.is_true(in_disabled)

    local function index_of(list, target)
      for idx, id in ipairs(list) do
        if id == target then
          return idx
        end
      end
      return nil
    end
    assert.is_nil(index_of(reader_menu_order.tools, "ai_assistant"))
    assert.is_nil(index_of(filemanager_menu_order.tools, "ai_assistant"))
    assert.is_nil(reader_menu_order.search_settings)
    assert.is_nil(filemanager_menu_order.search_settings)

    local reader_vocab = index_of(reader_menu_order.search, "vocabbuilder")
    local reader_ask_general =
      index_of(reader_menu_order.search, "ai_assistant_ask")
    local reader_ask = index_of(reader_menu_order.search, "ai_assistant_ask_book")
    local reader_wiki = index_of(reader_menu_order.search, "wikipedia_lookup")
    local reader_bookmark = index_of(reader_menu_order.search, "bookmark_search")
    local reader_ai = index_of(reader_menu_order.search, "ai_assistant")
    assert.is_number(reader_vocab)
    assert.is_number(reader_ask_general)
    assert.is_number(reader_ask)
    assert.is_number(reader_wiki)
    assert.is_number(reader_bookmark)
    assert.is_number(reader_ai)
    assert.is_true(reader_vocab < reader_ask_general)
    assert.are.equal(reader_ask_general + 1, reader_ask)
    assert.is_true(reader_ask < reader_wiki)
    assert.are.equal(
      "----------------------------",
      reader_menu_order.search[reader_ask_general - 1]
    )
    assert.are.equal(
      "----------------------------",
      reader_menu_order.search[reader_ask + 1]
    )
    assert.is_true(reader_bookmark < reader_ai)

    local fm_vocab = index_of(filemanager_menu_order.search, "vocabbuilder")
    local fm_ask = index_of(filemanager_menu_order.search, "ai_assistant_ask")
    local fm_ask_book =
      index_of(filemanager_menu_order.search, "ai_assistant_ask_book")
    local fm_wiki = index_of(filemanager_menu_order.search, "wikipedia_lookup")
    local fm_opds = index_of(filemanager_menu_order.search, "opds")
    local fm_ai = index_of(filemanager_menu_order.search, "ai_assistant")
    assert.is_number(fm_vocab)
    assert.is_number(fm_ask)
    assert.is_number(fm_ask_book)
    assert.is_number(fm_wiki)
    assert.is_number(fm_opds)
    assert.is_number(fm_ai)
    assert.is_true(fm_vocab < fm_ask)
    assert.are.equal(fm_ask + 1, fm_ask_book)
    assert.is_true(fm_ask_book < fm_wiki)
    assert.are.equal(
      "----------------------------",
      filemanager_menu_order.search[fm_ask - 1]
    )
    assert.are.equal(
      "----------------------------",
      filemanager_menu_order.search[fm_ask_book + 1]
    )
    assert.is_true(fm_opds < fm_ai)
  end)

  it(
    "registers AI Assistant menu lazily and opens, edits, validates, and resets prompt editors",
    function()
      package.loaded["plugins/assistant.koplugin/settings"] = nil
      local Assistant = require("plugins/assistant.koplugin/main")
      local registered
      local plugin = Assistant:new({
        ui = {
          menu = {
            registerToMainMenu = function(_, mod)
              registered = mod
            end,
          },
        },
      })
      assert.are.equal(plugin, registered)

      local menu_items = {}
      plugin:addToMainMenu(menu_items)
      assert.is_nil(menu_items.ai_assistant_ask_book)
      assert.is_table(menu_items.ai_assistant_ask)
      assert.is_true(menu_items.ai_assistant_ask.close_menu)
      assert.is_table(menu_items.ai_assistant)
      assert.are.equal(
        gettext("AI Assistant settings"),
        menu_items.ai_assistant.text
      )
      assert.is_nil(package.loaded["plugins/assistant.koplugin/settings"])

      local sub = menu_items.ai_assistant.sub_item_table_func()
      assert.is_not_nil(package.loaded["plugins/assistant.koplugin/settings"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/providersetup"])
      assert.are.equal(5, #sub)
      assert.are.equal(gettext("Providers"), sub[1].text)
      assert.are.equal(gettext("System prompt"), sub[2].text)
      assert.are.equal(gettext("Annotation summary prompt"), sub[3].text)
      assert.are.equal(gettext("Highlight quick prompts"), sub[4].text)
      assert.are.equal(gettext("Book quick prompts"), sub[5].text)
      for _, item in ipairs(sub) do
        assert.is_nil(item.keep_menu_open)
        assert.is_nil(item.close_menu)
      end

      -- 1. System prompt editor: open, save, reopen, reset.
      sub[2].callback()
      local sys_dialog = top_titled_widget()
      assert.are.equal(gettext("System prompt"), sys_dialog.title)
      assert.is_true(sys_dialog:isKeyboardVisible())
      sys_dialog:setInputText("Short plain prose.")
      find_button(sys_dialog, gettext("Save")).callback()
      assert.are.equal("Short plain prose.", plugin:getSettings():getSystemPrompt())
      assert.is_nil(UIManager:getTopmostVisibleWidget())

      sub[2].callback()
      sys_dialog = top_titled_widget()
      find_button(sys_dialog, gettext("Reset")).callback()
      assert.are_not.equal(
        "Short plain prose.",
        plugin:getSettings():getSystemPrompt()
      )

      -- 2. Annotation summary prompt editor: open and save.
      sub[3].callback()
      local ann_dialog = top_titled_widget()
      assert.are.equal(gettext("Annotation summary prompt"), ann_dialog.title)
      ann_dialog:setInputText("One sentence.")
      find_button(ann_dialog, gettext("Save")).callback()
      assert.are.equal("One sentence.", plugin:getSettings():getAnnotatePrompt())

      -- 3. Highlight quick prompts menu: keep_menu_open across edit, blank-save guard, add, delete, reset.
      local notify_spy = spy.on(Notification, "notify")
      local ok, err = pcall(function()
        sub[4].callback()
        local qmenu = UIManager:getTopmostVisibleWidget()
        assert.are.equal(gettext("Highlight quick prompts"), qmenu.title)
        local initial_count = #plugin:getSettings():getHighlightPrompts()

        -- Edit first entry via Menu:onMenuSelect: menu must stay open underneath.
        qmenu:onMenuSelect(qmenu.item_table[1])
        local edit_dialog = top_titled_widget()
        assert.are.equal(gettext("Edit quick prompt"), edit_dialog.title)

        -- Blank label rejects Save and keeps dialog open.
        edit_dialog.input_fields[1]:setText("   ")
        find_button(edit_dialog, gettext("Save")).callback()
        assert.are.equal(edit_dialog, top_titled_widget())
        assert.spy(notify_spy).was.called(1)
        assert.are.equal(
          gettext("Label and prompt are required."),
          notify_spy.calls[1].vals[2]
        )

        -- Valid edit saves and returns to the still-open menu.
        edit_dialog.input_fields[1]:setText("Clarify")
        edit_dialog.input_fields[2]:setText("Clarify this passage.")
        find_button(edit_dialog, gettext("Save")).callback()
        assert.are.equal(qmenu, top_titled_widget())
        assert.are.equal(
          "Clarify",
          plugin:getSettings():getHighlightPrompts()[1].text
        )
        assert.are.equal("Clarify", qmenu.item_table[1].text)

        -- Add quick prompt via Menu:onMenuSelect.
        qmenu:onMenuSelect(qmenu.item_table[#qmenu.item_table - 1])
        local add_dialog = top_titled_widget()
        assert.are.equal(gettext("Add quick prompt"), add_dialog.title)
        add_dialog.input_fields[1]:setText("Context")
        add_dialog.input_fields[2]:setText("Historical context.")
        find_button(add_dialog, gettext("Save")).callback()
        assert.are.equal(qmenu, top_titled_widget())
        assert.are.equal(
          initial_count + 1,
          #plugin:getSettings():getHighlightPrompts()
        )

        -- Delete added entry.
        qmenu:onMenuSelect(qmenu.item_table[initial_count + 1])
        local del_dialog = top_titled_widget()
        find_button(del_dialog, gettext("Delete")).callback()
        assert.are.equal(qmenu, top_titled_widget())
        assert.are.equal(
          initial_count,
          #plugin:getSettings():getHighlightPrompts()
        )

        -- Reset to defaults keeps menu open and restores localized defaults.
        qmenu:onMenuSelect(qmenu.item_table[#qmenu.item_table])
        assert.are.equal(qmenu, top_titled_widget())
        assert.are.equal(
          gettext("Explain"),
          plugin:getSettings():getHighlightPrompts()[1].text
        )
        UIManager:close(qmenu)

        -- 4. Book quick prompts menu opens cleanly too.
        sub[5].callback()
        local bmenu = top_titled_widget()
        assert.are.equal(gettext("Book quick prompts"), bmenu.title)
        assert.are.equal(gettext("About"), bmenu.item_table[1].text)
        UIManager:close(bmenu)
      end)
      notify_spy:revert()
      assert.is_true(ok, err)
    end
  )

  it(
    "registers Ask <provider> about this book in ReaderUI top Search menu lazily, leaves AI Assistant settings-only, and updates dynamically",
    function()
      package.loaded["plugins/assistant.koplugin/settings"] = nil
      local Assistant = require("plugins/assistant.koplugin/main")
      local T = ffiUtil.template
      local fm_plugin = Assistant:new({
        ui = {
          menu = { registerToMainMenu = function() end },
        },
      })
      local reader_plugin = Assistant:new({
        ui = {
          document = {},
          menu = { registerToMainMenu = function() end },
        },
      })

      local fm_menu, reader_menu = {}, {}
      fm_plugin:addToMainMenu(fm_menu)
      reader_plugin:addToMainMenu(reader_menu)
      assert.is_nil(package.loaded["plugins/assistant.koplugin/settings"])

      -- FileManager gets ai_assistant_ask (never ai_assistant_ask_book); ReaderUI gets only ai_assistant_ask_book; both AI Assistant submenus contain only settings.
      assert.is_nil(fm_menu.ai_assistant_ask_book)
      assert.is_table(fm_menu.ai_assistant_ask)
      assert.is_nil(reader_menu.ai_assistant_ask)
      assert.is_table(reader_menu.ai_assistant_ask_book)

      -- Without an active provider, Ask entries are disabled with non-nil fallback labels, and AI Assistant starts at Providers.
      assert.is_false(fm_menu.ai_assistant_ask.enabled_func())
      assert.are.equal(
        T(gettext("Ask %1"), "AI"),
        fm_menu.ai_assistant_ask.text_func()
      )
      assert.is_false(reader_menu.ai_assistant_ask_book.enabled_func())
      assert.are.equal(
        gettext("Ask AI about this book"),
        reader_menu.ai_assistant_ask_book.text_func()
      )
      assert.are.equal(
        gettext("Providers"),
        fm_menu.ai_assistant.sub_item_table_func()[1].text
      )
      assert.are.equal(
        gettext("Providers"),
        reader_menu.ai_assistant.sub_item_table_func()[1].text
      )

      -- Adding an active provider enables top-level entries dynamically without adding them into AI Assistant settings.
      local p1 = assert(reader_plugin:getSettings():saveProvider({
        name = "Claude",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1",
        model = "claude-sonnet-4-5",
      }))
      reader_plugin:getSettings():flush()
      fm_plugin._settings = nil

      assert.is_nil(fm_menu.ai_assistant_ask_book)
      assert.is_true(fm_menu.ai_assistant_ask.enabled_func())
      assert.are.equal(
        T(gettext("Ask %1"), "Claude"),
        fm_menu.ai_assistant_ask.text_func()
      )
      local fm_items = fm_menu.ai_assistant.sub_item_table_func()
      assert.are.equal(gettext("Providers"), fm_items[1].text)

      assert.is_true(reader_menu.ai_assistant_ask_book.enabled_func())
      assert.are.equal(
        T(gettext("Ask %1 about this book"), "Claude"),
        reader_menu.ai_assistant_ask_book.text_func()
      )
      local reader_items = reader_menu.ai_assistant.sub_item_table_func()
      assert.are.equal(5, #reader_items)
      assert.are.equal(gettext("Providers"), reader_items[1].text)

      -- Switching active provider updates labels dynamically on both menus.
      local p2 = assert(reader_plugin:getSettings():saveProvider({
        name = "Gemini",
        protocol = "gemini",
        base_url = "https://generativelanguage.googleapis.com/v1beta/models",
        model = "gemini-flash-lite-latest",
      }))
      reader_plugin:getSettings():setActiveProvider(p2.id)
      reader_plugin:getSettings():flush()
      fm_plugin._settings = nil

      assert.is_true(fm_menu.ai_assistant_ask.enabled_func())
      assert.are.equal(
        T(gettext("Ask %1"), "Gemini"),
        fm_menu.ai_assistant_ask.text_func()
      )
      assert.is_true(reader_menu.ai_assistant_ask_book.enabled_func())
      assert.are.equal(
        T(gettext("Ask %1 about this book"), "Gemini"),
        reader_menu.ai_assistant_ask_book.text_func()
      )

      -- Deleting all providers disables both top-level entries and falls back to generic labels.
      assert.is_true(reader_plugin:getSettings():deleteProvider(p2.id))
      assert.is_true(reader_plugin:getSettings():deleteProvider(p1.id))
      reader_plugin:getSettings():flush()
      fm_plugin._settings = nil

      assert.is_false(fm_menu.ai_assistant_ask.enabled_func())
      assert.are.equal(
        T(gettext("Ask %1"), "AI"),
        fm_menu.ai_assistant_ask.text_func()
      )
      assert.is_false(reader_menu.ai_assistant_ask_book.enabled_func())
      assert.are.equal(
        gettext("Ask AI about this book"),
        reader_menu.ai_assistant_ask_book.text_func()
      )
    end
  )

  it(
    "opens general ResultViewer and Ask InputDialog via openGeneralViewer and handles missing API key",
    function()
      local Assistant = require("plugins/assistant.koplugin/main")
      local Request = require("plugins/assistant.koplugin/request")
      local Settings = require("plugins/assistant.koplugin/settings")
      local fm_plugin = Assistant:new({
        ui = {
          menu = { registerToMainMenu = function() end },
        },
      })
      assert(fm_plugin:getSettings():saveProvider({
        name = "Claude",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1",
        model = "claude-sonnet-4-5",
      }))
      fm_plugin:getSettings():flush()

      local key_path, rel_path = assert(Settings.getKeyFilePath("Claude"))
      os.remove(key_path)
      local send_spy = spy.on(Request, "send")
      finally(function()
        send_spy:revert()
        os.remove(key_path)
      end)

      local fm_menu = {}
      fm_plugin:addToMainMenu(fm_menu)
      assert.is_table(fm_menu.ai_assistant_ask)

      -- Missing API key surfaces InfoMessage cleanly without opening ResultViewer.
      assert.is_nil(fm_plugin:openGeneralViewer())
      local info_msg = UIManager:getTopmostVisibleWidget()
      assert.is_table(info_msg)
      assert.is_truthy(info_msg.text:find(rel_path, 1, true))
      assert.spy(send_spy).was_not_called()
      close_all_widgets()

      -- Active provider with API key opens ResultViewer and immediately opens Ask InputDialog.
      assert(Settings.writeKeyFile("Claude", "sk-test-key"))
      fm_menu.ai_assistant_ask.callback()
      local ask_dialog = top_titled_widget()
      assert.is_table(ask_dialog)
      assert.are.equal(gettext("Ask"), ask_dialog.title)
      assert.spy(send_spy).was_not_called()

      find_button(ask_dialog, gettext("Cancel")).callback()
      local viewer = top_titled_widget()
      assert.is_table(viewer)
      assert.are.equal("Claude (claude-sonnet-4-5)", viewer.title)
      assert.are.equal("general", viewer.conversation.mode)
      assert.are.equal("", viewer.conversation:buildContextText())
      assert.are.same({}, viewer.quick_prompts)
      UIManager:close(viewer)

      local returned_viewer = fm_plugin:openGeneralViewer()
      assert.is_table(returned_viewer)
      assert.are.equal("general", returned_viewer.conversation.mode)
      assert.are.equal(gettext("Ask"), top_titled_widget().title)
      assert.spy(send_spy).was_not_called()
    end
  )
end)
