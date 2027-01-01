describe("KOSync plugin tests", function()
  local KOSyncClass, KOSyncClient, kosync, mock_ui, mock_client
  local Device, UIManager, NetworkMgr, Dispatcher, G_reader_settings, MultiInputDialog, BackgroundJobs, ReaderUI, gettext
  local match, test_file, test_file_md5

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    match = require("luassert.match")
    test_file = "/tmp/kosync_spec_" .. require("ffi/util").getpid() .. ".epub"
    local f = assert(io.open(test_file, "wb"))
    f:write("kosync fixture content")
    f:close()
    test_file_md5 = require("util").partialMD5(test_file)
  end)

  teardown(function()
    os.remove(test_file)
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  local function forkLikeInsertKeyed(job)
    local res = false
    if job.action then
      local ok, ret = pcall(job.action)
      if ok then
        res = ret
      end
    end
    job.result = res
    if job.callback then
      job.callback(job)
    end
    return true
  end

  local function lastShownText()
    local call_args = UIManager.show.calls[#UIManager.show.calls].refs
    return (call_args[2] or call_args[1]).text
  end

  before_each(function()
    Device = require("device")
    UIManager = require("ui/uimanager")
    NetworkMgr = require("ui/network/manager")
    Dispatcher = require("dispatcher")
    MultiInputDialog = require("ui/widget/multiinputdialog")
    gettext = require("gettext")
    G_reader_settings = _G.G_reader_settings

    G_reader_settings:delete("kosync")
    G_reader_settings:delete("device_id")
    G_reader_settings:delete("wifi_enable_action")

    KOSyncClass = dofile("plugins/kosync.koplugin/main.lua")

    mock_ui = {
      menu = {
        registerToMainMenu = spy.new(function() end),
      },
      document = {
        file = test_file,
        info = {
          has_pages = true,
        },
      },
      paging = {
        getLastPercent = function()
          return 0.5
        end,
        getLastProgress = function()
          return "50"
        end,
      },
      rolling = {
        getLastPercent = function()
          return 0.5
        end,
        getLastProgress = function()
          return "/xpointer(1)"
        end,
      },
      doc_settings = require("luasettings"):extend({
        data = {},
      }),
      view = {
        document = {
          file = test_file,
        },
      },
    }

    mock_client = {
      register = spy.new(function(_, username, userkey)
        return true, { message = "Registered" }
      end),
      authorize = spy.new(function(_, username, userkey)
        return true, { message = "Authorized" }
      end),
      update_progress = spy.new(
        function(
          self_arg,
          username,
          userkey,
          doc_digest,
          progress,
          percentage,
          device_model,
          device_id
        )
          return true, { message = "Progress updated" }
        end
      ),
      get_progress = spy.new(function(self_arg, username, userkey, doc_digest)
        return true,
          {
            progress = "60",
            percentage = 0.6,
            device = "OtherDevice",
            device_id = "other_id",
            timestamp = 1000,
          }
      end),
    }

    stub(NetworkMgr, "isOnline")
    NetworkMgr.isOnline.returns(true)

    stub(NetworkMgr, "runWhenOnline", function(...)
      for _, arg in ipairs({ ... }) do
        if type(arg) == "function" then
          arg()
        end
      end
      return true
    end)
    stub(NetworkMgr, "willRerunWhenOnline", function(...)
      for _, arg in ipairs({ ... }) do
        if type(arg) == "function" then
          arg()
        end
      end
      return false
    end)
    stub(NetworkMgr, "shouldRestoreWifi")
    NetworkMgr.shouldRestoreWifi.returns(false)

    stub(UIManager, "show")
    stub(UIManager, "close")
    stub(UIManager, "broadcastEvent")
    stub(UIManager, "scheduleIn", function(self_arg, delay, callback)
      local cb = type(self_arg) == "function" and self_arg or callback
      if cb then
        cb()
      end
    end)
    stub(UIManager, "runWith", function(...)
      for _, arg in ipairs({ ... }) do
        if type(arg) == "function" then
          arg()
        end
      end
    end)

    stub(MultiInputDialog, "new", function(self_arg, spec)
      local s = (type(self_arg) == "table" and self_arg.fields) and self_arg
        or spec
      s.fields_value = { "", "" }
      s.getFields = function(self_field)
        return self_field.fields_value
      end
      return s
    end)

    ReaderUI = require("apps/reader/readerui")
    ReaderUI.instance = mock_ui

    BackgroundJobs = require("background_jobs")
    stub(BackgroundJobs, "insertKeyed", forkLikeInsertKeyed)

    kosync = KOSyncClass:new({
      ui = mock_ui,
      path = "plugins/kosync.koplugin",
    })
    KOSyncClient = require("plugins/kosync.koplugin/KOSyncClient")
    stub(KOSyncClient, "new", function(_, o)
      mock_client.custom_url = o.custom_url
      return mock_client
    end)
  end)

  after_each(function()
    ReaderUI.instance = nil

    if
      type(BackgroundJobs.insertKeyed) == "table"
      and BackgroundJobs.insertKeyed.revert
    then
      BackgroundJobs.insertKeyed:revert()
    end

    NetworkMgr.isOnline:revert()
    NetworkMgr.runWhenOnline:revert()
    NetworkMgr.willRerunWhenOnline:revert()
    NetworkMgr.shouldRestoreWifi:revert()

    UIManager.show:revert()
    UIManager.close:revert()
    UIManager.broadcastEvent:revert()
    UIManager.scheduleIn:revert()
    UIManager.runWith:revert()

    MultiInputDialog.new:revert()

    KOSyncClient.new:revert()

    package.unload("plugins/kosync.koplugin/main")
    G_reader_settings:delete("kosync")
    G_reader_settings:delete("device_id")
    G_reader_settings:delete("wifi_enable_action")
  end)

  describe("Initialization", function()
    it("initializes default settings and registers to main menu", function()
      kosync:init()

      assert.is_not_nil(kosync.settings)
      assert.are.equal(false, kosync.settings.auto_sync)
      assert.are.equal(1, kosync.settings.sync_forward) -- PROMPT
      assert.are.equal(3, kosync.settings.sync_backward) -- DISABLE
      assert.are.equal(0, kosync.settings.checksum_method) -- BINARY
      assert
        .spy(mock_ui.menu.registerToMainMenu)
        .was_called_with(mock_ui.menu, kosync)
      assert.is_not_nil(G_reader_settings:read("device_id"))
    end)

    it(
      "disables auto_sync if seamless wifi toggle enabled but wifi_enable_action is not turn_on",
      function()
        stub(Device, "hasSeamlessWifiToggle")
        Device.hasSeamlessWifiToggle.returns(true)
        G_reader_settings:save("wifi_enable_action", "prompt")
        G_reader_settings:save("kosync", { auto_sync = true })

        kosync:init()

        assert.is_false(kosync.settings.auto_sync)

        Device.hasSeamlessWifiToggle:revert()
      end
    )

    it(
      "initializes document state during init only when ui:ready() returns true",
      function()
        local get_stub = stub(kosync, "_getProgress")
        finally(function()
          get_stub:revert()
        end)

        kosync.data_initialized = nil
        G_reader_settings:save("kosync", { auto_sync = true })
        G_reader_settings:save("wifi_enable_action", "turn_on")
        mock_ui.doc_settings:save("partial_md5_checksum", "legacy_md5")
        mock_ui.doc_props = { title = "Book" }
        mock_ui.ready = nil
        kosync:init()
        assert.is_falsy(kosync.data_initialized)
        assert.stub(get_stub).was_not_called()

        mock_ui.ready = function()
          return false
        end
        kosync:init()
        assert.is_falsy(kosync.data_initialized)
        assert.stub(get_stub).was_not_called()

        mock_ui.ready = function()
          return true
        end
        kosync:init()
        assert.is_true(kosync.data_initialized)
        assert.stub(get_stub).was_called(1)
      end
    )

    it(
      "does not re-initialize document state if already initialized",
      function()
        kosync.data_initialized = true
        stub(kosync, "_getProgress")

        kosync:initDocumentState()

        assert.stub(kosync._getProgress).was_not_called()
        kosync._getProgress:revert()
      end
    )
  end)

  describe("Dispatcher Actions & Reader Ready", function()
    it("registers dispatcher actions and handles onReaderReady", function()
      stub(Dispatcher, "registerAction")
      stub(kosync, "initDocumentState")

      kosync:onDispatcherRegisterActions()
      assert.stub(Dispatcher.registerAction).was_called(2)

      kosync:onReaderReady()
      assert.stub(kosync.initDocumentState).was_called_with(match.is_table())

      Dispatcher.registerAction:revert()
      kosync.initDocumentState:revert()
    end)
  end)

  describe("Settings Mutators", function()
    it("sets custom server correctly when valid", function()
      kosync:init()
      kosync:setCustomServer("https://sync.example.com")
      assert.are.equal(
        "https://sync.example.com",
        kosync.settings.custom_server
      )

      kosync:setCustomServer("")
      assert.is_nil(kosync.settings.custom_server)
    end)

    it("reverts custom server and shows warning when invalid", function()
      kosync:init()
      kosync.settings.custom_server = "https://old.example.com"
      stub(KOSyncClient, "new", function()
        error("invalid url")
      end)

      kosync:setCustomServer("invalid_url")

      assert.are.equal("https://old.example.com", kosync.settings.custom_server)
      assert.are.equal("invalid_url", kosync.last_custom_server_attempt)
      assert.stub(UIManager.show).was_called()
      KOSyncClient.new:revert()
    end)

    it("updates custom server and recreates client when valid", function()
      kosync:init()
      kosync:setCustomServer("https://sync.example.com")
      assert.are.equal(
        "https://sync.example.com",
        kosync.settings.custom_server
      )
      assert.are.equal("https://sync.example.com", mock_client.custom_url)
    end)

    it(
      "treats default 'https://' input as reset to default without error or stale retry",
      function()
        KOSyncClient.new:revert()
        finally(function()
          stub(KOSyncClient, "new", function(_, o)
            mock_client.custom_url = o.custom_url
            return mock_client
          end)
        end)

        kosync:init()
        local menu_items = {}
        kosync:addToMainMenu(menu_items)
        local custom_server_item = menu_items.progress_sync.sub_item_table[1]
        assert.are.equal("https://", custom_server_item.tap_input_func().input)

        kosync:setCustomServer("https://sync.example.com")
        assert.are.equal(
          "https://sync.example.com",
          kosync.settings.custom_server
        )
        assert.is_nil(kosync.last_custom_server_attempt)

        kosync:setCustomServer("invalid_url")
        assert.are.equal(
          "https://sync.example.com",
          kosync.settings.custom_server
        )
        assert.are.equal("invalid_url", kosync.last_custom_server_attempt)
        assert.stub(UIManager.show).was_called(1)
        UIManager.show:clear()

        kosync:setCustomServer("https://")
        assert.is_nil(kosync.settings.custom_server)
        assert.is_nil(kosync.last_custom_server_attempt)
        assert.stub(UIManager.show).was_not_called()
        assert.are.equal("https://", custom_server_item.tap_input_func().input)

        kosync:setCustomServer("bad_url")
        assert.is_nil(kosync.settings.custom_server)
        assert.are.equal("bad_url", kosync.last_custom_server_attempt)
        assert.are.equal("bad_url", custom_server_item.tap_input_func().input)
        assert.stub(UIManager.show).was_called(1)
        UIManager.show:clear()

        kosync:setCustomServer("https://sync.example.com")
        assert.are.equal(
          "https://sync.example.com",
          kosync.settings.custom_server
        )
        assert.is_nil(kosync.last_custom_server_attempt)
        assert.stub(UIManager.show).was_not_called()

        kosync:setCustomServer("")
        assert.is_nil(kosync.settings.custom_server)
        assert.are.equal("https://", custom_server_item.tap_input_func().input)
      end
    )

    it("sets sync strategies and checksum method", function()
      kosync:init()
      kosync:setSyncForward(2)
      assert.are.equal(2, kosync.settings.sync_forward)

      kosync:setSyncBackward(1)
      assert.are.equal(1, kosync.settings.sync_backward)

      kosync:setChecksumMethod(1)
      assert.are.equal(1, kosync.settings.checksum_method)
    end)
  end)

  describe("Main Menu Construction", function()
    it("adds kosync menu items to main menu", function()
      kosync:init()
      local menu_items = {}
      kosync:addToMainMenu(menu_items)

      assert.is_not_nil(menu_items.progress_sync)
      local sub_items = menu_items.progress_sync.sub_item_table
      assert.is_table(sub_items)
    end)

    it("handles custom server menu item tap_input_func", function()
      kosync:init()
      local menu_items = {}
      kosync:addToMainMenu(menu_items)
      local custom_server_item = menu_items.progress_sync.sub_item_table[1]

      local input_spec = custom_server_item.tap_input_func()
      assert.are.equal("https://", input_spec.input)

      stub(kosync, "setCustomServer")
      input_spec.callback("https://new.example.com")
      assert
        .stub(kosync.setCustomServer)
        .was_called_with(match.is_table(), "https://new.example.com")
      kosync.setCustomServer:revert()
    end)

    it("handles login/logout menu item text and callback", function()
      kosync:init()
      local menu_items = {}
      kosync:addToMainMenu(menu_items)
      local login_item = menu_items.progress_sync.sub_item_table[2]

      -- When logged out
      assert.is_truthy(
        login_item.text_func():find(gettext("Register") .. " / " .. gettext("Login"), 1, true)
      )
      local cb = login_item.callback_func()
      stub(kosync, "_login")
      cb("mock_menu")
      assert.stub(kosync._login).was_called_with(match.is_table(), "mock_menu")

      -- When logged in
      kosync.settings.userkey = "dummy_userkey"
      assert.are.equal(gettext("Logout"), login_item.text_func())
      local cb_logout = login_item.callback_func()
      stub(kosync, "_logout")
      cb_logout("mock_menu")
      assert.stub(kosync._logout).was_called_with(match.is_table(), "mock_menu")
    end)

    it("handles auto_sync menu item callback and wifi check", function()
      kosync:init()
      local menu_items = {}
      kosync:addToMainMenu(menu_items)
      local auto_sync_item = menu_items.progress_sync.sub_item_table[3]

      assert.is_false(auto_sync_item.checked_func())
      assert.is_string(auto_sync_item.help_text)

      -- Toggle auto_sync ON (calls _getProgress)
      stub(kosync, "_getProgress")
      auto_sync_item.callback()
      assert.is_true(kosync.settings.auto_sync)
      assert.stub(kosync._getProgress).was_called_with(match.is_table(), true)

      -- Toggle auto_sync OFF (calls _updateProgress)
      stub(kosync, "_updateProgress")
      auto_sync_item.callback()
      assert.is_false(kosync.settings.auto_sync)
      assert
        .stub(kosync._updateProgress)
        .was_called_with(match.is_table(), true)

      -- Wifi check block when toggle ON
      stub(Device, "hasSeamlessWifiToggle")
      Device.hasSeamlessWifiToggle.returns(true)
      G_reader_settings:save("wifi_enable_action", "prompt")
      auto_sync_item.callback()
      assert.is_false(kosync.settings.auto_sync)
      assert.stub(UIManager.show).was_called()

      Device.hasSeamlessWifiToggle:revert()
    end)

    it("handles sync strategy and checksum menu subitems", function()
      kosync:init()
      local menu_items = {}
      kosync:addToMainMenu(menu_items)

      -- Sync forward menu item (index 4)
      local forward_item = menu_items.progress_sync.sub_item_table[4]
      assert.is_string(forward_item.text_func())
      forward_item.sub_item_table[1].callback() -- Silently
      assert.are.equal(2, kosync.settings.sync_forward)
      assert.is_true(forward_item.sub_item_table[1].checked_func())

      forward_item.sub_item_table[2].callback() -- Prompt
      assert.are.equal(1, kosync.settings.sync_forward)
      assert.is_true(forward_item.sub_item_table[2].checked_func())

      forward_item.sub_item_table[3].callback() -- Never
      assert.are.equal(3, kosync.settings.sync_forward)
      assert.is_true(forward_item.sub_item_table[3].checked_func())

      -- Sync backward menu item (index 5)
      local backward_item = menu_items.progress_sync.sub_item_table[5]
      assert.is_string(backward_item.text_func())
      backward_item.sub_item_table[1].callback() -- Silently
      assert.are.equal(2, kosync.settings.sync_backward)

      backward_item.sub_item_table[2].callback() -- Prompt
      assert.are.equal(1, kosync.settings.sync_backward)

      backward_item.sub_item_table[3].callback() -- Never
      assert.are.equal(3, kosync.settings.sync_backward)

      -- Push / Pull items (index 6 & 7)
      local push_item = menu_items.progress_sync.sub_item_table[6]
      local pull_item = menu_items.progress_sync.sub_item_table[7]
      assert.is_false(push_item.enabled_func())
      assert.is_false(pull_item.enabled_func())
      kosync.settings.userkey = "valid"
      assert.is_true(push_item.enabled_func())
      assert.is_true(pull_item.enabled_func())

      stub(kosync, "_updateProgress")
      push_item.callback()
      assert
        .stub(kosync._updateProgress)
        .was_called_with(match.is_table(), true)

      stub(kosync, "_getProgress")
      pull_item.callback()
      assert.stub(kosync._getProgress).was_called_with(match.is_table(), true)

      -- Checksum method subitems (index 8)
      local checksum_item = menu_items.progress_sync.sub_item_table[8]
      checksum_item.sub_item_table[2].callback() -- Filename
      assert.are.equal(1, kosync.settings.checksum_method)
      assert.is_true(checksum_item.sub_item_table[2].checked_func())

      checksum_item.sub_item_table[1].callback() -- Binary
      assert.are.equal(0, kosync.settings.checksum_method)
      assert.is_true(checksum_item.sub_item_table[1].checked_func())
    end)
  end)

  describe("Login and Registration", function()

    it("shows login dialog and handles invalid user input", function()
      kosync:init()
      kosync:_login()

      assert.stub(UIManager.show).was_called()
      local call_args = UIManager.show.calls[1].refs
      local dialog = call_args[2] or call_args[1]
      assert.is_not_nil(dialog)

      dialog.fields_value = { "", "" }

      -- Click Login with empty fields
      local buttons = dialog.buttons[1]
      local login_btn = buttons[2]
      login_btn.callback()
      assert.stub(UIManager.show).was_called(2) -- Error InfoMessage shown

      -- Click Cancel button
      local cancel_btn = buttons[1]
      cancel_btn.callback()
      assert.stub(UIManager.close).was_called_with(match.is_table(), dialog)
    end)

    it("triggers _doLogin when valid fields submitted", function()
      kosync:init()
      stub(kosync, "_doLogin")
      kosync:_login()

      local call_args = UIManager.show.calls[1].refs
      local dialog = call_args[2] or call_args[1]
      dialog.fields_value = { "testuser", "testpass" }

      local login_btn = dialog.buttons[1][2]
      login_btn.callback()

      assert
        .stub(kosync._doLogin)
        .was_called_with(match.is_table(), "testuser", "testpass", nil)
    end)

    it("triggers _doRegister when register button clicked", function()
      kosync:init()
      stub(kosync, "_doRegister")
      kosync:_login()

      local call_args = UIManager.show.calls[1].refs
      local dialog = call_args[2] or call_args[1]

      -- Invalid input test on register
      dialog.fields_value = { "", "" }
      local reg_btn = dialog.buttons[1][3]
      reg_btn.callback()
      assert.stub(UIManager.show).was_called(2)

      -- Valid input test on register
      dialog.fields_value = { "newuser", "newpass" }
      reg_btn.callback()
      assert
        .stub(kosync._doRegister)
        .was_called_with(match.is_table(), "newuser", "newpass", nil)
      assert
        .stub(UIManager.runWith)
        .was_called_with(match.is_table(), match.is_function(), gettext("Registering. Please wait…"))
    end)

    it("handles _doLogin success and failure cases", function()
      kosync:init()
      local mock_menu = { updateItems = spy.new(function() end) }

      -- Success case
      kosync:_doLogin("user1", "pass1", mock_menu)
      assert.are.equal("user1", kosync.settings.username)
      assert.is_string(kosync.settings.userkey)
      assert.spy(mock_menu.updateItems).was_called()
      assert.are.equal(gettext("Logged in to KOReader server."), lastShownText())
      local userkey = kosync.settings.userkey

      -- Server rejects the login with a message
      mock_client.authorize = spy.new(function()
        return false, { message = "Account suspended" }
      end)
      kosync:_doLogin("user1", "wrongpass", mock_menu)
      assert.are.equal(
        gettext("Cannot login: %1"):gsub("%%1", "Account suspended"),
        lastShownText()
      )

      -- Request fails without a response body or with whitespace body
      for _, tc in ipairs({
        { body = nil },
        { body = { message = "" } },
        { body = { message = "   " } },
        { body = "   " },
      }) do
        UIManager.show:clear()
        mock_client.authorize = spy.new(function()
          return false, tc.body
        end)
        kosync:_doLogin("user1", "wrongpass", mock_menu)
        assert.stub(UIManager.show).was_called(1)
        assert.are.equal(
          gettext("Cannot login: %1"):gsub("%%1", gettext("Unknown server error")),
          lastShownText()
        )
      end

      -- Request not sent, e.g. offline
      mock_client.authorize = spy.new(function()
        return false, "offline"
      end)
      local orig_lang = gettext.current_lang
      gettext.changeLang("zh_CN")
      finally(function()
        gettext.changeLang(orig_lang)
      end)
      local expected = gettext("Cannot login: %1"):gsub("%%1", gettext("offline"))
      assert.are_not.equal("offline", gettext("offline"))
      kosync:_doLogin("user1", "wrongpass", mock_menu)
      assert.are.equal(expected, lastShownText())

      -- Failures keep the logged-in account
      assert.are.equal(userkey, kosync.settings.userkey)
      assert.spy(mock_menu.updateItems).was_called(1)
    end)

    it("handles _doRegister success and failure cases", function()
      kosync:init()
      local mock_menu = { updateItems = spy.new(function() end) }

      -- Success case
      kosync:_doRegister("user2", "pass2", mock_menu)
      assert.are.equal("user2", kosync.settings.username)
      assert.is_string(kosync.settings.userkey)
      assert.spy(mock_menu.updateItems).was_called()
      assert.are.equal(gettext("Registered to KOReader server."), lastShownText())
      local userkey = kosync.settings.userkey

      -- Server rejects the registration with a message
      mock_client.register = spy.new(function()
        return false, { message = "Registration forbidden" }
      end)
      kosync:_doRegister("user3", "pass3", mock_menu)
      assert.are.equal(
        gettext("Cannot register: %1"):gsub("%%1", "Registration forbidden"),
        lastShownText()
      )

      -- Request fails without a response body or with empty fields
      for _, tc in ipairs({
        { body = nil },
        { body = { message = "" } },
        { body = { message = "   " } },
        { body = "   " },
      }) do
        UIManager.show:clear()
        mock_client.register = spy.new(function()
          return false, tc.body
        end)
        kosync:_doRegister("user3", "pass3", mock_menu)
        assert.stub(UIManager.show).was_called(1)
        assert.are.equal(
          gettext("Cannot register: %1"):gsub("%%1", gettext("Unknown server error")),
          lastShownText()
        )
      end

      -- Request not sent, e.g. offline
      mock_client.register = spy.new(function()
        return false, "offline"
      end)
      local orig_lang = gettext.current_lang
      gettext.changeLang("zh_CN")
      finally(function()
        gettext.changeLang(orig_lang)
      end)
      local expected = gettext("Cannot register: %1"):gsub("%%1", gettext("offline"))
      assert.are_not.equal("offline", gettext("offline"))
      kosync:_doRegister("user3", "pass3", mock_menu)
      assert.are.equal(expected, lastShownText())

      -- Failures keep the registered account
      assert.are.equal("user2", kosync.settings.username)
      assert.are.equal(userkey, kosync.settings.userkey)
      assert.spy(mock_menu.updateItems).was_called(1)
    end)

    it("handles _logout", function()
      kosync:init()
      kosync.settings.userkey = "some_key"
      kosync.settings.auto_sync = false
      local mock_menu = { updateItems = spy.new(function() end) }

      kosync:_logout(mock_menu)

      assert.is_nil(kosync.settings.userkey)
      assert.is_true(kosync.settings.auto_sync)
      assert.spy(mock_menu.updateItems).was_called()
    end)
  end)

  describe("Progress & Document Digest", function()
    it(
      "calculates document progress for paged and rolling documents",
      function()
        kosync:init()

        -- Paged document
        mock_ui.document.info.has_pages = true
        assert.are.equal(0.5, kosync:_getLastPercent())
        assert.are.equal("50", kosync:_getLastProgress())

        -- Rolling document
        mock_ui.document.info.has_pages = false
        assert.are.equal(0.5, kosync:_getLastPercent())
        assert.are.equal("/xpointer(1)", kosync:_getLastProgress())
      end
    )

    it("calculates document digest based on checksum method", function()
      kosync:init()

      -- BINARY checksum method computes live partialMD5 (ignores legacy doc_settings key)
      kosync.settings.checksum_method = 0
      mock_ui.doc_settings:save("partial_md5_checksum", "stale_legacy_md5")
      assert.are.equal(test_file_md5, kosync:_getDocumentDigest())

      -- Modifying a file on disk updates BINARY digest without changing FILENAME digest
      local tmp_book = "/tmp/kosync_live_md5_"
        .. require("ffi/util").getpid()
        .. ".epub"
      local elapsed_stub = stub(
        UIManager,
        "getElapsedTimeSinceBoot",
        function()
          return require("ui/time").s(100)
        end
      )
      finally(function()
        elapsed_stub:revert()
        os.remove(tmp_book)
        mock_ui.document = {
          file = test_file,
          info = { has_pages = true },
        }
      end)
      local f = assert(io.open(tmp_book, "wb"))
      f:write("version 1")
      f:close()
      mock_ui.document.file = tmp_book
      kosync.settings.checksum_method = 0
      local digest_v1 = kosync:_getDocumentDigest()
      kosync.settings.checksum_method = 1
      local filename_v1 = kosync:_getDocumentDigest()
      f = assert(io.open(tmp_book, "wb"))
      f:write("version 2 updated")
      f:close()
      kosync.settings.checksum_method = 0
      local digest_v2 = kosync:_getDocumentDigest()
      kosync.settings.checksum_method = 1
      assert.are_not.equal(digest_v1, digest_v2)
      assert.are.equal(filename_v1, kosync:_getDocumentDigest())

      -- Deleted/missing file returns nil digest and skips sync without advancing debounce timestamps
      os.remove(tmp_book)
      kosync.settings.checksum_method = 0
      assert.is_nil(kosync:_getDocumentDigest())
      kosync.settings.username = "u"
      kosync.settings.userkey = "k"
      kosync.push_timestamp = 0
      kosync.pull_timestamp = 0

      UIManager.show:clear()
      mock_client.update_progress:clear()
      kosync:_updateProgress(true)
      assert.stub(UIManager.show).was_called(1)
      assert.are.equal(
        gettext("Failed to compute document checksum for progress sync."),
        lastShownText()
      )
      assert.spy(mock_client.update_progress).was_not_called()
      assert.are.equal(0, kosync.push_timestamp)

      UIManager.show:clear()
      mock_client.get_progress:clear()
      kosync:_getProgress(true)
      assert.stub(UIManager.show).was_called(1)
      assert.are.equal(
        gettext("Failed to compute document checksum for progress sync."),
        lastShownText()
      )
      assert.spy(mock_client.get_progress).was_not_called()
      assert.are.equal(0, kosync.pull_timestamp)

      UIManager.show:clear()
      mock_client.update_progress:clear()
      kosync:_updateProgress(false)
      assert.stub(UIManager.show).was_not_called()
      assert.spy(mock_client.update_progress).was_not_called()
      assert.are.equal(0, kosync.push_timestamp)

      UIManager.show:clear()
      mock_client.get_progress:clear()
      kosync:_getProgress(false)
      assert.stub(UIManager.show).was_not_called()
      assert.spy(mock_client.get_progress).was_not_called()
      assert.are.equal(0, kosync.pull_timestamp)

      -- FILENAME checksum method
      mock_ui.document.file = test_file
      kosync.settings.checksum_method = 1
      assert.is_string(kosync:_getDocumentDigest())

      -- FILENAME when document.file is nil
      mock_ui.document.file = nil
      assert.has_error(function()
        kosync:_getDocumentDigest()
      end)
      mock_ui.document.file = test_file

      -- When self.ui.document is nil
      mock_ui.document = nil
      assert.has_error(function()
        kosync:_getDocumentDigest()
      end)
    end)

    it("checks if current document matches", function()
      kosync:init()
      kosync.settings.checksum_method = 0

      assert.is_true(kosync:_isCurrentDocument(test_file_md5))
      assert.is_false(kosync:_isCurrentDocument("other_checksum"))

      -- UI instance mismatch
      ReaderUI.instance = {}
      assert.is_false(kosync:_isCurrentDocument(test_file_md5))
      ReaderUI.instance = mock_ui

      -- self.ui is nil
      local original_ui = kosync.ui
      kosync.ui = nil
      assert.is_false(kosync:_isCurrentDocument(test_file_md5))
      kosync.ui = original_ui

      -- self.ui.document is nil
      local original_doc = mock_ui.document
      mock_ui.document = nil
      assert.is_false(kosync:_isCurrentDocument(test_file_md5))
      mock_ui.document = original_doc

      -- doc_digest is nil
      assert.has_error(function()
        kosync:_isCurrentDocument(nil)
      end)

      -- FILENAME checksum method
      kosync.settings.checksum_method = 1
      local filename_digest = kosync:_getDocumentDigest()
      assert.is_string(filename_digest)
      assert.is_true(kosync:_isCurrentDocument(filename_digest))
      assert.is_false(kosync:_isCurrentDocument("wrong_digest"))
    end)

    it("syncs to progress for paged and rolling documents", function()
      kosync:init()

      -- Paged document
      mock_ui.document.info.has_pages = true
      kosync:_syncToProgress("10", 0.1)
      assert.stub(UIManager.broadcastEvent).was_called()

      -- Rolling document
      UIManager.broadcastEvent:clear()
      mock_ui.document.info.has_pages = false
      kosync:_syncToProgress("/xpointer(2)", 0.2)
      assert.stub(UIManager.broadcastEvent).was_called()

      -- When document is nil
      mock_ui.document = nil
      kosync:_syncToProgress("10", 0.1)
    end)
  end)

  describe("Push Progress", function()
    it("prompts login when trying to push without login", function()
      kosync:init()
      kosync.settings.username = nil
      kosync.settings.userkey = nil

      kosync:_updateProgress(true)
      assert.stub(UIManager.show).was_called()
    end)

    it("debounces push progress when non-interactive", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"

      kosync.push_timestamp = UIManager:getElapsedTimeSinceBoot()
      mock_client.update_progress:clear()

      kosync:_updateProgress(false)
      assert.spy(mock_client.update_progress).was_not_called()
    end)

    it("pushes progress successfully in interactive mode", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"

      kosync:_updateProgress(true)
      assert.spy(mock_client.update_progress).was_called()
      assert.stub(UIManager.show).was_called()
    end)

    it("handles push progress failure in interactive mode", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"

      -- Client returns ok = false with various error payloads
      for _, tc in ipairs({
        { body = { message = "Server busy" }, expect = "Server busy" },
        { body = "timeout", expect = "timeout" },
        { body = "offline", expect = gettext("offline") },
        { body = nil, expect = gettext("Unknown server error") },
        { body = { message = "" }, expect = gettext("Unknown server error") },
        { body = { message = "   " }, expect = gettext("Unknown server error") },
        { body = "   ", expect = gettext("Unknown server error") },
      }) do
        UIManager.show:clear()
        kosync.push_timestamp = 0
        mock_client.update_progress = spy.new(function()
          return false, tc.body
        end)
        kosync:_updateProgress(true)
        assert.stub(UIManager.show).was_called(1)
        assert.are.equal(
          gettext("Failed to sync progress: %1"):gsub("%%1", tc.expect),
          lastShownText()
        )
      end

      -- Pull error surfaces server, transport, offline, and fallback messages
      for _, tc in ipairs({
        { body = { message = "Unauthorized" }, expect = "Unauthorized" },
        { body = "connection refused", expect = "connection refused" },
        { body = "offline", expect = gettext("offline") },
        { body = { message = "" }, expect = gettext("Unknown server error") },
        { body = { message = "   " }, expect = gettext("Unknown server error") },
        { body = "   ", expect = gettext("Unknown server error") },
      }) do
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        mock_client.get_progress = spy.new(function()
          return false, tc.body
        end)
        kosync:_getProgress(true)
        assert.stub(UIManager.show).was_called(1)
        assert.are.equal(
          gettext("Failed to sync progress: %1"):gsub("%%1", tc.expect),
          lastShownText()
        )
      end
    end)

    it("shows the interactive push message once online", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      -- Offline: runWhenOnline keeps the callback until the network is up.
      local on_online
      NetworkMgr.runWhenOnline:revert()
      stub(NetworkMgr, "runWhenOnline", function(_, callback)
        on_online = callback
      end)

      kosync:_updateProgress(true)
      assert.stub(UIManager.runWith).was_not_called()
      assert.spy(mock_client.update_progress).was_not_called()

      on_online()
      assert
        .stub(UIManager.runWith)
        .was_called_with(match.is_table(), match.is_function(), gettext("Pushing progress…"))
      assert.spy(mock_client.update_progress).was_called()
    end)

    it("pushes progress via background job when non-interactive", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      kosync.push_timestamp = 0

      local insert_keyed_called = false
      stub(BackgroundJobs, "insertKeyed", function(job)
        insert_keyed_called = true
        assert.are.equal("fork", job.executable)
        assert.is_function(job.action)
        assert.is_function(job.callback)
        local res = false
        local ok, ret = pcall(job.action)
        if ok then
          res = ret
        end
        assert.is_table(res)
        assert.is_true(res.ok)
        job.result = res
        job.callback(job)
        return true
      end)

      UIManager.show:clear()
      kosync:_updateProgress(false)

      assert.is_true(insert_keyed_called)
      assert.spy(mock_client.update_progress).was_called()
      assert.stub(UIManager.show).was_not_called()
      BackgroundJobs.insertKeyed:revert()
    end)

    it(
      "pushes progress in background even if document was closed before action executes",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.push_timestamp = 0

        local action_executed = false
        stub(BackgroundJobs, "insertKeyed", function(job)
          -- Simulate document closing before subprocess action runs
          mock_ui.document = nil
          ReaderUI.instance = nil
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          action_executed = true
          assert.is_table(res)
          assert.is_true(res.ok)
          job.result = res
          job.callback(job)
          return true
        end)

        kosync:_updateProgress(false)
        assert.is_true(action_executed)
        assert.spy(mock_client.update_progress).was_called()

        -- Restore
        ReaderUI.instance = mock_ui
        mock_ui.document = {
          file = test_file,
          info = { has_pages = true },
        }
        BackgroundJobs.insertKeyed:revert()
      end
    )

    it(
      "handles background push failure gracefully when job.result is non-table",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.push_timestamp = 0

        for _, bad_res in ipairs({ false, 222 }) do
          stub(BackgroundJobs, "insertKeyed", function(job)
            job.result = bad_res
            job.callback(job)
            return true
          end)

          assert.has_no.errors(function()
            kosync:_updateProgress(false)
          end)
          BackgroundJobs.insertKeyed:revert()
          kosync.push_timestamp = 0
        end
      end
    )

    it(
      "handles background push subprocess action exception gracefully",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.push_timestamp = 0

        mock_client.update_progress = function()
          error("subprocess crashed: socket closed")
        end

        assert.has_no.errors(function()
          kosync:_updateProgress(false)
        end)
        assert.are.equal(0, kosync.push_timestamp)
      end
    )

    it(
      "defers background push via NetworkMgr:willRerunWhenOnline when offline",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.push_timestamp = 0

        local deferred_callback = nil
        NetworkMgr.willRerunWhenOnline:revert()
        stub(NetworkMgr, "willRerunWhenOnline", function(self_arg, cb)
          local callback = type(self_arg) == "function" and self_arg or cb
          deferred_callback = callback
          return true
        end)

        local insert_keyed_called = false
        stub(BackgroundJobs, "insertKeyed", function(job)
          insert_keyed_called = true
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          job.result = res
          job.callback(job)
          return true
        end)

        kosync:_updateProgress(false)
        assert.is_not_nil(deferred_callback)
        assert.is_false(insert_keyed_called)

        -- Simulate network coming back online
        deferred_callback()
        assert.is_true(insert_keyed_called)
        assert.spy(mock_client.update_progress).was_called()

        BackgroundJobs.insertKeyed:revert()
        NetworkMgr.willRerunWhenOnline:revert()
        stub(NetworkMgr, "willRerunWhenOnline", function(...)
          for _, arg in ipairs({ ... }) do
            if type(arg) == "function" then
              arg()
            end
          end
          return false
        end)
      end
    )

    it("resets push_timestamp on background push failure", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      kosync.push_timestamp = 0

      stub(BackgroundJobs, "insertKeyed", function(job)
        job.result = { ok = false }
        job.callback(job)
        return true
      end)

      kosync:_updateProgress(false)
      assert.are.equal(0, kosync.push_timestamp)
      BackgroundJobs.insertKeyed:revert()
    end)

    it(
      "defers background pull via NetworkMgr:willRerunWhenOnline when offline",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.pull_timestamp = 0

        local deferred_callback = nil
        NetworkMgr.willRerunWhenOnline:revert()
        stub(NetworkMgr, "willRerunWhenOnline", function(self_arg, cb)
          local callback = type(self_arg) == "function" and self_arg or cb
          deferred_callback = callback
          return true
        end)

        local insert_keyed_called = false
        stub(BackgroundJobs, "insertKeyed", function(job)
          insert_keyed_called = true
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          job.result = res
          job.callback(job)
          return true
        end)

        kosync:_getProgress(false)
        assert.is_not_nil(deferred_callback)
        assert.is_false(insert_keyed_called)

        -- Simulate network coming back online
        deferred_callback()
        assert.is_true(insert_keyed_called)
        assert.spy(mock_client.get_progress).was_called()

        BackgroundJobs.insertKeyed:revert()
        NetworkMgr.willRerunWhenOnline:revert()
        stub(NetworkMgr, "willRerunWhenOnline", function(...)
          for _, arg in ipairs({ ... }) do
            if type(arg) == "function" then
              arg()
            end
          end
          return false
        end)
      end
    )

    it("resets pull_timestamp on background pull failure", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      kosync.pull_timestamp = 12345

      stub(BackgroundJobs, "insertKeyed", function(job)
        job.result = { ok = false }
        job.callback(job)
        return true
      end)

      kosync:_getProgress(false)
      assert.are.equal(0, kosync.pull_timestamp)
      BackgroundJobs.insertKeyed:revert()
    end)

    it(
      "deduplicates concurrent background push jobs with identical state",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"

        BackgroundJobs.insertKeyed:revert()
        stub(BackgroundJobs, "insert", function() end)

        kosync.push_timestamp = 0
        kosync:_updateProgress(false)
        assert.stub(BackgroundJobs.insert).was_called(1)

        -- Reset push_timestamp to simulate another trigger while the first job is in flight
        kosync.push_timestamp = 0
        kosync:_updateProgress(false)
        -- Second insertKeyed must be filtered out as duplicate
        assert.stub(BackgroundJobs.insert).was_called(1)

        -- Completing the in-flight job clears its key from BackgroundJobs
        local job = BackgroundJobs.insert.calls[1].vals[1]
        job.callback({ result = { ok = true } })

        -- Now that the job finished, the next push should be accepted
        kosync.push_timestamp = 0
        kosync:_updateProgress(false)
        assert.stub(BackgroundJobs.insert).was_called(2)

        BackgroundJobs.insert:revert()
        BackgroundJobs.clearKeys()
        stub(BackgroundJobs, "insertKeyed", forkLikeInsertKeyed)
      end
    )
  end)

  describe("Pull Progress", function()
    it("prompts login when trying to pull without login", function()
      kosync:init()
      kosync.settings.username = nil
      kosync.settings.userkey = nil

      kosync:_getProgress(true)
      assert.stub(UIManager.show).was_called()
    end)

    it("debounces pull progress when non-interactive", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"

      kosync.pull_timestamp = UIManager:getElapsedTimeSinceBoot()
      mock_client.get_progress:clear()

      kosync:_getProgress(false)
      assert.spy(mock_client.get_progress).was_not_called()
    end)

    it(
      "handles missing progress or same device or already synchronized",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"

        -- Response without body/ok
        UIManager.show:clear()
        mock_client.get_progress = spy.new(function()
          return false, nil
        end)
        kosync:_getProgress(true)
        assert.stub(UIManager.show).was_called(1)

        -- Response without percentage
        UIManager.show:clear()
        mock_client.get_progress = spy.new(function()
          return true, {}
        end)
        kosync:_getProgress(true)
        assert.stub(UIManager.show).was_called(1)

        -- Response from same device
        UIManager.show:clear()
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.8,
              device = Device.model,
              device_id = kosync.device_id,
            }
        end)
        kosync:_getProgress(true)
        assert.stub(UIManager.show).was_called(1)

        -- Response with same progress / percentage
        UIManager.show:clear()
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.5,
              progress = "50",
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)
        kosync:_getProgress(true)
        assert.stub(UIManager.show).was_called(1)
      end
    )

    it(
      "remains silent during non-interactive pull for missing progress, same device, or already synchronized",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"

        -- 1. No percentage
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        mock_client.get_progress = spy.new(function()
          return true, {}
        end)
        kosync:_getProgress(false)
        assert.stub(UIManager.show).was_not_called()

        -- 2. Same device
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.8,
              device = Device.model,
              device_id = kosync.device_id,
            }
        end)
        kosync:_getProgress(false)
        assert.stub(UIManager.show).was_not_called()

        -- 3. Already synchronized
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.5,
              progress = "50",
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)
        kosync:_getProgress(false)
        assert.stub(UIManager.show).was_not_called()

        -- 4. Failure/error
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        mock_client.get_progress = spy.new(function()
          return false, nil
        end)
        kosync:_getProgress(false)
        assert.stub(UIManager.show).was_not_called()
      end
    )

    it("pulls and syncs progress in interactive mode", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"

      mock_client.get_progress = spy.new(function()
        return true,
          {
            percentage = 0.8,
            progress = "80",
            device = "OtherDevice",
            device_id = "other_id",
          }
      end)

      stub(kosync, "_syncToProgress")
      kosync:_getProgress(true)
      assert
        .stub(kosync._syncToProgress)
        .was_called_with(match.is_table(), "80", 0.8)

      kosync._syncToProgress:revert()
    end)

    it("shows the interactive pull message once online", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      -- Offline: runWhenOnline keeps the callback until the network is up.
      local on_online
      NetworkMgr.runWhenOnline:revert()
      stub(NetworkMgr, "runWhenOnline", function(_, callback)
        on_online = callback
      end)

      kosync:_getProgress(true)
      assert.stub(UIManager.runWith).was_not_called()
      assert.spy(mock_client.get_progress).was_not_called()

      on_online()
      assert
        .stub(UIManager.runWith)
        .was_called_with(match.is_table(), match.is_function(), gettext("Pulling progress…"))
      assert.spy(mock_client.get_progress).was_called()
    end)

    it(
      "handles non-interactive pull progress strategies (forward / backward)",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"

        -- Forward sync strategy: SILENT
        kosync.settings.sync_forward = 2 -- SILENT
        kosync.last_page_turn_timestamp = 100
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.8,
              progress = "80",
              timestamp = 200, -- newer
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)
        stub(kosync, "_syncToProgress")
        finally(function()
          kosync._syncToProgress:revert()
        end)

        kosync._syncToProgress:clear()
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.stub(kosync._syncToProgress).was_called(1)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), "80", 0.8)

        -- Forward sync strategy: PROMPT
        UIManager.show:clear()
        kosync._syncToProgress:clear()
        kosync.settings.sync_forward = 1 -- PROMPT
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.stub(UIManager.show).was_called(1)
        assert.stub(kosync._syncToProgress).was_not_called()
        local call_args = UIManager.show.calls[#UIManager.show.calls].refs
        local confirm_box = call_args[2] or call_args[1]
        confirm_box.ok_callback()
        assert.stub(kosync._syncToProgress).was_called(1)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), "80", 0.8)

        -- Backward sync strategy: SILENT
        kosync._syncToProgress:clear()
        kosync.settings.sync_backward = 2 -- SILENT
        kosync.last_page_turn_timestamp = 300
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.2,
              progress = "20",
              timestamp = 200, -- older
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.stub(kosync._syncToProgress).was_called(1)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), "20", 0.2)

        -- Backward sync strategy: PROMPT
        UIManager.show:clear()
        kosync._syncToProgress:clear()
        kosync.settings.sync_backward = 1 -- PROMPT
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.stub(UIManager.show).was_called(1)
        assert.stub(kosync._syncToProgress).was_not_called()
        local call_args_back = UIManager.show.calls[#UIManager.show.calls].refs
        local confirm_box_back = call_args_back[2] or call_args_back[1]
        confirm_box_back.ok_callback()
        assert.stub(kosync._syncToProgress).was_called(1)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), "20", 0.2)

        -- When timestamp is nil (legacy server), uses percentage comparison
        kosync._syncToProgress:clear()
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.8,
              progress = "80",
              timestamp = nil,
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)
        kosync.settings.sync_forward = 2 -- SILENT
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.stub(kosync._syncToProgress).was_called(1)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), "80", 0.8)

        -- Error during get_progress
        UIManager.show:clear()
        mock_client.get_progress = spy.new(function()
          return false, nil
        end)
        kosync.pull_timestamp = 0
        kosync:_getProgress(true)
        assert.stub(UIManager.show).was_called(1)
      end
    )

    it(
      "does not sync progress if document changed or closed before pull completion",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"

        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.8,
              progress = "80",
              timestamp = 200,
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)
        stub(kosync, "_syncToProgress")

        -- Case 1: document closed before response
        kosync.settings.sync_forward = 1 -- PROMPT
        kosync.pull_timestamp = 0
        UIManager.show:clear()

        local original_doc = kosync.ui.document
        kosync.ui.document = nil
        kosync:_getProgress(false)
        assert.stub(kosync._syncToProgress).was_not_called()
        assert.stub(UIManager.show).was_not_called()

        -- Case 2: document changed before response
        kosync.ui.document = {
          file = "/path/to/another.epub",
          info = { has_pages = true },
        }
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        kosync:_applyPullUI(true, {
          percentage = 0.8,
          progress = "80",
          timestamp = 200,
          device = "OtherDevice",
          device_id = "other_id",
        }, "stale_digest", false)
        assert.stub(kosync._syncToProgress).was_not_called()
        assert.stub(UIManager.show).was_not_called()

        -- Case 3: ReaderUI.instance closed or changed
        kosync.ui.document = original_doc
        ReaderUI.instance = nil
        UIManager.show:clear()
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.stub(kosync._syncToProgress).was_not_called()
        assert.stub(UIManager.show).was_not_called()

        -- Restore
        ReaderUI.instance = mock_ui
        kosync.ui.document = original_doc
        kosync._syncToProgress:revert()
      end
    )

    it("pulls progress via background job when non-interactive", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      kosync.pull_timestamp = 0
      kosync.settings.sync_forward = 2 -- SILENT

      mock_client.get_progress = spy.new(function()
        return true,
          {
            percentage = 0.9,
            progress = "90",
            timestamp = 200,
            device = "OtherDevice",
            device_id = "other_id",
          }
      end)

      local insert_keyed_called = false
      stub(BackgroundJobs, "insertKeyed", function(job)
        insert_keyed_called = true
        assert.are.equal("fork", job.executable)
        local res = false
        local ok, ret = pcall(job.action)
        if ok then
          res = ret
        end
        job.result = res
        job.callback(job)
        return true
      end)

      stub(kosync, "_syncToProgress")
      kosync:_getProgress(false)

      assert.is_true(insert_keyed_called)
      assert.spy(mock_client.get_progress).was_called()
      assert
        .stub(kosync._syncToProgress)
        .was_called_with(match.is_table(), "90", 0.9)

      kosync._syncToProgress:revert()
      BackgroundJobs.insertKeyed:revert()
    end)

    it(
      "sanitizes background pull response to remove non-serializable values such as json null sentinels",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.pull_timestamp = 0
        kosync.settings.sync_forward = 2 -- SILENT

        -- Simulate server returning JSON with explicit rapidjson.null sentinels
        local json = require("rapidjson")
        local mock_null = json.null
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.85,
              progress = "85",
              timestamp = 300,
              device = "OtherDevice",
              device_id = mock_null,
              unknown_field = function() end,
            }
        end)

        local executed_result
        stub(BackgroundJobs, "insertKeyed", function(job)
          assert.are.equal("fork", job.executable)
          local ok, ret = pcall(job.action)
          local res = ok and ret or false
          -- Use real dump and loadstring serialization as CommandRunner does in fork mode
          local dump = require("dump")
          local serialized = string.format(
            "return { result = %s, timeout = false }\n",
            dump(res)
          )
          local load_ok, parsed = pcall(function()
            return loadstring(serialized)()
          end)
          if load_ok and type(parsed) == "table" then
            job.result = parsed.result
          else
            job.result = 222
          end
          executed_result = job.result
          job.callback(job)
          return true
        end)

        stub(kosync, "_syncToProgress")
        kosync:_getProgress(false)

        assert.is_table(executed_result)
        assert.are_not.equal(222, executed_result)
        assert.is_true(executed_result.ok)
        assert.is_table(executed_result.body)
        assert.are.equal(0.85, executed_result.body.percentage)
        assert.are.equal("85", executed_result.body.progress)
        assert.are.equal("OtherDevice", executed_result.body.device)
        assert.is_nil(executed_result.body.device_id)
        assert.is_nil(executed_result.body.unknown_field)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), "85", 0.85)

        kosync._syncToProgress:revert()
        BackgroundJobs.insertKeyed:revert()
      end
    )

    it(
      "samples local progress live in _applyPullUI, avoiding backward sync when reading in flight",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.settings.sync_forward = 2 -- SILENT
        kosync.settings.sync_backward = 3 -- DISABLE
        kosync.pull_timestamp = 0

        -- Server has 80% without timestamp (legacy server)
        mock_client.get_progress = spy.new(function()
          return true,
            {
              percentage = 0.8,
              progress = "80",
              timestamp = nil,
              device = "OtherDevice",
              device_id = "other_id",
            }
        end)

        stub(kosync, "_syncToProgress")
        local current_percent = 0.5
        local current_progress = "50"
        mock_ui.paging.getLastPercent = function()
          return current_percent
        end
        mock_ui.paging.getLastProgress = function()
          return current_progress
        end

        stub(BackgroundJobs, "insertKeyed", function(job)
          -- User advances to 90% while request is in flight
          current_percent = 0.9
          current_progress = "90"
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          job.result = res
          job.callback(job)
          return true
        end)

        kosync:_getProgress(false)

        -- Since local is now 90% and remote is 80%, remote is older.
        -- sync_backward is DISABLE, so it should NOT jump backwards.
        assert.stub(kosync._syncToProgress).was_not_called()

        BackgroundJobs.insertKeyed:revert()
        kosync._syncToProgress:revert()
        mock_ui.paging.getLastPercent = function()
          return 0.5
        end
        mock_ui.paging.getLastProgress = function()
          return "50"
        end
      end
    )

    it(
      "skips background pull action if document was closed or changed before action executes",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.pull_timestamp = 0

        mock_client.get_progress:clear()
        stub(kosync, "_syncToProgress")

        stub(BackgroundJobs, "insertKeyed", function(job)
          -- Simulate document closing before action executes
          ReaderUI.instance = nil
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          assert.is_table(res)
          assert.is_true(res.skipped)
          job.result = res
          job.callback(job)
          return true
        end)

        kosync:_getProgress(false)
        assert.spy(mock_client.get_progress).was_not_called()
        assert.stub(kosync._syncToProgress).was_not_called()

        -- Restore
        ReaderUI.instance = mock_ui
        kosync._syncToProgress:revert()
        BackgroundJobs.insertKeyed:revert()
      end
    )

    it(
      "handles background pull failure gracefully when job.result is non-table",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.pull_timestamp = 0

        for _, bad_res in ipairs({ false, 222 }) do
          stub(BackgroundJobs, "insertKeyed", function(job)
            job.result = bad_res
            job.callback(job)
            return true
          end)

          assert.has_no.errors(function()
            kosync:_getProgress(false)
          end)
          BackgroundJobs.insertKeyed:revert()
          kosync.pull_timestamp = 0
        end
      end
    )

    it(
      "handles background pull subprocess action exception gracefully",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.pull_timestamp = 0

        mock_client.get_progress = function()
          error("subprocess crashed: connection refused")
        end

        assert.has_no.errors(function()
          kosync:_getProgress(false)
        end)
      end
    )

    it("ignores pull when sync strategy is disabled", function()
      kosync:init()
      kosync.settings.username = "user"
      kosync.settings.userkey = "key"
      kosync.pull_timestamp = 0
      kosync.settings.sync_forward = 3 -- DISABLE
      kosync.settings.sync_backward = 3 -- DISABLE
      kosync.last_page_turn_timestamp = 100

      mock_client.get_progress = spy.new(function()
        return true,
          {
            percentage = 0.9,
            progress = "90",
            timestamp = 200, -- newer
            device = "OtherDevice",
            device_id = "other_id",
          }
      end)

      stub(kosync, "_syncToProgress")
      UIManager.show:clear()

      kosync:_getProgress(false)

      assert.stub(kosync._syncToProgress).was_not_called()
      assert.stub(UIManager.show).was_not_called()

      kosync._syncToProgress:revert()
    end)

    it(
      "falls back to GotoPercent on cross-engine, empty, nil, or non-integer progress across pull paths",
      function()
        local orig_paging_progress = mock_ui.paging.getLastProgress
        local orig_paging_percent = mock_ui.paging.getLastPercent
        local orig_rolling_progress = mock_ui.rolling.getLastProgress
        local orig_rolling_percent = mock_ui.rolling.getLastPercent
        finally(function()
          mock_ui.paging.getLastProgress = orig_paging_progress
          mock_ui.paging.getLastPercent = orig_paging_percent
          mock_ui.rolling.getLastProgress = orig_rolling_progress
          mock_ui.rolling.getLastPercent = orig_rolling_percent
        end)

        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"

        -- Invalid percentage invariants fail fast in _syncToProgress
        for _, bad_pct in ipairs({ -0.1, 1.5, 0 / 0 }) do
          assert.has_error(function()
            kosync:_syncToProgress("10", bad_pct)
          end)
        end
        assert.has_error(function()
          kosync:_syncToProgress("10", nil)
        end)

        -- Paged document receiving xpointer / null / invalid page strings falls back to GotoPercent
        mock_ui.document.info.has_pages = true
        for _, bad_page in ipairs({
          "/body/DocFragment[2]/body/p[1].0",
          "",
          "nan",
          "inf",
          "-inf",
          "0",
          "-5",
          "12.5",
          math.huge,
          -math.huge,
          0 / 0,
        }) do
          UIManager.broadcastEvent:clear()
          kosync:_syncToProgress(bad_page, 0.75)
          local ev = UIManager.broadcastEvent.calls[1].refs[2]
          assert.are.equal("onGotoPercent", ev.handler)
          assert.are.equal(75, ev.args[1])
        end

        for _, bound_pct in ipairs({ 0, 1 }) do
          UIManager.broadcastEvent:clear()
          kosync:_syncToProgress(nil, bound_pct)
          local bound_ev = UIManager.broadcastEvent.calls[1].refs[2]
          assert.are.equal("onGotoPercent", bound_ev.handler)
          assert.are.equal(bound_pct * 100, bound_ev.args[1])
        end

        UIManager.broadcastEvent:clear()
        kosync:_syncToProgress(nil, 0.75)
        local nil_ev = UIManager.broadcastEvent.calls[1].refs[2]
        assert.are.equal("onGotoPercent", nil_ev.handler)
        assert.are.equal(75, nil_ev.args[1])

        -- Valid integer page (string or number) dispatches GotoPage on paged documents
        for _, good_page in ipairs({ "10", 10 }) do
          UIManager.broadcastEvent:clear()
          kosync:_syncToProgress(good_page, 0.5)
          local ev = UIManager.broadcastEvent.calls[1].refs[2]
          assert.are.equal("onGotoPage", ev.handler)
          assert.are.equal(10, ev.args[1])
        end

        -- Remote nil progress does not match local nil progress as already synchronized
        mock_ui.paging.getLastProgress = function()
          return nil
        end
        mock_ui.paging.getLastPercent = function()
          return 0.2
        end
        mock_client.get_progress = function()
          return true,
            {
              percentage = 0.75,
              progress = nil,
              timestamp = 200,
              device = "OtherDevice",
              device_id = "other_id",
            }
        end
        UIManager.broadcastEvent:clear()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        kosync.settings.sync_forward = 2 -- SILENT
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.are.equal(
          "onGotoPercent",
          UIManager.broadcastEvent.calls[1].refs[2].handler
        )
        assert.are.equal(75, UIManager.broadcastEvent.calls[1].refs[2].args[1])

        -- Rolling document receiving numeric page strings / non-finite strings / nil falls back cleanly
        mock_ui.document.info.has_pages = false
        for _, cross_prog in ipairs({
          "12",
          12,
          "",
          "   ",
          "nan",
          "inf",
          "-inf",
          "+infinity",
        }) do
          UIManager.broadcastEvent:clear()
          kosync:_syncToProgress(cross_prog, 0.4)
          local ev = UIManager.broadcastEvent.calls[1].refs[2]
          assert.are.equal("onGotoPercent", ev.handler)
          assert.are.equal(40, ev.args[1])
        end
        UIManager.broadcastEvent:clear()
        kosync:_syncToProgress(nil, 0.4)
        local rolling_nil_ev = UIManager.broadcastEvent.calls[1].refs[2]
        assert.are.equal("onGotoPercent", rolling_nil_ev.handler)
        assert.are.equal(40, rolling_nil_ev.args[1])

        -- Valid CREngine xpointer still dispatches GotoXPointer
        UIManager.broadcastEvent:clear()
        kosync:_syncToProgress("/body/DocFragment[2]/body/p[1].0", 0.4)
        local xptr_ev = UIManager.broadcastEvent.calls[1].refs[2]
        assert.are.equal("onGotoXPointer", xptr_ev.handler)
        assert.are.equal("/body/DocFragment[2]/body/p[1].0", xptr_ev.args[1])

        -- Interactive, SILENT, and PROMPT (forward & backward) with nil/stripped device fallback
        local T = require("ffi/util").template
        mock_client.get_progress = function()
          return true,
            {
              percentage = 0.4,
              progress = "12",
              timestamp = 500,
              device = 123,
              device_id = "other_id",
            }
        end
        kosync.settings.sync_forward = 1 -- PROMPT
        kosync.pull_timestamp = 0
        UIManager.show:clear()
        UIManager.broadcastEvent:clear()
        kosync:_getProgress(false)
        assert.stub(UIManager.broadcastEvent).was_not_called()
        local prompt = UIManager.show.calls[#UIManager.show.calls].refs[2]
          or UIManager.show.calls[#UIManager.show.calls].refs[1]
        assert.are.equal(
          T(gettext("Sync to latest location %1% from device '%2'?"), 40, ""),
          prompt.text
        )
        prompt.ok_callback()
        assert.are.equal(
          "onGotoPercent",
          UIManager.broadcastEvent.calls[1].refs[2].handler
        )
        assert.are.equal(40, UIManager.broadcastEvent.calls[1].refs[2].args[1])

        -- Backward PROMPT also falls back to empty string for nil/stripped device
        kosync.last_page_turn_timestamp = 1000
        kosync.settings.sync_backward = 1 -- PROMPT
        kosync.pull_timestamp = 0
        UIManager.show:clear()
        UIManager.broadcastEvent:clear()
        kosync:_getProgress(false)
        assert.stub(UIManager.broadcastEvent).was_not_called()
        local backward_prompt = UIManager.show.calls[#UIManager.show.calls].refs[2]
          or UIManager.show.calls[#UIManager.show.calls].refs[1]
        assert.are.equal(
          T(gettext("Sync to previous location %1% from device '%2'?"), 40, ""),
          backward_prompt.text
        )
        backward_prompt.ok_callback()
        assert.are.equal(
          "onGotoPercent",
          UIManager.broadcastEvent.calls[1].refs[2].handler
        )
        assert.are.equal(40, UIManager.broadcastEvent.calls[1].refs[2].args[1])

        UIManager.broadcastEvent:clear()
        kosync:_getProgress(true)
        assert.are.equal(
          "onGotoPercent",
          UIManager.broadcastEvent.calls[1].refs[2].handler
        )
        assert.are.equal(40, UIManager.broadcastEvent.calls[1].refs[2].args[1])
      end
    )

    it(
      "rejects malformed percentage and strips non-finite or wrong-typed server payload fields",
      function()
        kosync:init()
        kosync.settings.username = "user"
        kosync.settings.userkey = "key"
        stub(kosync, "_syncToProgress")
        local captured_body
        local orig_apply = kosync._applyPullUI
        stub(kosync, "_applyPullUI", function(self_k, ok, body, digest, inter)
          captured_body = body
          return orig_apply(self_k, ok, body, digest, inter)
        end)
        finally(function()
          kosync._syncToProgress:revert()
          kosync._applyPullUI:revert()
        end)

        -- Invalid percentages abort pull cleanly without syncing
        for _, bad_pct in ipairs({ -0.1, 1.5, 0 / 0, math.huge, "0.5", true }) do
          kosync._syncToProgress:clear()
          UIManager.show:clear()
          mock_client.get_progress = function()
            return true,
              {
                percentage = bad_pct,
                progress = "80",
                timestamp = 200,
                device = "OtherDevice",
                device_id = "other_id",
              }
          end
          kosync.pull_timestamp = 0
          assert.has_no.errors(function()
            kosync:_getProgress(true)
          end)
          assert.stub(kosync._syncToProgress).was_not_called()
          assert.are.equal(
            gettext("No progress found for this document."),
            (
              UIManager.show.calls[#UIManager.show.calls].refs[2]
              or UIManager.show.calls[#UIManager.show.calls].refs[1]
            ).text
          )
        end

        -- Non-table ok = true response becomes error, resets pull_timestamp, and shows sync error
        for _, bad_body in ipairs({ 42, true, "raw-string" }) do
          kosync._syncToProgress:clear()
          UIManager.show:clear()
          mock_client.get_progress = function()
            return true, bad_body
          end
          kosync.pull_timestamp = 12345
          assert.has_no.errors(function()
            kosync:_getProgress(true)
          end)
          assert.are.equal(gettext("Invalid server response"), captured_body)
          assert.are.equal(0, kosync.pull_timestamp)
          assert.stub(kosync._syncToProgress).was_not_called()
          assert.are.equal(
            gettext("Failed to sync progress: %1"):gsub("%%1", gettext("Invalid server response")),
            (
              UIManager.show.calls[#UIManager.show.calls].refs[2]
              or UIManager.show.calls[#UIManager.show.calls].refs[1]
            ).text
          )
        end

        -- Non-ok non-string, non-table body normalizes to nil; whitespace message strips to nil
        mock_client.get_progress = function()
          return false, 42
        end
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.is_nil(captured_body)

        mock_client.get_progress = function()
          return false, { message = "   " }
        end
        kosync.pull_timestamp = 0
        kosync:_getProgress(false)
        assert.are.same({}, captured_body)

        -- Direct _applyPullUI invariant assertions reject unsanitized internal callers
        local doc_digest = kosync:_getDocumentDigest()
        for _, bad_internal in ipairs({
          "raw",
          42,
          { percentage = 1.5 },
          { percentage = 0.5, timestamp = "200" },
        }) do
          assert.has_error(function()
            orig_apply(kosync, true, bad_internal, doc_digest, true)
          end)
        end

        -- Malformed timestamp / device / device_id / empty progress / non-finite numeric progress are stripped safely
        kosync.settings.sync_forward = 2 -- SILENT
        kosync.last_page_turn_timestamp = 100
        mock_client.get_progress = function()
          return true,
            {
              percentage = 0.8,
              progress = "",
              timestamp = "200",
              device = true,
              device_id = 999,
            }
        end
        kosync.pull_timestamp = 0
        assert.has_no.errors(function()
          kosync:_getProgress(false)
        end)
        assert.is_nil(captured_body.progress)
        assert.is_nil(captured_body.timestamp)
        assert.is_nil(captured_body.device)
        assert.is_nil(captured_body.device_id)
        assert
          .stub(kosync._syncToProgress)
          .was_called_with(match.is_table(), nil, 0.8)

        for _, bad_num in ipairs({ 0 / 0, math.huge, -math.huge }) do
          kosync._syncToProgress:clear()
          mock_client.get_progress = function()
            return true,
              {
                percentage = 0.9,
                progress = bad_num,
                timestamp = bad_num,
                device = "OtherDevice",
                device_id = "other_id",
              }
          end
          kosync.pull_timestamp = 0
          assert.has_no.errors(function()
            kosync:_getProgress(false)
          end)
          assert.is_nil(captured_body.progress)
          assert.is_nil(captured_body.timestamp)
          assert
            .stub(kosync._syncToProgress)
            .was_called_with(match.is_table(), nil, 0.9)
        end

        for _, bound_pct in ipairs({ 0, 1 }) do
          kosync._syncToProgress:clear()
          mock_client.get_progress = function()
            return true,
              {
                percentage = bound_pct,
                progress = nil,
                timestamp = 200,
                device = "OtherDevice",
                device_id = "other_id",
              }
          end
          kosync.pull_timestamp = 0
          assert.has_no.errors(function()
            kosync:_getProgress(true)
          end)
          assert.are.equal(bound_pct, captured_body.percentage)
          assert
            .stub(kosync._syncToProgress)
            .was_called_with(match.is_table(), nil, bound_pct)
        end
      end
    )
  end)

  describe("Event Handlers", function()
    it("handles onPageUpdate", function()
      kosync:init()
      kosync.settings.auto_sync = false
      kosync:onPageUpdate(1)
      assert.are.equal(0, kosync.last_page_turn_timestamp)

      kosync.settings.auto_sync = true
      kosync:onPageUpdate(nil)
      assert.are.equal(0, kosync.last_page_turn_timestamp)

      kosync:onPageUpdate(5)
      assert.is_not_equal(0, kosync.last_page_turn_timestamp)
    end)

    it("handles onSaveSettings", function()
      kosync:init()
      stub(kosync, "_updateProgress")

      kosync.settings.auto_sync = false
      kosync:onSaveSettings()
      assert.stub(kosync._updateProgress).was_not_called()

      kosync.settings.auto_sync = true
      kosync.push_timestamp = 0
      kosync:onSaveSettings()
      assert.stub(kosync._updateProgress).was_called(1)

      kosync._updateProgress:revert()
    end)

    it("does not register onSuspend or onNetworkDisconnecting", function()
      assert.is_nil(kosync.onSuspend)
      assert.is_nil(kosync.onNetworkDisconnecting)
    end)

    it("handles onResume and onNetworkOnline", function()
      kosync:init()
      stub(kosync, "_getProgress")

      kosync.settings.auto_sync = false
      kosync:onResume()
      kosync:onNetworkOnline()
      assert.stub(kosync._getProgress).was_not_called()

      kosync.settings.auto_sync = true
      kosync.pull_timestamp = 0
      kosync:onResume()
      kosync.pull_timestamp = 0
      kosync:onNetworkOnline()
      assert.stub(kosync._getProgress).was_called(2)

      -- When NetworkMgr:shouldRestoreWifi() is true
      NetworkMgr.shouldRestoreWifi.returns(true)
      kosync._getProgress:clear()
      kosync:onResume()
      assert.stub(kosync._getProgress).was_not_called()

      kosync._getProgress:revert()
    end)

    it("handles onKOSyncPushProgress and onKOSyncPullProgress", function()
      kosync:init()
      local push_stub = stub(kosync, "_updateProgress")
      local pull_stub = stub(kosync, "_getProgress")
      finally(function()
        push_stub:revert()
        pull_stub:revert()
      end)

      kosync:onKOSyncPushProgress()
      assert.stub(push_stub).was_called_with(match.is_table(), true)

      kosync:onKOSyncPullProgress()
      assert.stub(pull_stub).was_called_with(match.is_table(), true)
    end)

    it("registers dispatcher actions safely", function()
      local register_stub = stub(Dispatcher, "registerAction")
      finally(function()
        register_stub:revert()
      end)

      kosync:init()
      register_stub:clear()
      kosync:onDispatcherRegisterActions()
      assert.stub(register_stub).was_called(2)
      assert.stub(register_stub).was_called_with(
        Dispatcher,
        "kosync_push_progress",
        {
          category = "none",
          event = "KOSyncPushProgress",
          title = gettext("Push progress from this device"),
          reader = true,
        }
      )
      assert.stub(register_stub).was_called_with(
        Dispatcher,
        "kosync_pull_progress",
        {
          category = "none",
          event = "KOSyncPullProgress",
          title = gettext("Pull progress from other devices"),
          reader = true,
          separator = true,
        }
      )
    end)

    it(
      "validates and repairs corrupted kosync settings via LuaSettings.checkSchema",
      function()
        G_reader_settings:save("kosync", "corrupt")
        kosync:init()
        assert.is_false(kosync.settings.auto_sync)
        assert.are.equal(1, kosync.settings.sync_forward)
        assert.are.equal(3, kosync.settings.sync_backward)
        assert.are.equal(0, kosync.settings.checksum_method)

        G_reader_settings:save("kosync", {
          custom_server = "https://sync.example.com",
          username = "alice",
          userkey = "secret",
          auto_sync = "bad",
          sync_forward = "bad",
          sync_backward = 0 / 0,
          checksum_method = true,
          extra_key = "keep",
        })
        kosync:init()
        assert.are.equal(
          "https://sync.example.com",
          kosync.settings.custom_server
        )
        assert.are.equal("alice", kosync.settings.username)
        assert.are.equal("secret", kosync.settings.userkey)
        assert.is_false(kosync.settings.auto_sync)
        assert.are.equal(1, kosync.settings.sync_forward)
        assert.are.equal(3, kosync.settings.sync_backward)
        assert.are.equal(0, kosync.settings.checksum_method)
        assert.are.equal("keep", kosync.settings.extra_key)
      end
    )

    it(
      "returns disabled table and skips saving device_id when Device:hasNetwork() is false",
      function()
        local orig_has_network = Device.hasNetwork
        finally(function()
          Device.hasNetwork = orig_has_network
        end)

        Device.hasNetwork = function()
          return false
        end
        G_reader_settings:delete("device_id")
        local mod = dofile("plugins/kosync.koplugin/main.lua")
        assert.are.same({ disabled = true }, mod)
        assert.is_true(G_reader_settings:hasNot("device_id"))
      end
    )

    it(
      "sanitizes non-string credentials or custom_server and empty custom_server on init",
      function()
        local logger = require("logger")
        local warn_stub = stub(logger, "warn")
        finally(function()
          warn_stub:revert()
        end)

        G_reader_settings:save("kosync", {
          custom_server = 123,
          username = {},
          userkey = true,
          auto_sync = false,
        })
        local fresh = KOSyncClass:new({
          ui = mock_ui,
          path = "plugins/kosync.koplugin",
        })
        assert.is_nil(fresh.settings.custom_server)
        assert.is_nil(fresh.settings.username)
        assert.is_nil(fresh.settings.userkey)
        assert.stub(warn_stub).was_called(3)
        local menu_items = {}
        fresh:addToMainMenu(menu_items)
        assert.are.equal(
          "https://",
          menu_items.progress_sync.sub_item_table[1].tap_input_func().input
        )
        fresh:onKOSyncPullProgress()

        warn_stub:clear()
        G_reader_settings:save("kosync", {
          custom_server = {},
          username = "alice",
          userkey = "secret",
        })
        kosync:init()
        assert.is_nil(kosync.settings.custom_server)
        assert.are.equal("alice", kosync.settings.username)
        assert.are.equal("secret", kosync.settings.userkey)
        assert.stub(warn_stub).was_called(1)

        warn_stub:clear()
        G_reader_settings:save("kosync", {
          custom_server = "",
          username = "alice",
          userkey = "secret",
        })
        local empty_server_inst = KOSyncClass:new({
          ui = mock_ui,
          path = "plugins/kosync.koplugin",
        })
        assert.is_nil(empty_server_inst.settings.custom_server)
        empty_server_inst:onKOSyncPullProgress()
        assert.is_nil(mock_client.custom_url)

        warn_stub:clear()
        G_reader_settings:save("kosync", {
          custom_server = "https://",
          username = "alice",
          userkey = "secret",
        })
        local default_prefix_inst = KOSyncClass:new({
          ui = mock_ui,
          path = "plugins/kosync.koplugin",
        })
        assert.is_nil(default_prefix_inst.settings.custom_server)
        assert.stub(warn_stub).was_not_called()
        default_prefix_inst:onKOSyncPullProgress()
        assert.is_nil(mock_client.custom_url)

        warn_stub:clear()
        G_reader_settings:save("kosync", {
          custom_server = "https://sync.example.com/1",
          username = "alice",
          userkey = "secret",
        })
        kosync:init()
        assert.are.equal(
          "https://sync.example.com/1",
          kosync.settings.custom_server
        )
        assert.are.equal("alice", kosync.settings.username)
        assert.are.equal("secret", kosync.settings.userkey)
        assert.stub(warn_stub).was_not_called()
      end
    )
  end)

  describe("initial last_page_turn_timestamp from ReadHistory", function()
    local ReadHistory, ffiutil, lfs
    local orig_hist, orig_scheduleIn, tmp_dir, real_book

    local function makeUi(file_path)
      return {
        menu = {
          registerToMainMenu = spy.new(function() end),
        },
        document = {
          file = file_path,
          info = {
            has_pages = true,
          },
        },
        paging = {
          getLastPercent = function()
            return 0.5
          end,
          getLastProgress = function()
            return "50"
          end,
        },
        rolling = {
          getLastPercent = function()
            return 0.5
          end,
          getLastProgress = function()
            return "/xpointer(1)"
          end,
        },
        doc_settings = require("luasettings"):extend({
          data = {},
        }),
        ready = function()
          return true
        end,
        view = {
          document = {
            file = file_path,
          },
        },
      }
    end

    before_each(function()
      ReadHistory = require("readhistory")
      ffiutil = require("ffi/util")
      lfs = require("libs/libkoreader-lfs")
      orig_hist = ReadHistory.hist
      orig_scheduleIn = UIManager.scheduleIn

      tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      assert.is_true(lfs.mkdir(tmp_dir))
      real_book = tmp_dir .. "/book.epub"
      local f = assert(io.open(real_book, "wb"))
      f:write("book")
      f:close()
    end)

    after_each(function()
      ReadHistory.hist = orig_hist
      UIManager.scheduleIn = orig_scheduleIn
      ffiutil.purgeDir(tmp_dir)
    end)

    it(
      "snapshots ReadHistory time before addItem and restores it in the scheduled auto-sync callback",
      function()
        local hist_time = os.time() - 3600
        local real_path = ffiutil.realpath(real_book)
        ReadHistory.hist = {
          { file = real_path, time = hist_time },
        }
        G_reader_settings:save("wifi_enable_action", "turn_on")
        G_reader_settings:save("kosync", {
          auto_sync = true,
          sync_forward = 2,
          sync_backward = 3,
          checksum_method = 0,
          username = "user",
          userkey = "key",
        })

        local scheduled = {}
        UIManager.scheduleIn = function(self_arg, delay, callback)
          local cb = type(self_arg) == "function" and self_arg or callback
          if cb then
            table.insert(scheduled, cb)
          end
        end

        local plugin = KOSyncClass:new({
          ui = makeUi(real_book),
          path = "plugins/kosync.koplugin",
        })
        assert.are.equal(hist_time, plugin.initial_last_read_timestamp)
        assert.are.equal(hist_time, plugin.last_page_turn_timestamp)
        assert.are.equal(1, #scheduled)

        -- Simulate ReaderUI adding the book to ReadHistory after plugin init
        -- and an intervening PageUpdate before the 0.1s callback runs.
        assert.is_true(ReadHistory:addItem(real_book, nil, true))
        assert.is_true(ReadHistory.hist[1].time > hist_time)
        plugin:onPageUpdate(5)
        assert.is_true(plugin.last_page_turn_timestamp > hist_time)

        scheduled[1]()
        assert.are.equal(hist_time, plugin.last_page_turn_timestamp)
      end
    )

    it(
      "resolves symlink paths via ffiutil.realpath when matching ReadHistory",
      function()
        local hist_time = os.time() - 1800
        local link_book = tmp_dir .. "/book_link.epub"
        assert.is_true(lfs.link(real_book, link_book, true))
        ReadHistory.hist = {
          { file = ffiutil.realpath(real_book), time = hist_time },
        }

        local plugin = KOSyncClass:new({
          ui = makeUi(link_book),
          path = "plugins/kosync.koplugin",
        })
        assert.are.equal(hist_time, plugin.initial_last_read_timestamp)
        assert.are.equal(hist_time, plugin.last_page_turn_timestamp)
      end
    )

    it("defaults initial timestamps to 0 when absent from ReadHistory", function()
      ReadHistory.hist = {}

      local plugin = KOSyncClass:new({
        ui = makeUi(real_book),
        path = "plugins/kosync.koplugin",
      })
      assert.are.equal(0, plugin.initial_last_read_timestamp)
      assert.are.equal(0, plugin.last_page_turn_timestamp)
    end)

    it(
      "routes auto-pull comparisons against the snapshotted ReadHistory timestamp",
      function()
        local hist_time = os.time() - 3600
        ReadHistory.hist = {
          { file = ffiutil.realpath(real_book), time = hist_time },
        }
        G_reader_settings:save("wifi_enable_action", "turn_on")
        G_reader_settings:save("kosync", {
          auto_sync = true,
          sync_forward = 2, -- SILENT
          sync_backward = 3, -- DISABLE
          checksum_method = 0,
          username = "user",
          userkey = "key",
        })

        local remote_ts = hist_time - 10
        mock_client.get_progress = spy.new(function()
          return true,
            {
              progress = "20",
              percentage = 0.2,
              device = "OtherDevice",
              device_id = "other_id",
              timestamp = remote_ts,
            }
        end)

        -- Capture the init callback so we drive _getProgress explicitly below.
        UIManager.scheduleIn = function() end
        local ui = makeUi(real_book)
        ReaderUI.instance = ui
        local plugin = KOSyncClass:new({
          ui = ui,
          path = "plugins/kosync.koplugin",
        })
        local sync_spy = spy.on(plugin, "_syncToProgress")
        finally(function()
          sync_spy:revert()
        end)

        -- Remote older than ReadHistory time -> sync_backward (DISABLE).
        plugin.pull_timestamp = 0
        plugin:_getProgress(false)
        assert.spy(mock_client.get_progress).was_called(1)
        assert.spy(sync_spy).was_not_called()

        -- Remote equal to ReadHistory time -> sync_backward (DISABLE).
        remote_ts = hist_time
        plugin.pull_timestamp = 0
        plugin:_getProgress(false)
        assert.spy(mock_client.get_progress).was_called(2)
        assert.spy(sync_spy).was_not_called()

        -- Remote newer than ReadHistory time -> sync_forward (SILENT).
        remote_ts = hist_time + 10
        plugin.pull_timestamp = 0
        plugin:_getProgress(false)
        assert.spy(mock_client.get_progress).was_called(3)
        assert.spy(sync_spy).was_called(1)
        assert.spy(sync_spy).was_called_with(plugin, "20", 0.2)
      end
    )
  end)
end)

describe("KOSync end-to-end cross-engine pull", function()
  local DataStorage, Device, DocumentRegistry, NetworkMgr, ReaderUI, Screen, UIManager
  local KOSyncClient, BackgroundJobs, lfs, ffiutil
  local created_paths = {}

  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    Device = require("device")
    DocumentRegistry = require("document/documentregistry")
    NetworkMgr = require("ui/network/manager")
    ReaderUI = require("apps/reader/readerui")
    Screen = Device.screen
    UIManager = require("ui/uimanager")
    KOSyncClient = require("plugins/kosync.koplugin/KOSyncClient")
    BackgroundJobs = require("background_jobs")
    lfs = require("libs/libkoreader-lfs")
    ffiutil = require("ffi/util")
  end)

  local function removeTree(path)
    if lfs.attributes(path, "mode") == "directory" then
      for entry in lfs.dir(path) do
        if entry ~= "." and entry ~= ".." then
          removeTree(path .. "/" .. entry)
        end
      end
      lfs.rmdir(path)
    elseif lfs.attributes(path, "mode") then
      os.remove(path)
    end
  end

  local function openTempReader(src_rel, tmp_name)
    local dst_path = DataStorage:getTmpDir() .. "/" .. tmp_name
    table.insert(created_paths, dst_path)
    table.insert(created_paths, dst_path:gsub("%.[^.]+$", "") .. ".sdr")
    assert.is_nil(ffiutil.copyFile(src_rel, dst_path))
    return ReaderUI:new({
      dimen = Screen:getSize(),
      document = assert(DocumentRegistry:openDocument(dst_path)),
    })
  end

  it(
    "navigates real ReaderPaging and CreDocument cleanly on cross-engine and nil progress pulls",
    function()
      local readerui
      local mock_response
      local orig_online = NetworkMgr.isOnline
      local orig_run_online = NetworkMgr.runWhenOnline
      local orig_client_new = KOSyncClient.new
      local orig_insert = BackgroundJobs.insertKeyed
      created_paths = {}
      finally(function()
        NetworkMgr.isOnline = orig_online
        NetworkMgr.runWhenOnline = orig_run_online
        KOSyncClient.new = orig_client_new
        BackgroundJobs.insertKeyed = orig_insert
        if ReaderUI.instance then
          ReaderUI.instance:onExit(true)
        end
        while #UIManager._window_stack > 0 do
          UIManager:close(
            UIManager._window_stack[#UIManager._window_stack].widget
          )
        end
        UIManager._dirty = {}
        UIManager._task_queue = {}
        G_reader_settings:delete("kosync")
        for _, p in ipairs(created_paths) do
          removeTree(p)
        end
      end)

      NetworkMgr.isOnline = function()
        return true
      end
      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      KOSyncClient.new = function()
        return {
          get_progress = function()
            return true, mock_response
          end,
        }
      end
      BackgroundJobs.insertKeyed = function(job)
        local ok, ret = pcall(job.action)
        job.result = ok and ret or false
        job.callback(job)
        return true
      end

      -- 1. Paged PDF receiving CREngine xpointer & nil progress
      readerui = openTempReader(
        "spec/front/unit/data/sample.pdf",
        "kosync_e2e_sample.pdf"
      )
      local total_pages = readerui.document:getPageCount()
      assert.is_true(total_pages > 2)
      local plugin = readerui.kosync
      plugin.settings.username = "user"
      plugin.settings.userkey = "key"
      plugin.settings.sync_forward = 2 -- SILENT

      mock_response = {
        percentage = 0.5,
        progress = "/body/DocFragment[2]/body/p[1].0",
        timestamp = 9999999999,
        device = "CREDevice",
        device_id = "cre_1",
      }
      plugin.pull_timestamp = 0
      plugin:_getProgress(true)
      assert.are.equal(
        math.floor(total_pages * 0.5),
        readerui.paging.current_page
      )

      -- PROMPT path with nil progress on paged PDF
      plugin.settings.sync_forward = 1 -- PROMPT
      mock_response = {
        percentage = 0.25,
        progress = nil,
        timestamp = 9999999999,
        device = "CREDevice",
        device_id = "cre_1",
      }
      plugin.pull_timestamp = 0
      plugin:_getProgress(false)
      local confirm = UIManager._window_stack[#UIManager._window_stack].widget
      assert.is_function(confirm.ok_callback)
      confirm.ok_callback()
      assert.are.equal(
        math.floor(total_pages * 0.25),
        readerui.paging.current_page
      )

      readerui:onExit(true)
      while #UIManager._window_stack > 0 do
        UIManager:close(
          UIManager._window_stack[#UIManager._window_stack].widget
        )
      end
      assert.is_nil(ReaderUI.instance)

      -- 2. CREngine EPUB receiving MuPDF numeric page string & nil progress
      readerui = openTempReader(
        "spec/front/unit/data/leaves.epub",
        "kosync_e2e_leaves.epub"
      )
      plugin = readerui.kosync
      plugin.settings.username = "user"
      plugin.settings.userkey = "key"
      plugin.settings.sync_forward = 2 -- SILENT

      mock_response = {
        percentage = 0.5,
        progress = "3",
        timestamp = 9999999999,
        device = "PDFDevice",
        device_id = "pdf_1",
      }
      plugin.pull_timestamp = 0
      plugin:_getProgress(true)
      assert.is_true(plugin:_getLastPercent() >= 0.45)

      mock_response = {
        percentage = 0.75,
        progress = nil,
        timestamp = 9999999999,
        device = "PDFDevice",
        device_id = "pdf_1",
      }
      plugin.pull_timestamp = 0
      plugin:_getProgress(false)
      assert.is_true(plugin:_getLastPercent() >= 0.7)
    end
  )
end)
