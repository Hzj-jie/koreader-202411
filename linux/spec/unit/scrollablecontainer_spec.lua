local match = require("luassert.match")
local spy = require("luassert.spy")
local stub = require("luassert.stub")

describe("ScrollableContainer module", function()
  local ScrollableContainer, Widget, Screen, BD, Geom, Blitbuffer
  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Screen = require("device").screen
    BD = require("ui/bidi")
    ScrollableContainer = require("ui/widget/container/scrollablecontainer")
    Widget = require("ui/widget/widget")
    Geom = require("ui/geometry")
    Blitbuffer = require("ffi/blitbuffer")
  end)

  teardown(function()
    if Screen then
      Screen:setDPI(nil)
    end
  end)

  local function createContent(w, h)
    local content = Widget:new()
    content.getSize = function()
      return { w = w, h = h }
    end
    return content
  end

  it("should calculate scrollbar width", function()
    finally(function()
      Screen:setDPI(nil)
    end)
    Screen:setDPI(160)
    local container = ScrollableContainer:new({
      scroll_bar_width = 10,
    })
    assert.are.equal(35, container:getScrollbarWidth())
    assert.are.equal(20, container:getScrollbarWidth(5))
  end)

  it("should initialize ignore_events and key events", function()
    local container = ScrollableContainer:new({
      ignore_events = {
        "touch",
        "hold",
        "pan",
        "swipe",
        "key_pg_back",
        "key_pg_fwd",
      },
    })
    container:init()
    assert.is_nil(container.ges_events.ScrollableTouch)
    assert.is_nil(container.ges_events.ScrollableHold)
    assert.is_nil(container.ges_events.ScrollablePan)
    assert.is_nil(container.ges_events.ScrollableSwipe)
    assert.is_nil(container.key_events.ScrollPageUp)
    assert.is_nil(container.key_events.ScrollPageDown)
  end)

  it("should setup gutters and scrollbars correctly", function()
    Screen:setDPI(160)
    local content = createContent(170, 300)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()

    assert.is_not_nil(container._v_scroll_bar)
    assert.is_nil(container._h_scroll_bar)
    local expected_vgutter = container._v_scroll_bar:getRequiredWidth()
    assert.are.equal(200 - expected_vgutter, container._crop_w)

    local content2 = createContent(300, 170)
    local container2 = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content2,
    })
    container2:initState()

    assert.is_nil(container2._v_scroll_bar)
    assert.is_not_nil(container2._h_scroll_bar)
    local expected_hgutter = container2._h_scroll_bar:getRequiredHeight()
    assert.are.equal(200 - expected_hgutter, container2._crop_h)

    local content3 = createContent(300, 300)
    local container3 = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content3,
    })
    container3:initState()

    assert.is_not_nil(container3._v_scroll_bar)
    assert.is_not_nil(container3._h_scroll_bar)
    local v_gutter = container3._v_scroll_bar:getRequiredWidth()
    assert.are.equal(200 - v_gutter, container3._h_scroll_bar.width)
  end)

  it("handles non-scrollable content sizing and paintTo", function()
    local content = createContent(100, 100)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()
    assert.is_false(container._is_scrollable)
    assert.is_nil(container._v_scroll_bar)
    assert.is_nil(container._h_scroll_bar)

    local bb = {
      getType = function()
        return 1
      end,
      blitFrom = function() end,
    }
    local painted_pos = {}
    content.paintTo = function(self, target_bb, x, y)
      painted_pos.x = x
      painted_pos.y = y
    end

    -- LTR paint
    local mirrored_stub = stub(BD, "mirroredUILayout", function()
      return false
    end)
    container:paintTo(bb, 10, 20)
    assert.are.equal(10, painted_pos.x)
    assert.are.equal(20, painted_pos.y)

    -- RTL paint (mirrored)
    mirrored_stub:revert()
    mirrored_stub = stub(BD, "mirroredUILayout", function()
      return true
    end)
    container:paintTo(bb, 10, 20)
    assert.are.equal(10 + (200 - 100), painted_pos.x)
    assert.are.equal(20, painted_pos.y)
    mirrored_stub:revert()

    -- Empty container paintTo
    local empty_container =
      ScrollableContainer:new({ width = 100, height = 100 })
    empty_container:paintTo(bb, 0, 0)
  end)

  it("should paint horizontal scrollbar with shift in RTL", function()
    local bb = {
      getType = function()
        return 1
      end,
      blitFrom = function() end,
    }
    local content = createContent(300, 300)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()

    container._h_scroll_bar.paintTo = spy.new(function() end)
    container._v_scroll_bar.paintTo = spy.new(function() end)

    local mirrored_stub = stub(BD, "mirroredUILayout", function()
      return false
    end)
    container:paintTo(bb, 50, 100)

    assert
      .spy(container._h_scroll_bar.paintTo)
      .was_called_with(container._h_scroll_bar, bb, 50, match._)
    container._h_scroll_bar.paintTo:clear()

    mirrored_stub:revert()
    mirrored_stub = stub(BD, "mirroredUILayout", function()
      return true
    end)

    container:paintTo(bb, 50, 100)

    local shift = container._v_scroll_bar:getRequiredWidth()
    assert
      .spy(container._h_scroll_bar.paintTo)
      .was_called_with(container._h_scroll_bar, bb, 50 + shift, match._)

    mirrored_stub:revert()
  end)

  it("should calculate scroll bounds and offsets", function()
    local content = createContent(500, 500)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()
    assert.is_table(container)
    assert.is_table(container:getScrolledOffset())
    container:setScrolledOffset({ x = 50, y = 50 })
    assert.are.equal(50, container._scroll_offset_x)
    assert.are.equal(50, container._scroll_offset_y)

    local crop = container:getCropRegion()
    assert.are.equal(container._crop_w, crop.w)
    assert.are.equal(container._crop_h, crop.h)
  end)

  it("should handle scroll reset and panning gestures", function()
    local content = createContent(500, 500)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()

    -- Test scrollBy and setScrolledOffset
    container:scrollBy(50, 50)
    assert.is_table(container:getScrolledOffset())
    container:setScrolledOffset({ x = 10, y = 10 })
    assert.are.equal(10, container._scroll_offset_x)
    assert.are.equal(10, container._scroll_offset_y)

    -- Test scrollToRatio
    container:scrollToRatio(0.5, 0.5)
    assert.is_table(container:getScrolledOffset())
    container:scrollToRatio(-1, -1)
    assert.are.equal(0, container._scroll_offset_x)
    assert.are.equal(0, container._scroll_offset_y)
    container:scrollToRatio(10, 10)
    assert.are.equal(container._max_scroll_offset_x, container._scroll_offset_x)
    assert.are.equal(container._max_scroll_offset_y, container._scroll_offset_y)

    container.dimen = Geom:new({ x = 0, y = 0, w = 200, h = 200 })

    -- Test touch events inside & outside
    assert.is_false(
      container:onScrollableTouch(nil, { pos = Geom:new({ x = 50, y = 50 }) })
    )
    assert.is_true(container._touch_pre_pan_was_inside)
    assert.is_false(
      container:onScrollableTouch(nil, { pos = Geom:new({ x = 500, y = 500 }) })
    )
    assert.is_false(container._touch_pre_pan_was_inside)

    -- Test pan gestures
    container:onScrollablePan(
      nil,
      { pos = Geom:new({ x = 50, y = 50 }), relative = { x = -20, y = -20 } }
    )
    assert.is_true(container._scrolling)
    container:onScrollablePanRelease(nil, {})
    assert.is_false(container._scrolling)

    -- Pan outside without scrolling
    assert.is_false(container:onScrollablePan(nil, {
      pos = Geom:new({ x = 500, y = 500 }),
      relative = { x = -20, y = -20 },
    }))
    assert.is_false(container:onScrollablePanRelease(nil, {}))

    -- Test hold gestures
    assert.is_true(
      container:onScrollableHold(nil, { pos = Geom:new({ x = 50, y = 50 }) })
    )
    assert.is_false(
      container:onScrollableHold(nil, { pos = Geom:new({ x = 500, y = 500 }) })
    )
    assert.is_true(
      container:onScrollableHoldPan(nil, { pos = Geom:new({ x = 60, y = 60 }) })
    )
    assert.is_true(
      container:onScrollableHoldRelease(
        nil,
        { pos = Geom:new({ x = 80, y = 80 }) }
      )
    )
    assert.is_false(
      container:onScrollableHoldRelease(
        nil,
        { pos = Geom:new({ x = 80, y = 80 }) }
      )
    )

    -- HoldPan when not scrolling and not inside
    container._scrolling = false
    container._touch_pre_pan_was_inside = false
    assert.is_false(
      container:onScrollableHoldPan(
        nil,
        { pos = Geom:new({ x = 500, y = 500 }) }
      )
    )

    -- Test swipe gestures in swipe_full_view = true
    container.swipe_full_view = true
    local directions = {
      "north",
      "south",
      "east",
      "west",
      "northeast",
      "northwest",
      "southeast",
      "southwest",
    }
    for _, dir in ipairs(directions) do
      assert.is_true(
        container:onScrollableSwipe(
          nil,
          { pos = Geom:new({ x = 50, y = 50 }), direction = dir, distance = 30 }
        )
      )
    end
    -- Swipe outside
    assert.is_false(
      container:onScrollableSwipe(
        nil,
        { pos = Geom:new({ x = 500, y = 500 }), direction = "north" }
      )
    )

    -- Test swipe gestures in swipe_full_view = false
    container.swipe_full_view = false
    for _, dir in ipairs(directions) do
      assert.is_true(
        container:onScrollableSwipe(
          nil,
          { pos = Geom:new({ x = 50, y = 50 }), direction = dir, distance = 30 }
        )
      )
    end

    -- Page up/down
    container:onScrollPageUp()
    container:onScrollPageDown()

    -- Reset & onClose
    container:onClose()
    assert.is_nil(container._bb)
    container:reset()
    assert.is_nil(container._is_scrollable)
  end)

  it(
    "consumes throttled scrollbar pans without leaking and cancels pending timers on close or reset",
    function()
      local now_s = 100.0
      local UIManager = require("ui/uimanager")
      local Event = require("ui/event")
      local time = require("ui/time")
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
      local child_pan_calls = 0
      local freed_full
      local content = createContent(400, 400)
      content.onGesture = function()
        child_pan_calls = child_pan_calls + 1
        return true
      end
      content.free = function(_, full)
        freed_full = full
      end
      local container = ScrollableContainer:new({
        width = 200,
        height = 200,
        [1] = content,
      })
      container.dimen = Geom:new({ x = 0, y = 0, w = 200, h = 200 })
      local bb = Blitbuffer.new(200, 200)
      finally(function()
        bb:free()
        container:onClose()
        rate_stub:revert()
        mono_stub:revert()
      end)

      container:paintTo(bb, 0, 0)
      assert.is_not_nil(container._v_scroll_bar)
      assert.is_not_nil(container._h_scroll_bar)

      local v_pos = Geom:new({
        x = container._v_scroll_bar.touch_dimen.x + 1,
        y = container._v_scroll_bar.touch_dimen.y + 120,
      })
      local v_pos_throttled = Geom:new({
        x = container._v_scroll_bar.touch_dimen.x + 1,
        y = container._v_scroll_bar.touch_dimen.y + 160,
      })

      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = v_pos }):asUserInput()
        )
      )
      local offset_after_leading = container._scroll_offset_y
      assert.is_true(offset_after_leading > 0)

      -- Throttled pan in scrollbar must still be consumed and not leak to inner container/child
      now_s = 100.1
      assert.is_true(
        container:handleEvent(
          Event:new("Gesture", {
            ges = "pan",
            pos = v_pos_throttled,
            relative = { x = 0, y = 40 },
          }):asUserInput()
        )
      )
      assert.are.equal(0, child_pan_calls)
      assert.is_falsy(container._scrolling)
      assert.are.equal(offset_after_leading, container._scroll_offset_y)

      -- Swipe after throttled pan on scrollbar cancels pending trailing timer via EventListener
      now_s = 100.15
      container:handleEvent(Event:new("Gesture", {
        ges = "swipe",
        pos = v_pos_throttled,
        direction = "south",
      }):asUserInput())
      local offset_after_swipe = container._scroll_offset_y
      assert.is_true(offset_after_swipe < offset_after_leading)
      now_s = 100.7
      UIManager:_checkTasks()
      assert.are.equal(offset_after_swipe, container._scroll_offset_y)

      -- Re-arm and verify closing cancels pending vertical scrollbar trailing timer
      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = v_pos }):asUserInput()
        )
      )
      assert.are.equal(offset_after_leading, container._scroll_offset_y)
      now_s = 100.75
      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = v_pos_throttled })
            :asUserInput()
        )
      )
      container:onClose()
      now_s = 101.5
      UIManager:_checkTasks()
      assert.are.equal(offset_after_leading, container._scroll_offset_y)

      -- Reset cancels pending horizontal scrollbar trailing timer
      container:paintTo(bb, 0, 0)
      local h_pos = Geom:new({
        x = container._h_scroll_bar.touch_dimen.x + 120,
        y = container._h_scroll_bar.touch_dimen.y + 1,
      })
      local h_pos_throttled = Geom:new({
        x = container._h_scroll_bar.touch_dimen.x + 160,
        y = container._h_scroll_bar.touch_dimen.y + 1,
      })
      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = h_pos }):asUserInput()
        )
      )
      local offset_x_after_leading = container._scroll_offset_x
      now_s = 101.6
      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = h_pos_throttled })
            :asUserInput()
        )
      )
      container:reset()
      now_s = 102.5
      UIManager:_checkTasks()
      assert.are.equal(0, container._scroll_offset_x)
      assert.is_true(offset_x_after_leading ~= 0)

      -- free(full) cancels pending scrollbar trailing timers and delegates to children
      container:paintTo(bb, 0, 0)
      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = v_pos }):asUserInput()
        )
      )
      local offset_before_free = container._scroll_offset_y
      now_s = 102.6
      assert.is_true(
        container:propagateEvent(
          Event:new("Gesture", { ges = "pan", pos = v_pos_throttled })
            :asUserInput()
        )
      )
      container:free(true)
      assert.is_true(freed_full)
      now_s = 103.5
      UIManager:_checkTasks()
      assert.are.equal(offset_before_free, container._scroll_offset_y)
    end
  )

  it("handles non-scrollable gesture event guards", function()
    local content = createContent(100, 100)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()
    assert.is_false(container._is_scrollable)

    local dummy_ges = { pos = Geom:new({ x = 50, y = 50 }) }
    assert.is_false(container:onScrollableSwipe(nil, dummy_ges))
    assert.is_false(container:onScrollableTouch(nil, dummy_ges))
    assert.is_false(container:onScrollableHold(nil, dummy_ges))
    assert.is_false(container:onScrollableHoldPan(nil, dummy_ges))
    assert.is_false(container:onScrollableHoldRelease(nil, dummy_ges))
    assert.is_false(container:onScrollablePan(nil, dummy_ges))
    assert.is_false(container:onScrollablePanRelease(nil, dummy_ges))
    assert.is_false(container:onScrollPageUp())
    assert.is_false(container:onScrollPageDown())
  end)

  it("handles propagateEvent with scrollbars and gestures", function()
    local content = createContent(500, 500)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()
    container.dimen = Geom:new({ x = 0, y = 0, w = 200, h = 200 })

    -- Gesture outside bounds
    local outside_event = {
      handler = "onGesture",
      args = { { pos = Geom:new({ x = 500, y = 500 }) } },
    }
    assert.is_false(container:propagateEvent(outside_event))

    -- Scrollbar handled event
    local event_handled = { handler = "test" }
    local v_bar_stub = stub(container._v_scroll_bar, "handleEvent", function()
      return true
    end)
    assert.is_true(container:propagateEvent(event_handled))
    v_bar_stub:revert()

    local h_bar_stub = stub(container._h_scroll_bar, "handleEvent", function()
      return true
    end)
    assert.is_true(container:propagateEvent(event_handled))
    h_bar_stub:revert()

    -- Non-scrollable propagateEvent
    container._is_scrollable = false
    local called_child = false
    content.handleEvent = function()
      called_child = true
      return true
    end
    assert.is_true(container:propagateEvent({ handler = "test" }))
    assert.is_true(called_child)
  end)

  it("handles parent notification on page scroll", function()
    local content = createContent(200, 1000)
    local scrolled_row = nil
    local parent_mock = {
      _onPageScrollToRow = function(self, row)
        scrolled_row = row
      end,
    }
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      step_scroll_grid = {
        { top = 0, bottom = 100, row_num = 1 },
        { top = 101, bottom = 200, row_num = 2 },
      },
      [1] = content,
    })
    container:initState()
    container.showParent = function()
      return parent_mock
    end

    container:onScrollPageDown()
    assert.is_not_nil(scrolled_row)
  end)

  it(
    "handles step scroll grid edge cases, truncation hiding and overflow",
    function()
      local content = createContent(200, 1000)
      local step_grid = {
        { top = 0, bottom = 100, content_top = 0, content_bottom = 90 },
        { top = 101, bottom = 200, content_top = 105, content_bottom = 195 },
        { top = 201, bottom = 300, content_top = 205, content_bottom = 295 },
        { top = 301, bottom = 400, content_top = 305, content_bottom = 395 },
        { top = 401, bottom = 500, content_top = 405, content_bottom = 495 },
        { top = 501, bottom = 600, content_top = 505, content_bottom = 595 },
      }
      local container = ScrollableContainer:new({
        width = 200,
        height = 200,
        hide_truncated_grid_items = true,
        step_scroll_grid_func = function()
          return step_grid
        end,
        [1] = content,
      })
      container:initState()
      assert.is_not_nil(container.step_scroll_grid)

      -- Scroll down with step grid
      container:scrollBy(0, 150, true)
      -- Scroll up with step grid
      container:scrollBy(0, -150, true)

      -- Overflow top repeatedly
      container._scroll_offset_y = 0
      container:scrollBy(0, -50, true)
      assert.are.equal(0, container._scroll_offset_y)

      -- Overflow bottom repeatedly
      container._scroll_offset_y = container._max_scroll_offset_y
      container:scrollBy(0, 50, true)
      assert.are.equal(
        container._max_scroll_offset_y,
        container._scroll_offset_y
      )

      -- Test RTL scrollBy
      local mirrored_stub = stub(BD, "mirroredUILayout", function()
        return true
      end)
      local old_x = container._scroll_offset_x
      container:scrollBy(10, 0)
      mirrored_stub:revert()
    end
  )

  describe("Defect verifications", function()
    it(
      "should ensure scrollBy does not crash on first_row.bottom when first row starts at top > 0",
      function()
        local content = createContent(200, 300)
        local step_grid = {
          { top = 10, bottom = 50, content_top = 10, content_bottom = 50 },
        }
        local container = ScrollableContainer:new({
          width = 200,
          height = 200,
          hide_truncated_grid_items = true,
          step_scroll_grid_func = function()
            return step_grid
          end,
          [1] = content,
        })
        container:initState()
        container._scroll_offset_y = 50
        assert.has_no.errors(function()
          container:scrollBy(0, -100, true)
        end)
      end
    )

    it(
      "snaps scrollToRatio, hold/pan release, and bottom clamp to step_scroll_grid and clears/blocks truncated rows",
      function()
        local propagated_count = 0
        local content = createContent(150, 450)
        content.paintTo = function(self, bb, x, y)
          bb:paintRect(x, y, 150, 450, Blitbuffer.COLOR_BLACK)
        end
        content.onGesture = function()
          propagated_count = propagated_count + 1
          return true
        end
        local step_grid = {}
        for i = 1, 9 do
          table.insert(step_grid, {
            row_num = i,
            top = (i - 1) * 50,
            bottom = i * 50 - 1,
            content_top = (i - 1) * 50,
            content_bottom = i * 50 - 1,
          })
        end
        -- Viewport h = 170 => 3 full rows = 150px, bottom row 4 (150..199) truncated.
        local container = ScrollableContainer:new({
          width = 200,
          height = 170,
          hide_truncated_grid_items = true,
          step_scroll_grid_func = function()
            return step_grid
          end,
          [1] = content,
        })
        -- Before initState, getCropRegion still returns valid geometry.
        assert.are.same(Geom:new({ w = 200, h = 170 }), container:getCropRegion())

        local target_bb = Blitbuffer.new(200, 170)
        finally(function()
          target_bb:free()
          container:onClose()
        end)
        container:paintTo(target_bb, 0, 0)
        assert.are.equal(150, container._crop_h_limited)
        assert.are.equal(150, container:getCropRegion().h)

        -- Paint non-white pixels into the truncated bottom band [150, 170) on target_bb,
        -- then verify repainting clears stale pixels in that band back to white.
        target_bb:paintRect(0, 150, 10, 20, Blitbuffer.COLOR_BLACK)
        container:paintTo(target_bb, 0, 0)
        assert.are.equal(
          Blitbuffer.COLOR_WHITE,
          target_bb:getPixel(5, 160)
        )

        -- Taps inside visible area (y = 100) reach child, but taps inside the
        -- hidden truncated strip (y = 160) or scrollbar gutter are rejected.
        local Event = require("ui/event")
        assert.is_true(container:propagateEvent(
          Event:new("Gesture", { pos = Geom:new({ x = 50, y = 100 }) })
            :asUserInput()
        ))
        assert.are.equal(1, propagated_count)
        assert.is_false(container:propagateEvent(
          Event:new("Gesture", { pos = Geom:new({ x = 50, y = 160 }) })
            :asUserInput()
        ))
        assert.is_false(container:propagateEvent(
          Event:new("Gesture", { pos = Geom:new({ x = 195, y = 50 }) })
            :asUserInput()
        ))
        assert.are.equal(1, propagated_count)

        -- scrollToRatio must snap to an exact row.top (including bottom clamp).
        container:scrollToRatio(nil, 0.35)
        assert.are.equal(0, container._scroll_offset_y % 50)
        container:scrollToRatio(nil, 1.0)
        assert.are.equal(0, container._scroll_offset_y % 50)
        -- Last row (400..449) must be completely visible at bottom (offset 300 => [300..469]).
        assert.are.equal(300, container._scroll_offset_y)

        -- PanRelease and HoldRelease also snap to row boundaries.
        container:scrollBy(0, -300, true)
        container:onScrollablePan(
          nil,
          { pos = Geom:new({ x = 50, y = 50 }), relative = { x = 0, y = -62 } }
        )
        container:onScrollablePanRelease(nil, {})
        assert.are.equal(50, container._scroll_offset_y)

        container._scrolling = true
        container._scroll_relative_x = 0
        container._scroll_relative_y = 64
        container:onScrollableHoldRelease(
          nil,
          { pos = Geom:new({ x = 0, y = 0 }) }
        )
        assert.are.equal(100, container._scroll_offset_y)

        -- A single tall row exceeding _crop_h must not collapse _crop_h_limited to <= 0.
        local tall_content = createContent(150, 400)
        local tall = ScrollableContainer:new({
          width = 200,
          height = 100,
          hide_truncated_grid_items = true,
          step_scroll_grid = {
            {
              row_num = 1,
              top = 0,
              bottom = 399,
              content_top = 0,
              content_bottom = 399,
            },
          },
          [1] = tall_content,
        })
        tall:initState()
        assert.is_nil(tall._crop_h_limited)
        assert.are.equal(100, tall:getCropRegion().h)
      end
    )

    it("preserves horizontal scrollToRatio offset under mirrored RTL layout", function()
      local BD = require("ui/bidi")
      local orig_mirrored = BD.mirroredUILayout
      BD.mirroredUILayout = function()
        return true
      end
      finally(function()
        BD.mirroredUILayout = orig_mirrored
      end)

      local container = ScrollableContainer:new({
        width = 200,
        height = 120,
        [1] = createContent(500, 300),
      })
      container:initState()

      container:scrollToRatio(0.8, nil)
      assert.is_true(container._scroll_offset_x > 0)
      assert.are.equal(311, container._scroll_offset_x)
    end)
  end)

  it("matches VerticalScrollBar width so vertical scroll does not spawn horizontal scrollbar", function()
    local VerticalScrollBar = require("ui/widget/verticalscrollbar")
    finally(function()
      Screen:setDPI(nil)
    end)
    Screen:setDPI(160)

    local sb_w = ScrollableContainer:getScrollbarWidth()
    assert.are.equal(
      VerticalScrollBar.getRequiredWidth({ width = ScrollableContainer.scroll_bar_width }),
      sb_w
    )
    assert.are.equal(
      VerticalScrollBar.getRequiredWidth({ width = 10 }),
      ScrollableContainer:getScrollbarWidth(10)
    )

    local content = createContent(200 - sb_w, 300)
    local container = ScrollableContainer:new({
      width = 200,
      height = 200,
      [1] = content,
    })
    container:initState()

    assert.is_not_nil(container._v_scroll_bar)
    assert.is_nil(container._h_scroll_bar)
    assert.are.equal(0, container._max_scroll_offset_x)
    assert.are.equal(200, container._crop_h)
  end)
end)
