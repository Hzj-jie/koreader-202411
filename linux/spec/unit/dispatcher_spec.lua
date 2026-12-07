local Dispatcher
local UIManager
local Event
local gettext

describe("dispatcher", function()
  local captured_inputs = {}
  local captured_broadcasts = {}

  setup(function()
    require("commonrequire")
    UIManager = require("ui/uimanager")
    Event = require("ui/event")
    Dispatcher = require("dispatcher")
    gettext = require("gettext")

    UIManager.userInput = function(_, event)
      if type(event) == "string" then
        event = Event:new(event)
      end
      table.insert(captured_inputs, event)
    end

    UIManager.broadcastEvent = function(_, event)
      if type(event) == "string" then
        event = Event:new(event)
      end
      table.insert(captured_broadcasts, event)
    end
  end)

  before_each(function()
    captured_inputs = {}
    captured_broadcasts = {}
  end)

  describe("registerAction and removeAction", function()
    after_each(function()
      Dispatcher:removeAction("test_action")
    end)

    it("registers and removes custom action successfully", function()
      package.loaded["apps/reader/readerui"] = {
        instance = {
          paging = true,
        },
      }

      local action_def = {
        category = "none",
        event = "MyCustomEvent",
        reader = true,
      }

      -- Should register custom action
      assert.is_true(Dispatcher:registerAction("test_action", action_def))

      -- Should trigger the event upon execution
      Dispatcher:execute({ test_action = true })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onMyCustomEvent", captured_inputs[1].handler)

      -- Should remove custom action
      assert.is_true(Dispatcher:removeAction("test_action"))

      -- Execution should no longer trigger the event
      captured_inputs = {}
      Dispatcher:execute({ test_action = true })
      assert.are.equal(0, #captured_inputs)
    end)
  end)

  describe("isActionEnabled", function()
    it("handles condition-based activation", function()
      assert.is_true(Dispatcher:isActionEnabled({}))
      assert.is_true(Dispatcher:isActionEnabled({ condition = true }))
      assert.is_false(Dispatcher:isActionEnabled({ condition = false }))
    end)

    it("handles FileManager context when reader context is missing", function()
      package.loaded["apps/reader/readerui"] = {
        instance = nil,
      }

      -- Should be disabled if it's reader only
      assert.is_false(Dispatcher:isActionEnabled({ reader = true }))
      assert.is_false(Dispatcher:isActionEnabled({ paging = true }))
      assert.is_false(Dispatcher:isActionEnabled({ rolling = true }))

      -- Should be enabled if not restricted or explicitly filemanager
      assert.is_true(Dispatcher:isActionEnabled({ filemanager = true }))
      assert.is_true(
        Dispatcher:isActionEnabled({ filemanager = true, reader = true })
      )
    end)

    it("handles Paging Reader context", function()
      package.loaded["apps/reader/readerui"] = {
        instance = {
          paging = true,
        },
      }

      assert.is_true(Dispatcher:isActionEnabled({ reader = true }))
      assert.is_true(Dispatcher:isActionEnabled({ paging = true }))
      assert.is_false(Dispatcher:isActionEnabled({ rolling = true }))
    end)

    it("handles Rolling Reader context", function()
      package.loaded["apps/reader/readerui"] = {
        instance = {
          paging = false,
        },
      }

      assert.is_true(Dispatcher:isActionEnabled({ reader = true }))
      assert.is_false(Dispatcher:isActionEnabled({ paging = true }))
      assert.is_true(Dispatcher:isActionEnabled({ rolling = true }))
    end)
  end)

  describe("execute categories", function()
    setup(function()
      package.loaded["apps/reader/readerui"] = {
        instance = {
          paging = true,
        },
      }
    end)

    after_each(function()
      Dispatcher:removeAction("test_action")
    end)

    it("handles category 'none' without arguments", function()
      Dispatcher:registerAction("test_action", {
        category = "none",
        event = "EventNone",
        reader = true,
      })

      Dispatcher:execute({ test_action = true })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventNone", captured_inputs[1].handler)
      assert.are.equal(0, captured_inputs[1].args.n)
    end)

    it("handles category 'none' with static argument", function()
      Dispatcher:registerAction("test_action", {
        category = "none",
        event = "EventNoneWithArg",
        arg = "static_value",
        reader = true,
      })

      local exec_props = { gesture = "some_gesture" }
      Dispatcher:execute({ test_action = true }, exec_props)
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventNoneWithArg", captured_inputs[1].handler)
      assert.are.equal(2, captured_inputs[1].args.n)
      assert.are.equal("static_value", captured_inputs[1].args[1])
      assert.are.same(exec_props, captured_inputs[1].args[2])
    end)

    it("handles category 'absolutenumber'", function()
      Dispatcher:registerAction("test_action", {
        category = "absolutenumber",
        event = "EventAbsoluteNumber",
        reader = true,
      })

      Dispatcher:execute({ test_action = 42 })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventAbsoluteNumber", captured_inputs[1].handler)
      assert.are.equal(1, captured_inputs[1].args.n)
      assert.are.equal(42, captured_inputs[1].args[1])
    end)

    it("handles category 'string'", function()
      Dispatcher:registerAction("test_action", {
        category = "string",
        event = "EventString",
        reader = true,
      })

      Dispatcher:execute({ test_action = "value_str" })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventString", captured_inputs[1].handler)
      assert.are.equal(1, captured_inputs[1].args.n)
      assert.are.equal("value_str", captured_inputs[1].args[1])
    end)

    it("handles category 'arg' with gesture", function()
      Dispatcher:registerAction("test_action", {
        category = "arg",
        event = "EventArg",
        arg = "default_arg",
        reader = true,
      })

      Dispatcher:execute({ test_action = true }, { gesture = "swipe_down" })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventArg", captured_inputs[1].handler)
      assert.are.equal(1, captured_inputs[1].args.n)
      assert.are.equal("swipe_down", captured_inputs[1].args[1])
    end)

    it("handles category 'arg' without gesture", function()
      Dispatcher:registerAction("test_action", {
        category = "arg",
        event = "EventArg",
        arg = "default_arg",
        reader = true,
      })

      Dispatcher:execute({ test_action = true })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventArg", captured_inputs[1].handler)
      assert.are.equal(1, captured_inputs[1].args.n)
      assert.are.equal("default_arg", captured_inputs[1].args[1])
    end)

    it("handles category 'incrementalnumber' with value", function()
      Dispatcher:registerAction("test_action", {
        category = "incrementalnumber",
        event = "EventIncNum",
        reader = true,
      })

      Dispatcher:execute({ test_action = 3 })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventIncNum", captured_inputs[1].handler)
      assert.are.equal(1, captured_inputs[1].args.n)
      assert.are.equal(3, captured_inputs[1].args[1])
    end)

    it("handles category 'incrementalnumber' with gesture", function()
      Dispatcher:registerAction("test_action", {
        category = "incrementalnumber",
        event = "EventIncNum",
        reader = true,
      })

      Dispatcher:execute({ test_action = 0 }, { gesture = "swipe_left" })
      assert.are.equal(1, #captured_inputs)
      assert.are.equal("onEventIncNum", captured_inputs[1].handler)
      assert.are.equal(1, captured_inputs[1].args.n)
      assert.are.equal("swipe_left", captured_inputs[1].args[1])
    end)

    it("handles batched updates for multiple actions", function()
      Dispatcher:registerAction("test_action1", {
        category = "none",
        event = "Event1",
        reader = true,
      })
      Dispatcher:registerAction("test_action2", {
        category = "none",
        event = "Event2",
        reader = true,
      })

      -- We use ordered settings list or simple settings map
      -- If we pass simple map, order is arbitrary, but both should be triggered
      Dispatcher:execute({ test_action1 = true, test_action2 = true })

      Dispatcher:removeAction("test_action1")
      Dispatcher:removeAction("test_action2")

      assert.are.equal(2, #captured_inputs)
      local event_names =
        { captured_inputs[1].handler, captured_inputs[2].handler }
      table.sort(event_names)
      assert.are.same({ "onEvent1", "onEvent2" }, event_names)

      -- Should also broadcast BatchedUpdate and BatchedUpdateDone
      assert.are.equal(2, #captured_broadcasts)
      assert.are.equal("onBatchedUpdate", captured_broadcasts[1].handler)
      assert.are.equal("onBatchedUpdateDone", captured_broadcasts[2].handler)
    end)

    it("handles configurable and notification in execute", function()
      local Notification = require("ui/widget/notification")
      local old_notify = Notification.notify
      local notified_text
      Notification.notify = function(_, text)
        notified_text = text
      end

      Dispatcher:registerAction("test_conf", {
        category = "string",
        event = "SetMargin",
        reader = true,
        args = { "small", "large" },
        configurable = {
          name = "margin_size",
          values = { 10, 50 },
        },
      })

      local settings = {
        test_conf = "large",
        settings = {
          notify = true,
          name = "My Profile",
          order = { "test_conf" },
        },
      }

      Dispatcher:execute(settings)

      Dispatcher:removeAction("test_conf")
      Notification.notify = old_notify

      assert.is_truthy(notified_text)
      -- Check ConfigChange input event
      local config_change = false
      for _, ev in ipairs(captured_inputs) do
        if ev.handler == "onConfigChange" then
          config_change = true
          assert.are.equal("margin_size", ev.args[1])
          assert.are.equal(50, ev.args[2])
        end
      end
      assert.is_true(config_change)
    end)
  end)

  describe("helper and UI methods", function()
    setup(function()
      Dispatcher:init()
    end)

    it("getNameFromItem formats titles correctly", function()
      assert.are.equal(
        "Unknown item",
        Dispatcher:getNameFromItem("non_existent_key")
      )

      -- none category
      assert.are.equal(
        "Reading progress",
        Dispatcher:getNameFromItem("reading_progress")
      )

      -- string / configurable category with table
      Dispatcher:registerAction("test_table_val", {
        category = "string",
        title = "Table Option",
        unit = "pt",
      })
      assert.are.equal(
        "Table Option: 10 / 20 pt",
        Dispatcher:getNameFromItem(
          "test_table_val",
          { test_table_val = { 10, 20 } }
        )
      )
      Dispatcher:removeAction("test_table_val")

      -- string with args_func
      Dispatcher:registerAction("test_dynamic_args", {
        category = "string",
        title = "Dynamic",
        args_func = function()
          return { "opt1", "opt2" }, { "Option One", "Option Two" }
        end,
      })
      assert.are.equal(
        "Dynamic: Option One",
        Dispatcher:getNameFromItem(
          "test_dynamic_args",
          { test_dynamic_args = "opt1" }
        )
      )
      Dispatcher:removeAction("test_dynamic_args")

      -- absolutenumber
      Dispatcher:registerAction("test_abs_num", {
        category = "absolutenumber",
        title = "Brightness",
        unit = "%",
      })
      assert.are.equal(
        "Brightness: 75 %",
        Dispatcher:getNameFromItem("test_abs_num", { test_abs_num = 75 })
      )
      Dispatcher:removeAction("test_abs_num")

      -- incrementalnumber
      Dispatcher:registerAction("test_inc_num", {
        category = "incrementalnumber",
        title = "Scroll",
      })
      assert.are.equal(
        "Scroll: gesture distance",
        Dispatcher:getNameFromItem("test_inc_num", { test_inc_num = 0 })
      )
      assert.are.equal(
        "Scroll: 10",
        Dispatcher:getNameFromItem("test_inc_num", { test_inc_num = 10 })
      )
      Dispatcher:removeAction("test_inc_num")
    end)

    it("getArgFromValue maps configurable values to args", function()
      Dispatcher:registerAction("test_map", {
        category = "string",
        args = { "small", "medium", "large" },
        configurable = {
          values = { 10, 20, 30 },
        },
      })
      assert.are.equal("medium", Dispatcher:getArgFromValue("test_map", 20))
      Dispatcher:removeAction("test_map")
    end)

    it("registers CreOptions status_line and executes SetStatusLine", function()
      local CreOptions = require("ui/data/creoptions")
      local Configurable = require("configurable")

      local orig_readerui = package.loaded["apps/reader/readerui"]
      package.loaded["apps/reader/readerui"] = {
        instance = {
          paging = false,
        },
      }
      finally(function()
        package.loaded["apps/reader/readerui"] = orig_readerui
        G_reader_settings:delete("copt_status_line")
      end)

      -- Storage claim verification: Configurable:loadDefaults loads copt_status_line
      G_reader_settings:save("copt_status_line", 0)
      local conf = Configurable:new()
      conf:loadDefaults(CreOptions)
      assert.are.equal(0, conf.status_line)

      -- Dispatcher registration verification
      assert.are.equal(
        gettext("Alt Status Bar") .. ": " .. gettext("on"),
        Dispatcher:getNameFromItem("status_line", { status_line = 0 })
      )
      assert.are.equal(
        gettext("Alt Status Bar") .. ": " .. gettext("off"),
        Dispatcher:getNameFromItem("status_line", { status_line = 1 })
      )

      -- Execution sends onSetStatusLine event
      Dispatcher:execute({ status_line = 0 })
      local found_set_status_line = false
      for _, ev in ipairs(captured_inputs) do
        if ev.handler == "onSetStatusLine" then
          found_set_status_line = true
          assert.are.equal(0, ev.args[1])
        end
      end
      assert.is_true(found_set_status_line)
    end)

    it("manages order via _addToOrder and _removeFromOrder", function()
      local loc = {
        prof = {
          reading_progress = true,
          history = true,
        },
      }
      -- add all
      Dispatcher:_addToOrder(loc, "prof", nil)
      assert.is_not_nil(loc.prof.settings.order)
      assert.are.equal(2, #loc.prof.settings.order)

      -- add specific
      Dispatcher:_addToOrder(loc, "prof", "favorites")
      assert.is_true(
        require("util").arrayContains(loc.prof.settings.order, "favorites")
          ~= false
      )

      -- remove specific
      Dispatcher:_removeFromOrder(loc, "prof", "favorites")
      assert.is_false(
        require("util").arrayContains(loc.prof.settings.order, "favorites")
          ~= false
      )

      -- remove all
      Dispatcher:_removeFromOrder(loc, "prof", nil)
      assert.is_nil(loc.prof.settings)
    end)

    it("menuTextFunc returns correct strings", function()
      assert.are.equal("Pass through", Dispatcher:menuTextFunc(nil))
      assert.are.equal("Nothing", Dispatcher:menuTextFunc({}))
      assert.are.equal(
        "Reading progress",
        Dispatcher:menuTextFunc({ reading_progress = true })
      )
      local multi =
        Dispatcher:menuTextFunc({ reading_progress = true, history = true })
      assert.is_truthy(multi:match("actions"))
    end)

    it("getDisplayList returns items matching conditions", function()
      Dispatcher:registerAction("test_cond_true", {
        category = "none",
        title = "Enabled Cond",
        condition = true,
      })
      Dispatcher:registerAction("test_cond_false", {
        category = "none",
        title = "Disabled Cond",
        condition = false,
      })

      local list = Dispatcher:getDisplayList({
        test_cond_true = true,
        test_cond_false = true,
        settings = { order = { "test_cond_true", "test_cond_false" } },
      })

      assert.are.equal(1, #list)
      assert.are.equal("Enabled Cond", list[1].text)
      assert.are.equal("test_cond_true", list[1].key)

      Dispatcher:removeAction("test_cond_true")
      Dispatcher:removeAction("test_cond_false")
    end)

    it("builds menus with addSubMenu and _addItem callbacks", function()
      local gettext = require("gettext")
      local orig_show = UIManager.show
      finally(function()
        UIManager.show = orig_show
      end)

      local caller = { updated = false }
      local menus = {}
      local location = {
        my_prof = {
          reading_progress = true,
          font_size = 20,
        },
      }

      Dispatcher:addSubMenu(caller, menus, location, "my_prof")
      assert.is_true(#menus > 0)

      -- Find Nothing item
      local nothing_item = menus[1]
      assert.are.equal(gettext("Nothing"), nothing_item.text)
      nothing_item.callback({ updateItems = function() end })
      assert.is_true(caller.updated)
      assert.are.equal(0, Dispatcher:_itemsCount(location.my_prof))

      -- With allow_empty = false, "Nothing" is omitted and clearing last action resets location[settings] to nil
      local no_empty_caller = { updated = false }
      local no_empty_menus = {}
      local no_empty_loc = {
        my_ges = {
          reading_progress = true,
          font_size = 20,
          settings = { always_active = true },
        },
      }
      Dispatcher:addSubMenu(
        no_empty_caller,
        no_empty_menus,
        no_empty_loc,
        "my_ges",
        false
      )
      for _, item in ipairs(no_empty_menus) do
        assert.are_not.equal(gettext("Nothing"), item.text)
      end
      -- Hold-clear General (removes reading_progress) while font_size remains
      no_empty_menus[1].hold_callback({ updateItems = function() end })
      assert.is_table(no_empty_loc.my_ges)
      -- Hold-clear remaining font_size via section hold_callback -> resets my_ges to nil
      for _, item in ipairs(no_empty_menus) do
        if item.hold_callback and item.sub_item_table then
          item.hold_callback({ updateItems = function() end })
        end
      end
      assert.is_nil(no_empty_loc.my_ges)

      -- Also verify toggling/holding single item via _addItem resets to nil
      no_empty_loc.single = {
        reading_progress = true,
        settings = { anchor_quickmenu = true },
      }
      local single_menus = {}
      Dispatcher:addSubMenu(
        no_empty_caller,
        single_menus,
        no_empty_loc,
        "single",
        false
      )
      for _, sub in ipairs(single_menus[1].sub_item_table) do
        if sub.text == gettext("Reading progress") then
          sub.callback({ updateItems = function() end })
          break
        end
      end
      assert.is_nil(no_empty_loc.single)

      -- Trigger section submenu callbacks and checked_func
      local sub_callbacks = 0
      local arrange_opened = false
      for _, m in ipairs(menus) do
        if m.sub_item_table then
          if m.checked_func then
            local checked = m.checked_func()
            assert.is_true(checked == nil or type(checked) == "boolean")
          end
          if m.hold_callback then
            m.hold_callback({ updateItems = function() end })
          end
          for _, sub in ipairs(m.sub_item_table) do
            if sub.checked_func then
              local checked = sub.checked_func()
              assert.is_true(checked == nil or type(checked) == "boolean")
            end
            if sub.callback then
              -- mock UIManager:show for spin/sort widgets
              UIManager.show = function(_, widget)
                if widget and widget.callback then
                  widget.value = widget.value or 10
                  widget.callback(widget)
                end
              end
              sub_callbacks = sub_callbacks + 1
              sub.callback({ updateItems = function() end })
              UIManager.show = orig_show
            end
            if sub.hold_callback then
              sub.hold_callback({ updateItems = function() end })
            end
            if sub.sub_item_table then
              for _, subsub in ipairs(sub.sub_item_table) do
                if subsub.checked_func then
                  local checked = subsub.checked_func()
                  assert.is_true(checked == nil or type(checked) == "boolean")
                end
                if subsub.callback then
                  sub_callbacks = sub_callbacks + 1
                  subsub.callback()
                end
              end
            end
          end
        end
        if m.text == gettext("Arrange actions") then
          if m.checked_func then
            local checked = m.checked_func()
            assert.is_true(checked == nil or type(checked) == "boolean")
          end
          UIManager.show = function(_, widget)
            if widget and widget.callback then
              arrange_opened = true
              widget.callback()
            end
          end
          m.callback({ updateItems = function() end })
          if m.hold_callback then
            m.hold_callback({ updateItems = function() end })
          end
          UIManager.show = orig_show
        elseif m.text == gettext("Show as QuickMenu") then
          m.callback()
          assert.is_true(location.my_prof.settings.show_as_quickmenu)
          m.callback()
          assert.is_nil(
            location.my_prof.settings
              and location.my_prof.settings.show_as_quickmenu
          )
        elseif m.text == gettext("Keep QuickMenu open") then
          m.callback()
          assert.is_true(location.my_prof.settings.keep_open_on_apply)
          m.callback()
          assert.is_nil(
            location.my_prof.settings
              and location.my_prof.settings.keep_open_on_apply
          )
        end
      end
      assert.is_true(sub_callbacks >= 5)
      assert.is_true(arrange_opened)
    end)

    it("_showAsMenu opens QuickMenu and executes actions", function()
      local shown_dialog
      local old_show = UIManager.show
      local old_close = UIManager.close
      finally(function()
        UIManager.show = old_show
        UIManager.close = old_close
      end)
      UIManager.show = function(_, w)
        shown_dialog = w
      end
      UIManager.close = function(_, w) end

      local settings = {
        reading_progress = true,
        settings = {
          name = "Test QM",
          show_as_quickmenu = true,
          order = { "reading_progress" },
        },
      }

      Dispatcher:execute(settings, { qm_show = true })
      assert.is_not_nil(shown_dialog)
      assert.are.equal("Test QM", shown_dialog.title)

      -- Test button callback in quickmenu
      assert.is_truthy(#shown_dialog.buttons >= 1)
      local exec_all_btn = shown_dialog.buttons[1][1]
      exec_all_btn.callback()
    end)
  end)

  describe("Defect verifications", function()
    after_each(function()
      Dispatcher:removeAction("test_custom_str")
    end)

    it(
      "getNameFromItem falls back to string format for unknown string setting",
      function()
        Dispatcher:registerAction("test_custom_str", {
          category = "string",
          title = "Custom String Action",
          args = { "opt_a", "opt_b" },
          toggle = { "Option A", "Option B" },
        })

        assert.has_no.errors(function()
          local name = Dispatcher:getNameFromItem(
            "test_custom_str",
            { test_custom_str = "opt_unknown" }
          )
          assert.are.equal("Custom String Action: opt_unknown", name)
        end)
      end
    )

    it(
      "disables Wi-Fi and show_network_info dispatcher actions when Device:hasNetwork() is false",
      function()
        local Device = require("device")
        local orig_dispatcher = package.loaded["dispatcher"]
        local orig_has_network = Device.hasNetwork
        local orig_has_toggle = Device.hasWifiToggle
        finally(function()
          Device.hasNetwork = orig_has_network
          Device.hasWifiToggle = orig_has_toggle
          package.loaded["dispatcher"] = orig_dispatcher
        end)

        Device.hasNetwork = function()
          return false
        end
        Device.hasWifiToggle = function()
          return true
        end
        package.loaded["dispatcher"] = nil
        local actions = {
          wifi_on = true,
          wifi_off = true,
          toggle_wifi = true,
          show_network_info = true,
        }
        local no_net_disp = require("dispatcher")
        assert.are.same({}, no_net_disp:getDisplayList(actions))

        -- Device with network but no Wi-Fi toggle still enables show_network_info while hiding Wi-Fi toggles
        Device.hasNetwork = function()
          return true
        end
        Device.hasWifiToggle = function()
          return false
        end
        package.loaded["dispatcher"] = nil
        local unmanaged_disp = require("dispatcher")
        local unmanaged_list = unmanaged_disp:getDisplayList(actions)
        assert.are.equal(1, #unmanaged_list)
        assert.are.equal("show_network_info", unmanaged_list[1].key)
      end
    )

    it(
      "hides and skips wikipedia_lookup and translate_page when Device:hasNetwork() is false",
      function()
        local Device = require("device")
        local ReaderUI = require("apps/reader/readerui")
        local UIManager = require("ui/uimanager")
        local orig_dispatcher = package.loaded["dispatcher"]
        local orig_has_network = Device.hasNetwork
        local orig_reader_instance = ReaderUI.instance
        local events = {}
        local user_input_stub = stub(UIManager, "userInput", function(_self, ev)
          table.insert(events, ev.handler)
        end)
        finally(function()
          user_input_stub:revert()
          Device.hasNetwork = orig_has_network
          ReaderUI.instance = orig_reader_instance
          package.loaded["dispatcher"] = orig_dispatcher
        end)

        ReaderUI.instance = { rolling = true }
        local actions = {
          wikipedia_lookup = true,
          translate_page = true,
        }

        Device.hasNetwork = function()
          return false
        end
        package.loaded["dispatcher"] = nil
        local no_net_disp = require("dispatcher")
        assert.are.same({}, no_net_disp:getDisplayList(actions))
        no_net_disp:execute(actions)
        assert.are.same({}, events)

        Device.hasNetwork = function()
          return true
        end
        package.loaded["dispatcher"] = nil
        local net_disp = require("dispatcher")
        local net_list = net_disp:getDisplayList(actions)
        assert.are.equal(2, #net_list)
        net_disp:execute(actions)
        table.sort(events)
        assert.are.same(
          { "onShowWikipediaLookup", "onTranslateCurrentPage" },
          events
        )
      end
    )
  end)

  describe("broadcast delivery for global actions", function()
    it(
      "routes broadcast-flagged custom actions across all execute categories via broadcastEvent",
      function()
        finally(function()
          Dispatcher:removeAction("test_bc_none")
          Dispatcher:removeAction("test_bc_none_arg")
          Dispatcher:removeAction("test_bc_abs")
          Dispatcher:removeAction("test_bc_str")
          Dispatcher:removeAction("test_bc_arg")
          Dispatcher:removeAction("test_bc_inc")
          Dispatcher:removeAction("test_ui_none")
        end)

        Dispatcher:registerAction("test_bc_none", {
          category = "none",
          event = "TestBcNone",
          general = true,
          broadcast = true,
        })
        Dispatcher:registerAction("test_bc_none_arg", {
          category = "none",
          event = "TestBcNoneArg",
          arg = "preset",
          general = true,
          broadcast = true,
        })
        Dispatcher:registerAction("test_bc_abs", {
          category = "absolutenumber",
          event = "TestBcAbs",
          min = 0,
          max = 10,
          general = true,
          broadcast = true,
        })
        Dispatcher:registerAction("test_bc_str", {
          category = "string",
          event = "TestBcStr",
          args = { "a", "b" },
          general = true,
          broadcast = true,
        })
        Dispatcher:registerAction("test_bc_arg", {
          category = "arg",
          event = "TestBcArg",
          arg = "fallback_arg",
          general = true,
          broadcast = true,
        })
        Dispatcher:registerAction("test_bc_inc", {
          category = "incrementalnumber",
          event = "TestBcInc",
          min = 1,
          max = 5,
          general = true,
          broadcast = true,
        })
        Dispatcher:registerAction("test_ui_none", {
          category = "none",
          event = "TestUiNone",
          general = true,
        })

        local exec_props = { from = "spec" }
        Dispatcher:execute({ test_bc_none = true })
        Dispatcher:execute({ test_bc_none_arg = true }, exec_props)
        Dispatcher:execute({ test_bc_abs = 7 })
        Dispatcher:execute({ test_bc_str = "b" })
        Dispatcher:execute({ test_bc_arg = true })
        Dispatcher:execute({ test_bc_arg = true }, { gesture = "ges_arg" })
        Dispatcher:execute({ test_bc_inc = 3 })
        Dispatcher:execute({ test_bc_inc = 0 }, { gesture = "ges_inc" })
        assert.are.equal(0, #captured_inputs)
        assert.are.equal(8, #captured_broadcasts)
        assert.are.equal("onTestBcNone", captured_broadcasts[1].handler)
        assert.are.equal("onTestBcNoneArg", captured_broadcasts[2].handler)
        assert.are.equal("preset", captured_broadcasts[2].args[1])
        assert.are.same(exec_props, captured_broadcasts[2].args[2])
        assert.are.equal("onTestBcAbs", captured_broadcasts[3].handler)
        assert.are.equal(7, captured_broadcasts[3].args[1])
        assert.are.equal("onTestBcStr", captured_broadcasts[4].handler)
        assert.are.equal("b", captured_broadcasts[4].args[1])
        assert.are.equal("onTestBcArg", captured_broadcasts[5].handler)
        assert.are.equal("fallback_arg", captured_broadcasts[5].args[1])
        assert.are.equal("onTestBcArg", captured_broadcasts[6].handler)
        assert.are.equal("ges_arg", captured_broadcasts[6].args[1])
        assert.are.equal("onTestBcInc", captured_broadcasts[7].handler)
        assert.are.equal(3, captured_broadcasts[7].args[1])
        assert.are.equal("onTestBcInc", captured_broadcasts[8].handler)
        assert.are.equal("ges_inc", captured_broadcasts[8].args[1])

        captured_broadcasts = {}
        Dispatcher:execute({ test_bc_none = true, test_ui_none = true })
        assert.are.equal(1, #captured_inputs)
        assert.are.equal("onTestUiNone", captured_inputs[1].handler)
        assert.are.equal(3, #captured_broadcasts)
        assert.are.equal("onBatchedUpdate", captured_broadcasts[1].handler)
        assert.are.equal("onTestBcNone", captured_broadcasts[2].handler)
        assert.are.equal("onBatchedUpdateDone", captured_broadcasts[3].handler)
      end
    )

    it(
      "broadcasts unconditional global actions while keeping screensaver and exit on userInput",
      function()
        local broadcast_cases = {
          { key = "screenshot", val = true, handler = "onScreenshot" },
          { key = "toggle_rotation", val = true, handler = "onSwapRotation" },
          { key = "invert_rotation", val = true, handler = "onInvertRotation" },
          {
            key = "iterate_rotation",
            val = true,
            handler = "onIterateRotation",
          },
          {
            key = "iterate_rotation_ccw",
            val = true,
            handler = "onIterateRotation",
            arg = true,
          },
          { key = "night_mode", val = true, handler = "onToggleNightMode" },
          {
            key = "set_night_mode",
            val = true,
            handler = "onToggleNightMode",
            arg = true,
          },
          { key = "full_refresh", val = true, handler = "onFullRefresh" },
        }
        for _, case in ipairs(broadcast_cases) do
          captured_inputs = {}
          captured_broadcasts = {}
          Dispatcher:execute({ [case.key] = case.val })
          assert.are.equal(0, #captured_inputs, case.key)
          assert.are.equal(1, #captured_broadcasts, case.key)
          assert.are.equal(
            case.handler,
            captured_broadcasts[1].handler,
            case.key
          )
          if case.arg ~= nil then
            assert.are.equal(case.arg, captured_broadcasts[1].args[1], case.key)
          end
        end

        local input_cases = {
          { key = "exit_screensaver", handler = "onExitScreensaver" },
          { key = "exit", handler = "onExit" },
        }
        for _, case in ipairs(input_cases) do
          captured_inputs = {}
          captured_broadcasts = {}
          Dispatcher:execute({ [case.key] = true })
          assert.are.equal(1, #captured_inputs, case.key)
          assert.are.equal(case.handler, captured_inputs[1].handler, case.key)
          assert.are.equal(0, #captured_broadcasts, case.key)
        end
      end
    )

    it(
      "broadcasts device-gated global actions while keeping restart and IgnoreTouchInput on userInput",
      function()
        local Device = require("device")
        local orig_dispatcher = package.loaded["dispatcher"]
        local orig_methods = {
          canToggleMassStorage = Device.canToggleMassStorage,
          canSuspend = Device.canSuspend,
          canRestart = Device.canRestart,
          canReboot = Device.canReboot,
          canPowerOff = Device.canPowerOff,
          isTouchDevice = Device.isTouchDevice,
          hasDPad = Device.hasDPad,
          useDPadAsActionKeys = Device.useDPadAsActionKeys,
          hasKeys = Device.hasKeys,
          canKeyRepeat = Device.canKeyRepeat,
          hasGSensor = Device.hasGSensor,
          hasNetwork = Device.hasNetwork,
          hasWifiToggle = Device.hasWifiToggle,
          isAlwaysFullscreen = Device.isAlwaysFullscreen,
          hasFrontlight = Device.hasFrontlight,
          hasNaturalLight = Device.hasNaturalLight,
          hasEinkScreen = Device.hasEinkScreen,
        }
        finally(function()
          for name, fn in pairs(orig_methods) do
            Device[name] = fn
          end
          package.loaded["dispatcher"] = orig_dispatcher
        end)

        for name in pairs(orig_methods) do
          Device[name] = function()
            return name ~= "isAlwaysFullscreen"
          end
        end
        package.loaded["dispatcher"] = nil
        local full_disp = require("dispatcher")

        local broadcast_cases = {
          { key = "start_usbms", val = true, handler = "onRequestUSBMS" },
          { key = "suspend", val = true, handler = "onRequestSuspend" },
          { key = "reboot", val = true, handler = "onRequestReboot" },
          { key = "poweroff", val = true, handler = "onRequestPowerOff" },
          {
            key = "toggle_hold_corners",
            val = true,
            handler = "onIgnoreHoldCorners",
          },
          {
            key = "swap_left_page_turn_buttons",
            val = true,
            handler = "onSwapPageTurnButtons",
            arg = "left",
          },
          {
            key = "swap_right_page_turn_buttons",
            val = true,
            handler = "onSwapPageTurnButtons",
            arg = "right",
          },
          {
            key = "swap_page_turn_buttons",
            val = true,
            handler = "onSwapPageTurnButtons",
          },
          {
            key = "toggle_key_repeat",
            val = true,
            handler = "onToggleKeyRepeat",
          },
          { key = "toggle_gsensor", val = true, handler = "onToggleGSensor" },
          { key = "temp_gsensor_on", val = true, handler = "onTempGSensorOn" },
          { key = "lock_gsensor", val = true, handler = "onLockGSensor" },
          { key = "wifi_on", val = true, handler = "onInfoWifiOn" },
          { key = "wifi_off", val = true, handler = "onInfoWifiOff" },
          { key = "toggle_wifi", val = true, handler = "onToggleWifi" },
          {
            key = "toggle_fullscreen",
            val = true,
            handler = "onToggleFullscreen",
          },
          {
            key = "show_network_info",
            val = true,
            handler = "onShowNetworkInfo",
          },
          {
            key = "show_frontlight_dialog",
            val = true,
            handler = "onShowFlDialog",
          },
          {
            key = "toggle_frontlight",
            val = true,
            handler = "onToggleFrontlight",
          },
          {
            key = "set_frontlight",
            val = 5,
            handler = "onSetFlIntensity",
            arg = 5,
          },
          {
            key = "increase_frontlight",
            val = 2,
            handler = "onIncreaseFlIntensity",
            arg = 2,
          },
          {
            key = "decrease_frontlight",
            val = 2,
            handler = "onDecreaseFlIntensity",
            arg = 2,
          },
          {
            key = "set_frontlight_warmth",
            val = 20,
            handler = "onSetFlWarmth",
            arg = 20,
          },
          {
            key = "increase_frontlight_warmth",
            val = 3,
            handler = "onIncreaseFlWarmth",
            arg = 3,
          },
          {
            key = "decrease_frontlight_warmth",
            val = 3,
            handler = "onDecreaseFlWarmth",
            arg = 3,
          },
          {
            key = "set_refresh_rate",
            val = 10,
            handler = "onSetRefreshRate",
            arg = 10,
          },
        }
        for _, case in ipairs(broadcast_cases) do
          captured_inputs = {}
          captured_broadcasts = {}
          full_disp:execute({ [case.key] = case.val })
          assert.are.equal(0, #captured_inputs, case.key)
          assert.are.equal(1, #captured_broadcasts, case.key)
          assert.are.equal(
            case.handler,
            captured_broadcasts[1].handler,
            case.key
          )
          if case.arg ~= nil then
            assert.are.equal(case.arg, captured_broadcasts[1].args[1], case.key)
          end
        end

        local input_cases = {
          { key = "restart", handler = "onRestart" },
          {
            key = "touch_input_on",
            handler = "onIgnoreTouchInput",
            arg = false,
          },
          {
            key = "touch_input_off",
            handler = "onIgnoreTouchInput",
            arg = true,
          },
          { key = "toggle_touch_input", handler = "onIgnoreTouchInput" },
        }
        for _, case in ipairs(input_cases) do
          captured_inputs = {}
          captured_broadcasts = {}
          full_disp:execute({ [case.key] = true })
          assert.are.equal(1, #captured_inputs, case.key)
          assert.are.equal(case.handler, captured_inputs[1].handler, case.key)
          if case.arg ~= nil then
            assert.are.equal(case.arg, captured_inputs[1].args[1], case.key)
          end
          assert.are.equal(0, #captured_broadcasts, case.key)
        end
      end
    )
  end)

  describe("hasOnlyGlobalActions", function()
    it(
      "identifies broadcast and touch_input actions and rejects empty, mixed, or non-global actions",
      function()
        local Device = require("device")
        local ReaderUI = require("apps/reader/readerui")
        local orig_is_touch = Device.isTouchDevice
        local orig_reader = ReaderUI.instance
        local orig_dispatcher = package.loaded["dispatcher"]
        finally(function()
          Device.isTouchDevice = orig_is_touch
          ReaderUI.instance = orig_reader
          package.loaded["dispatcher"] = orig_dispatcher
        end)

        Device.isTouchDevice = function()
          return true
        end
        package.loaded["dispatcher"] = nil
        local disp = require("dispatcher")

        assert.is_false(disp:hasOnlyGlobalActions(nil))
        assert.is_false(disp:hasOnlyGlobalActions({}))
        assert.is_false(
          disp:hasOnlyGlobalActions({ settings = { always_active = true } })
        )
        assert.is_true(disp:hasOnlyGlobalActions({ screenshot = true }))
        assert.is_true(disp:hasOnlyGlobalActions({
          screenshot = true,
          full_refresh = true,
          settings = { order = { "screenshot", "full_refresh" } },
        }))
        assert.is_true(disp:hasOnlyGlobalActions({ touch_input_on = true }))
        assert.is_true(disp:hasOnlyGlobalActions({ touch_input_off = true }))
        assert.is_true(disp:hasOnlyGlobalActions({ toggle_touch_input = true }))
        assert.is_false(disp:hasOnlyGlobalActions({ show_menu = true }))
        assert.is_false(disp:hasOnlyGlobalActions({ restart = true }))
        assert.is_false(
          disp:hasOnlyGlobalActions({ screenshot = true, show_menu = true })
        )

        ReaderUI.instance = nil
        assert.is_true(
          disp:hasOnlyGlobalActions({ screenshot = true, toc = true })
        )
        ReaderUI.instance = { paging = true }
        assert.is_false(
          disp:hasOnlyGlobalActions({ screenshot = true, toc = true })
        )
      end
    )
  end)
end)
