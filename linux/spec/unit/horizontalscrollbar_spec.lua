local match = require("luassert.match")
local spy = require("luassert.spy")
local stub = require("luassert.stub")

describe("HorizontalScrollBar module", function()
  local HorizontalScrollBar, Screen, BD, Geom, UIManager, time, Event
  setup(function()
    require("commonrequire")
    Screen = require("device").screen
    BD = require("ui/bidi")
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
    assert.are.equal(3 * 10 + Screen:scaleBySize(5), sb:getRequiredHeight())

    Screen:setDPI(320)
    local sb2 = HorizontalScrollBar:new({ height = 20 })
    assert.are.equal(3 * 20 + Screen:scaleBySize(5), sb2:getRequiredHeight())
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
        bordercolor = 0,
        rectcolor = 0,
      })
      sb:paintTo(bb, 50, 100)

      -- Touch dimen: y = 100 - 10 = 90, h = 3 * 10 = 30
      assert.are.equal(90, sb.touch_dimen.y)
      assert.are.equal(30, sb.touch_dimen.h)

      -- Separator line: y - height = 100 - 10 = 90
      assert.spy(bb.paintRect).was_called_with(bb, 50, 90, 100, 1, match._)

      -- RTL painting
      bb.paintRect:clear()
      local mirrored_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)
      sb:paintTo(bb, 50, 100)
      assert.spy(bb.paintRect).was_called()
      mirrored_stub:revert()

      -- Disabled painting
      sb.enable = false
      bb.paintRect:clear()
      sb:paintTo(bb, 0, 0)
      assert.spy(bb.paintRect).was_not_called()
    end
  )

  it(
    "throttles pan gestures without dropping trailing or release updates and cleans up on close",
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
        sb:free()
        mirrored_stub:revert()
        rate_stub:revert()
        mono_stub:revert()
      end)
      assert.is_nil(HorizontalScrollBar.onClose)
      sb.touch_dimen = Geom:new({ x = 50, y = 0, w = 200, h = 30 })

      if sb.ges_events then
        assert.is_nil(sb.ges_events.HoldPanScroll[1].rate)
        assert.is_nil(sb.ges_events.PanScroll[1].rate)
      end

      -- Leading pan fires immediately and returns true
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 70, y = 10 }),
      }):asUserInput()))
      assert.are.same({ 0.1 }, ratios)

      -- Throttled pans still return true and coalesce to latest position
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

      now_s = 100.5
      UIManager:_checkTasks()
      assert.are.same({ 0.1, 0.4 }, ratios)

      -- Release cancels pending trailing pan and applies release coordinate immediately
      now_s = 100.6
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 150, y = 10 }),
      }):asUserInput()))
      assert.are.same({ 0.1, 0.4 }, ratios)
      now_s = 100.65
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "hold_release",
        pos = Geom:new({ x = 210, y = 10 }),
      }):asUserInput()))
      assert.are.same({ 0.1, 0.4, 0.8 }, ratios)

      now_s = 102.0
      UIManager:_checkTasks()
      assert.are.same({ 0.1, 0.4, 0.8 }, ratios)

      -- Quick drag ending in swipe/multiswipe/pan_release/tap resets pending trailing pan (no snap-back)
      for _, case in ipairs({
        { ges = "swipe", handled = false, extra = nil },
        { ges = "multiswipe", handled = false, extra = nil },
        { ges = "pan_release", handled = true, extra = 0.8 },
        { ges = "tap", handled = true, extra = 0.8 },
      }) do
        local before_count = #ratios
        assert.is_true(sb:handleEvent(Event:new("Gesture", {
          ges = "pan",
          pos = Geom:new({ x = 70, y = 10 }),
        }):asUserInput()))
        now_s = now_s + 0.1
        assert.is_true(sb:handleEvent(Event:new("Gesture", {
          ges = "pan",
          pos = Geom:new({ x = 110, y = 10 }),
        }):asUserInput()))
        now_s = now_s + 0.05
        assert.are.equal(
          case.handled,
          sb:handleEvent(Event:new("Gesture", {
            ges = case.ges,
            pos = Geom:new({ x = 210, y = 10 }),
          }):asUserInput())
        )
        now_s = now_s + 1.0
        UIManager:_checkTasks()
        local expected_count = before_count + 1 + (case.extra and 1 or 0)
        assert.are.equal(expected_count, #ratios)
        if case.extra then
          assert.are.equal(case.extra, ratios[#ratios])
        end
      end

      -- Event:new("Close") and direct free() both cancel pending trailing timer
      local before_close = #ratios
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 100, y = 10 }),
      }):asUserInput()))
      now_s = now_s + 0.1
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 170, y = 10 }),
      }):asUserInput()))
      assert.is_false(sb:handleEvent(Event:new("Close")))
      now_s = now_s + 1.0
      UIManager:_checkTasks()
      assert.are.equal(before_close + 1, #ratios)
      assert.are.equal(0.25, ratios[#ratios])

      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 100, y = 10 }),
      }):asUserInput()))
      now_s = now_s + 0.1
      assert.is_true(sb:handleEvent(Event:new("Gesture", {
        ges = "pan",
        pos = Geom:new({ x = 170, y = 10 }),
      }):asUserInput()))
      sb:free()
      now_s = now_s + 1.0
      UIManager:_checkTasks()
      assert.are.equal(before_close + 2, #ratios)
      assert.are.equal(0.25, ratios[#ratios])

      -- Without scroll_callback, pan does not claim the event
      local no_cb_sb = HorizontalScrollBar:new({ width = 100 })
      no_cb_sb.touch_dimen = Geom:new({ x = 0, y = 0, w = 100, h = 30 })
      assert.is_nil(
        no_cb_sb:onPanScroll(nil, { pos = Geom:new({ x = 50, y = 10 }) })
      )
    end
  )
end)
