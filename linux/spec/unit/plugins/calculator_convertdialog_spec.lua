describe("CalculatorConvertDialog widget", function()
  local CalculatorConvertDialog, CalculatorUnitsDialog, Geom, UIManager

  setup(function()
    require("commonrequire")
    require("document/canvascontext"):init(require("device"))
    Geom = require("ui/geometry")
    UIManager = require("ui/uimanager")
    CalculatorUnitsDialog =
      require("plugins/calculator.koplugin/calculatorunitsdialog")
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
    "should build 2-column ButtonDialog in self[1] with 10 unit categories and close button",
    function()
      local inserted
      local dialog = CalculatorConvertDialog:new({
        insert_callback = function(val)
          inserted = val
        end,
      })

      assert.is_table(dialog)
      assert.is_table(dialog[1])
      local button_dialog = dialog[1]
      assert.is_table(button_dialog.buttons)

      -- 11 buttons arranged in 2-column rows -> 6 rows
      assert.are.equal(6, #button_dialog.buttons)

      local button_texts = {}
      for _, row in ipairs(button_dialog.buttons) do
        for _, btn in ipairs(row) do
          table.insert(button_texts, btn.text)
        end
      end

      assert.are.equal(11, #button_texts)
      assert.are.equal("Length", button_texts[1])
      assert.are.equal("Area", button_texts[2])
      assert.are.equal("Volume", button_texts[3])
      assert.are.equal("Speed", button_texts[4])
      assert.are.equal("Time", button_texts[5])
      assert.are.equal("Energy", button_texts[6])
      assert.are.equal("Power", button_texts[7])
      assert.are.equal("Mass", button_texts[8])
      assert.are.equal("Pressure", button_texts[9])
      assert.are.equal("Temperature", button_texts[10])
      assert.are.equal("✕", button_texts[11])
    end
  )

  it(
    "should close dialog and show CalculatorUnitsDialog on category button click",
    function()
      local dialog = CalculatorConvertDialog:new({
        insert_callback = function() end,
      })

      -- Find Length button (Row 1, Column 1)
      local length_btn = dialog[1].buttons[1][1]
      assert.are.equal("Length", length_btn.text)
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
    local close_btn = dialog[1].buttons[6][1]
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
      assert.is_nil(CalculatorConvertDialog.onExit)

      UIManager:clearRenderStack()
      dialog[1].movable:setMovedOffset(Geom:new({ x = 0, y = -60 }))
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
end)
