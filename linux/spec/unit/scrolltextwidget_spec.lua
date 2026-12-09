describe("ScrollTextWidget module", function()
  local ScrollTextWidget, Screen
  setup(function()
    require("commonrequire")
    Screen = require("device").screen
    ScrollTextWidget = require("ui/widget/scrolltextwidget")
  end)

  teardown(function()
    -- Reset DPI to default to avoid affecting other tests
    if Screen then
      Screen:setDPI(nil)
    end
  end)

  it("should scale dimensions dynamically based on current DPI", function()
    -- Calculate expected values dynamically at 160 DPI
    Screen:setDPI(160)
    local expected_sbw_160 =
      Screen:scaleBySize(ScrollTextWidget.DEFAULT_SCROLL_BAR_WIDTH)
    local expected_rw_160 = 3 * expected_sbw_160 + Screen:scaleBySize(5)
    local widget_160 = ScrollTextWidget:new({ text = "test" })

    -- Calculate expected values dynamically at 320 DPI
    Screen:setDPI(320)
    local expected_sbw_320 =
      Screen:scaleBySize(ScrollTextWidget.DEFAULT_SCROLL_BAR_WIDTH)
    local expected_rw_320 = 3 * expected_sbw_320 + Screen:scaleBySize(5)
    local widget_320 = ScrollTextWidget:new({ text = "test" })

    -- Verify that the test environment actually scales differently at 320 DPI
    assert.is_true(expected_sbw_160 < expected_sbw_320)
    assert.is_true(expected_rw_160 < expected_rw_320)

    -- Verify that dimensions in the instantiated widgets match the expected scaling
    assert.are.equal(expected_sbw_160, widget_160.scroll_bar_width)
    assert.are.equal(expected_sbw_320, widget_320.scroll_bar_width)
    assert.are.equal(expected_rw_160, widget_160.reserved_width)
    assert.are.equal(expected_rw_320, widget_320.reserved_width)
  end)

  it("should respect text_scroll_span when explicitly passed", function()
    Screen:setDPI(160)
    local custom_span = 50
    local widget =
      ScrollTextWidget:new({ text = "test", text_scroll_span = custom_span })
    assert.are.equal(
      custom_span,
      widget.reserved_width - widget.v_scroll_bar:getRequiredWidth()
    )
  end)

  it("should enable scrollbar when text exceeds height", function()
    local text = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10"
    local widget = ScrollTextWidget:new({
      text = text,
      height = 50,
      width = 200,
    })
    assert.is_true(widget.v_scroll_bar.enable)
  end)

  it("should disable scrollbar when text fits height", function()
    local text = "1\n2"
    local widget = ScrollTextWidget:new({
      text = text,
      height = 100,
      width = 200,
    })
    assert.is_false(widget.v_scroll_bar.enable)
  end)

  it(
    "cancels pending scrollbar trailing timer on free() so resetScroll stays at top",
    function()
      local stub = require("luassert.stub")
      local Geom = require("ui/geometry")
      local UIManager = require("ui/uimanager")
      local time = require("ui/time")
      local now_s = 100.0
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      local rate_stub = stub(
        G_named_settings,
        "low_pan_rate_or_scroll",
        function()
          return 2
        end
      )
      local dirty_stub = stub(UIManager, "setDirty")
      local lines = {}
      for i = 1, 50 do
        table.insert(lines, "Line " .. i)
      end
      local widget = ScrollTextWidget:new({
        text = table.concat(lines, "\n"),
        height = 50,
        width = 200,
        dialog = { movable = {} },
      })
      finally(function()
        widget:free()
        dirty_stub:revert()
        rate_stub:revert()
        mono_stub:revert()
      end)
      widget.v_scroll_bar.touch_dimen =
        Geom:new({ x = 0, y = 0, w = 30, h = widget.v_scroll_bar.height })

      assert.is_true(
        widget.v_scroll_bar:onPanScroll(
          nil,
          { pos = Geom:new({ x = 10, y = 5 }) }
        )
      )
      now_s = 100.1
      assert.is_true(
        widget.v_scroll_bar:onPanScroll(
          nil,
          { pos = Geom:new({ x = 10, y = widget.v_scroll_bar.height - 5 }) }
        )
      )

      widget:free()
      widget:resetScroll()
      local line_after_reset = widget.text_widget.virtual_line_num

      now_s = 101.0
      UIManager:_checkTasks()
      assert.are.equal(line_after_reset, widget.text_widget.virtual_line_num)
    end
  )
end)
