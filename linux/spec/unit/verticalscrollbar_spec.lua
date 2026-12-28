local match = require("luassert.match")
local spy = require("luassert.spy")
local stub = require("luassert.stub")

describe("VerticalScrollBar module", function()
  local VerticalScrollBar, Screen, BD, Blitbuffer, Geom
  setup(function()
    require("commonrequire")
    Screen = require("device").screen
    BD = require("ui/bidi")
    Blitbuffer = require("ffi/blitbuffer")
    Geom = require("ui/geometry")
    VerticalScrollBar = require("ui/widget/verticalscrollbar")
  end)

  teardown(function()
    if Screen then
      Screen:setDPI(nil)
    end
  end)

  it("should calculate correct required width with dynamic DPI", function()
    Screen:setDPI(160)
    local sb = VerticalScrollBar:new({ width = 10 })
    assert.are.equal(3 * 10 + Screen:scaleBySize(5), sb:getRequiredWidth())

    Screen:setDPI(320)
    local sb2 = VerticalScrollBar:new({ width = 20 })
    assert.are.equal(3 * 20 + Screen:scaleBySize(5), sb2:getRequiredWidth())
  end)

  it("should handle set(low, high)", function()
    local sb = VerticalScrollBar:new()
    sb:set(0.2, 0.8)
    assert.are.equal(0.2, sb.low)
    assert.are.equal(0.8, sb.high)

    sb:set(-0.5, 1.5)
    assert.are.equal(0, sb.low)
    assert.are.equal(1, sb.high)
  end)

  it("should handle scroll callbacks on touch events", function()
    local scroll_ratio = nil
    local sb = VerticalScrollBar:new({
      height = 200,
      scroll_callback = function(r)
        scroll_ratio = r
      end,
    })
    sb.touch_dimen = Geom:new({ x = 0, y = 100, w = 30, h = 200 })

    local ges = { pos = Geom:new({ x = 10, y = 150 }) }
    local res = sb:onTapScroll(nil, ges)
    assert.is_true(res)
    assert.are.equal(0.25, scroll_ratio) -- (150 - 100) / 200 = 50 / 200 = 0.25

    scroll_ratio = nil
    sb:onHoldScroll(nil, ges)
    assert.are.equal(0.25, scroll_ratio)

    scroll_ratio = nil
    sb:onHoldPanScroll(nil, ges)
    assert.are.equal(0.25, scroll_ratio)

    scroll_ratio = nil
    sb:onHoldReleaseScroll(nil, ges)
    assert.are.equal(0.25, scroll_ratio)

    scroll_ratio = nil
    sb:onPanScroll(nil, ges)
    assert.are.equal(0.25, scroll_ratio)

    scroll_ratio = nil
    sb:onPanScrollRelease(nil, ges)
    assert.are.equal(0.25, scroll_ratio)
  end)

  it(
    "should calculate correct touch_dimen and draw separator line on correct side",
    function()
      local bb = {
        paintRect = spy.new(function() end),
        paintBorder = spy.new(function() end),
      }

      -- Test LTR
      local mirrored_stub = stub(BD, "mirroredUILayout", function()
        return false
      end)
      local sb = VerticalScrollBar:new({
        width = 10,
        height = 100,
        bordersize = 1,
        radius = 0,
      })
      assert.is_nil(sb.bordercolor)
      assert.is_nil(sb.rectcolor)
      sb:paintTo(bb, 50, 100)

      -- Touch dimen: x = 50 - 10 = 40, w = 3 * 10 = 30
      assert.are.equal(40, sb.touch_dimen.x)
      assert.are.equal(30, sb.touch_dimen.w)

      -- Separator line: LTR => x - width = 50 - 10 = 40
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 40, 100, 1, 100, Blitbuffer.COLOR_BLACK)
      assert
        .spy(bb.paintBorder)
        .was_called_with(bb, 50, 100, 10, 100, 1, Blitbuffer.COLOR_BLACK, 0)
      bb.paintRect:clear()

      -- Test RTL
      mirrored_stub:revert()
      mirrored_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)

      sb:paintTo(bb, 50, 100)

      -- Separator line: RTL => x + 2 * width - border = 50 + 20 - 1 = 69
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 69, 100, 1, 100, Blitbuffer.COLOR_BLACK)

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
        .was_called_with(bb, 40, 100, 1, 100, Blitbuffer.COLOR_GRAY)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 50, 100, 10, 100, Blitbuffer.COLOR_WHITE)
      assert.spy(bb.paintBorder).was_called(1)
      assert
        .spy(bb.paintBorder)
        .was_called_with(bb, 50, 100, 10, 100, 1, Blitbuffer.COLOR_GRAY, 0)

      -- RTL disabled divider also uses COLOR_GRAY
      mirrored_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)
      bb.paintRect:clear()
      sb:paintTo(bb, 50, 100)
      assert.spy(bb.paintRect).was_called(2)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 69, 100, 1, 100, Blitbuffer.COLOR_GRAY)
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
        .was_called_with(bb, 40, 100, 1, 100, Blitbuffer.COLOR_BLACK)
      assert
        .spy(bb.paintRect)
        .was_called_with(bb, 51, match._, 8, match._, Blitbuffer.COLOR_BLACK)
      assert
        .spy(bb.paintBorder)
        .was_called_with(bb, 50, 100, 10, 100, 1, Blitbuffer.COLOR_BLACK, 0)
    end
  )

  it(
    "ignores touch callbacks when enable is false even with stale touch_dimen",
    function()
      local scroll_calls = 0
      local sb = VerticalScrollBar:new({
        height = 200,
        enable = false,
        scroll_callback = function()
          scroll_calls = scroll_calls + 1
        end,
      })
      sb.touch_dimen = Geom:new({ x = 0, y = 100, w = 30, h = 200 })

      local ges = { pos = Geom:new({ x = 10, y = 150 }) }
      assert.is_nil(sb:onTapScroll(nil, ges))
      assert.is_nil(sb:onHoldScroll(nil, ges))
      assert.is_nil(sb:onHoldPanScroll(nil, ges))
      assert.is_nil(sb:onHoldReleaseScroll(nil, ges))
      assert.is_nil(sb:onPanScroll(nil, ges))
      assert.is_nil(sb:onPanScrollRelease(nil, ges))
      assert.are.equal(0, scroll_calls)

      sb.enable = true
      assert.is_true(sb:onTapScroll(nil, ges))
      assert.are.equal(1, scroll_calls)
    end
  )
end)
