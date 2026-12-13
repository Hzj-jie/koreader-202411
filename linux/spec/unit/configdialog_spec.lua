describe("ConfigDialog", function()
  local ConfigDialog
  local OptionsUtil
  local UIManager
  local Geom

  local mock_options
  local mock_configurable

  setup(function()
    require("commonrequire")

    OptionsUtil = require("ui/data/optionsutil")
    UIManager = require("ui/uimanager")
    Geom = require("ui/geometry")

    package.loaded["ui/widget/configdialog"] = nil
    ConfigDialog = require("ui/widget/configdialog")
  end)

  before_each(function()
    mock_options = {
      prefix = "test_prefix",
      {
        icon = "appbar.settings",
        options = {
          {
            name = "opt_text",
            name_text = "Text Option",
            item_text = { "Small", "Medium", "Large" },
            values = { "s", "m", "l" },
            default_pos = 1,
            event = "SetTextOpt",
            args = { "arg_s", "arg_m", "arg_l" },
          },
          {
            name = "opt_icon",
            name_text = "Icon Option",
            item_icons = { "icon1", "icon2" },
            values = { 1, 2 },
            labels = { "Icon 1", "Icon 2" },
            event = "SetIconOpt",
          },
          {
            name = "opt_toggle",
            name_text = "Toggle Option",
            toggle = { "Off", "On" },
            values = { "off", "on" },
            default_pos = 1,
            more_options = true,
            more_options_param = {
              value_min = 1,
              value_max = 10,
            },
          },
          {
            name = "opt_progress",
            name_text = "Progress Option",
            buttonprogress = true,
            values = { 1, 2, 3, 4, 5 },
            default_pos = 3,
            fine_tune = true,
            more_options = true,
          },
        },
      },
      {
        icon = "appbar.view",
        options = {
          {
            name = "opt_second_tab",
            name_text = "Second Tab Opt",
            toggle = { "No", "Yes" },
            values = { "no", "yes" },
          },
          {
            name = "h_page_margins",
            name_text = "Margins",
            buttonprogress = true,
            values = { { 10, 10 }, { 20, 20 } },
          },
        },
      },
    }
    OptionsUtil.initOptions(mock_options)

    mock_configurable = {
      opt_text = "s",
      opt_icon = 1,
      opt_toggle = "off",
      opt_progress = 3,
      opt_second_tab = "no",
      h_page_margins = { 10, 10 },
    }
  end)

  after_each(function()
    while #UIManager._window_stack > 0 do
      UIManager:close(
        UIManager._window_stack[#UIManager._window_stack].widget
      )
    end
    UIManager._task_queue = {}
  end)

  it("should instantiate and initialize ConfigDialog correctly", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })
    assert.is_not_nil(dialog)
    assert.are.equal(1, dialog.panel_index)
    assert.is_not_nil(dialog.dialog_frame)
    assert.is_not_nil(dialog.config_menubar)
    assert.is_not_nil(dialog.config_panel)
  end)

  it("should navigate between configuration panels", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    assert.are.equal(1, dialog.panel_index)

    dialog:onNextPage()
    assert.are.equal(2, dialog.panel_index)

    dialog:onNextPage()
    assert.are.equal(1, dialog.panel_index) -- wrap around

    dialog:onPrevPage()
    assert.are.equal(2, dialog.panel_index) -- wrap around back

    dialog:onPrevPage()
    assert.are.equal(1, dialog.panel_index)

    dialog:showConfigPanel(2)
    assert.are.equal(2, dialog.panel_index)

    dialog:closeDialog()
  end)

  it("should manage active instance count on show and close", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    assert.has_no.errors(function()
      UIManager:close(dialog)
    end)
  end)

  it(
    "should close dialog and invoke callback on closeDialog and onExit",
    function()
      local callback_called = false
      local dialog = ConfigDialog:new({
        config_options = mock_options,
        configurable = mock_configurable,
        close_callback = function()
          callback_called = true
        end,
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      assert.is_true(dialog:onExit())
      assert.is_true(callback_called)
    end
  )

  it("should handle tap to close menu outside of dialog frame", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    -- Inside frame
    local inside_event = {
      pos = Geom:new({
        x = dialog.dialog_frame.dimen.x + 1,
        y = dialog.dialog_frame.dimen.y + 1,
        w = 1,
        h = 1,
      }),
    }
    assert.is_nil(dialog:onTapCloseMenu(nil, inside_event))

    -- Outside frame
    local outside_event = {
      pos = Geom:new({
        x = -100,
        y = -100,
        w = 1,
        h = 1,
      }),
    }
    assert.is_true(dialog:onTapCloseMenu(nil, outside_event))
  end)

  it("should handle swipe south to close menu", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local swipe_south = {
      direction = "south",
      pos = Geom:new({
        x = dialog.dialog_frame.dimen.x + 1,
        y = dialog.dialog_frame.dimen.y + 1,
        w = 1,
        h = 1,
      }),
    }
    assert.is_true(dialog:onSwipeCloseMenu(nil, swipe_south))

    local dialog2 = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })
    UIManager:show(dialog2)
    UIManager:forceRepaint()

    local swipe_north = {
      direction = "north",
      pos = Geom:new({
        x = dialog2.dialog_frame.dimen.x + 1,
        y = dialog2.dialog_frame.dimen.y + 1,
        w = 1,
        h = 1,
      }),
    }
    assert.is_nil(dialog2:onSwipeCloseMenu(nil, swipe_north))

    dialog2:closeDialog()
  end)

  it("should handle choice and event broadcasting", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local spy_choice = spy.on(UIManager, "broadcastEvent")
    finally(function()
      spy_choice:revert()
    end)

    spy_choice:clear()
    dialog:onConfigChoice("test_opt", "test_val")
    assert.spy(spy_choice).was_called(1)
    assert.are.equal("onConfigChange", spy_choice.calls[1].vals[2].handler)

    spy_choice:clear()
    dialog:onConfigEvent("TestEvent", "test_arg")
    assert.spy(spy_choice).was_called(1)
    assert.are.equal("onTestEvent", spy_choice.calls[1].vals[2].handler)

    dialog:closeDialog()
  end)

  it("should handle onConfigChoose with tickAfterNext", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local events = {}
    local orig_broadcast = UIManager.broadcastEvent
    UIManager.broadcastEvent = function(_self, ev)
      table.insert(events, ev)
    end
    finally(function()
      UIManager.broadcastEvent = orig_broadcast
    end)

    dialog:onConfigChoose(
      { "s", "m", "l" },
      "opt_text",
      "SetTextOpt",
      { "arg_s", "arg_m", "arg_l" },
      2,
      true
    )

    assert.are.equal(0, #events)

    -- Flush task queue (tickAfterNext)
    UIManager:_checkTasks()
    UIManager:_checkTasks()
    assert.are.equal(2, #events)
    assert.are.equal("onConfigChange", events[1].handler)
    assert.are.equal("opt_text", events[1].args[1])
    assert.are.equal("m", events[1].args[2])
    assert.are.equal("onSetTextOpt", events[2].handler)
    assert.are.equal("arg_m", events[2].args[1])
    assert.is_function(events[2].args[2])
    assert.is_true(dialog.skip_paint)
    events[2].args[2]()
    assert.is_nil(dialog.skip_paint)

    dialog:onConfigChoose(
      { "s", "m", "l" },
      "opt_text",
      "SetTextOpt",
      { "arg_s", "arg_m", "arg_l" },
      3,
      false
    )
    UIManager:_checkTasks()
    UIManager:_checkTasks()
    assert.are.equal(4, #events)
    assert.are.equal("l", events[3].args[2])
    assert.are.equal("arg_l", events[4].args[1])
    assert.is_nil(events[4].args[2])

    dialog:closeDialog()
  end)

  it(
    "should handle onConfigFineTuneChoose for increment and decrement",
    function()
      local dialog = ConfigDialog:new({
        config_options = mock_options,
        configurable = mock_configurable,
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      local last_choice_name, last_choice_val
      dialog.onConfigChoice = function(self, name, val)
        last_choice_name = name
        last_choice_val = val
      end

      -- Numeric decrement
      dialog:onConfigFineTuneChoose(
        { 1, 2, 3, 4, 5 },
        "opt_progress",
        nil,
        nil,
        "-",
        false,
        { value_step = 1 }
      )
      UIManager:_checkTasks()
      UIManager:_checkTasks()
      assert.are.equal("opt_progress", last_choice_name)
      assert.are.equal(2, last_choice_val)

      -- Numeric increment
      dialog:onConfigFineTuneChoose(
        { 1, 2, 3, 4, 5 },
        "opt_progress",
        nil,
        nil,
        "+",
        false,
        { value_step = 1 }
      )
      UIManager:_checkTasks()
      UIManager:_checkTasks()
      assert.are.equal("opt_progress", last_choice_name)
      assert.are.equal(4, last_choice_val)

      -- Table value decrement
      dialog:onConfigFineTuneChoose(
        { { 10, 10 }, { 20, 20 } },
        "h_page_margins",
        nil,
        nil,
        "-",
        false,
        { value_step = 2 }
      )
      UIManager:_checkTasks()
      UIManager:_checkTasks()
      assert.are.equal("h_page_margins", last_choice_name)
      assert.is_same({ 8, 8 }, last_choice_val)

      -- Table value increment
      dialog:onConfigFineTuneChoose(
        { { 10, 10 }, { 20, 20 } },
        "h_page_margins",
        nil,
        nil,
        "+",
        false,
        { value_step = 2 }
      )
      UIManager:_checkTasks()
      UIManager:_checkTasks()
      assert.are.equal("h_page_margins", last_choice_name)
      assert.is_same({ 12, 12 }, last_choice_val)

      dialog:closeDialog()
    end
  )

  it(
    "should handle onMakeDefault for normal, font_fine_tune, and h_page_margins options",
    function()
      local dialog = ConfigDialog:new({
        config_options = mock_options,
        configurable = mock_configurable,
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      local confirm_box_shown = nil
      dialog.showWidget = function(self, widget)
        confirm_box_shown = widget
      end
      local update_spy = spy.on(dialog, "update")

      -- font_fine_tune ignore
      dialog:onMakeDefault("font_fine_tune", 1)
      assert.is_nil(confirm_box_shown)

      -- h_page_margins
      dialog:onMakeDefault("h_page_margins", 1)
      assert.is_not_nil(confirm_box_shown)

      -- Test ok_callback in ConfirmBox
      confirm_box_shown.ok_callback()
      assert.spy(update_spy).was_called(1)

      -- Normal primitive value
      confirm_box_shown = nil
      dialog:onMakeDefault("opt_text", 1)
      assert.is_not_nil(confirm_box_shown)
      confirm_box_shown.ok_callback()
      assert.spy(update_spy).was_called(2)

      dialog:closeDialog()
    end
  )

  it("should handle onMakeFineTuneDefault", function()
    local dialog = ConfigDialog:new({
      config_options = mock_options,
      configurable = mock_configurable,
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local confirm_box_shown = nil
    dialog.showWidget = function(self, widget)
      confirm_box_shown = widget
    end

    -- Numeric option
    dialog:onMakeFineTuneDefault(
      "opt_progress",
      "Progress Opt",
      { 1, 5 },
      { 1, 5 },
      "+"
    )
    assert.is_not_nil(confirm_box_shown)
    confirm_box_shown.ok_callback()

    -- Table option (h_page_margins)
    confirm_box_shown = nil
    dialog:onMakeFineTuneDefault(
      "h_page_margins",
      "Margins",
      { { 10, 10 } },
      { { 10, 10 } },
      "-"
    )
    assert.is_not_nil(confirm_box_shown)
    confirm_box_shown.ok_callback()

    dialog:closeDialog()
  end)

  it(
    "should handle onConfigMoreChoose with SpinWidget and DoubleSpinWidget",
    function()
      local dialog = ConfigDialog:new({
        config_options = mock_options,
        configurable = mock_configurable,
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      local widget_shown = nil
      dialog.showWidget = function(self, widget)
        widget_shown = widget
      end

      -- Single value SpinWidget
      dialog:onConfigMoreChoose(
        { 1, 5, 10 },
        5,
        "opt_progress",
        "SetProgress",
        nil,
        "Progress Option",
        {
          value_min = 1,
          value_max = 10,
        },
        false
      )
      UIManager:_checkTasks()
      UIManager:_checkTasks()
      assert.is_not_nil(widget_shown)

      -- Test spin widget callback & extra_callback
      if widget_shown.callback then
        widget_shown.callback(widget_shown)
      end
      if widget_shown.extra_callback then
        widget_shown.extra_callback(widget_shown)
      end

      -- Double value DoubleSpinWidget
      widget_shown = nil
      dialog:onConfigMoreChoose(
        { { 5, 5 }, { 20, 20 } },
        { 10, 10 },
        "h_page_margins",
        "SetMargins",
        nil,
        "Margins",
        {
          left_min = 0,
          left_max = 50,
          right_min = 0,
          right_max = 50,
        },
        false
      )
      UIManager:_checkTasks()
      UIManager:_checkTasks()
      assert.is_not_nil(widget_shown)

      if widget_shown.callback then
        widget_shown.callback(12, 12)
      end
      if widget_shown.extra_callback then
        widget_shown.extra_callback(12, 12)
      end

      dialog:closeDialog()
    end
  )

  it(
    "should support custom option callbacks, show_func, enabled_func, and text functions",
    function()
      local hold_called = false
      local custom_options = {
        prefix = "custom",
        {
          icon = "appbar.custom",
          options = {
            {
              name = "dyn_name",
              name_text_func = function()
                return "Dynamic Text"
              end,
              name_text_hold_callback = function()
                hold_called = true
              end,
              item_icons_func = function()
                return { "icon_a", "icon_b" }
              end,
              values = { "a", "b" },
              show_func = function()
                return true
              end,
              enabled_func = function()
                return true
              end,
            },
            {
              name = "hidden_opt",
              name_text = "Hidden",
              toggle = { "Off", "On" },
              values = { "off", "on" },
              show_func = function()
                return false
              end,
            },
            {
              name = "disabled_opt",
              name_text = "Disabled",
              toggle = { "Off", "On" },
              values = { "off", "on" },
              enabled_func = function()
                return false
              end,
            },
          },
        },
      }

      OptionsUtil.initOptions(custom_options)

      local dialog = ConfigDialog:new({
        config_options = custom_options,
        configurable = {
          dyn_name = "a",
          hidden_opt = "off",
          disabled_opt = "off",
        },
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      assert.is_not_nil(dialog)
      local opt = dialog.config_options.dyn_name
      assert.is_not_nil(opt)
      if opt.name_text_hold_callback then
        opt.name_text_hold_callback()
      end
      assert.is_true(hold_called)

      assert.is_not_nil(dialog.config_options.hidden_opt)
      assert.is_not_nil(dialog.config_options.disabled_opt)

      dialog:closeDialog()
    end
  )

  it(
    "should handle direct tap and hold events on config panel option items",
    function()
      local dialog = ConfigDialog:new({
        config_options = mock_options,
        configurable = mock_configurable,
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      -- Helper to recursively trigger onTapSelect and onHoldSelect on option items
      local function triggerItemEvents(widget)
        if type(widget) ~= "table" then
          return
        end
        local ges = {
          pos = widget.dimen and {
            x = widget.dimen.x + 5,
            y = widget.dimen.y + 5,
          } or { x = 5, y = 5 },
        }
        if widget.onTapSelect then
          widget:onTapSelect(nil, ges)
        end
        if widget.onHoldSelect then
          widget:onHoldSelect(nil, ges)
          while #UIManager._window_stack > 0 do
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            if top == dialog then
              break
            end
            UIManager:close(top)
          end
        end
        for _, child in ipairs(widget) do
          triggerItemEvents(child)
        end
      end

      triggerItemEvents(dialog.config_panel)

      -- Switch to tab 2 and trigger
      dialog:showConfigPanel(2)
      UIManager:forceRepaint()
      triggerItemEvents(dialog.config_panel)

      -- Test onFocus / onUnfocus and disabled tap on OptionTextItem
      local function findItemWithUnderline(widget)
        if type(widget) ~= "table" then
          return
        end
        if
          widget.underline_container
          and widget.onFocus
          and widget.onUnfocus
        then
          return widget
        end
        for _, child in ipairs(widget) do
          local res = findItemWithUnderline(child)
          if res then
            return res
          end
        end
      end

      dialog:showConfigPanel(1)
      local item = findItemWithUnderline(dialog.config_panel)
      if item then
        item:onFocus()
        assert.are.equal(
          require("ffi/blitbuffer").COLOR_BLACK,
          item.underline_container.color
        )
        item:onUnfocus()
        assert.are.equal(
          require("ffi/blitbuffer").COLOR_WHITE,
          item.underline_container.color
        )

        item.enabled = false
        assert.is_true(item:onTapSelect())
      end

      dialog:closeDialog()
    end
  )

  it(
    "should preserve name_text_func in onMakeDefault confirmation dialog",
    function()
      local gettext = require("gettext")
      local T = require("ffi/util").template
      local ToggleSwitch = require("ui/widget/toggleswitch")
      local rows_label = gettext("Rows")
      local custom_options = {
        prefix = "kopt",
        {
          icon = "appbar.crop",
          options = {
            {
              name = "zoom_range_number",
              name_text_func = function(configurable)
                return configurable.zoom_mode_genus == 1 and rows_label
                  or "Columns"
              end,
              toggle = { "1", "2" },
              values = { 1, 2 },
              labels = { "1", "2" },
              event = "SetZoomRangeNumber",
            },
          },
        },
      }
      OptionsUtil.initOptions(custom_options)

      local dialog = ConfigDialog:new({
        config_options = custom_options,
        configurable = { zoom_range_number = 2, zoom_mode_genus = 1 },
      })
      UIManager:show(dialog)
      UIManager:forceRepaint()

      local confirm_box_shown = nil
      dialog.showWidget = function(_self, widget)
        confirm_box_shown = widget
      end
      finally(function()
        G_reader_settings:delete("kopt_zoom_range_number")
        dialog:closeDialog()
      end)

      local function findToggleSwitch(widget)
        if type(widget) ~= "table" then
          return nil
        end
        if
          widget.name == "zoom_range_number"
          and widget.setPosition == ToggleSwitch.setPosition
        then
          return widget
        end
        for _, child in ipairs(widget) do
          local res = findToggleSwitch(child)
          if res then
            return res
          end
        end
        return nil
      end

      local switch = findToggleSwitch(dialog.config_panel)
      assert.is_not_nil(switch)
      local dimen = switch:getSize()
      switch:onHoldSelect(nil, {
        pos = Geom:new({
          x = dimen.x + dimen.w * 0.75,
          y = dimen.y + dimen.h * 0.5,
        }),
      })

      assert.is_not_nil(confirm_box_shown)
      assert.are.equal(
        T(gettext("Set default %1 to %2?"), rows_label, "2"),
        confirm_box_shown.text
      )
      confirm_box_shown.ok_callback()
      assert.are.equal(2, G_reader_settings:read("kopt_zoom_range_number"))
    end
  )

  describe("deferred refresh guards after close", function()
    local logger

    setup(function()
      logger = require("logger")
    end)

    local function withFixMeSpy(fn)
      local fixme_msgs = {}
      local orig_warn = logger.warn
      logger.warn = function(first, ...)
        if type(first) == "string" and first:find("FixMe:", 1, true) then
          table.insert(fixme_msgs, first)
        end
        return orig_warn(first, ...)
      end
      local ok, err = pcall(fn, fixme_msgs)
      logger.warn = orig_warn
      if not ok then
        error(err, 0)
      end
    end

    local function countTask(fn)
      assert.is_not_nil(fn)
      local n = 0
      for _, task in ipairs(UIManager._task_queue) do
        if task.action == fn then
          n = n + 1
        end
      end
      return n
    end

    it(
      "skips onConfigChoose update and setDirty when closed before tick or during apply",
      function()
        withFixMeSpy(function(fixme_msgs)
          local dialog = ConfigDialog:new({
            config_options = mock_options,
            configurable = mock_configurable,
          })
          local close_on_apply = false
          local orig_broadcast = UIManager.broadcastEvent
          UIManager.broadcastEvent = function(_self, ev)
            if ev.handler == "onConfigChange" then
              mock_configurable[ev.args[1]] = ev.args[2]
              if close_on_apply then
                dialog:closeDialog()
              end
            end
          end

          finally(function()
            UIManager.broadcastEvent = orig_broadcast
            if UIManager:isWindowWidget(dialog) then
              dialog:closeDialog()
            end
            UIManager:forceRepaint()
          end)

          -- 1. Close before tickAfterNext fires
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigChoose(nil, "opt_text", nil, nil, 3, nil)
          dialog:closeDialog()
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.are.equal("s", mock_configurable.opt_text)
          assert.are.same({}, fixme_msgs)

          -- 2. Re-show clears closed state, and closing inside apply prevents update/setDirty
          UIManager:show(dialog)
          UIManager:forceRepaint()
          close_on_apply = true
          local update_calls = 0
          local orig_update = dialog.update
          dialog.update = function(d, ...)
            update_calls = update_calls + 1
            return orig_update(d, ...)
          end
          dialog:onConfigChoose(nil, "opt_text", nil, nil, 2, nil)
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.are.equal("m", mock_configurable.opt_text)
          assert.are.equal(0, update_calls)
          assert.are.same({}, fixme_msgs)
        end)
      end
    )

    it(
      "unschedules hide_on_apply timer and ignores late callback after close",
      function()
        withFixMeSpy(function(fixme_msgs)
          local captured_cb
          local custom_options = {
            prefix = "test_close_timer",
            {
              icon = "appbar.settings",
              options = {
                {
                  name = "opt_text",
                  name_text = "Text Option",
                  item_text = { "A", "B" },
                  values = { 1, 2 },
                  args = { "a1", "a2" },
                  default_pos = 1,
                  event = "CustomTimerEvt",
                },
              },
            },
          }
          OptionsUtil.initOptions(custom_options)
          local custom_cfg = { opt_text = 1 }
          local dialog = ConfigDialog:new({
            config_options = custom_options,
            configurable = custom_cfg,
          })
          local orig_broadcast = UIManager.broadcastEvent
          UIManager.broadcastEvent = function(_self, ev)
            if ev.handler == "onCustomTimerEvt" then
              captured_cb = ev.args[2]
            end
          end
          finally(function()
            UIManager.broadcastEvent = orig_broadcast
            if UIManager:isWindowWidget(dialog) then
              dialog:closeDialog()
            end
            UIManager:forceRepaint()
          end)

          -- Numeric hide_on_apply schedules UIManager:scheduleIn and unschedules on close
          UIManager:show(dialog)
          UIManager:forceRepaint()
          captured_cb = false
          dialog:onConfigChoose(nil, "opt_text", nil, nil, 2, 0.5)
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.is_nil(captured_cb)
          local refresh_func = dialog._refresh_func
          assert.is_not_nil(refresh_func)
          assert.are.equal(1, countTask(refresh_func))
          dialog:onConfigChoose(nil, "opt_text", nil, nil, 1, 0.5)
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          local latest_refresh_func = dialog._refresh_func
          assert.is_not_nil(latest_refresh_func)
          assert.are.equal(0, countTask(refresh_func))
          assert.are.equal(1, countTask(latest_refresh_func))
          dialog:closeDialog()
          assert.is_nil(dialog._refresh_func)
          assert.are.equal(0, countTask(latest_refresh_func))
          assert.are.same({}, fixme_msgs)

          -- Boolean hide_on_apply callback fired after dialog closes does not setDirty
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigChoose(nil, "opt_text", nil, nil, 1, true)
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.is_function(captured_cb)
          dialog:closeDialog()
          captured_cb()
          assert.are.same({}, fixme_msgs)
        end)
      end
    )

    it(
      "guards onConfigFineTuneChoose and onConfigMoreChoose across close",
      function()
        withFixMeSpy(function(fixme_msgs)
          local custom_options = {
            prefix = "test_finetune_more",
            {
              icon = "appbar.crop",
              options = {
                {
                  name = "fine_opt",
                  name_text = "Fine Opt",
                  values = { 10, 20, 30 },
                  default_value = 20,
                  event = "SetFineOpt",
                },
              },
            },
          }
          OptionsUtil.initOptions(custom_options)
          local custom_cfg = { fine_opt = 20 }
          local dialog = ConfigDialog:new({
            config_options = custom_options,
            configurable = custom_cfg,
          })
          local captured_spin
          dialog.showWidget = function(_self, w)
            captured_spin = w
          end
          dialog.onConfigEvent = function(_self, _event, _arg, cb)
            if cb == dialog._refresh_func or not cb then
              dialog:closeDialog()
            end
          end
          finally(function()
            if UIManager:isWindowWidget(dialog) then
              dialog:closeDialog()
            end
            UIManager:forceRepaint()
          end)

          -- onConfigFineTuneChoose closed inside onConfigEvent
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigFineTuneChoose(
            { 10, 20, 30 },
            "fine_opt",
            "SetFineOpt",
            nil,
            "+",
            nil,
            {}
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.are.same({}, fixme_msgs)

          -- onConfigMoreChoose with numeric hide_on_apply unschedules timer on close
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigMoreChoose(
            { 10, 20, 30 },
            20,
            "fine_opt",
            "SetFineOpt",
            nil,
            "Fine Opt",
            {},
            0.5
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          local more_refresh_func = dialog._refresh_func
          assert.is_not_nil(more_refresh_func)
          assert.are.equal(1, countTask(more_refresh_func))
          dialog:closeDialog()
          assert.are.equal(0, countTask(more_refresh_func))
          assert.is_not_nil(captured_spin)
          assert.are.same({}, fixme_msgs)

          -- Normal refresh fire clears _refresh_func
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigMoreChoose(
            { 10, 20, 30 },
            20,
            "fine_opt",
            "SetFineOpt",
            nil,
            "Fine Opt",
            {},
            0.5
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          local scheduled_refresh = dialog._refresh_func
          assert.is_function(scheduled_refresh)
          scheduled_refresh(true)
          assert.is_nil(dialog._refresh_func)
          dialog:closeDialog()

          -- onConfigMoreChoose with hide_on_apply = true wires SpinWidget close_callback
          -- that becomes a safe no-op after ConfigDialog closes
          captured_spin = nil
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigMoreChoose(
            { 10, 20, 30 },
            20,
            "fine_opt",
            "SetFineOpt",
            nil,
            "Fine Opt",
            {},
            true
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.is_not_nil(captured_spin)
          assert.is_function(captured_spin.close_callback)
          dialog:closeDialog()
          captured_spin.close_callback()
          assert.are.same({}, fixme_msgs)
        end)
      end
    )

    it(
      "returns a callback from _setupDelayedRefresh only for non-numeric hide_on_apply",
      function()
        local dialog = ConfigDialog:new({
          config_options = mock_options,
          configurable = mock_configurable,
        })
        finally(function()
          if UIManager:isWindowWidget(dialog) then
            dialog:closeDialog()
          end
          UIManager:forceRepaint()
        end)

        local calls = 0
        local function refresh()
          calls = calls + 1
        end

        UIManager:show(dialog)
        UIManager:forceRepaint()

        assert.are.same({}, { dialog:_setupDelayedRefresh(nil, refresh) })
        assert.are.same({}, { dialog:_setupDelayedRefresh(false, refresh) })
        assert.are.same({}, { dialog:_setupDelayedRefresh(0.5, refresh) })
        local scheduled = dialog._refresh_func
        assert.is_function(scheduled)

        local cb_results = { dialog:_setupDelayedRefresh(true, refresh) }
        assert.are.equal(1, #cb_results)
        assert.is_function(cb_results[1])
        cb_results[1]()
        assert.are.equal(1, calls)

        dialog:closeDialog()
        scheduled()
        cb_results[1]()
        assert.are.equal(1, calls)
      end
    )

    it(
      "skips onConfigFineTuneChoose and onConfigMoreChoose work after close across remaining guards",
      function()
        withFixMeSpy(function(fixme_msgs)
          local custom_options = {
            prefix = "test_close_guards",
            {
              icon = "appbar.crop",
              options = {
                {
                  name = "fine_opt",
                  name_text = "Fine Opt",
                  values = { 10, 20, 30 },
                  default_value = 20,
                  event = "SetFineOpt",
                  more_options_param = {
                    other_button = {
                      text = "Other",
                      other_option = "fine_opt",
                    },
                  },
                },
              },
            },
          }
          OptionsUtil.initOptions(custom_options)
          local dialog = ConfigDialog:new({
            config_options = custom_options,
            configurable = { fine_opt = 20 },
          })
          local update_calls, event_calls = 0, 0
          local close_on_choice, close_on_show = false, false
          local orig_update = dialog.update
          dialog.update = function(d, ...)
            update_calls = update_calls + 1
            return orig_update(d, ...)
          end
          local orig_choice = dialog.onConfigChoice
          dialog.onConfigChoice = function(d, ...)
            if close_on_choice then
              d:closeDialog()
            end
            return orig_choice(d, ...)
          end
          dialog.onConfigEvent = function()
            event_calls = event_calls + 1
          end
          local captured_spin
          dialog.showWidget = function(d, w)
            captured_spin = w
            if close_on_show then
              d:closeDialog()
            end
          end
          finally(function()
            if dialog._refresh_func then
              UIManager:unschedule(dialog._refresh_func)
            end
            if UIManager:isWindowWidget(dialog) then
              dialog:closeDialog()
            end
            UIManager:forceRepaint()
          end)

          -- onConfigFineTuneChoose closed before tick
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigFineTuneChoose(
            { 10, 20, 30 },
            "fine_opt",
            "SetFineOpt",
            nil,
            "+",
            0.5,
            {}
          )
          dialog:closeDialog()
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.is_nil(dialog._refresh_func)
          assert.is_nil(dialog.skip_paint)
          assert.are.equal(0, update_calls)
          assert.are.same({}, fixme_msgs)

          -- onConfigFineTuneChoose closed inside onConfigChoice
          UIManager:show(dialog)
          UIManager:forceRepaint()
          close_on_choice = true
          dialog:onConfigFineTuneChoose(
            { 10, 20, 30 },
            "fine_opt",
            "SetFineOpt",
            nil,
            "+",
            nil,
            {}
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          close_on_choice = false
          assert.are.equal(0, event_calls)
          assert.are.equal(0, update_calls)
          assert.are.same({}, fixme_msgs)

          -- onConfigMoreChoose closed before tick
          captured_spin = nil
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigMoreChoose(
            { 10, 20, 30 },
            20,
            "fine_opt",
            "SetFineOpt",
            nil,
            "Fine Opt",
            {},
            nil
          )
          dialog:closeDialog()
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.is_nil(captured_spin)
          assert.are.same({}, fixme_msgs)

          -- onConfigMoreChoose option_callback returns early if widget:onExit closes dialog
          UIManager:show(dialog)
          UIManager:forceRepaint()
          dialog:onConfigMoreChoose(
            { 10, 20, 30 },
            20,
            "fine_opt",
            "SetFineOpt",
            nil,
            "Fine Opt",
            custom_options[1].options[1].more_options_param,
            nil
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          assert.is_not_nil(captured_spin)
          assert.is_function(captured_spin.option_callback)
          local orig_more = dialog.onConfigMoreChoose
          local reopen_calls = 0
          dialog.onConfigMoreChoose = function(...)
            reopen_calls = reopen_calls + 1
            return orig_more(...)
          end
          captured_spin.onExit = function()
            dialog:closeDialog()
          end
          captured_spin.option_callback()
          dialog.onConfigMoreChoose = orig_more
          assert.are.equal(0, reopen_calls)
          assert.are.same({}, fixme_msgs)

          -- onConfigMoreChoose closed inside showWidget skips final refresh
          captured_spin = nil
          UIManager:show(dialog)
          UIManager:forceRepaint()
          close_on_show = true
          dialog:onConfigMoreChoose(
            { 10, 20, 30 },
            20,
            "fine_opt",
            "SetFineOpt",
            nil,
            "Fine Opt",
            {},
            nil
          )
          UIManager:_checkTasks()
          UIManager:_checkTasks()
          close_on_show = false
          assert.is_not_nil(captured_spin)
          assert.are.same({}, fixme_msgs)
        end)
      end
    )
  end)
end)
