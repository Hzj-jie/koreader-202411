describe("CommonInfoMenuTable element", function()
  local CommonInfoMenuTable
  local DataStorage, Device, Event, FfiUtil, Notification, UIManager, Version, dbg, lfs
  local orig_canRestart, orig_hasKeyboard, orig_hasNetwork, orig_isAndroid, orig_isKindle, orig_isKobo
  local orig_lfs_attributes
  local orig_getCurrentRevision, orig_getUncachedCurrentRevision, orig_getShortVersion

  local function loadModule()
    package.loaded["ui/elements/common_info_menu_table"] = nil
    return require("ui/elements/common_info_menu_table")
  end

  setup(function()
    require("commonrequire")

    DataStorage = require("datastorage")
    Device = require("device")
    Event = require("ui/event")
    FfiUtil = require("ffi/util")
    Notification = require("ui/widget/notification")
    UIManager = require("ui/uimanager")
    Version = require("version")
    dbg = require("dbg")
    lfs = require("libs/libkoreader-lfs")

    orig_canRestart = Device.canRestart
    orig_hasKeyboard = Device.hasKeyboard
    orig_hasNetwork = Device.hasNetwork
    orig_isAndroid = Device.isAndroid
    orig_isKindle = Device.isKindle
    orig_isKobo = Device.isKobo
    orig_lfs_attributes = lfs.attributes
    orig_getCurrentRevision = Version.getCurrentRevision
    orig_getUncachedCurrentRevision = Version.getUncachedCurrentRevision
    orig_getShortVersion = Version.getShortVersion
  end)

  teardown(function()
    Device.canRestart = orig_canRestart
    Device.hasKeyboard = orig_hasKeyboard
    Device.hasNetwork = orig_hasNetwork
    Device.isAndroid = orig_isAndroid
    Device.isKindle = orig_isKindle
    Device.isKobo = orig_isKobo
    lfs.attributes = orig_lfs_attributes
    Version.getCurrentRevision = orig_getCurrentRevision
    Version.getUncachedCurrentRevision = orig_getUncachedCurrentRevision
    Version.getShortVersion = orig_getShortVersion
  end)

  before_each(function()
    G_reader_settings:delete("debug_verbose")
    G_reader_settings:delete("debug")
    Device.canRestart = orig_canRestart
    Device.hasKeyboard = function()
      return false
    end
    Device.hasNetwork = function()
      return false
    end
    Device.isAndroid = function()
      return false
    end
    Device.isKindle = function()
      return false
    end
    Device.isKobo = function()
      return false
    end
    lfs.attributes = orig_lfs_attributes
    CommonInfoMenuTable = loadModule()
  end)

  it("should return a valid common info menu table", function()
    assert.is_table(CommonInfoMenuTable)
    assert.is_table(CommonInfoMenuTable.help)
    assert.are.equal("Help", CommonInfoMenuTable.help.text)
    assert.is_table(CommonInfoMenuTable.quickstart_guide)
    assert.are.equal(
      "Quickstart guide",
      CommonInfoMenuTable.quickstart_guide.text
    )
    assert.is_true(CommonInfoMenuTable.quickstart_guide.close_menu)
    assert.is_table(CommonInfoMenuTable.search_menu)
    assert.are.equal("Menu search", CommonInfoMenuTable.search_menu.text)
    assert.is_nil(CommonInfoMenuTable.search_menu.keep_menu_open)
    assert.is_nil(CommonInfoMenuTable.search_menu.close_menu)
    assert.is_table(CommonInfoMenuTable.report_bug)
    assert.is_nil(CommonInfoMenuTable.report_bug.keep_menu_open)
    assert.is_nil(CommonInfoMenuTable.report_bug.close_menu)
    assert.is_table(CommonInfoMenuTable.about)
    assert.is_nil(CommonInfoMenuTable.about.keep_menu_open)
    assert.is_nil(CommonInfoMenuTable.about.close_menu)
  end)

  describe("keyboard shortcuts option", function()
    it("is omitted when Device does not have keyboard", function()
      Device.hasKeyboard = function()
        return false
      end
      local table_no_kb = loadModule()
      assert.is_nil(table_no_kb.keyboard_shortcuts)
    end)

    it(
      "is included when Device has keyboard and displays shortcuts page",
      function()
        Device.hasKeyboard = function()
          return true
        end
        local table_kb = loadModule()
        assert.is_table(table_kb.keyboard_shortcuts)
        assert.are.equal("Keyboard shortcuts", table_kb.keyboard_shortcuts.text)

        local mock_key_events = {
          { "Home", { "Go home" } },
          { "Back", { "Go back" } },
        }
        local spy_keyEvents = stub(UIManager, "keyEvents", function()
          local i = 0
          return function()
            i = i + 1
            if mock_key_events[i] then
              return mock_key_events[i][1], mock_key_events[i][2]
            end
          end
        end)
        local spy_show = stub(UIManager, "show")

        table_kb.keyboard_shortcuts.callback()

        assert.stub(spy_keyEvents).was_called(1)
        assert.stub(spy_show).was_called(1)
        local shown_page = spy_show.calls[1].vals[2]
        assert.are.equal("Keyboard shortcuts", shown_page.title)

        UIManager.keyEvents:revert()
        UIManager.show:revert()
      end
    )
  end)

  describe("developer mode items", function()
    it("omits dev options when DEV_MODE is false", function()
      G_defaults:save("DEV_MODE", false)
      local menu = loadModule()
      assert.is_nil(menu.common_log_files)
      assert.is_nil(menu.advanced_settings)
      assert.is_nil(menu.developer_options)
    end)

    it("includes dev options when DEV_MODE is true", function()
      G_defaults:save("DEV_MODE", true)
      local menu = loadModule()
      assert.is_table(menu.common_log_files)
      assert.are.equal("Common log files", menu.common_log_files.text)
      assert.is_table(menu.common_log_files.sub_item_table)
      assert.are.equal(3, #menu.common_log_files.sub_item_table)

      assert.is_not_nil(menu.advanced_settings)
      assert.is_not_nil(menu.developer_options)

      local item1 = menu.common_log_files.sub_item_table[1]
      assert.are.equal("batterystat.log", item1.text)

      local mock_readerui = { showReader = stub() }
      package.loaded["apps/reader/readerui"] = mock_readerui

      item1.callback()

      local expected_path =
        FfiUtil.realpath(DataStorage:getFullDataDir() .. "/batterystat.log")
      assert
        .stub(mock_readerui.showReader)
        .was_called_with(mock_readerui, expected_path)

      -- Check enabled_func
      local is_enabled = item1.enabled_func()
      local expected_enabled = expected_path ~= nil
        and lfs.attributes(expected_path, "mode") == "file"
      assert.are.equal(expected_enabled, is_enabled)

      package.loaded["apps/reader/readerui"] = nil
      G_defaults:save("DEV_MODE", false)
    end)
  end)

  describe("quickstart guide option", function()
    it("opens quickstart guide", function()
      local mock_readerui = { showReader = stub() }
      local mock_quickstart = {
        getQuickStart = function()
          return "/path/to/quickstart.epub"
        end,
      }

      package.loaded["apps/reader/readerui"] = mock_readerui
      package.loaded["ui/quickstart"] = mock_quickstart

      CommonInfoMenuTable.quickstart_guide.callback()

      assert
        .stub(mock_readerui.showReader)
        .was_called_with(mock_readerui, "/path/to/quickstart.epub")

      package.loaded["apps/reader/readerui"] = nil
      package.loaded["ui/quickstart"] = nil
    end)
  end)

  describe("search menu option", function()
    it("broadcasts ShowMenuSearch event", function()
      local spy_broadcast = stub(UIManager, "broadcastEvent")

      CommonInfoMenuTable.search_menu.callback()

      assert.stub(spy_broadcast).was_called(1)
      local event = spy_broadcast.calls[1].vals[2]
      assert.are.equal("onShowMenuSearch", event.handler)

      UIManager.broadcastEvent:revert()
    end)
  end)

  describe("report bug option", function()
    it("returns correct text based on debug_verbose setting", function()
      G_reader_settings:delete("debug_verbose")
      assert.are.equal(
        "Report a bug",
        CommonInfoMenuTable.report_bug.text_func()
      )

      G_reader_settings:save("debug_verbose", true)
      assert.are.equal(
        "Report a bug (verbose logging is enabled)",
        CommonInfoMenuTable.report_bug.text_func()
      )
    end)

    it("triggers log dump on android and shows confirm box", function()
      Device.isAndroid = function()
        return true
      end

      local mock_android = { dumpLogs = stub() }
      package.loaded["android"] = mock_android

      local spy_show = stub(UIManager, "show")
      local mock_menu = { updateItems = stub() }

      CommonInfoMenuTable.report_bug.callback(mock_menu)

      assert.stub(mock_android.dumpLogs).was_called(1)
      assert.stub(spy_show).was_called(1)

      local confirm_box = spy_show.calls[1].vals[2]
      assert.is_not_nil(confirm_box.text)
      assert.is_table(confirm_box.other_buttons)

      -- Test toggle button in confirm box (enabling verbose logging)
      local toggle_btn_cb = confirm_box.other_buttons[1][1].callback
      local spy_turnOn = stub(dbg, "turnOn")
      local spy_setVerbose = stub(dbg, "setVerbose")
      local spy_notify = stub(Notification, "notify")
      local spy_askForRestart = stub(UIManager, "askForRestart")

      G_reader_settings:delete("debug_verbose")
      toggle_btn_cb()

      assert.stub(spy_turnOn).was_called(1)
      assert.stub(spy_setVerbose).was_called_with(dbg, true)
      assert.is_true(G_reader_settings:isTrue("debug_verbose"))
      assert.is_true(G_reader_settings:isTrue("debug"))
      assert
        .stub(spy_notify)
        .was_called_with(Notification, "Verbose logging enabled")
      assert.stub(mock_menu.updateItems).was_called(1)
      assert.stub(spy_askForRestart).was_called(1)

      -- Test toggle button in confirm box (disabling verbose logging)
      local spy_turnOff = stub(dbg, "turnOff")

      toggle_btn_cb()

      assert.stub(spy_setVerbose).was_called_with(dbg, false)
      assert.stub(spy_turnOff).was_called(1)
      assert.is_false(G_reader_settings:isTrue("debug_verbose"))
      assert.is_false(G_reader_settings:isTrue("debug"))
      assert
        .stub(spy_notify)
        .was_called_with(Notification, "Verbose logging disabled")

      dbg.turnOn:revert()
      dbg.turnOff:revert()
      dbg.setVerbose:revert()
      Notification.notify:revert()
      UIManager.askForRestart:revert()
      UIManager.show:revert()
      package.loaded["android"] = nil
    end)
  end)

  describe("about option", function()
    it("has short version in text", function()
      Version.getShortVersion = function()
        return "v2024.11"
      end
      local menu = loadModule()
      assert.is_not_nil(string.find(menu.about.text, "v2024.11"))
    end)

    it("shows info message when revision matches source revision", function()
      local gettext = require("gettext")
      local uncached_calls = 0
      Version.getCurrentRevision = function()
        return "git-12345"
      end
      Version.getUncachedCurrentRevision = function()
        uncached_calls = uncached_calls + 1
        return "git-12345"
      end

      local spy_show = stub(UIManager, "show")
      finally(function()
        UIManager.show:revert()
      end)

      CommonInfoMenuTable.about.callback()

      assert.stub(spy_show).was_called(1)
      local info_msg = spy_show.calls[1].vals[2]
      assert.is_nil(info_msg.width)
      assert.are.equal(
        math.floor(math.min(Device.screen:getWidth(), Device.screen:getHeight()) * 2 / 3),
        info_msg.text_widget_width
      )
      assert.are.equal("koreader", info_msg.icon)
      assert.is_true(info_msg.no_ok_button)
      assert.are.equal(
        gettext("Binary versions"),
        info_msg.other_buttons[1][1].text
      )
      assert.are.equal(1, #info_msg.movable[1][1][3].buttons[2])
      assert.is_nil(
        string.find(
          info_msg.text,
          FfiUtil.template(
            gettext(
              "Running version may not match source code version %1.\n"
                .. "Please consider restarting KOReader at the ealiest convenience."
            ),
            "git-12345"
          ),
          1,
          true
        )
      )
      assert.are.equal(1, uncached_calls)
    end)

    it(
      "shows restart warning and Restart KOReader button when running revision does not match source revision",
      function()
        local Size = require("ui/size")
        local gettext = require("gettext")
        local current_calls = 0
        local uncached_calls = 0
        Version.getCurrentRevision = function()
          current_calls = current_calls + 1
          return "git-12345"
        end
        Version.getUncachedCurrentRevision = function()
          uncached_calls = uncached_calls + 1
          return "git-67890"
        end
        Device.canRestart = function()
          return true
        end

        local spy_show = stub(UIManager, "show")
        local spy_broadcast = stub(UIManager, "broadcastEvent")
        local spy_close = stub(UIManager, "close")
        finally(function()
          UIManager.show:revert()
          UIManager.broadcastEvent:revert()
          UIManager.close:revert()
        end)

        CommonInfoMenuTable.about.callback()

        assert.stub(spy_show).was_called(1)
        local info_msg = spy_show.calls[1].vals[2]
        local expected_width = Device.screen:getWidth()
          - 2 * Size.margin.default
        assert.are.equal(expected_width, info_msg.width)
        assert.are.equal(expected_width, info_msg.movable[1]:getSize().w)
        assert.is_false(info_msg.no_ok_button)
        assert.are.equal(gettext("Restart KOReader"), info_msg.ok_text)
        assert.are.equal(
          gettext("Binary versions"),
          info_msg.other_buttons[1][1].text
        )
        assert.is_not_nil(
          string.find(
            info_msg.text,
            FfiUtil.template(
              gettext(
                "Running version may not match source code version %1.\n"
                  .. "Please consider restarting KOReader at the ealiest convenience."
              ),
              "git-67890"
            ),
            1,
            true
          )
        )
        assert.are.equal(1, current_calls)
        assert.are.equal(1, uncached_calls)

        local bottom_row = info_msg.movable[1][1][3].buttons[2]
        assert.are.equal(2, #bottom_row)
        assert.are.equal(gettext("Cancel"), bottom_row[1].text)
        assert.are.equal(gettext("Restart KOReader"), bottom_row[2].text)

        bottom_row[2].callback()
        assert.stub(spy_broadcast).was_called_with(UIManager, "Restart")
        assert.stub(spy_close).was_called_with(UIManager, info_msg)
      end
    )

    it(
      "omits Restart KOReader button on version mismatch when Device:canRestart is false",
      function()
        local Size = require("ui/size")
        local gettext = require("gettext")
        Version.getCurrentRevision = function()
          return "git-12345"
        end
        Version.getUncachedCurrentRevision = function()
          return "git-67890"
        end
        Device.canRestart = function()
          return false
        end

        local spy_show = stub(UIManager, "show")
        finally(function()
          UIManager.show:revert()
        end)

        CommonInfoMenuTable.about.callback()

        assert.stub(spy_show).was_called(1)
        local info_msg = spy_show.calls[1].vals[2]
        assert.are.equal(
          Device.screen:getWidth() - 2 * Size.margin.default,
          info_msg.width
        )
        assert.is_true(info_msg.no_ok_button)
        assert.are.equal(1, #info_msg.movable[1][1][3].buttons[2])
        assert.are.equal(
          gettext("Cancel"),
          info_msg.movable[1][1][3].buttons[2][1].text
        )
        assert.is_not_nil(
          string.find(
            info_msg.text,
            FfiUtil.template(
              gettext(
                "Running version may not match source code version %1.\n"
                  .. "Please consider restarting KOReader at the ealiest convenience."
              ),
              "git-67890"
            ),
            1,
            true
          )
        )
      end
    )
  end)

  describe("ota_update option", function()
    it("is omitted when Device is not Kindle or Kobo", function()
      Device.hasNetwork = function()
        return true
      end
      lfs.attributes = function(path, attr)
        if path == "./ko_update.sh" and attr == "mode" then
          return nil
        end
        return orig_lfs_attributes(path, attr)
      end

      local menu = loadModule()
      assert.is_nil(menu.ota_update)
    end)

    it("is omitted when Device does not have network", function()
      Device.isKindle = function()
        return true
      end
      Device.hasNetwork = function()
        return false
      end
      lfs.attributes = function(path, attr)
        if path == "./ko_update.sh" and attr == "mode" then
          return "file"
        end
        return orig_lfs_attributes(path, attr)
      end

      local menu = loadModule()
      assert.is_nil(menu.ota_update)
    end)

    it("asserts when networked Kindle is missing ./ko_update.sh", function()
      Device.isKindle = function()
        return true
      end
      Device.hasNetwork = function()
        return true
      end
      lfs.attributes = function(path, attr)
        if path == "./ko_update.sh" and attr == "mode" then
          return nil
        end
        return orig_lfs_attributes(path, attr)
      end

      assert.has_error(loadModule)
    end)

    it("asserts when networked Kobo is missing ./ko_update.sh", function()
      Device.isKobo = function()
        return true
      end
      Device.hasNetwork = function()
        return true
      end
      lfs.attributes = function(path, attr)
        if path == "./ko_update.sh" and attr == "mode" then
          return nil
        end
        return orig_lfs_attributes(path, attr)
      end

      assert.has_error(loadModule)
    end)

    it("is omitted when DISABLE_OTA_UPDATE is true", function()
      Device.isKindle = function()
        return true
      end
      Device.hasNetwork = function()
        return true
      end
      lfs.attributes = function(path, attr)
        if path == "./ko_update.sh" and attr == "mode" then
          return "file"
        end
        return orig_lfs_attributes(path, attr)
      end

      finally(function()
        G_defaults:delete("DISABLE_OTA_UPDATE")
      end)
      G_defaults:save("DISABLE_OTA_UPDATE", true)

      local menu = loadModule()
      assert.is_nil(menu.ota_update)
    end)

    it(
      "is included when Device is networked Kindle or Kobo and ./ko_update.sh exists",
      function()
        local gettext = require("gettext")
        Device.isKindle = function()
          return true
        end
        Device.hasNetwork = function()
          return true
        end
        lfs.attributes = function(path, attr)
          if path == "./ko_update.sh" and attr == "mode" then
            return "file"
          end
          return orig_lfs_attributes(path, attr)
        end

        local Updater = require("ui/updater")
        local spy_update = stub(Updater, "update")
        finally(function()
          Updater.update:revert()
        end)

        local menu = loadModule()
        assert.is_table(menu.ota_update)
        assert.are.equal(
          gettext.pgettext("Application update | Menu", "Update"),
          menu.ota_update.text
        )

        menu.ota_update.callback()
        assert.stub(spy_update).was_called(1)

        Device.isKindle = function()
          return false
        end
        Device.isKobo = function()
          return true
        end
        local kobo_menu = loadModule()
        assert.is_table(kobo_menu.ota_update)
      end
    )
  end)

  describe("lua_benchmark option", function()
    it("is omitted when Device cannot restart", function()
      Device.canRestart = function()
        return false
      end
      lfs.attributes = function(path, attr)
        if path == "./tools/run_benchmark.sh" and attr == "mode" then
          return "file"
        end
        return orig_lfs_attributes(path, attr)
      end

      local menu = loadModule()
      assert.is_nil(menu.lua_benchmark)
    end)

    it(
      "asserts when Device can restart and ./tools/run_benchmark.sh is absent",
      function()
        Device.canRestart = function()
          return true
        end
        lfs.attributes = function(path, attr)
          if path == "./tools/run_benchmark.sh" and attr == "mode" then
            return nil
          end
          return orig_lfs_attributes(path, attr)
        end

        assert.has_error(loadModule)
      end
    )

    it(
      "is included when Device can restart and ./tools/run_benchmark.sh exists, and confirms Restart(90)",
      function()
        local gettext = require("gettext")
        Device.canRestart = function()
          return true
        end
        lfs.attributes = function(path, attr)
          if path == "./tools/run_benchmark.sh" and attr == "mode" then
            return "file"
          end
          return orig_lfs_attributes(path, attr)
        end

        local show_stub = stub(UIManager, "show")
        local bcast_stub = stub(UIManager, "broadcastEvent")
        finally(function()
          show_stub:revert()
          bcast_stub:revert()
        end)

        local menu = loadModule()
        assert.is_table(menu.lua_benchmark)
        assert.are.equal(
          gettext("Lua vs LuaJIT benchmark"),
          menu.lua_benchmark.text
        )

        menu.lua_benchmark.callback()
        assert.stub(show_stub).was_called(1)
        assert.stub(bcast_stub).was_not_called()

        local box = show_stub.calls[1].vals[2]
        assert.are.equal(
          gettext(
            "KOReader will restart to run the Lua vs LuaJIT benchmark (this can take several minutes on slower devices) and reopen automatically afterward.\n\nStart benchmark now?"
          ),
          box.text
        )
        assert.are.equal(gettext("Benchmark"), box.ok_text)

        box.ok_callback()
        assert.stub(bcast_stub).was_called(1)
        local evt = bcast_stub.calls[1].vals[2]
        assert.are.equal("onRestart", evt.handler)
        assert.are.equal(90, evt.args[1])
        assert.are.equal(1, evt.args.n)
      end
    )
  end)
end)
