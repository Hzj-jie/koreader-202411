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
    "consumes throttled scrollbar pan and hold_pan without leaking to MovableContainer",
    function()
      local stub = require("luassert.stub")
      local Blitbuffer = require("ffi/blitbuffer")
      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local MovableContainer = require("ui/widget/container/movablecontainer")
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
      })
      local movable = MovableContainer:new({ widget })
      widget.dialog = { movable = movable }
      local bb = Blitbuffer.new(300, 200)
      finally(function()
        bb:free()
        widget:free()
        movable:onClose()
        dirty_stub:revert()
        rate_stub:revert()
        mono_stub:revert()
      end)

      movable:paintTo(bb, 0, 0)
      local sb = widget.v_scroll_bar
      local sb_top = Geom:new({
        x = sb.touch_dimen.x + 1,
        y = sb.touch_dimen.y,
      })
      local sb_bottom = Geom:new({
        x = sb.touch_dimen.x + 1,
        y = sb.touch_dimen.y + sb.touch_dimen.h - 2,
      })

      assert.is_true(
        movable:handleEvent(
          Event:new("Gesture", { ges = "pan", pos = sb_bottom }):asUserInput()
        )
      )
      local line_after_leading = widget.text_widget.virtual_line_num
      assert.is_true(line_after_leading > 1)

      -- Throttled pan and hold_pan must be consumed by scrollbar and not drag MovableContainer
      now_s = 100.1
      assert.is_true(movable:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = sb_top,
        relative = { x = 0, y = 25 },
      }):asUserInput()))
      now_s = 100.2
      assert.is_true(
        movable:handleEvent(
          Event:new("Gesture", { ges = "hold_pan", pos = sb_top }):asUserInput()
        )
      )
      assert.is_false(movable._moving)
      assert.are.equal(0, movable._moved_offset_x)
      assert.are.equal(0, movable._moved_offset_y)
      assert.are.equal(line_after_leading, widget.text_widget.virtual_line_num)

      -- Advancing past cooldown does not trigger any async scroll; next pan works
      now_s = 100.6
      UIManager:_checkTasks()
      assert.are.equal(line_after_leading, widget.text_widget.virtual_line_num)
      assert.is_true(
        movable:handleEvent(
          Event:new("Gesture", { ges = "pan", pos = sb_top }):asUserInput()
        )
      )
      assert.are.equal(1, widget.text_widget.virtual_line_num)
    end
  )
end)
