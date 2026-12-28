local match = require("luassert.match")
local spy = require("luassert.spy")
local stub = require("luassert.stub")

describe("HorizontalScrollBar module", function()
  local HorizontalScrollBar, Screen, BD, Blitbuffer, Geom, UIManager, time, Event
  setup(function()
    require("commonrequire")
    Screen = require("device").screen
    BD = require("ui/bidi")
    Blitbuffer = require("ffi/blitbuffer")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    UIManager = require("ui/uimanager")
    time = require("ui/time")
    HorizontalScrollBar = require("ui/widget/horizontalscrollbar")
  end)

  teardown(function()
    if Screen then
      Screen:setDPI(nil)
    end
  end)

  it("should calculate correct required height with dynamic DPI", function()
    Screen:setDPI(160)
    local sb = HorizontalScrollBar:new({ height = 10 })
    assert.are.equal(3 * 10 + Screen:scaleByDPI(5), sb:getRequiredHeight())

    Screen:setDPI(320)
    local sb2 = HorizontalScrollBar:new({ height = 20 })
    assert.are.equal(3 * 20 + Screen:scaleByDPI(5), sb2:getRequiredHeight())
  end)

  it("should handle set(low, high)", function()
    local sb = HorizontalScrollBar:new()
    sb:set(0.3, 0.7)
    assert.are.equal(0.3, sb.low)
    assert.are.equal(0.7, sb.high)

    sb:set(-0.2, 1.4)
    assert.are.equal(0, sb.low)
    assert.are.equal(1, sb.high)
  end)

  it("should handle scroll callbacks on touch events in LTR and RTL", function()
    local scroll_ratio = nil
    local sb = HorizontalScrollBar:new({
      width = 200,
      scroll_callback = function(r)
        scroll_ratio = r
      end,
    })
    sb.touch_dimen = Geom:new({ x = 50, y = 0, w = 200, h = 30 })

    local pos = Geom:new({ x = 100, y = 10 })
    assert.is_true(
      sb:handleEvent(
        Event:new("Gesture", { ges = "tap", pos = pos }):asUserInput()
      )
    )
    assert.are.equal(0.25, scroll_ratio) -- (100 - 50) / 200 = 50 / 200 = 0.25

    for _, ges_name in ipairs({
      "hold",
      "hold_pan",
      "hold_release",
      "pan",
      "pan_release",
    }) do
      scroll_ratio = nil
      assert.is_true(
        sb:handleEvent(
          Event:new("Gesture", { ges = ges_name, pos = pos }):asUserInput()
        )
      )
      assert.are.equal(0.25, scroll_ratio)
    end

    -- RTL mode
    local mirrored_stub = stub(BD, "mirroredUILayout", function()
      return true
    end)
    scroll_ratio = nil
    assert.is_true(
      sb:handleEvent(
        Event:new("Gesture", { ges = "tap", pos = pos }):asUserInput()
      )
    )
    assert.are.equal(0.75, scroll_ratio) -- 1 - 0.25 = 0.75
    mirrored_stub:revert()
  end)

  it(
    "should calculate correct touch_dimen and draw separator line in LTR and RTL",
    function()
      local bb = {
        paintRect = spy.new(function() end),
        paintBorder = spy.new(function() end),
      }

      local sb = HorizontalScrollBar:new({
        width = 100,
        height = 10,
        bordersize = 1,
        radius = 0,
      })
      assert.is_nil(sb.bordercolor)
      assert.is_nil(sb.rectcolor)
      sb:paintTo(bb, 50, 100)

      -- Touch dimen: y = 100 - 10 = 90, h = 3 * 10 = 30
      assert.are.equal(90, sb.touch_dimen.y)
      assert.are.equal(30, sb.touch_dimen.h)

      -- Separator line: y - height = 100 - 10 = 90
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 50, 90, 100, 1, Blitbuffer.COLOR_BLACK)
      assert
        .spy(bb.paintBorder)
        .was_called_with(bb, 50, 100, 100, 10, 1, Blitbuffer.COLOR_BLACK, 0)

      -- RTL painting
      bb.paintRect:clear()
      local mirrored_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)
      sb:paintTo(bb, 50, 100)
      assert.spy(bb.paintRect).was_called()
      mirrored_stub:revert()

      -- Disabled: clears stale touch_dimen, paints muted track and border with no thumb
      sb.enable = false
      bb.paintRect:clear()
      bb.paintBorder:clear()
      sb:paintTo(bb, 50, 100)
      assert.is_nil(sb.touch_dimen)
      assert.spy(bb.paintRect).was_called(2)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 50, 90, 100, 1, Blitbuffer.COLOR_GRAY)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 50, 100, 100, 10, Blitbuffer.COLOR_WHITE)
      assert.spy(bb.paintBorder).was_called(1)
      assert
        .spy(bb.paintBorder)
        .was_called_with(bb, 50, 100, 100, 10, 1, Blitbuffer.COLOR_GRAY, 0)

      -- RTL disabled paints muted track without thumb as well
      bb.paintRect:clear()
      mirrored_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)
      sb:paintTo(bb, 50, 100)
      assert.is_nil(sb.touch_dimen)
      assert.spy(bb.paintRect).was_called(2)
      mirrored_stub:revert()

      -- Re-enabling restores touch_dimen, active border/thumb colors, and thumb paintRect
      sb.enable = true
      bb.paintRect:clear()
      bb.paintBorder:clear()
      sb:paintTo(bb, 50, 100)
      assert.is_not_nil(sb.touch_dimen)
      assert.spy(bb.paintRect).was_called(3)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 50, 90, 100, 1, Blitbuffer.COLOR_BLACK)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, match._, 101, match._, 8, Blitbuffer.COLOR_BLACK)
      assert
        .spy(bb.paintBorder)
        .was_called_with(bb, 50, 100, 100, 10, 1, Blitbuffer.COLOR_BLACK, 0)
    end
  )

  it(
    "ignores touch callbacks when enable is false even with stale touch_dimen",
    function()
      local scroll_calls = 0
      local sb = HorizontalScrollBar:new({
        width = 200,
        enable = false,
        scroll_callback = function()
          scroll_calls = scroll_calls + 1
        end,
      })
      sb.touch_dimen = Geom:new({ x = 50, y = 0, w = 200, h = 30 })

      local ges = { pos = Geom:new({ x = 100, y = 10 }) }
      assert.is_nil(sb:onTapScroll(nil, ges))
      assert.is_nil(sb:onHoldScroll(nil, ges))
      assert.is_nil(sb:onHoldPanScroll(nil, ges))
      assert.is_nil(sb:onHoldReleaseScroll(nil, ges))
      assert.is_nil(sb:onPanScroll(nil, ges))
      assert.is_nil(sb:onPanScrollRelease(nil, ges))
      assert.are.equal(0, scroll_calls)

      sb.enable = true
      assert.is_true(sb:onPanScroll(nil, ges))
      assert.is_true(sb:onTapScroll(nil, ges))
      assert.are.equal(2, scroll_calls)
      sb._pan_throttle:reset()
    end
  )

  it(
    "drops in-cooldown pan updates while consuming events and resets cooldown on tap or release",
    function()
      local now_s = 100.0
      local ratios = {}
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
      local mirrored_stub = stub(BD, "mirroredUILayout", function()
        return false
      end)
      local sb = HorizontalScrollBar:new({
        width = 200,
        scroll_callback = function(r)
          table.insert(ratios, r)
        end,
      })
      finally(function()
        sb._pan_throttle:reset()
        mirrored_stub:revert()
        rate_stub:revert()
        mono_stub:revert()
      end)
      sb.touch_dimen = Geom:new({ x = 50, y = 0, w = 200, h = 30 })

      if sb.ges_events then
        assert.is_nil(sb.ges_events.HoldPanScroll[1].rate)
        assert.is_nil(sb.ges_events.PanScroll[1].rate)
      end

      -- Leading pan fires immediately and returns true
      local initial_tasks = #UIManager._task_queue
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 70, y = 10 }),
      }):asUserInput()))
      assert.are.same({ 0.1 }, ratios)
      assert.are.equal(initial_tasks, #UIManager._task_queue)

      -- In-cooldown pan and hold_pan return true (consumed, not leaked) without scrolling
      now_s = 100.1
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 90, y = 10 }),
      }):asUserInput()))
      now_s = 100.2
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "hold_pan",
        pos = Geom:new({ x = 130, y = 10 }),
      }):asUserInput()))
      assert.are.same({ 0.1 }, ratios)
      assert.are.equal(initial_tasks, #UIManager._task_queue)

      -- Advancing past cooldown does not trigger any delayed refire
      now_s = 100.6
      UIManager:_checkTasks()
      assert.are.same({ 0.1 }, ratios)

      -- Post-cooldown pan applies immediately
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 150, y = 10 }),
      }):asUserInput()))
      assert.are.same({ 0.1, 0.5 }, ratios)

      -- Tap/hold/release gestures apply immediately and reset cooldown for subsequent drags
      for _, reset_ges in ipairs({
        "pan_release",
        "hold_release",
        "tap",
        "hold",
      }) do
        now_s = now_s + 0.05
        assert.is_true(sb:handleEvent(Event:new("Gesture", {
          ges = reset_ges,
          pos = Geom:new({ x = 210, y = 10 }),
        }):asUserInput()))
        assert.are.equal(0.8, ratios[#ratios])

        -- Inside cooldown (< 0.5s): allowed immediately because reset_ges cleared cooldown
        now_s = now_s + 0.05
        assert.is_true(sb:handleEvent(Event:new("Gesture", {
          ges = "pan",
          pos = Geom:new({ x = 110, y = 10 }),
        }):asUserInput()))
        assert.are.equal(0.3, ratios[#ratios])
      end

      -- Swipe/multiswipe after throttled pan are not consumed by scrollbar and schedule nothing
      now_s = now_s + 0.1
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 70, y = 10 }),
      }):asUserInput()))
      assert.is_false(sb:handleEvent(Event:new("Gesture", {
        ges = "swipe",
        pos = Geom:new({ x = 170, y = 10 }),
      }):asUserInput()))
      assert.is_false(sb:handleEvent(Event:new("Gesture", {
        ges = "multiswipe",
        pos = Geom:new({ x = 170, y = 10 }),
      }):asUserInput()))
      assert.are.equal(initial_tasks, #UIManager._task_queue)

      -- Without scroll_callback, pan does not claim the event
      local no_cb_sb = HorizontalScrollBar:new({ width = 100 })
      no_cb_sb.touch_dimen = Geom:new({ x = 0, y = 0, w = 100, h = 30 })
      assert.is_nil(
        no_cb_sb:onPanScroll(nil, { pos = Geom:new({ x = 50, y = 10 }) })
      )
    end
  )
end)
