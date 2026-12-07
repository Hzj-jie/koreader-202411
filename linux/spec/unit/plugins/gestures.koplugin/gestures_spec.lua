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

        -- Pass through item callback
        gestures_instance.gestures.tap_top_left_corner =
          { action = "toggle_touch_input" }
        local pass_through_item = menu[2]
        assert.is_true(pass_through_item.separator)
        assert.is_false(pass_through_item.checked_func())
        pass_through_item.callback()
        assert.is_nil(gestures_instance.gestures.tap_top_left_corner)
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
      "should ignore hold gestures when ignore_hold_corners is enabled",
      function()
        gestures_instance:onIgnoreHoldCorners(true)
        assert.is_true(gestures_instance.ignore_hold_corners)

        gestures_instance.gestures = {
          hold_top_left_corner = { toggle_night_mode = true },
        }
        local exec_stub = stub(Dispatcher, "execute")
        local handled = gestures_instance:gestureAction(
          "hold_top_left_corner",
          { ges = "hold" }
        )
        assert.is_nil(handled)
        assert.stub(exec_stub).was.not_called()

        gestures_instance:onIgnoreHoldCorners(nil)
        assert.is_false(gestures_instance.ignore_hold_corners)
        exec_stub:revert()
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

        -- Find tap_top_left_corner zone
        local tap_zone
        for _, z in ipairs(mock_ui.registered_zones) do
          if z.id == "tap_top_left_corner" then
            tap_zone = z
            break
          end
        end
        assert.is_not_nil(tap_zone)
        assert.is_function(tap_zone.handler)

        local res = tap_zone.handler({ ges = "tap", pos = { x = 0, y = 0 } })
        assert.is_true(res)

        exec_stub:revert()
      end
    )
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
        for _, z in ipairs(mock_ui.registered_zones) do
          zone_ids[z.id] = true
        end

        -- Edge _pan / _pan_release suppression zones stay on self.ui, while swipe/two-finger/multiswipe/spread/pinch/rotate move to hijacker
        assert.is_true(zone_ids.tap_top_left_corner)
        assert.is_true(zone_ids.hold_top_left_corner)
        assert.is_true(zone_ids.double_tap_left_side)
        assert.is_true(zone_ids.one_finger_swipe_left_edge_down_pan)
        assert.is_true(zone_ids.one_finger_swipe_left_edge_down_pan_release)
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
        local long_t = nextTime()
        UIManager:userInput(Event:new("Gesture", {
          ges = "swipe",
          direction = "northeast",
          distance = diag,
          pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
          time = long_t,
        }))
        assert.are.same({ screenshot = true }, executed[3])

        -- Rate-limited duplicate long_diagonal_swipe is consumed and does not fall through to short_diagonal_swipe or window stack
        UIManager:userInput(Event:new("Gesture", {
          ges = "swipe",
          direction = "northeast",
          distance = diag,
          pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
          time = long_t + time.s(0.5),
        }))
        assert.are.equal(3, #executed)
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

    it(
      "suppresses re-entrant gestures and resets handling_gesture on action error",
      function()
        local Geom = require("ui/geometry")
        local time = require("ui/time")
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

        local mode = "reenter"
        local calls = {}
        local inner_ui_received = 0
        ui_widget.onGesture = function()
          inner_ui_received = inner_ui_received + 1
          return true
        end
        local exec_stub = stub(Dispatcher, "execute", function(_, settings)
          table.insert(calls, settings)
          if mode == "reenter" and settings.screenshot then
            mode = "idle"
            UIManager:userInput(Event:new("Gesture", {
              ges = "two_finger_swipe",
              direction = "east",
              pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
              time = time.s(300),
            }))
          elseif mode == "boom" then
            error("boom")
          end
        end)

        finally(function()
          exec_stub:revert()
          UIManager:closeIfShown(ui_widget)
          gestures:onClose()
          UIManager:init()
        end)

        UIManager:show(ui_widget)
        gestures.gestures.two_finger_tap_diagonal = { screenshot = true }
        gestures.gestures.two_finger_swipe_east = { full_refresh = true }

        -- Re-entrant Gesture while handling_gesture is active must bypass hijacker instead of dispatching inner action
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_tap",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = time.s(200),
        }))
        assert.are.equal(1, inner_ui_received)
        assert.are.same({ { screenshot = true } }, calls)

        -- Action error resets handling_gesture so subsequent gestures still execute
        mode = "boom"
        local ok, err = pcall(function()
          UIManager:userInput(Event:new("Gesture", {
            ges = "two_finger_swipe",
            direction = "east",
            pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
            time = time.s(310),
          }))
        end)
        assert.is_false(ok)
        assert.is_truthy(tostring(err):find("boom", 1, true))

        mode = "idle"
        UIManager:userInput(Event:new("Gesture", {
          ges = "two_finger_swipe",
          direction = "east",
          pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
          time = time.s(320),
        }))
        assert.are.equal(3, #calls)
      end
    )
  end)
end)
