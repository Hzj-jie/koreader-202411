describe("Profiles plugin", function()
  local ProfilesClass, DataStorage, Dispatcher, UIManager, LuaSettings, util, Device, Screen
  local mock_ui, profiles_instance, test_profiles_file

  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    Dispatcher = require("dispatcher")
    UIManager = require("ui/uimanager")
    LuaSettings = require("luasettings")
    util = require("util")
    Device = require("device")
    Screen = Device.screen
    ProfilesClass = require("plugins/profiles.koplugin/main")
  end)

  before_each(function()
    test_profiles_file = DataStorage:getSettingsDir()
      .. "/test_profiles_"
      .. os.time()
      .. ".lua"
    os.remove(test_profiles_file)

    G_reader_settings:save("profiles_autoexec", {})

    mock_ui = {
      menu = {
        registerToMainMenu = stub(),
      },
      document = nil,
    }

    profiles_instance = ProfilesClass:new({
      ui = mock_ui,
      profiles_file = test_profiles_file,
    })
  end)

  after_each(function()
    if test_profiles_file then
      os.remove(test_profiles_file)
    end
    G_reader_settings:delete("profiles_autoexec")
  end)

  describe("Initialization & Loading", function()
    it(
      "should initialize Profiles plugin class and register to main menu",
      function()
        assert.is_table(profiles_instance)
        assert.are.equal("profiles", profiles_instance.name)
        assert.stub(mock_ui.menu.registerToMainMenu).was.called(1)
      end
    )

    it("should load profiles and assign profile names if missing", function()
      local lua_settings = LuaSettings:open(test_profiles_file)
      lua_settings.data = {
        ["Night Mode"] = {
          toggle_night_mode = true,
          settings = {},
        },
      }
      lua_settings:flush()

      profiles_instance.profiles = nil
      profiles_instance:loadProfiles()

      assert.is_not_nil(profiles_instance.data["Night Mode"])
      assert.are.equal(
        "Night Mode",
        profiles_instance.data["Night Mode"].settings.name
      )
    end)

    it("should flush settings when updated flag is set", function()
      profiles_instance:loadProfiles()
      profiles_instance.updated = true

      stub(profiles_instance.profiles, "flush")
      profiles_instance:onFlushSettings()

      assert.stub(profiles_instance.profiles.flush).was.called(1)
      assert.is_false(profiles_instance.updated)
      profiles_instance.profiles.flush:revert()
    end)

    it(
      "validates and repairs corrupted profiles via LuaSettings.checkSchema",
      function()
        util.writeToFile(
          [[return {
  [1] = { settings = { name = "NumKey" } },
  ["CorruptValue"] = "bad",
  ["BadSettings"] = { settings = "bad", toggle_night_mode = true },
  ["BadName"] = {
    settings = { name = 123, registered = true },
    toggle_night_mode = true,
  },
  ["Valid"] = { settings = { name = "Valid", registered = true } },
}
]],
          test_profiles_file
        )

        profiles_instance.profiles = nil
        profiles_instance:loadProfiles()

        assert.is_nil(profiles_instance.data[1])
        assert.is_nil(profiles_instance.data["CorruptValue"])
        assert.are.same({
          settings = { name = "BadSettings" },
          toggle_night_mode = true,
        }, profiles_instance.data["BadSettings"])
        assert.are.same({
          settings = { name = "BadName", registered = true },
          toggle_night_mode = true,
        }, profiles_instance.data["BadName"])
        assert.are.same({
          settings = { name = "Valid", registered = true },
        }, profiles_instance.data["Valid"])
        assert.is_false(profiles_instance.updated)

        local reloaded = LuaSettings:open(test_profiles_file)
        assert.is_nil(reloaded.data[1])
        assert.is_nil(reloaded.data["CorruptValue"])
        assert.are.equal(
          "BadName",
          reloaded.data["BadName"].settings.name
        )

        local flush_spy = spy.on(LuaSettings, "flush")
        finally(function()
          flush_spy:revert()
        end)
        profiles_instance.profiles = nil
        profiles_instance:loadProfiles()
        assert.spy(flush_spy).was_not_called()
        assert.is_false(profiles_instance.updated)
      end
    )
  end)

  describe("Dispatcher Registration", function()
    it(
      "should register profiles with settings.registered = true when action registration is requested",
      function()
        local register_stub = stub(Dispatcher, "registerAction")
        profiles_instance.data = {
          ["RegProfile"] = {
            settings = { name = "RegProfile", registered = true },
          },
        }

        profiles_instance:onDispatcherRegisterActions()

        assert
          .stub(register_stub).was
          .called_with(Dispatcher, "profile_exec_RegProfile", match.is_table())
        register_stub:revert()
      end
    )
  end)

  describe("Profile Creation from Book Settings", function()
    it(
      "should extract profile from current book settings in non-rolling mode",
      function()
        mock_ui.rolling = nil
        mock_ui.document = {
          configurable = {
            rotation_mode = "portrait",
            text_wrap = 1,
            trim_page = 0,
            page_margin = 10,
            zoom_overlap_h = 0,
            zoom_overlap_v = 0,
            max_columns = 2,
            zoom_mode_genus = 1,
            zoom_mode_type = 1,
            zoom_factor = 1.2,
            zoom_direction = 0,
            page_scroll = 0,
            line_spacing = 1.2,
            font_size = 20,
            contrast = 1.0,
            quality = 1,
          },
        }
        profiles_instance.ui = mock_ui
        profiles_instance.document = mock_ui.document

        local profile =
          profiles_instance:getProfileFromCurrentBookSettings("BookProfile")
        assert.are.equal("BookProfile", profile.settings.name)
        assert.are.equal(20, profile.kopt_font_size)
      end
    )

    it(
      "should extract profile from current book settings in rolling mode",
      function()
        mock_ui.rolling = true
        mock_ui.font = { font_face = "Noto Sans" }
        mock_ui.document = {
          configurable = {
            rotation_mode = "portrait",
            font_size = 22,
            font_gamma = 15,
            font_base_weight = 0,
            font_hinting = 1,
            font_kerning = 1,
            word_spacing = 100,
            word_expansion = 0,
            visible_pages = 1,
            h_page_margins = 10,
            sync_t_b_page_margins = true,
            t_page_margin = 5,
            b_page_margin = 5,
            view_mode = "page",
            block_rendering_mode = 0,
            render_dpi = 300,
            line_spacing = 1.5,
            embedded_css = true,
            embedded_fonts = true,
            smooth_scaling = false,
            nightmode_images = false,
            status_line = true,
          },
        }
        profiles_instance.ui = mock_ui
        profiles_instance.document = mock_ui.document

        local profile =
          profiles_instance:getProfileFromCurrentBookSettings("RollingProfile")
        assert.are.equal("RollingProfile", profile.settings.name)
        assert.are.equal(22, profile.font_size)
        assert.are.equal("Noto Sans", profile.set_font)
      end
    )
  end)

  describe("Profile Management Operations", function()
    before_each(function()
      profiles_instance.data = {
        ["ProfileA"] = {
          settings = { name = "ProfileA", registered = true },
          action1 = true,
        },
      }
    end)

    it(
      "should update autoexec entries when profile name changes or is removed",
      function()
        profiles_instance.autoexec = {
          Start = { ProfileA = true },
          Resume = { ProfileA = true },
        }

        profiles_instance:updateAutoExec("ProfileA", "ProfileB")
        assert.is_nil(profiles_instance.autoexec.Start.ProfileA)
        assert.is_true(profiles_instance.autoexec.Start.ProfileB)

        profiles_instance:updateAutoExec("ProfileB", nil)
        assert.is_nil(profiles_instance.autoexec.Start)
        assert.is_nil(profiles_instance.autoexec.Resume)
      end
    )

    it(
      "should update profile actions when action names are renamed or removed",
      function()
        profiles_instance.data = {
          ["Profile1"] = {
            settings = { name = "Profile1", order = { "action_old" } },
            action_old = true,
          },
        }

        profiles_instance:updateProfiles("action_old", "action_new")
        assert.is_nil(profiles_instance.data.Profile1.action_old)
        assert.is_true(profiles_instance.data.Profile1.action_new)
        assert.are.equal(
          "action_new",
          profiles_instance.data.Profile1.settings.order[1]
        )

        profiles_instance:updateProfiles("action_new", nil)
        assert.is_nil(profiles_instance.data.Profile1.action_new)
        assert.is_nil(profiles_instance.data.Profile1.settings.order)
      end
    )
  end)

  describe("Profile Execution", function()
    it("should execute profile via Dispatcher", function()
      profiles_instance.data = {
        ["TestProfile"] = { settings = { name = "TestProfile" } },
      }
      local exec_stub = stub(Dispatcher, "execute")

      profiles_instance:onProfileExecute("TestProfile", { qm_show = false })
      assert
        .stub(exec_stub).was
        .called_with(Dispatcher, profiles_instance.data["TestProfile"], { qm_show = false })
      exec_stub:revert()
    end)

    it(
      "should execute autoexec profile on next tick when ask is not set",
      function()
        profiles_instance.data = {
          ["AutoProfile"] = { settings = { name = "AutoProfile" } },
        }
        local next_tick_stub = stub(UIManager, "nextTick")

        profiles_instance:executeAutoExec("AutoProfile")
        assert.stub(next_tick_stub).was.called(1)
        next_tick_stub:revert()
      end
    )

    it("should show ConfirmBox when auto_exec_ask is true", function()
      profiles_instance.data = {
        ["AskProfile"] = {
          settings = { name = "AskProfile", auto_exec_ask = true },
        },
      }
      local show_stub = stub(UIManager, "show")

      profiles_instance:executeAutoExec("AskProfile")
      assert.stub(show_stub).was.called(1)
      show_stub:revert()
    end)
  end)

  describe("Event Triggers", function()
    before_each(function()
      profiles_instance.data = {
        ["P1"] = { settings = { name = "P1" } },
      }
    end)

    it(
      "should handle executeAutoExecEvent for Start and Resume events",
      function()
        profiles_instance.autoexec = { Start = { P1 = true } }
        local exec_stub = stub(profiles_instance, "executeAutoExec")

        profiles_instance:executeAutoExecEvent("Start")
        assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
        exec_stub:revert()
      end
    )

    it("should handle onResume", function()
      profiles_instance.autoexec = { Resume = { P1 = true } }
      local exec_stub = stub(profiles_instance, "executeAutoExec")

      profiles_instance:onResume()
      assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
      exec_stub:revert()
    end)

    it("should handle onSetRotationMode", function()
      profiles_instance.autoexec = {
        SetRotationMode = { P1 = { portrait = true } },
      }
      local broadcast_stub = stub(UIManager, "broadcastEvent")
      local exec_stub = stub(profiles_instance, "executeAutoExec")

      profiles_instance:onSetRotationMode("portrait")
      assert.stub(broadcast_stub).was.called_with(UIManager, "CloseConfigMenu")
      assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
      broadcast_stub:revert()
      exec_stub:revert()
    end)

    it(
      "should handle onPathChanged with matching has and has_not patterns",
      function()
        profiles_instance.autoexec = {
          PathChanged = {
            P1 = { has = "books,reading" },
            P2 = { has_not = "private" },
          },
        }
        profiles_instance.data = {
          ["P1"] = { settings = { name = "P1" } },
          ["P2"] = { settings = { name = "P2" } },
        }
        local exec_stub = stub(profiles_instance, "executeAutoExec")

        profiles_instance:onPathChanged("/sdcard/books/fiction")
        assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
        assert.stub(exec_stub).was.called_with(profiles_instance, "P2")
        exec_stub:revert()
      end
    )

    it(
      "should handle onReaderReady and onCloseDocument when not reloading",
      function()
        profiles_instance.autoexec = {
          ReaderReady = { P1 = true },
          CloseDocument = { P1 = true },
        }
        mock_ui.reloading = false
        profiles_instance.ui = mock_ui
        local exec_event_stub = stub(profiles_instance, "executeAutoExecEvent")

        profiles_instance:onReaderReady()
        assert
          .stub(exec_event_stub).was
          .called_with(profiles_instance, "ReaderReady")

        profiles_instance:onCloseDocument()
        assert
          .stub(exec_event_stub).was
          .called_with(profiles_instance, "CloseDocument")
        exec_event_stub:revert()
      end
    )
  end)

  describe("Doc Conditional AutoExec", function()
    it("should execute when orientation matches", function()
      profiles_instance.data = { ["P1"] = { settings = { name = "P1" } } }
      profiles_instance.autoexec = {
        ReaderReadyAll = {
          P1 = { orientation = { portrait = true } },
        },
      }
      local rotation_stub = stub(Screen, "getRotationMode")
      rotation_stub.returns("portrait")
      local exec_stub = stub(profiles_instance, "executeAutoExec")

      profiles_instance:executeAutoExecDocConditional("ReaderReadyAll")
      assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
      rotation_stub:revert()
      exec_stub:revert()
    end)

    it("should execute when doc_props matches", function()
      profiles_instance.data = { ["P1"] = { settings = { name = "P1" } } }
      profiles_instance.autoexec = {
        ReaderReadyAll = {
          P1 = { doc_props = { title = "Sci-Fi,Fantasy" } },
        },
      }
      mock_ui.document = {}
      mock_ui.doc_props = { display_title = "Dune Sci-Fi Special" }
      profiles_instance.ui = mock_ui
      local exec_stub = stub(profiles_instance, "executeAutoExec")

      profiles_instance:executeAutoExecDocConditional("ReaderReadyAll")
      assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
      exec_stub:revert()
    end)

    it("should execute when filepath matches", function()
      profiles_instance.data = { ["P1"] = { settings = { name = "P1" } } }
      profiles_instance.autoexec = {
        ReaderReadyAll = {
          P1 = { filepath = "downloads" },
        },
      }
      mock_ui.document = { file = "/sdcard/downloads/sample.epub" }
      profiles_instance.ui = mock_ui
      local exec_stub = stub(profiles_instance, "executeAutoExec")

      profiles_instance:executeAutoExecDocConditional("ReaderReadyAll")
      assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
      exec_stub:revert()
    end)

    it("should execute when collections match", function()
      profiles_instance.data = { ["P1"] = { settings = { name = "P1" } } }
      profiles_instance.autoexec = {
        ReaderReadyAll = {
          P1 = { collections = { Favorites = true } },
        },
      }
      mock_ui.document = { file = "/sdcard/book.epub" }
      profiles_instance.ui = mock_ui

      local ReadCollection = require("readcollection")
      local is_in_coll_stub = stub(ReadCollection, "isFileInCollection")
      is_in_coll_stub.returns(true)
      local exec_stub = stub(profiles_instance, "executeAutoExec")

      profiles_instance:executeAutoExecDocConditional("ReaderReadyAll")
      assert.stub(exec_stub).was.called_with(profiles_instance, "P1")
      is_in_coll_stub:revert()
      exec_stub:revert()
    end)
  end)

  describe("Menu Generators", function()
    it("should populate main menu items table", function()
      local menu_items = {}
      profiles_instance:addToMainMenu(menu_items)

      assert.is_not_nil(menu_items.profiles)
      assert.is_function(menu_items.profiles.sub_item_table_func)

      local sub_items = menu_items.profiles.sub_item_table_func()
      assert.is_table(sub_items)
      assert.are.equal("New", sub_items[1].text)
    end)

    it("should generate autoexec menu item and handle callback", function()
      profiles_instance.autoexec = {}
      local item =
        profiles_instance:genAutoExecMenuItem("On Start", "Start", "P1")

      assert.is_nil(item.checked_func())
      item.callback()
      assert.is_true(item.checked_func())
      item.callback()
      assert.is_nil(item.checked_func())
    end)

    it("should generate autoexec set rotation mode menu item", function()
      profiles_instance.autoexec = {}
      local item = profiles_instance:genAutoExecSetRotationModeMenuItem(
        "On Rotation",
        "SetRotationMode",
        "P1"
      )

      assert.is_nil(item.checked_func())
      local sub_items = item.sub_item_table_func()
      assert.is_table(sub_items)
      assert.is_true(#sub_items > 0)
    end)

    it("should generate autoexec path changed menu item", function()
      profiles_instance.autoexec = {}
      local item = profiles_instance:genAutoExecPathChangedMenuItem(
        "On Folder",
        "PathChanged",
        "P1"
      )

      assert.is_nil(item.checked_func())
      local sub_items = item.sub_item_table_func()
      assert.is_table(sub_items)
      assert.are.equal(2, #sub_items)
    end)

    it("should generate doc conditional autoexec menu item", function()
      profiles_instance.autoexec = {}
      local item = profiles_instance:genAutoExecDocConditionalMenuItem(
        "On Book Open",
        "ReaderReadyAll",
        "P1"
      )

      assert.is_nil(item.checked_func())
      local sub_items = item.sub_item_table_func()
      assert.is_table(sub_items)
      assert.is_true(#sub_items >= 4)
    end)

    it("should test editProfileName dialog actions", function()
      local show_stub = stub(UIManager, "show")
      local close_stub = stub(UIManager, "close")
      local edited_name
      local edit_cb = function(name)
        edited_name = name
      end

      profiles_instance.data = {
        ["ExistingProfile"] = { settings = { name = "ExistingProfile" } },
      }
      profiles_instance.profiles.data = profiles_instance.data

      profiles_instance:editProfileName(edit_cb, "OldName")
      assert.stub(show_stub).was.called(1)
      local dialog = show_stub.calls[1].vals[2]
      assert.is_table(dialog)

      -- Cancel button
      dialog.buttons[1][1].callback()
      assert.stub(close_stub).was.called(1)

      -- Save button with same name (no-op)
      dialog:setInputText("OldName")
      dialog.buttons[1][2].callback()
      assert.is_nil(edited_name)

      -- Save button with existing name -> InfoMessage shown
      local cb = dialog.buttons[1][2].callback
      local _, captured_input = debug.getupvalue(cb, 1)
      captured_input:setInputText("ExistingProfile")
      dialog.buttons[1][2].callback()
      assert.stub(show_stub).was.called(2) -- 1 for dialog, 1 for InfoMessage

      -- Save button with new valid name -> calls editCallback
      captured_input:setInputText("BrandNewProfile")
      dialog.buttons[1][2].callback()
      assert.are.equal("BrandNewProfile", edited_name)

      show_stub:revert()
      close_stub:revert()
    end)

    it("should exercise all getSubMenuItems callbacks and actions", function()
      profiles_instance.profiles.data = {
        ["P1"] = {
          settings = {
            name = "P1",
            registered = true,
            notify = true,
            auto_exec_ask = true,
          },
          action1 = true,
        },
      }
      profiles_instance.data = profiles_instance.profiles.data
      profiles_instance.autoexec = {
        Start = { P1 = true },
      }

      local mock_menu = {
        item_table = {},
        item_table_stack = { {} },
        updateItems = stub(),
        onExit = stub(),
      }

      local sub_items = profiles_instance:getSubMenuItems()
      assert.is_table(sub_items)

      local show_stub = stub(UIManager, "show")
      local close_stub = stub(UIManager, "close")

      -- 1. "New" button callback
      sub_items[1].callback(mock_menu)
      local new_dialog = show_stub.calls[#show_stub.calls].vals[2]
      local _, new_input =
        debug.getupvalue(new_dialog.buttons[1][2].callback, 1)
      new_input:setInputText("CreatedProfile")
      new_dialog.buttons[1][2].callback()
      assert.is_not_nil(profiles_instance.data["CreatedProfile"])

      -- 2. "New with current book settings" callback
      profiles_instance.ui.document = {
        configurable = {
          rotation_mode = "portrait",
          contrast = 1.0,
          quality = 1,
        },
      }
      profiles_instance.document = profiles_instance.ui.document
      sub_items[2].callback(mock_menu)
      local book_dialog = show_stub.calls[#show_stub.calls].vals[2]
      local _, book_input =
        debug.getupvalue(book_dialog.buttons[1][2].callback, 1)
      book_input:setInputText("BookSettingProfile")
      book_dialog.buttons[1][2].callback()
      assert.is_not_nil(profiles_instance.data["BookSettingProfile"])

      -- 3. Profile "P1" subitems
      local p1_item = sub_items[#sub_items]
      assert.is_table(p1_item.sub_item_table)

      local p1_sub = p1_item.sub_item_table
      assert.is_true(p1_item.hold_close_menu)
      -- Execute
      assert.is_true(p1_sub[1].close_menu)
      p1_sub[1].callback()
      -- Show as QuickMenu
      assert.is_true(p1_sub[2].close_menu)
      p1_sub[2].callback()
      assert.stub(mock_menu.onExit).was_not_called()
      -- Auto-execute checked & hold
      assert.is_true(p1_sub[3].checked_func())
      p1_sub[3].hold_callback(mock_menu)
      assert.is_nil(profiles_instance.autoexec.Start)
      -- Auto-execute sub-item table func
      local auto_sub = p1_sub[3].sub_item_table_func()
      assert.is_table(auto_sub)
      assert.is_true(auto_sub[1].checked_func())
      auto_sub[1].callback() -- toggle ask
      assert.is_nil(profiles_instance.data.P1.settings.auto_exec_ask)

      -- Show notification toggle
      assert.is_true(p1_sub[4].checked_func())
      p1_sub[4].callback()
      assert.is_nil(profiles_instance.data.P1.settings.notify)

      -- Show in action list toggle
      assert.is_true(p1_sub[5].checked_func())
      p1_sub[5].callback()
      assert.is_nil(profiles_instance.data.P1.settings.registered)
      p1_sub[5].callback()
      assert.is_true(profiles_instance.data.P1.settings.registered)

      -- Duplicate
      profiles_instance.data["P1_Copy"] = nil
      sub_items = profiles_instance:getSubMenuItems()
      local p1_item_copy = sub_items[#sub_items]
      if
        p1_item_copy
        and p1_item_copy.sub_item_table
        and p1_item_copy.sub_item_table[8]
      then
        p1_item_copy.sub_item_table[8].callback(mock_menu)
        local dup_dialog = show_stub.calls[#show_stub.calls].vals[2]
        local _, dup_input =
          debug.getupvalue(dup_dialog.buttons[1][2].callback, 1)
        dup_input:setInputText("P1_Copy")
        dup_dialog.buttons[1][2].callback()
        assert.is_not_nil(profiles_instance.data["P1_Copy"])
      end

      -- Rename
      p1_sub[7].callback(mock_menu)
      local rename_dialog = show_stub.calls[#show_stub.calls].vals[2]
      local _, rename_input =
        debug.getupvalue(rename_dialog.buttons[1][2].callback, 1)
      rename_input:setInputText("P1_Renamed")
      rename_dialog.buttons[1][2].callback()
      assert.is_nil(profiles_instance.data.P1)
      assert.is_not_nil(profiles_instance.data.P1_Renamed)

      -- Delete
      local updated_sub_items = profiles_instance:getSubMenuItems()
      local p1_renamed_item = updated_sub_items[#updated_sub_items]
      p1_renamed_item.sub_item_table[9].callback(mock_menu)
      local del_box = show_stub.calls[#show_stub.calls].vals[2]
      assert.is_table(del_box)
      del_box.ok_callback()
      assert.is_nil(profiles_instance.data.P1_Renamed)

      show_stub:revert()
      close_stub:revert()
    end)
  end)

  describe("AutoExec Triggers and Conditions", function()
    it(
      "should handle onStart, onResume, onSetRotationMode, and onPathChanged",
      function()
        local show_stub = stub(UIManager, "show")
        local next_tick_stub = stub(UIManager, "nextTick", function(self, fn)
          if type(self) == "function" then
            self()
          elseif fn then
            fn()
          end
        end)
        local exec_stub = stub(Dispatcher, "execute")

        profiles_instance.data = {
          ["P_Rot"] = { settings = { name = "P_Rot" } },
          ["P_Path"] = { settings = { name = "P_Path" } },
          ["P_Ask"] = { settings = { name = "P_Ask", auto_exec_ask = true } },
        }

        profiles_instance.autoexec = {
          Start = { P_Rot = true },
          Resume = { P_Rot = true },
          SetRotationMode = {
            P_Rot = { [0] = true },
            P_Ask = { [1] = true },
          },
          PathChanged = {
            P_Path = { has = "books,novels", has_not = "ignore" },
          },
        }

        -- onStart & onResume
        profiles_instance:onStart()
        profiles_instance:onResume()
        profiles_instance:executeAutoExecEvent("Start")

        -- onSetRotationMode
        profiles_instance:onSetRotationMode(0)

        -- onSetRotationMode with auto_exec_ask -> opens ConfirmBox
        profiles_instance:onSetRotationMode(1)
        local confirm_box = show_stub.calls[#show_stub.calls].vals[2]
        if confirm_box and confirm_box.ok_callback then
          confirm_box.ok_callback()
        end

        -- onPathChanged match
        profiles_instance:onPathChanged("/sdcard/books/fiction")

        show_stub:revert()
        next_tick_stub:revert()
        exec_stub:revert()
      end
    )

    it(
      "should handle onReaderReady and onCloseDocument with all condition types",
      function()
        local next_tick_stub = stub(UIManager, "nextTick", function(self, fn)
          if type(self) == "function" then
            self()
          elseif fn then
            fn()
          end
        end)
        local exec_stub = stub(Dispatcher, "execute")
        local ReadCollection = require("readcollection")
        local coll_stub = stub(
          ReadCollection,
          "isFileInCollection",
          function(self, file, coll)
            return coll == "Favorites"
          end
        )

        profiles_instance.data = {
          ["P_Cond"] = { settings = { name = "P_Cond" } },
        }

        profiles_instance.ui.document = { file = "/books/test.epub" }
        profiles_instance.ui.doc_props =
          { display_title = "My Novel", authors = "Author X" }
        local rot_stub = stub(Screen, "getRotationMode", function()
          return 0
        end)

        profiles_instance.autoexec = {
          ReaderReadyAll = {
            P_Cond = {
              orientation = { [0] = true },
              doc_props = { title = "Novel" },
              filepath = "test.epub",
              collections = { Favorites = true },
            },
          },
          CloseDocumentAll = {
            P_Cond = {
              filepath = "test.epub",
            },
          },
        }

        profiles_instance:onReaderReady()
        profiles_instance:onCloseDocument()

        rot_stub:revert()
        coll_stub:revert()
        next_tick_stub:revert()
        exec_stub:revert()
      end
    )

    it("should generate and exercise all autoexec menu item types", function()
      local show_stub = stub(UIManager, "show")
      local mock_menu = { updateItems = stub() }

      profiles_instance.autoexec = {}
      profiles_instance.ui.bookinfo = {
        props = { "title", "authors" },
        prop_text = { title = "Title:", authors = "Authors:" },
      }
      profiles_instance.ui.collections = {
        getCollectionTitle = function(self, id)
          return "Col_" .. id
        end,
        onShowCollList = function(self, selected, cb)
          cb({ col1 = true })
        end,
      }
      profiles_instance.ui.file_chooser = { path = "/sdcard/books" }
      profiles_instance.ui.document = { file = "/sdcard/books/book.epub" }
      profiles_instance.ui.doc_props =
        { display_title = "Book Title", authors = "Author" }

      -- 1. SetRotationMode menu
      local rot_item = profiles_instance:genAutoExecMenuItem(
        "Rotation",
        "SetRotationMode",
        "P1"
      )
      assert.is_table(rot_item)
      local rot_subs = rot_item.sub_item_table_func()
      assert.is_table(rot_subs)
      rot_subs[1].callback()
      rot_subs[1].callback()
      rot_item.hold_callback(mock_menu)

      -- 2. PathChanged menu
      local path_item =
        profiles_instance:genAutoExecMenuItem("Path", "PathChanged", "P1")
      assert.is_table(path_item)
      local path_subs = path_item.sub_item_table_func()
      assert.is_table(path_subs)
      assert.is_string(path_subs[1].text_func())
      path_subs[1].callback(mock_menu)
      local path_dlg = show_stub.calls[#show_stub.calls].vals[2]
      -- Current folder button
      path_dlg.buttons[1][1].callback()
      -- Save button with text
      path_dlg.getInputText = function()
        return "/sdcard/books"
      end
      path_dlg.buttons[2][2].callback()
      -- Save button empty (removes)
      path_subs[1].callback(mock_menu)
      path_dlg = show_stub.calls[#show_stub.calls].vals[2]
      path_dlg.getInputText = function()
        return ""
      end
      path_dlg.buttons[2][2].callback()
      path_item.hold_callback(mock_menu)

      -- 3. ReaderReadyAll doc conditional menu
      local doc_item = profiles_instance:genAutoExecMenuItem(
        "Reader Ready",
        "ReaderReadyAll",
        "P1"
      )
      assert.is_table(doc_item)
      local doc_subs = doc_item.sub_item_table_func()
      assert.is_table(doc_subs)

      -- 3a. orientation
      local orient_subs = doc_subs[2].sub_item_table_func()
      orient_subs[1].callback()
      orient_subs[1].callback()
      doc_subs[2].hold_callback(mock_menu)

      -- 3b. doc_props
      local props_subs = doc_subs[3].sub_item_table_func()
      assert.is_string(props_subs[1].text_func())
      props_subs[1].callback(mock_menu)
      local prop_dlg = show_stub.calls[#show_stub.calls].vals[2]
      prop_dlg.buttons[1][1].callback() -- current book button
      prop_dlg.getInputText = function()
        return "Novel"
      end
      prop_dlg.buttons[2][2].callback()
      props_subs[1].hold_callback(mock_menu)
      doc_subs[3].hold_callback(mock_menu)

      -- 3c. filepath
      assert.is_string(doc_subs[4].text_func())
      doc_subs[4].callback(mock_menu)
      local file_dlg = show_stub.calls[#show_stub.calls].vals[2]
      file_dlg.buttons[1][1].callback() -- current book
      file_dlg.getInputText = function()
        return "book.epub"
      end
      file_dlg.buttons[2][2].callback()
      doc_subs[4].hold_callback(mock_menu)

      -- 3d. collections
      assert.is_string(doc_subs[5].text_func())
      doc_subs[5].callback(mock_menu)
      doc_subs[5].hold_callback(mock_menu)

      -- Parent hold callback
      doc_item.hold_callback(mock_menu)

      show_stub:revert()
    end)

    it(
      "should handle getProfileFromCurrentBookSettings and updateProfiles with gestures",
      function()
        profiles_instance.ui.rolling = true
        profiles_instance.ui.font = { font_face = "FreeSerif" }
        profiles_instance.ui.document = {
          configurable = {
            rotation_mode = 0,
            font_size = 20,
            line_spacing = 100,
            render_dpi = 300,
          },
        }
        profiles_instance.document = profiles_instance.ui.document

        local rolling_prof =
          profiles_instance:getProfileFromCurrentBookSettings("RollingProfile")
        assert.is_table(rolling_prof)
        assert.are.equal("FreeSerif", rolling_prof.set_font)

        -- updateProfiles with gestures
        local gesture_stub = stub()
        profiles_instance.ui.gestures = { updateProfiles = gesture_stub }
        profiles_instance.data = {
          ["ProfA"] = {
            settings = { order = { "action_old" } },
            action_old = true,
          },
        }
        profiles_instance:updateProfiles("action_old", "action_new")
        assert.is_true(profiles_instance.data.ProfA.action_new)
        assert.is_nil(profiles_instance.data.ProfA.action_old)
        assert.stub(gesture_stub).was.called()
      end
    )
  end)
end)
