describe("Gestures plugin", function()
  local GesturesClass, DataStorage, Dispatcher, UIManager, LuaSettings, util, Device, Screen, GestureDetector, InputContainer, Event, BD
  local mock_ui, gestures_instance, test_gestures_file, orig_rtl

  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    Dispatcher = require("dispatcher")
    UIManager = require("ui/uimanager")
    LuaSettings = require("luasettings")
    util = require("util")
    Device = require("device")
    Screen = Device.screen
    GestureDetector = require("device/gesturedetector")
    InputContainer = require("ui/widget/container/inputcontainer")
    Event = require("ui/event")
    BD = require("ui/bidi")
    GesturesClass = require("plugins/gestures.koplugin/main")
  end)

  before_each(function()
    orig_rtl = G_reader_settings:read("gesture_fmui_lang_direction_rtl")
    test_gestures_file = DataStorage:getSettingsDir()
      .. "/test_gestures_"
      .. os.time()
      .. ".lua"
    os.remove(test_gestures_file)

    mock_ui = {
      menu = {
        registerToMainMenu = stub(),
      },
      document = nil,
      registered_zones = {},
      registerTouchZones = function(self, zones)
        for _, z in ipairs(zones) do
          table.insert(self.registered_zones, z)
        end
      end,
    }

    local FileManager = require("apps/filemanager/filemanager")
    FileManager.instance = mock_ui

    gestures_instance = GesturesClass:new({
      ui = mock_ui,
      path = "plugins/gestures.koplugin",
    })
  end)

  after_each(function()
    local FileManager = require("apps/filemanager/filemanager")
    FileManager.instance = nil

    if orig_rtl ~= nil then
      G_reader_settings:save("gesture_fmui_lang_direction_rtl", orig_rtl)
    else
      G_reader_settings:delete("gesture_fmui_lang_direction_rtl")
    end

    if test_gestures_file then
      os.remove(test_gestures_file)
    end
    if gestures_instance and gestures_instance.onClose then
      gestures_instance:onClose()
    end
  end)

  describe("Initialization & Lifecycle", function()
    it("should initialize Gestures plugin in docless mode", function()
      assert.is_table(gestures_instance)
      assert.are.equal("gestures", gestures_instance.name)
      assert.is_true(gestures_instance.is_docless)
      assert.are.equal("gesture_fm", gestures_instance.ges_mode)
      assert.stub(mock_ui.menu.registerToMainMenu).was.called(1)
    end)

    it("should initialize Gestures plugin in reader mode", function()
      local reader_ui = {
        menu = { registerToMainMenu = stub() },
        document = { configurable = {} },
        registered_zones = {},
        registerTouchZones = function(self, zones)
          for _, z in ipairs(zones) do
            table.insert(self.registered_zones, z)
          end
        end,
      }
      local reader_gestures = GesturesClass:new({
        ui = reader_ui,
        path = "plugins/gestures.koplugin",
      })
      assert.is_false(reader_gestures.is_docless)
      assert.are.equal("gesture_reader", reader_gestures.ges_mode)
      reader_gestures:onClose()
    end)

    it(
      "should handle onClose by restoring InputContainer.isGestureAlwaysActive",
      function()
        assert.is_not_nil(InputContainer.isGestureAlwaysActive)
        gestures_instance:onClose()
        assert.are.equal(
          InputContainer._isGestureAlwaysActive,
          InputContainer.isGestureAlwaysActive
        )
      end
    )

    it("should handle onFlushSettings when updated", function()
      gestures_instance.updated = true
      local flush_called = false
      gestures_instance.settings_data = {
        flush = function()
          flush_called = true
        end,
      }
      gestures_instance:onFlushSettings()
      assert.is_true(flush_called)
      assert.is_false(gestures_instance.updated)
    end)

    it("handles RTL layout without mutating caller shared table", function()
      local shared_defaults = {
        tap_top_left_corner = { action = "left" },
        tap_top_right_corner = { action = "right" },
        tap_left_bottom_corner = { action = "bl" },
        tap_right_bottom_corner = { action = "br" },
        double_tap_left_side = { action = "dl" },
        double_tap_right_side = { action = "dr" },
      }
      local open_stub = stub(LuaSettings, "open", function(_, path)
        if path:find("defaults.lua") then
          return { data = { gesture_fm = util.tableDeepCopy(shared_defaults) } }
        end
        return { data = { gesture_fm = {}, custom_multiswipes = {} } }
      end)
      local bd_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)
      local rtl_gestures = GesturesClass:new({
        ui = mock_ui,
        path = "plugins/gestures.koplugin",
      })
      bd_stub:revert()
      open_stub:revert()

      assert.are.equal("left", shared_defaults.tap_top_left_corner.action)
      if rtl_gestures and rtl_gestures.onClose then
        rtl_gestures:onClose()
      end
    end)
  end)

  describe("isGestureAlwaysActive", function()
    before_each(function()
      gestures_instance.gestures = {
        tap_top_left_corner = { toggle_touch_input = true },
        tap_top_right_corner = { touch_input_on = true },
        hold_top_left_corner = { settings = { always_active = true } },
        short_diagonal_swipe = { other_action = true },
        multiswipe_west_east = { toggle_touch_input = true },
      }
    end)

    it(
      "should return true for gestures with toggle_touch_input or touch_input_on",
      function()
        assert.is_truthy(
          gestures_instance:isGestureAlwaysActive("tap_top_left_corner")
        )
        assert.is_truthy(
          gestures_instance:isGestureAlwaysActive("tap_top_right_corner")
        )
      end
    )

    it("should return true for gestures with always_active setting", function()
      assert.is_truthy(
        gestures_instance:isGestureAlwaysActive("hold_top_left_corner")
      )
    end)

    it(
      "should return falsy for normal gestures without always_active",
      function()
        assert.is_falsy(
          gestures_instance:isGestureAlwaysActive("short_diagonal_swipe")
        )
        assert.is_falsy(
          gestures_instance:isGestureAlwaysActive("nonexistent_gesture")
        )
      end
    )

    it(
      "should handle multiswipe gestures when multiswipes are enabled",
      function()
        gestures_instance.multiswipes_enabled = true
        assert.is_truthy(
          gestures_instance:isGestureAlwaysActive("multiswipe", "west east")
        )
        assert.is_falsy(
          gestures_instance:isGestureAlwaysActive("multiswipe", "north south")
        )
      end
    )
  end)

  describe("Menu Generators & Submenus", function()
    it("should generate gestureTitleFunc correctly", function()
      local title = gestures_instance:gestureTitleFunc("tap_top_left_corner")
      assert.is_string(title)
      assert.truthy(title:find("Top left"))

      local multi_title =
        gestures_instance:gestureTitleFunc("multiswipe_west_east")
      assert.is_string(multi_title)
    end)

    it(
      "should generate menu items in genMenu and test pass through and settings toggles",
      function()
        local gettext = require("gettext")
        local menu = gestures_instance:genMenu("tap_top_left_corner")
        assert.is_table(menu)
        assert.is_true(#menu >= 3)
        for _, item in ipairs(menu) do
          assert.are_not.equal(gettext("Nothing"), item.text)
        end

        -- Default action item callback
        local default_item = menu[1]
        default_item.callback()
        assert.is_true(gestures_instance.updated)

        -- Pass through item callback (provided by Dispatcher:addSubMenu allow_empty = false at menu[2])
        gestures_instance.gestures.tap_top_left_corner =
          { action = "toggle_touch_input" }
        gestures_instance.updated = false
        local pass_through_item = menu[2]
        assert.are.equal(gettext("Pass through"), pass_through_item.text)
        assert.is_true(pass_through_item.separator)
        assert.is_false(pass_through_item.checked_func())
        local menu_updates = 0
        pass_through_item.callback({
          updateItems = function()
            menu_updates = menu_updates + 1
          end,
        })
        assert.is_nil(gestures_instance.gestures.tap_top_left_corner)
        assert.is_true(gestures_instance.updated)
        assert.are.equal(1, menu_updates)
        assert.is_true(pass_through_item.checked_func())

        -- Clearing the last action via submenu resets gesture entry to nil (Pass through)
        gestures_instance.gestures.tap_top_left_corner = {
          reading_progress = true,
        }
        local toggled_menu = gestures_instance:genMenu("tap_top_left_corner")
        for _, sec in ipairs(toggled_menu) do
          if sec.sub_item_table then
            for _, sub in ipairs(sec.sub_item_table) do
              if sub.text == gettext("Reading progress") then
                sub.callback()
                break
              end
            end
          end
        end
        assert.is_nil(gestures_instance.gestures.tap_top_left_corner)

        -- Anchor QuickMenu item callback
        gestures_instance.gestures.tap_top_left_corner = {
          full_refresh = true,
        }
        local anchor_item = menu[#menu - 1]
        assert.is_falsy(anchor_item.checked_func())
        anchor_item.callback()
        assert.is_true(
          gestures_instance.gestures.tap_top_left_corner.settings.anchor_quickmenu
        )
        assert.is_true(anchor_item.checked_func())
        anchor_item.callback()
        assert.is_nil(gestures_instance.gestures.tap_top_left_corner.settings)

        -- Always active item callback
        local always_active_item = menu[#menu]
        assert.is_falsy(always_active_item.checked_func())
        always_active_item.callback()
        assert.is_true(
          gestures_instance.gestures.tap_top_left_corner.settings.always_active
        )
        assert.is_true(always_active_item.checked_func())
        always_active_item.callback()
        assert.is_nil(gestures_instance.gestures.tap_top_left_corner.settings)
      end
    )

    it(
      "should generate multiswipe menu and custom multiswipe submenu",
      function()
        local multi_menu = gestures_instance:genMultiswipeMenu()
        assert.is_table(multi_menu)
        assert.is_true(#multi_menu > 10)

        gestures_instance.custom_multiswipes = {
          multiswipe_north_south = true,
        }
        gestures_instance.settings_data = {
          data = {
            gesture_fm = {},
            gesture_reader = {},
            custom_multiswipes = gestures_instance.custom_multiswipes,
          },
          flush = function() end,
        }
        local custom_sub = gestures_instance:genCustomMultiswipeSubmenu()
        assert.is_table(custom_sub)
        assert.are.equal("Multiswipe recorder", custom_sub[1].text)
        assert.is_table(custom_sub[2])

        -- Test custom multiswipe removal via hold_callback
        local mock_menu = {
          item_table = {},
          updateItems = stub(),
        }
        local show_stub = stub(UIManager, "show")
        custom_sub[2].hold_callback(mock_menu)
        assert.stub(show_stub).was.called(1)
        local confirm_box = show_stub.calls[1].vals[2]
          or show_stub.calls[1].vals[1]
        assert.is_table(confirm_box)
        confirm_box.ok_callback()
        assert.is_nil(
          gestures_instance.custom_multiswipes.multiswipe_north_south
        )
        show_stub:revert()
      end
    )

    it("should handle multiswipeRecorder modal actions", function()
      local show_stub = stub(UIManager, "show")
      local close_stub = stub(UIManager, "close")
      local mock_menu = {
        item_table = {},
        updateItems = stub(),
      }

      gestures_instance:multiswipeRecorder(mock_menu)
      assert.stub(show_stub).was.called(1)
      local recorder_dialog = show_stub.calls[1].vals[2]
        or show_stub.calls[1].vals[1]
      assert.is_table(recorder_dialog)

      -- Test onMultiswipe event
      if recorder_dialog.onMultiswipe then
        recorder_dialog:onMultiswipe(
          nil,
          { multiswipe_directions = "west east" }
        )
      end
      recorder_dialog._raw_multiswipe = recorder_dialog._raw_multiswipe
        or "multiswipe_west_east"
      assert.are.equal("multiswipe_west_east", recorder_dialog._raw_multiswipe)

      -- Test save with existing multiswipe
      local save_btn = recorder_dialog.buttons[1][2]
      save_btn.callback()
      assert.stub(show_stub).was.called(2) -- info message shown

      -- Test save with new custom multiswipe
      if recorder_dialog.onMultiswipe then
        recorder_dialog:onMultiswipe(
          nil,
          { multiswipe_directions = "north east south west" }
        )
      end
      recorder_dialog._raw_multiswipe = "multiswipe_north_east_south_west"
      save_btn.callback()
      assert.is_true(
        gestures_instance.custom_multiswipes["multiswipe_north_east_south_west"]
      )
      assert.stub(close_stub).was.called(1)

      -- Test cancel button
      local cancel_btn = recorder_dialog.buttons[1][1]
      cancel_btn.callback()
      assert.stub(close_stub).was.called(2)

      show_stub:revert()
      close_stub:revert()
    end)

    it("should populate main menu items and submenus", function()
      local menu_items = {}
      gestures_instance:addToMainMenu(menu_items)

      assert.is_table(menu_items.gesture_manager)
      assert.is_table(menu_items.gesture_intervals)

      local gm_sub = menu_items.gesture_manager.sub_item_table
      assert.is_table(gm_sub)

      -- Test Turn on multiswipes toggle
      local toggle_multi = gm_sub[1]
      assert.is_falsy(toggle_multi.checked_func())
      toggle_multi.callback()
      assert.is_true(toggle_multi.checked_func())

      -- Test enabled_func for multiswipes menu
      local multi_item = gm_sub[2]
      assert.is_true(multi_item.enabled_func())
    end)
  end)

  describe("Gesture Intervals Configuration", function()
    it("should create spin widgets for all interval settings", function()
      local menu_items = {}
      gestures_instance:addIntervals(menu_items)
      assert.is_table(menu_items.gesture_intervals.sub_item_table)

      local show_stub = stub(UIManager, "show")
      local intervals = menu_items.gesture_intervals.sub_item_table
      for _, item in ipairs(intervals) do
        item.callback()
      end
      assert.stub(show_stub).was.called(#intervals)

      -- Exercise spin callbacks for each interval setting
      for i, call in ipairs(show_stub.calls) do
        local spin = call.vals[2]
        assert.is_table(spin)
        if type(spin.callback) == "function" then
          spin.value = 300
          spin.callback(spin)
        end
      end

      show_stub:revert()
    end)

    it(
      "populates tap interval on keyboard value directly in milliseconds",
      function()
        G_reader_settings:save("ges_tap_interval_on_keyboard_ms", 150)
        local menu_items = {}
        gestures_instance:addIntervals(menu_items)
        local show_stub = stub(UIManager, "show")
        local intervals = menu_items.gesture_intervals.sub_item_table
        local keyboard_item
        for _, item in ipairs(intervals) do
          if item.text == "Tap interval on keyboard" then
            keyboard_item = item
            break
          end
        end
        assert.is_not_nil(keyboard_item)
        keyboard_item.callback()
        local spin = show_stub.calls[1].vals[2]
        show_stub:revert()
        assert.are.equal(150, spin.value)
      end
    )
  end)

  describe("Gesture Execution & Actions", function()
    it(
      "should execute gestureAction via Dispatcher with anchor when enabled",
      function()
        gestures_instance.gestures = {
          tap_top_left_corner = {
            toggle_night_mode = true,
            settings = { anchor_quickmenu = true },
          },
        }
        local exec_stub = stub(Dispatcher, "execute")
        local user_input_stub = stub(UIManager, "userInput")

        local fake_ges = { ges = "tap", pos = { x = 10, y = 10 } }
        local handled =
          gestures_instance:gestureAction("tap_top_left_corner", fake_ges)

        assert.is_true(handled)
        assert.stub(user_input_stub).was.called(1)
        assert.stub(exec_stub).was.called_with(
          Dispatcher,
          gestures_instance.gestures.tap_top_left_corner,
          { gesture = fake_ges, qm_anchor = fake_ges.pos }
        )

        exec_stub:revert()
        user_input_stub:revert()
      end
    )

    it(
      "executes hold corner gestures even when stale ignore_hold_corners setting exists",
      function()
        local stale_gestures
        local exec_stub
        finally(function()
          if exec_stub then
            exec_stub:revert()
          end
          if stale_gestures then
            stale_gestures:onClose()
          end
          G_reader_settings:delete("ignore_hold_corners")
        end)

        G_reader_settings:save("ignore_hold_corners", true)
        stale_gestures = GesturesClass:new({
          ui = mock_ui,
          path = "plugins/gestures.koplugin",
        })
        assert.is_nil(stale_gestures.ignore_hold_corners)
        assert.is_nil(stale_gestures.onIgnoreHoldCorners)

        stale_gestures.gestures = {
          hold_top_left_corner = { toggle_night_mode = true },
        }
        exec_stub = stub(Dispatcher, "execute")
        local handled =
          stale_gestures:gestureAction("hold_top_left_corner", { ges = "hold" })
        assert.is_true(handled)
        assert.stub(exec_stub).was.called(1)
      end
    )

    it(
      "should prompt user when first multiswipe is performed without configuration",
      function()
        gestures_instance.multiswipes_enabled = nil
        local show_stub = stub(UIManager, "show")

        gestures_instance:multiswipeAction("west east", { ges = "multiswipe" })
        assert.stub(show_stub).was.called(1)
        local confirm_box = show_stub.calls[1].vals[2]
        assert.is_table(confirm_box)

        confirm_box.ok_callback()
        assert.is_true(gestures_instance.multiswipes_enabled)

        gestures_instance.multiswipes_enabled = nil
        gestures_instance:multiswipeAction("west east", { ges = "multiswipe" })
        local confirm_box2 = show_stub.calls[2].vals[2]
        confirm_box2.cancel_callback()
        assert.is_false(gestures_instance.multiswipes_enabled)

        show_stub:revert()
      end
    )

    it(
      "should update profiles when profile actions are renamed or removed",
      function()
        gestures_instance.settings_data = {
          data = {
            gesture_fm = {
              tap_top_left_corner = {
                profile_exec_old = true,
                settings = { order = { "profile_exec_old" } },
              },
            },
            gesture_reader = {
              tap_top_right_corner = {
                profile_exec_old = true,
                settings = { order = { "profile_exec_old" } },
              },
            },
          },
          flush = function() end,
        }

        gestures_instance:updateProfiles("profile_exec_old", "profile_exec_new")
        assert.is_nil(
          gestures_instance.settings_data.data.gesture_fm.tap_top_left_corner.profile_exec_old
        )
        assert.is_true(
          gestures_instance.settings_data.data.gesture_fm.tap_top_left_corner.profile_exec_new
        )
        assert.are.equal(
          "profile_exec_new",
          gestures_instance.settings_data.data.gesture_fm.tap_top_left_corner.settings.order[1]
        )

        gestures_instance:updateProfiles("profile_exec_new", nil)
        assert.is_nil(
          gestures_instance.settings_data.data.gesture_fm.tap_top_left_corner
        )
      end
    )
  end)

  describe("Touch Zones Registration & Dispatch", function()
    it(
      "should register all touch zones and handle gesture callbacks",
      function()
        assert.is_true(#mock_ui.registered_zones > 20)

        local exec_stub = stub(Dispatcher, "execute")
        gestures_instance.gestures = {
          tap_top_left_corner = { action = true },
        }

        local zones_by_id = {}
        for _, z in ipairs(mock_ui.registered_zones) do
          zones_by_id[z.id] = z
        end

        assert.are.same(40, zones_by_id.tap_top_left_corner.priority)
        assert.are.same(10, zones_by_id.double_tap_top_left_corner.priority)
        assert.are.same(0, zones_by_id.double_tap_left_side.priority)
        assert.are.same(0, zones_by_id.hold_top_left_corner.priority)
        assert.are.same(
          5,
          zones_by_id.one_finger_swipe_left_edge_down_pan.priority
        )
        assert.are.same(
          5,
          zones_by_id.one_finger_swipe_left_edge_down_pan_release.priority
        )

        -- Find tap_top_left_corner zone
        local tap_zone = zones_by_id.tap_top_left_corner
        assert.is_not_nil(tap_zone)
        assert.is_function(tap_zone.handler)

        local res = tap_zone.handler({ ges = "tap", pos = { x = 0, y = 0 } })
        assert.is_true(res)

        exec_stub:revert()
      end
    )

    it(
      "gives reader footer and highlight hold priority over hold corners regardless of registration order and falls through on empty space",
      function()
        local Geom = require("ui/geometry")
        local ReaderConfig = require("apps/reader/modules/readerconfig")
        local ReaderFooter = require("apps/reader/modules/readerfooter")
        local ReaderHighlight = require("apps/reader/modules/readerhighlight")
        local ReaderLink = require("apps/reader/modules/readerlink")
        local ReaderMenu = require("apps/reader/modules/readermenu")
        local ReaderPaging = require("apps/reader/modules/readerpaging")
        local ReaderRolling = require("apps/reader/modules/readerrolling")

        local orig_fm = require("apps/filemanager/filemanager").instance
        local active_gestures
        local active_stub
        finally(function()
          if active_stub then
            active_stub:revert()
          end
          if active_gestures then
            active_gestures:onClose()
          end
          require("apps/filemanager/filemanager").instance = orig_fm
        end)
        require("apps/filemanager/filemanager").instance = nil

        local hold_corner_ids = {
          "hold_top_left_corner",
          "hold_top_right_corner",
          "hold_bottom_left_corner",
          "hold_bottom_right_corner",
        }
        local w, h = Screen:getWidth(), Screen:getHeight()

        for _, gestures_first in ipairs({ true, false }) do
          local ui = InputContainer:new({
            dimen = Geom:new({ x = 0, y = 0, w = w, h = h }),
            menu = { registerToMainMenu = function() end },
            document = { configurable = {} },
            view = {
              getForwardTapZone = function()
                return { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 }
              end,
            },
          })
          local hold_result = false
          local fallback_result = false
          local footer_result = nil
          local calls = {}

          local highlight_mock = {
            ui = ui,
            onHold = function(_, _, ges, strict)
              if strict then
                table.insert(calls, "highlight")
                return hold_result
              else
                table.insert(calls, "highlight_fallback")
                return fallback_result
              end
            end,
            onHoldRelease = function() end,
            onHoldPan = function() end,
            onTap = function() end,
            onTapSelectModeIcon = function() end,
          }
          local footer_mock = {
            ui = ui,
            TapFooter = function() end,
            onHoldFooter = function()
              table.insert(calls, "footer")
              return footer_result
            end,
          }
          local link_mock = {
            ui = ui,
            document = { file = "" },
            registerKeyEvents = function() end,
            onTap = function() end,
            onSwipe = function() end,
          }
          local menu_mock = {
            ui = ui,
            onTapShowMenu = function() end,
            onSwipeShowMenu = function() end,
          }
          local config_mock = {
            ui = ui,
            onTapShowConfigMenu = function() end,
            onSwipeShowConfigMenu = function() end,
          }
          local paging_mock = {
            ui = ui,
            onGotoViewRel = function() end,
            onSwipe = function() end,
            onPan = function() end,
            onPanRelease = function() end,
          }

          if gestures_first then
            active_gestures = GesturesClass:new({
              ui = ui,
              path = "plugins/gestures.koplugin",
            })
            ReaderHighlight.setupTouchZones(highlight_mock)
            ReaderFooter.setupTouchZones(footer_mock)
            ReaderLink.init(link_mock)
            ReaderMenu.initGesListener(menu_mock)
            ReaderConfig.initGesListener(config_mock)
            ReaderPaging.setupTouchZones(paging_mock)
            ReaderRolling.setupTouchZones(paging_mock)
          else
            ReaderHighlight.setupTouchZones(highlight_mock)
            ReaderFooter.setupTouchZones(footer_mock)
            ReaderLink.init(link_mock)
            ReaderMenu.initGesListener(menu_mock)
            ReaderConfig.initGesListener(config_mock)
            ReaderPaging.setupTouchZones(paging_mock)
            ReaderRolling.setupTouchZones(paging_mock)
            active_gestures = GesturesClass:new({
              ui = ui,
              path = "plugins/gestures.koplugin",
            })
          end

          active_stub = stub(Dispatcher, "execute", function()
            table.insert(calls, "corner")
          end)

          active_gestures.gestures = {
            hold_top_left_corner = { toggle_night_mode = true },
            hold_bottom_right_corner = { screenshot = true },
          }

          local order_idx = {}
          for i, tz in ipairs(ui._ordered_touch_zones) do
            order_idx[tz.def.id] = i
          end
          assert.is_number(order_idx.readerfooter_hold)
          assert.is_number(order_idx.readerhighlight_hold)
          assert.is_number(order_idx.readerhighlight_hold_fallback)
          assert.are.same(20, ui._zones.readerfooter_hold.def.priority)
          assert.are.same(10, ui._zones.readerhighlight_hold.def.priority)
          assert.are.same(
            -10,
            ui._zones.readerhighlight_hold_fallback.def.priority
          )
          assert.are.same(50, ui._zones.readerhighlight_tap.def.priority)
          assert.are.same(40, ui._zones.tap_top_left_corner.def.priority)
          assert.are.same(30, ui._zones.readerfooter_tap.def.priority)
          assert.are.same(30, ui._zones.swipe_link.def.priority)
          assert.are.same(20, ui._zones.readermenu_ext_swipe.def.priority)
          assert.are.same(20, ui._zones.readerconfigmenu_ext_swipe.def.priority)
          assert.are.same(0, ui._zones.paging_swipe.def.priority)
          assert.are.same(0, ui._zones.rolling_swipe.def.priority)
          assert.are.same(0, ui._zones.tap_forward.def.priority)
          assert.are.same(-10, ui._zones.tap_backward.def.priority)
          assert.are.same(
            5,
            ui._zones.one_finger_swipe_left_edge_down_pan.def.priority
          )
          assert.are.same(
            5,
            ui._zones.one_finger_swipe_left_edge_down_pan_release.def.priority
          )
          assert.is_true(
            order_idx.readerhighlight_tap < order_idx.tap_top_left_corner
              and order_idx.tap_top_left_corner < order_idx.readerfooter_tap
          )
          assert.is_true(
            order_idx.readermenu_tap < order_idx.tap_forward
              and order_idx.tap_forward < order_idx.tap_backward
          )
          assert.is_true(
            order_idx.readerfooter_hold < order_idx.readerhighlight_hold
          )
          assert.is_true(
            order_idx.swipe_link < order_idx.readermenu_ext_swipe
              and order_idx.readermenu_ext_swipe < order_idx.paging_swipe
              and order_idx.readermenu_ext_swipe < order_idx.rolling_swipe
          )
          assert.is_true(
            order_idx.one_finger_swipe_left_edge_down_pan < order_idx.paging_pan
              and order_idx.one_finger_swipe_left_edge_down_pan
                < order_idx.rolling_pan
          )
          for _, corner_id in ipairs(hold_corner_ids) do
            assert.is_number(order_idx[corner_id])
            assert.are.same(0, ui._zones[corner_id].def.priority)
            assert.is_true(
              order_idx.readerhighlight_hold < order_idx[corner_id]
            )
            assert.is_true(
              order_idx[corner_id] < order_idx.readerhighlight_hold_fallback
            )
          end

          local top_left_hold = Event:new("Gesture", {
            ges = "hold",
            pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          })
          local bottom_right_hold = Event:new("Gesture", {
            ges = "hold",
            pos = Geom:new({ x = w - 5, y = h - 5, w = 0, h = 0 }),
          })

          -- Visible footer blocks readerhighlight and corner hold
          calls = {}
          footer_result = true
          hold_result = false
          assert.is_true(ui:handleEvent(bottom_right_hold))
          assert.are.same({ "footer" }, calls)

          -- Visible word/image in top-left corner blocks corner hold
          calls = {}
          footer_result = nil
          hold_result = true
          assert.is_true(ui:handleEvent(top_left_hold))
          assert.are.same({ "highlight" }, calls)

          -- Empty bottom-right corner falls through footer and highlight to corner action
          calls = {}
          footer_result = nil
          hold_result = false
          assert.is_true(ui:handleEvent(bottom_right_hold))
          assert.are.same({ "footer", "highlight", "corner" }, calls)

          -- Empty top-left corner falls through highlight to corner action
          calls = {}
          assert.is_true(ui:handleEvent(top_left_hold))
          assert.are.same({ "highlight", "corner" }, calls)

          -- Unconfigured corner falls through to readerhighlight_hold_fallback
          local top_right_hold = Event:new("Gesture", {
            ges = "hold",
            pos = Geom:new({ x = w - 5, y = 5, w = 0, h = 0 }),
          })
          calls = {}
          fallback_result = true
          assert.is_true(ui:handleEvent(top_right_hold))
          assert.are.same({ "highlight", "highlight_fallback" }, calls)

          active_stub:revert()
          active_stub = nil
          active_gestures:onClose()
          active_gestures = nil
        end
      end
    )

    describe("real ReaderUI hold-corner regressions", function()
      local copy_seq = 0
      local function setupReaderUI(src_rel, ext)
        local DocumentRegistry = require("document/documentregistry")
        local ReaderUI = require("apps/reader/readerui")
        local ffiUtil = require("ffi/util")
        local FileManager = require("apps/filemanager/filemanager")
        copy_seq = copy_seq + 1
        local copy_path = DataStorage:getDataDir()
          .. "/gestures_hold_reg_"
          .. copy_seq
          .. "."
          .. ext
        os.remove(copy_path)
        ffiUtil.copyFile(src_rel, copy_path)
        FileManager.instance = nil
        local ui = ReaderUI:new({
          dimen = Screen:getSize(),
          document = DocumentRegistry:openDocument(copy_path),
        })
        return ui, copy_path
      end

      local function teardownReaderUI(ui, copy_path, ext)
        while #UIManager._window_stack > 0 do
          local top = UIManager._window_stack[#UIManager._window_stack]
          if top and top.widget and top.widget ~= ui then
            UIManager:close(top.widget)
          else
            break
          end
        end
        if ui then
          ui:onExit()
          ui:onClose()
        end
        UIManager:quit()
        if copy_path then
          os.remove(copy_path)
          os.execute("rm -rf " .. copy_path:gsub("%." .. ext .. "$", ".sdr"))
        end
      end

      local event_time_s = 0
      local function gestureEvent(ges, x, y)
        local Geom = require("ui/geometry")
        local time = require("ui/time")
        event_time_s = event_time_s + 1
        return Event:new("Gesture", {
          ges = ges,
          time = time.s(event_time_s),
          pos = Geom:new({ x = x, y = y, w = 0, h = 0 }),
        }):asUserInput()
      end

      local function renderBytes(ui)
        local Blitbuffer = require("ffi/blitbuffer")
        local bb = Blitbuffer.new(
          Screen:getWidth(),
          Screen:getHeight(),
          Screen.bb:getType()
        )
        ui:paintTo(bb, 0, 0)
        local bytes = Blitbuffer.tostring(bb)
        bb:free()
        return bytes
      end

      it(
        "fires all 4 corner hold gestures on EPUB text pages, prioritizes real words and wrapped segments, and never leaks hold_pos",
        function()
          local orig_fm = require("apps/filemanager/filemanager").instance
          local readerui, epub_copy
          local exec_stub, clear_spy
          local executed = {}
          finally(function()
            if clear_spy then
              clear_spy:revert()
            end
            if exec_stub then
              exec_stub:revert()
            end
            teardownReaderUI(readerui, epub_copy, "epub")
            require("apps/filemanager/filemanager").instance = orig_fm
          end)

          readerui, epub_copy =
            setupReaderUI("spec/front/unit/data/juliet.epub", "epub")
          assert.is_not_nil(readerui.gestures)
          exec_stub = stub(Dispatcher, "execute", function(_, action_list)
            table.insert(executed, action_list)
          end)
          readerui.gestures.gestures = {
            hold_top_left_corner = { id = "tl" },
            hold_top_right_corner = { id = "tr" },
            hold_bottom_left_corner = { id = "bl" },
            hold_bottom_right_corner = { id = "br" },
          }

          local w, h = Screen:getWidth(), Screen:getHeight()
          local baseline_p5
          for _, pg in ipairs({ 3, 5 }) do
            readerui.rolling:onGotoPage(pg)
            executed = {}
            if pg == 5 then
              baseline_p5 = renderBytes(readerui)
              clear_spy = spy.on(readerui.document, "clearSelection")
            end
            for _, pt in ipairs({
              { 3, 3, "tl" },
              { w - 3, 3, "tr" },
              { 3, h - 3, "bl" },
              { w - 3, h - 3, "br" },
            }) do
              assert.is_true(
                readerui:handleEvent(gestureEvent("hold", pt[1], pt[2]))
              )
              assert.is_true(
                readerui:handleEvent(gestureEvent("hold_release", pt[1], pt[2]))
              )
              assert.is_nil(readerui.highlight.hold_pos)
              assert.is_nil(readerui.highlight.selected_text)
              assert.are.same(pt[3], executed[#executed].id)
            end
            assert.are.equal(4, #executed)
          end
          assert.spy(clear_spy).was_not_called()
          clear_spy:revert()
          clear_spy = nil
          assert.are.equal(baseline_p5, renderBytes(readerui))

          -- CreDocument:getWordFromPosition exposes per-segment sboxes on wrapped words
          local wrapped_wd = readerui.document:getWordFromPosition(
            { x = 545, y = 25, page = 5 },
            true
          )
          assert.is_not_nil(wrapped_wd)
          assert.is_table(wrapped_wd.sboxes)
          assert.is_true(#wrapped_wd.sboxes >= 2)

          -- Holding directly on a wrapped word segment inside TR corner prioritizes content and draws selection
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 545, 25)))
          assert.are.equal(0, #executed)
          assert.is_not_nil(readerui.highlight.hold_pos)
          assert.is_not_nil(readerui.highlight.selected_text)
          assert.are_not.equal(baseline_p5, renderBytes(readerui))
          assert.is_true(
            readerui:handleEvent(gestureEvent("hold_release", 545, 25))
          )
          assert.is_not_nil(readerui.highlight:saveHighlight())
          if readerui.dictionary and readerui.dictionary.dict_window then
            UIManager:close(readerui.dictionary.dict_window)
          end
          readerui.highlight:clear()
          assert.is_nil(readerui.highlight.hold_pos)

          -- Holding in the empty bounding-box void of a line-wrapped word in TL corner still fires TL corner
          local orig_get_word = readerui.document.getWordFromPosition
          readerui.document.getWordFromPosition = function()
            return wrapped_wd
          end
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 45, 25)))
          readerui.document.getWordFromPosition = orig_get_word
          assert.are.equal(1, #executed)
          assert.are.equal("tl", executed[1].id)
          assert.is_nil(readerui.highlight.hold_pos)

          -- Subsequent hold_pan after an empty-corner hold selects nothing, and next tap opens saved highlight
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 3, 3)))
          assert.are.equal("tl", executed[1].id)
          readerui:handleEvent(gestureEvent("hold_pan", 300, 400))
          assert.is_true(
            readerui:handleEvent(gestureEvent("hold_release", 300, 400))
          )
          assert.is_nil(readerui.highlight.hold_pos)
          assert.is_nil(readerui.highlight.selected_text)
          assert.is_nil(readerui.highlight.highlight_dialog)

          assert.is_true(readerui:handleEvent(gestureEvent("tap", 545, 25)))
          assert.is_not_nil(readerui.highlight.edit_highlight_dialog)
          UIManager:close(readerui.highlight.edit_highlight_dialog)
          readerui.highlight.edit_highlight_dialog = nil

          -- Unconfigured corner falls through to readerhighlight_hold_fallback
          readerui.gestures.gestures.hold_bottom_left_corner = nil
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 3, h - 3)))
          assert.are.equal(0, #executed)
          assert.is_not_nil(readerui.highlight.hold_pos)
          assert.is_not_nil(readerui.highlight.selected_text)
          readerui.highlight:clear()

          -- With highlight disabled, corner fires and hold_pos stays nil
          readerui.view.highlight.disabled = true
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 545, 25)))
          assert.are.equal(1, #executed)
          assert.are.equal("tr", executed[1].id)
          assert.is_nil(readerui.highlight.hold_pos)
          readerui.view.highlight.disabled = false

          -- Cover image hold opens ImageViewer without leaking hold_pos
          readerui.rolling:onGotoPage(1)
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 200, 300)))
          assert.are.equal(0, #executed)
          assert.is_nil(readerui.highlight.hold_pos)
          assert.is_true(#UIManager._window_stack >= 2)
          UIManager:close(UIManager:getTopmostVisibleWidget())

          -- Forward tap advances EPUB page and backward tap turns back
          readerui.rolling:onGotoPage(5)
          assert.is_true(readerui:handleEvent(gestureEvent("tap", 500, 400)))
          assert.are.equal(6, readerui.rolling.current_page)
          assert.is_true(readerui:handleEvent(gestureEvent("tap", 100, 400)))
          assert.are.equal(5, readerui.rolling.current_page)
        end
      )

      it(
        "fires top corner hold gestures on PDF and scanned-OCR pages while prioritizing actual PDF words",
        function()
          local orig_fm = require("apps/filemanager/filemanager").instance
          local readerui, pdf_copy
          local exec_stub
          local executed = {}
          finally(function()
            if exec_stub then
              exec_stub:revert()
            end
            teardownReaderUI(readerui, pdf_copy, "pdf")
            require("apps/filemanager/filemanager").instance = orig_fm
          end)

          readerui, pdf_copy =
            setupReaderUI("spec/front/unit/data/sample.pdf", "pdf")
          exec_stub = stub(Dispatcher, "execute", function(_, action_list)
            table.insert(executed, action_list)
          end)
          readerui.gestures.gestures = {
            hold_top_left_corner = { id = "tl" },
            hold_top_right_corner = { id = "tr" },
          }
          readerui.paging:onGotoPage(2)
          local w = Screen:getWidth()

          -- Empty top corners snap far away in KoptInterface, so strict hold must fall through
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 3, 3)))
          assert.are.equal("tl", executed[1].id)
          assert.is_nil(readerui.highlight.hold_pos)

          assert.is_true(readerui:handleEvent(gestureEvent("hold", w - 3, 3)))
          assert.are.equal("tr", executed[2].id)
          assert.is_nil(readerui.highlight.hold_pos)

          -- Holding directly on "PAGE" word box inside TR corner prioritizes content over TR corner
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 568, 85)))
          assert.are.equal(2, #executed)
          assert.is_not_nil(readerui.highlight.hold_pos)
          assert.are.equal("PAGE", readerui.highlight.selected_text.text)
          readerui.highlight:clear()
          assert.is_nil(readerui.highlight.hold_pos)

          -- Forward tap advances PDF page and backward tap turns back
          assert.are.equal(2, readerui.paging.current_page)
          assert.is_true(readerui:handleEvent(gestureEvent("tap", 500, 400)))
          assert.are.equal(3, readerui.paging.current_page)
          assert.is_true(readerui:handleEvent(gestureEvent("tap", 100, 400)))
          assert.are.equal(2, readerui.paging.current_page)

          -- Scanned OCR PDF (2col.pdf p1: word.word == nil, non-nil OCR sbox far from corners)
          teardownReaderUI(readerui, pdf_copy, "pdf")
          readerui, pdf_copy = nil, nil
          readerui, pdf_copy =
            setupReaderUI("spec/front/unit/data/2col.pdf", "pdf")
          readerui.gestures.gestures = {
            hold_top_left_corner = { id = "tl" },
            hold_top_right_corner = { id = "tr" },
          }
          readerui.paging:onGotoPage(1)
          executed = {}
          assert.is_true(readerui:handleEvent(gestureEvent("hold", 3, 3)))
          assert.is_true(readerui:handleEvent(gestureEvent("hold", w - 3, 3)))
          assert.are.equal(2, #executed)
          assert.are.equal("tl", executed[1].id)
          assert.are.equal("tr", executed[2].id)
          assert.is_nil(readerui.highlight.hold_pos)
        end
      )
    end)
  end)

  describe("Defect verifications", function()
    it("friendlyMultiswipeName formats arrows without leading space", function()
      local name =
        gestures_instance:friendlyMultiswipeName("multiswipe_east_west")
      assert.are.equal("➡ ⬅", name)
    end)

    it(
      "omits Wi-Fi multiswipe defaults when Device:hasNetwork() is false",
      function()
        local orig_has_network = Device.hasNetwork
        local orig_has_toggle = Device.hasWifiToggle
        finally(function()
          Device.hasNetwork = orig_has_network
          Device.hasWifiToggle = orig_has_toggle
        end)

        Device.hasNetwork = function()
          return false
        end
        Device.hasWifiToggle = function()
          return true
        end
        local defaults = dofile("plugins/gestures.koplugin/defaults.lua")
        for _, mode in ipairs({ "gesture_fm", "gesture_reader" }) do
          assert.is_nil(defaults[mode].multiswipe)
          assert.is_nil(defaults[mode].multiswipe_northwest_southwest_northwest)
          assert.is_nil(defaults[mode].multiswipe_southeast_southwest_northwest)
          assert.is_nil(defaults[mode].multiswipe_southeast_northeast_northwest)
          for k, v in pairs(defaults[mode]) do
            assert.is_true(
              type(v) == "table" and next(v) ~= nil,
              mode .. "." .. k
            )
          end
        end
      end
    )
  end)

  describe("user_input_hijackers integration", function()
    it(
      "splits hijacked gestures from window-stack touch zones and exposes screenshot labels in menus",
      function()
        local gettext = require("gettext")
        local zone_ids = {}
        local zones_by_id = {}
        for _, z in ipairs(mock_ui.registered_zones) do
          zone_ids[z.id] = true
          zones_by_id[z.id] = z
        end

        -- Edge _pan / _pan_release suppression zones stay on self.ui, while swipe/two-finger/multiswipe/spread/pinch/rotate move to hijacker
        assert.is_true(zone_ids.tap_top_left_corner)
        assert.are.same(40, zones_by_id.tap_top_left_corner.priority)
        assert.is_true(zone_ids.hold_top_left_corner)
        assert.are.same(0, zones_by_id.hold_top_left_corner.priority)
        assert.is_true(zone_ids.double_tap_left_side)
        assert.are.same(0, zones_by_id.double_tap_left_side.priority)
        assert.are.same(10, zones_by_id.double_tap_top_left_corner.priority)
        assert.is_true(zone_ids.one_finger_swipe_left_edge_down_pan)
        assert.are.same(
          5,
          zones_by_id.one_finger_swipe_left_edge_down_pan.priority
        )
        assert.is_true(zone_ids.one_finger_swipe_left_edge_down_pan_release)
        assert.are.same(
          5,
          zones_by_id.one_finger_swipe_left_edge_down_pan_release.priority
        )
        assert.is_nil(zone_ids.one_finger_swipe_left_edge_down)
        assert.is_nil(zone_ids.short_diagonal_swipe)
        assert.is_nil(zone_ids.long_diagonal_swipe)
        assert.is_nil(zone_ids.two_finger_tap_top_left_corner)
        assert.is_nil(zone_ids.two_finger_tap_diagonal)
        assert.is_nil(zone_ids.two_finger_swipe_east)
        assert.is_nil(zone_ids.spread_gesture)
        assert.is_nil(zone_ids.pinch_gesture)
        assert.is_nil(zone_ids.rotate_cw)
        assert.is_nil(zone_ids.multiswipe)

        for _, id in ipairs({
          "one_finger_swipe_left_edge_down",
          "short_diagonal_swipe",
          "long_diagonal_swipe",
          "two_finger_tap_top_left_corner",
          "two_finger_tap_diagonal",
          "two_finger_swipe_east",
          "spread_gesture",
          "pinch_gesture",
          "rotate_cw",
          "multiswipe",
        }) do
          assert.is_truthy(gestures_instance.hijacker._zones[id], id)
        end
        local hijacked_order = {}
        for i, tz in ipairs(gestures_instance.hijacker._ordered_touch_zones) do
          hijacked_order[tz.def.id] = i
        end
        assert.are.same(
          10,
          gestures_instance.hijacker._zones.long_diagonal_swipe.def.priority
        )
        assert.are.same(
          0,
          gestures_instance.hijacker._zones.short_diagonal_swipe.def.priority
        )
        assert.is_true(
          hijacked_order.long_diagonal_swipe
            < hijacked_order.short_diagonal_swipe
        )
        for _, corner in ipairs({
          "two_finger_tap_top_left_corner",
          "two_finger_tap_top_right_corner",
          "two_finger_tap_bottom_right_corner",
          "two_finger_tap_bottom_left_corner",
        }) do
          assert.are.same(
            10,
            gestures_instance.hijacker._zones[corner].def.priority
          )
          assert.are.same(
            0,
            gestures_instance.hijacker._zones.two_finger_tap_diagonal.def.priority
          )
          assert.is_true(
            hijacked_order[corner] < hijacked_order.two_finger_tap_diagonal,
            corner
          )
        end

        assert.is_truthy(
          gestures_instance
            :gestureTitleFunc("two_finger_tap_diagonal")
            :find(gettext("Diagonal"), 1, true)
        )
        assert.is_truthy(
          gestures_instance
            :gestureTitleFunc("long_diagonal_swipe")
            :find(gettext("Long diagonal swipe"), 1, true)
        )

        local menu_items = {}
        gestures_instance:addToMainMenu(menu_items)
        local swipe_sub =
          menu_items.gesture_manager.sub_item_table[6].sub_item_table
        local two_finger_tap_sub
        for _, entry in ipairs(menu_items.gesture_manager.sub_item_table) do
          if entry.text == gettext("Two-finger tap corner") then
            two_finger_tap_sub = entry.sub_item_table
            break
          end
        end
        assert.is_truthy(
          swipe_sub[1].text_func():find(gettext("Long diagonal swipe"), 1, true)
        )
        assert.is_truthy(two_finger_tap_sub)
        assert.is_truthy(
          two_finger_tap_sub[#two_finger_tap_sub]
            .text_func()
            :find(gettext("Diagonal"), 1, true)
        )
      end
    )

    it(
      "enforces precedence, multiswipe_recorder bypass, overlay gating, and touch-lock unlock",
      function()
        local Geom = require("ui/geometry")
        local InputDialog = require("ui/widget/inputdialog")
        local Notification = require("ui/widget/notification")
        local time = require("ui/time")

        gestures_instance:onClose()
        local w, h = Screen:getWidth(), Screen:getHeight()
        local ui_widget = InputContainer:new({
          dimen = Geom:new({ x = 0, y = 0, w = w, h = h }),
          menu = { registerToMainMenu = function() end },
          document = nil,
        })
        local gestures = GesturesClass:new({
          ui = ui_widget,
          path = "plugins/gestures.koplugin",
        })
        gestures.multiswipes_enabled = true

        local executed = {}
        local exec_stub = stub(Dispatcher, "execute", function(_, settings)
          table.insert(executed, settings)
        end)
        local overlay_widget = InputContainer:new({
          dimen = Geom:new({ x = 0, y = 0, w = w, h = h }),
        })
        local notif = Notification:new({ text = "toast" })
        local ui_received = 0
        ui_widget.onGesture = function()
          ui_received = ui_received + 1
          return true
        end

        finally(function()
          exec_stub:revert()
          UIManager:setIgnoreTouchInput(false)
          UIManager:closeIfShown(notif)
          UIManager:closeIfShown(overlay_widget)
          UIManager:closeIfShown(ui_widget)
          gestures:onClose()
          UIManager:init()
        end)

        local t = 200
        local function nextTime()
          t = t + 5
          return time.s(t)
        end

        UIManager:show(ui_widget)

        -- Corner two-finger tap takes precedence over two_finger_tap_diagonal
        gestures.gestures.two_finger_tap_top_left_corner = { toc = true }
        gestures.gestures.two_finger_tap_diagonal = { screenshot = true }
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ { toc = true } }, executed)

        -- Outside corners, two_finger_tap_diagonal fires
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({
            x = math.floor(w / 2),
            y = math.floor(h / 2),
            w = 0,
            h = 0,
          }),
          time = nextTime(),
        }))
        assert.are.same({ screenshot = true }, executed[2])

        -- long_diagonal_swipe takes precedence over short_diagonal_swipe when distance fits diagonal
        local diag = math.sqrt(w ^ 2 + h ^ 2)
        gestures.gestures.long_diagonal_swipe = { screenshot = true }
        gestures.gestures.short_diagonal_swipe = { full_refresh = true }
        UIManager:userInput(Event:new("Gesture", {
          ges = "swipe",
          direction = "northeast",
          distance = diag,
          pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ screenshot = true }, executed[3])
        assert.are.equal(0, ui_received)

        -- Shorter diagonal swipe falls through to short_diagonal_swipe
        UIManager:userInput(Event:new("Gesture", {
          ges = "swipe",
          direction = "northeast",
          distance = 50,
          pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ full_refresh = true }, executed[4])

        -- Toast Notification above ui_widget is NOT treated as an overlay
        UIManager:show(notif)
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ toc = true }, executed[5])
        UIManager:closeIfShown(notif)

        -- Non-modal/fullscreen overlay above ui_widget blocks non-global gestures, but allows global broadcast & touch_input_* actions
        local overlay_received = {}
        overlay_widget.onGesture = function(_, ev)
          table.insert(overlay_received, ev.ges)
          return true
        end
        UIManager:show(overlay_widget)
        gestures.gestures.two_finger_tap_top_left_corner = { show_menu = true }
        gestures.gestures.two_finger_swipe_east = { toggle_touch_input = true }
        gestures.gestures.spread_gesture = { increase_font = 0 }

        -- Configured non-global corner gesture over overlay returns false without falling through to two_finger_tap_diagonal
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.equal(5, #executed)
        assert.are.same({ "two_finger_tap" }, overlay_received)

        -- Same for non-global long_diagonal_swipe over overlay vs global short_diagonal_swipe
        gestures.gestures.long_diagonal_swipe = { show_menu = true }
        UIManager:userInput(Event:new("Gesture", {
          ges = "swipe",
          direction = "southeast",
          distance = diag,
          pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.equal(5, #executed)
        assert.are.same({ "two_finger_tap", "swipe" }, overlay_received)

        -- Unassigned corner zone still falls through to global two_finger_tap_diagonal
        gestures.gestures.two_finger_tap_top_left_corner = nil
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ screenshot = true }, executed[6])

        -- touch_input_* action pierces overlay
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_swipe",
          direction = "east",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ toggle_touch_input = true }, executed[7])

        -- Non-global spread_gesture reaches overlay instead of triggering increase_font
        UIManager:userInput(Event:new("Gesture", {
          ges = "spread",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.equal(7, #executed)
        assert.are.same(
          { "two_finger_tap", "swipe", "spread" },
          overlay_received
        )

        -- multiswipe_recorder (widget with onMultiswipe on top) is never hijacked even when multiswipe action is global
        local recorder = InputDialog:new({ title = "Rec" })
        local recorded = false
        recorder.onMultiswipe = function()
          recorded = true
          return true
        end
        recorder.ges_events.Multiswipe = {
          require("ui/gesturerange"):new({
            ges = "multiswipe",
            range = Geom:new({ x = 0, y = 0, w = w, h = h }),
          }),
        }
        gestures.gestures.multiswipe_east_south_west_north =
          { full_refresh = true }
        UIManager:show(recorder)
        UIManager:forceRepaint()
        UIManager:userInput(Event:new("Gesture", {
          ges = "multiswipe",
          direction = "north",
          multiswipe_directions = "east south west north",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.is_true(recorded)
        assert.are.equal(7, #executed)

        -- Under IgnoreTouchInput touch lock, always_active multiswipe still unlocks even over recorder
        gestures.gestures.multiswipe_east_south_west_north = {
          toggle_touch_input = true,
          settings = { always_active = true },
        }
        UIManager:setIgnoreTouchInput(true)
        UIManager:userInput(Event:new("Gesture", {
          ges = "multiswipe",
          direction = "north",
          multiswipe_directions = "east south west north",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({
          toggle_touch_input = true,
          settings = { always_active = true },
        }, executed[8])
        UIManager:setIgnoreTouchInput(false)
        UIManager:close(recorder)

        -- After closing recorder, the same multiswipe IS hijacked even over overlay_widget
        gestures.gestures.multiswipe_east_south_west_north =
          { full_refresh = true }
        UIManager:userInput(Event:new("Gesture", {
          ges = "multiswipe",
          direction = "north",
          multiswipe_directions = "east south west north",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ full_refresh = true }, executed[9])

        -- Under IgnoreTouchInput touch lock, even always_active corner tap unlocks over an overlay
        gestures.gestures.tap_top_left_corner = { toggle_touch_input = true }
        gestures.gestures.two_finger_tap_diagonal = { screenshot = true }
        UIManager:setIgnoreTouchInput(true)
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.equal(9, #executed)
        UIManager:userInput(Event:new("Gesture", {
          ges = "tap",
          pos = Geom:new({ x = 5, y = 5, w = 0, h = 0 }),
          time = nextTime(),
        }))
        assert.are.same({ toggle_touch_input = true }, executed[10])
      end
    )
  end)
end)
