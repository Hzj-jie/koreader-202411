describe("CalculatorConvertDialog widget", function()
  local ButtonDialog, CalculatorConvertDialog, Device, Event, Geom, Key, UIManager, gettext, logger

  setup(function()
    require("commonrequire")
    require("document/canvascontext"):init(require("device"))
    ButtonDialog = require("ui/widget/buttondialog")
    Device = require("device")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    Key = require("device/key")
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    logger = require("logger")
    CalculatorConvertDialog =
      require("plugins/calculator.koplugin/calculatorconvertdialog")
  end)

  local orig_show, orig_close, orig_setDirty
  local shown_widgets, closed_widgets, dirtied_calls

  before_each(function()
    shown_widgets = {}
    closed_widgets = {}
    dirtied_calls = {}

    orig_show = UIManager.show
    orig_close = UIManager.close
    orig_setDirty = UIManager.setDirty

    UIManager.show = function(_self, widget)
      table.insert(shown_widgets, widget)
    end
    UIManager.close = function(_self, widget)
      table.insert(closed_widgets, widget)
    end
    UIManager.setDirty = function(_self, widget, func)
      table.insert(dirtied_calls, { widget = widget, func = func })
    end
  end)

  after_each(function()
    UIManager.show = orig_show
    UIManager.close = orig_close
    UIManager.setDirty = orig_setDirty
  end)

  it(
    "should build 2-column ButtonDialog with 10 unit categories and close button",
    function()
      local dialog = CalculatorConvertDialog:new({
        insert_callback = function() end,
      })

      assert.is_table(dialog)
      assert.are.equal(gettext("Convert"), dialog.title)
      assert.are.equal("center", dialog.title_align)
      assert.is_true(dialog.modal)
      assert.is_table(dialog.buttons)

      -- 11 buttons arranged in 2-column rows -> 6 rows
      assert.are.equal(6, #dialog.buttons)

      local button_texts = {}
      for _, row in ipairs(dialog.buttons) do
        for _, btn in ipairs(row) do
          table.insert(button_texts, btn.text)
        end
      end

      assert.are.equal(11, #button_texts)
      assert.are.equal(gettext("Length"), button_texts[1])
      assert.are.equal(gettext("Area"), button_texts[2])
      assert.are.equal(gettext("Volume"), button_texts[3])
      assert.are.equal(gettext("Speed"), button_texts[4])
      assert.are.equal(gettext("Time"), button_texts[5])
      assert.are.equal(gettext("Energy"), button_texts[6])
      assert.are.equal(gettext("Power"), button_texts[7])
      assert.are.equal(gettext("Mass"), button_texts[8])
      assert.are.equal(gettext("Pressure"), button_texts[9])
      assert.are.equal(gettext("Temperature"), button_texts[10])
      assert.are.equal("✕", button_texts[11])
    end
  )

  it("uses runtime gettext translations for title and categories", function()
    local orig_convert = gettext.translation["Convert"]
    local orig_length = gettext.translation["Length"]
    finally(function()
      gettext.translation["Convert"] = orig_convert
      gettext.translation["Length"] = orig_length
    end)
    gettext.translation["Convert"] = "转换"
    gettext.translation["Length"] = "长度"

    local dialog = CalculatorConvertDialog:new({
      insert_callback = function() end,
    })
    assert.are.equal("转换", dialog.title)
    assert.are.equal("长度", dialog.buttons[1][1].text)
  end)

  it(
    "should close dialog and show CalculatorUnitsDialog on category button click",
    function()
      local dialog = CalculatorConvertDialog:new({
        insert_callback = function() end,
      })

      -- Find Length button (Row 1, Column 1)
      local length_btn = dialog.buttons[1][1]
      assert.are.equal(gettext("Length"), length_btn.text)
      length_btn.callback()

      -- Verify dialog was closed
      assert.are.equal(1, #closed_widgets)
      assert.are.equal(dialog, closed_widgets[1])

      -- Verify CalculatorUnitsDialog was instantiated and shown
      assert.are.equal(1, #shown_widgets)
      assert.are.equal(dialog.units_dialog, shown_widgets[1])
      assert.are.equal(dialog, dialog.units_dialog.parent)
      assert.is_table(dialog.units_dialog.units)
      assert.are.equal("Å", dialog.units_dialog.units[1][1])
    end
  )

  it("should close dialog on close button click", function()
    local dialog = CalculatorConvertDialog:new({
      insert_callback = function() end,
    })

    -- Close button is in Row 6, Column 1
    local close_btn = dialog.buttons[6][1]
    assert.are.equal("✕", close_btn.text)
    close_btn.callback()

    assert.are.equal(1, #closed_widgets)
    assert.are.equal(dialog, closed_widgets[1])
  end)

  it(
    "refreshes moved dialog bounds on show and close without setDirty handlers",
    function()
      local orig_schedule = UIManager.scheduleRefresh
      local set_dirty_calls = 0
      local scheduled = {}
      UIManager.setDirty = function(self_uim, ...)
        set_dirty_calls = set_dirty_calls + 1
        return orig_setDirty(self_uim, ...)
      end
      UIManager.show = orig_show
      UIManager.close = orig_close
      UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
        table.insert(scheduled, {
          mode = mode,
          region = region and region:copy(),
        })
        return orig_schedule(self_uim, mode, region, dither)
      end

      local dialog = CalculatorConvertDialog:new({
        insert_callback = function() end,
      })
      finally(function()
        UIManager.scheduleRefresh = orig_schedule
        if UIManager:isWindowWidget(dialog) then
          UIManager:close(dialog)
        end
        UIManager:clearRenderStack()
      end)

      assert.is_nil(CalculatorConvertDialog.onShow)
      assert.is_nil(CalculatorConvertDialog.onClose)
      assert.are.equal(ButtonDialog.onExit, CalculatorConvertDialog.onExit)

      UIManager:clearRenderStack()
      dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -60 }))
      UIManager:show(dialog)
      UIManager:forceRepaint()
      assert.are.equal(0, set_dirty_calls)
      assert.are.same("ui", scheduled[#scheduled].mode)
      assert.are.same(dialog:dirtyRegion(), scheduled[#scheduled].region)

      scheduled = {}
      UIManager:close(dialog)
      UIManager:_refreshScreen()
      assert.are.equal(0, set_dirty_calls)
      assert.are.same("ui", scheduled[#scheduled].mode)
      assert.are.same(dialog:dirtyRegion(), scheduled[#scheduled].region)
    end
  )

  describe("with real UIManager", function()
    local warn_spy, open_widgets

    local function show_convert_dialog()
      local dialog = CalculatorConvertDialog:new({
        insert_callback = function() end,
      })
      table.insert(open_widgets, dialog)
      UIManager:show(dialog)
      assert.is_true(UIManager:isWindowWidget(dialog))
      return dialog
    end

    before_each(function()
      UIManager.show = orig_show
      UIManager.close = orig_close
      UIManager.setDirty = orig_setDirty
      UIManager:clearRenderStack()
      open_widgets = {}
      warn_spy = spy.on(logger, "warn")
    end)

    after_each(function()
      warn_spy:revert()
      for i = #open_widgets, 1, -1 do
        if UIManager:isWindowWidget(open_widgets[i]) then
          UIManager:close(open_widgets[i])
        end
      end
      UIManager:clearRenderStack()
    end)

    it("closes cleanly on Dismiss key without FixMe warnings", function()
      assert.is_true(#Device.input.group.Dismiss > 0)
      local dialog = show_convert_dialog()

      UIManager:userInput(
        Event:new("KeyPress", Key:new(Device.input.group.Dismiss[1], {}))
      )

      assert.is_false(UIManager:isWindowWidget(dialog))
      assert.spy(warn_spy).was_not_called()
    end)

    it("stays open on tap inside and closes on tap outside", function()
      local dialog = show_convert_dialog()
      UIManager:forceRepaint()

      local moved = dialog.movable:getMovedDimen()
      assert.is_table(moved)

      local inside_pos = Geom:new({
        x = moved.x + math.floor(moved.w / 2),
        y = moved.y + 5,
        w = 1,
        h = 1,
      })
      assert.is_false(inside_pos:notIntersectWith(moved))
      UIManager:userInput(
        Event:new("Gesture", { ges = "tap", pos = inside_pos })
      )
      assert.is_true(UIManager:isWindowWidget(dialog))
      assert.spy(warn_spy).was_not_called()

      local outside_pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 })
      assert.is_true(outside_pos:notIntersectWith(moved))
      UIManager:userInput(
        Event:new("Gesture", { ges = "tap", pos = outside_pos })
      )
      assert.is_false(UIManager:isWindowWidget(dialog))
      assert.spy(warn_spy).was_not_called()
    end)

    it("closes cleanly via X button and switches to units dialog", function()
      local dialog = show_convert_dialog()
      dialog.buttons[6][1].callback()
      assert.is_false(UIManager:isWindowWidget(dialog))
      assert.spy(warn_spy).was_not_called()

      local next_dialog = show_convert_dialog()
      next_dialog.buttons[1][1].callback()
      table.insert(open_widgets, next_dialog.units_dialog)
      assert.is_false(UIManager:isWindowWidget(next_dialog))
      assert.is_true(UIManager:isWindowWidget(next_dialog.units_dialog))
      assert.are.equal(next_dialog, next_dialog.units_dialog.parent)
      assert.spy(warn_spy).was_not_called()
    end)
  end)
end)
