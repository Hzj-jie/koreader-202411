describe("MovableContainer widget", function()
  local MovableContainer, Blitbuffer, BD, Device, Geom, Size, Widget, Screen

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    MovableContainer = require("ui/widget/container/movablecontainer")
    Blitbuffer = require("ffi/blitbuffer")
    BD = require("ui/bidi")
    Device = require("device")
    Geom = require("ui/geometry")
    Size = require("ui/size")
    Widget = require("ui/widget/widget")
    Screen = Device.screen
  end)

  it(
    "should initialize with default parameters, ignore_events, and unmovable flag",
    function()
      local inner_widget =
        Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
      local container = MovableContainer:new({
        [1] = inner_widget,
      })

      assert.is_table(container)
      local offset = container:getMovedOffset()
      assert.are.equal(0, offset.x)
      assert.are.equal(0, offset.y)
      assert.is_nil(container.alpha)
      assert.is_not_nil(container.ges_events)
      assert.is_not_nil(container.ges_events.MovableSwipe)

      -- With ignore_events
      local container_ignored = MovableContainer:new({
        [1] = inner_widget,
        ignore_events = {
          "touch",
          "swipe",
          "hold",
          "hold_pan",
          "hold_release",
          "pan",
          "pan_release",
        },
      })
      assert.is_nil(container_ignored.ges_events.MovableTouch)
      assert.is_nil(container_ignored.ges_events.MovableSwipe)
      assert.is_nil(container_ignored.ges_events.MovableHold)

      -- With unmovable
      local unmovable = MovableContainer:new({
        [1] = inner_widget,
        unmovable = true,
      })
      assert.is_nil(next(unmovable.ges_events))

      -- When not touch device
      local orig_is_touch = Device.isTouchDevice
      Device.isTouchDevice = function()
        return false
      end
      local non_touch = MovableContainer:new({
        [1] = inner_widget,
      })
      assert.is_nil(next(non_touch.ges_events))
      Device.isTouchDevice = orig_is_touch
    end
  )

  it("should handle setting and resetting moved offset", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
    })

    container:setMovedOffset(Geom:new({ x = 20, y = 30 }))
    local offset = container:getMovedOffset()
    assert.are.equal(20, offset.x)
    assert.are.equal(30, offset.y)

    container:setMovedOffset(nil)
    assert.are.equal(20, container._moved_offset_x)

    container:setMovedOffset(Geom:new({ x = 0, y = 0 }))
    offset = container:getMovedOffset()
    assert.are.equal(0, offset.x)
    assert.are.equal(0, offset.y)
  end)

  it(
    "should handle ensureAnchor under various positioning scenarios",
    function()
      local screen_w = Screen:getWidth()
      local screen_h = Screen:getHeight()

      local inner_widget = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = 50 })
        end,
      })

      -- No anchor
      local c_no_anchor = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
      })
      c_no_anchor:ensureAnchor(10, 10)
      assert.are.equal(0, c_no_anchor._moved_offset_x)

      -- Anchor with room above (standard popup above)
      local c_above = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = Geom:new({ x = 200, y = 300, w = 80, h = 40 }),
      })
      c_above:ensureAnchor(0, 0)
      assert.are.equal(200, c_above._moved_offset_x)
      assert.are.equal(300 - 50, c_above._moved_offset_y)

      -- Anchor with prefers_pop_down function
      local c_pop_down = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = function()
          return Geom:new({ x = 200, y = 300, w = 80, h = 40 }), true
        end,
      })
      c_pop_down:ensureAnchor(0, 0)
      assert.are.equal(200, c_pop_down._moved_offset_x)
      assert.are.equal(300 + 40, c_pop_down._moved_offset_y)

      -- Anchor near top (no room above, room below)
      local c_below = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = Geom:new({ x = 50, y = 10, w = 80, h = 40 }),
      })
      c_below:ensureAnchor(0, 0)
      assert.are.equal(50, c_below._moved_offset_x)
      assert.are.equal(10 + 40, c_below._moved_offset_y)

      -- Anchor clamped horizontally to left < 0 and right > screen_w
      local c_left_clamp = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = Geom:new({ x = -20, y = 200, w = 80, h = 40 }),
      })
      c_left_clamp:ensureAnchor(0, 0)
      assert.are.equal(0, c_left_clamp._moved_offset_x)

      local c_right_clamp = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = Geom:new({ x = screen_w - 50, y = 200, w = 80, h = 40 }),
      })
      c_right_clamp:ensureAnchor(0, 0)
      assert.are.equal(screen_w - 100, c_right_clamp._moved_offset_x)

      -- RTL layout
      local orig_mirrored = BD.mirroredUILayout
      BD.mirroredUILayout = function()
        return true
      end
      local c_rtl = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = Geom:new({ x = 200, y = 300, w = 80, h = 40 }),
      })
      c_rtl:ensureAnchor(0, 0)
      assert.are.equal(200 + 80 - 100, c_rtl._moved_offset_x)
      BD.mirroredUILayout = orig_mirrored

      -- Insufficient room above and below: h_remaining_if_above >= h_remaining_if_below
      local big_widget = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = screen_h }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = screen_h })
        end,
      })
      local c_tight_top = MovableContainer:new({
        [1] = big_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = screen_h }),
        anchor = Geom:new({
          x = 50,
          y = math.floor(screen_h / 2),
          w = 80,
          h = math.floor(screen_h / 2),
        }),
      })
      c_tight_top:ensureAnchor(0, 0)
      assert.are.equal(0, c_tight_top._moved_offset_y)

      -- Insufficient room above and below: h_remaining_if_above < h_remaining_if_below
      local c_tight_bottom = MovableContainer:new({
        [1] = big_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = screen_h }),
        anchor = Geom:new({ x = 50, y = 10, w = 80, h = 10 }),
      })
      c_tight_bottom:ensureAnchor(0, 0)
      assert.are.equal(screen_h - screen_h, c_tight_bottom._moved_offset_y)

      -- boxesAnchor helper
      assert.is_nil(MovableContainer.boxesAnchor(nil))
      assert.is_nil(MovableContainer.boxesAnchor({}))
      local pad = Size.padding.small
      local boxes_anchor, prefers_down = MovableContainer.boxesAnchor({
        Geom:new({ x = 20, y = 100, w = 80, h = 20 }),
        Geom:new({ x = 10, y = 125, w = 90, h = 25 }),
      })
      assert.is_true(prefers_down)
      assert.is_nil(boxes_anchor.x)
      assert.are.equal(100 - pad, boxes_anchor.y)
      assert.are.equal(50 + 2 * pad, boxes_anchor.h)

      -- x == nil preserves parent centering in both LTR and RTL layouts
      local c_centered_x = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 100, w = 80, h = 20 }),
          })
        end,
      })
      c_centered_x:ensureAnchor(150, 200)
      assert.are.equal(0, c_centered_x._moved_offset_x)
      assert.are.equal(120 + pad - 200, c_centered_x._moved_offset_y)

      local orig_mirrored_x = BD.mirroredUILayout
      BD.mirroredUILayout = function()
        return true
      end
      c_centered_x:ensureAnchor(150, 200)
      BD.mirroredUILayout = orig_mirrored_x
      assert.are.equal(0, c_centered_x._moved_offset_x)

      -- Custom anchor_min_y / anchor_max_y bounds
      -- Above fits in [0, 45] on screen, but not inside [anchor_min_y=40, ...], so goes below
      local c_min_y = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor_min_y = 40,
        anchor_max_y = 500,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 45, w = 80, h = 10 }),
          })
        end,
      })
      c_min_y:ensureAnchor(150, 200)
      assert.are.equal(55 + pad - 200, c_min_y._moved_offset_y)

      -- Below would fit before screen_h, but exceeds anchor_max_y=500, so flips above
      local c_max_y = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor_min_y = 40,
        anchor_max_y = 500,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 450, w = 80, h = 20 }),
          })
        end,
      })
      c_max_y:ensureAnchor(150, 200)
      assert.are.equal(450 - pad - 50 - 200, c_max_y._moved_offset_y)

      -- Neither fits inside [anchor_min_y, anchor_max_y]: picks larger side & clamps to min_y
      local tall_widget = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 300 }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = 300 })
        end,
      })
      local c_bounds_above = MovableContainer:new({
        [1] = tall_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 300 }),
        anchor_min_y = 40,
        anchor_max_y = 400,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 260, w = 80, h = 120 }),
          })
        end,
      })
      c_bounds_above:ensureAnchor(150, 50)
      assert.are.equal(40 - 50, c_bounds_above._moved_offset_y)

      local c_bounds_below = MovableContainer:new({
        [1] = tall_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 300 }),
        anchor_min_y = 40,
        anchor_max_y = 400,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 45, w = 80, h = 120 }),
          })
        end,
      })
      c_bounds_below:ensureAnchor(150, 50)
      assert.are.equal(400 - 300 - 50, c_bounds_below._moved_offset_y)

      local oversized_widget = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 400 }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = 400 })
        end,
      })
      local c_bounds_clamp = MovableContainer:new({
        [1] = oversized_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 400 }),
        anchor_min_y = 40,
        anchor_max_y = 300,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 45, w = 80, h = 120 }),
          })
        end,
      })
      c_bounds_clamp:ensureAnchor(150, 50)
      assert.are.equal(40 - 50, c_bounds_clamp._moved_offset_y)
    end
  )

  it(
    "should clamp ensureAnchor top against anchor_max_y while keeping top at anchor_min_y on overflow",
    function()
      local inner_widget = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = 50 })
        end,
      })
      local c_below_max = MovableContainer:new({
        [1] = inner_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        anchor_min_y = 40,
        anchor_max_y = 500,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 530, w = 80, h = 20 }),
          })
        end,
      })
      c_below_max:ensureAnchor(150, 200)
      assert.are.equal(500 - 50 - 200, c_below_max._moved_offset_y)

      local oversized_widget = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 400 }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = 400 })
        end,
      })
      local c_oversized = MovableContainer:new({
        [1] = oversized_widget,
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 400 }),
        anchor_min_y = 40,
        anchor_max_y = 300,
        anchor = function()
          return MovableContainer.boxesAnchor({
            Geom:new({ x = 10, y = 530, w = 80, h = 20 }),
          })
        end,
      })
      c_oversized:ensureAnchor(150, 50)
      assert.are.equal(40 - 50, c_oversized._moved_offset_y)
    end
  )

  it(
    "should paint to target blitbuffer with and without alpha and handle compose_bb cache lifecycle",
    function()
      local painted_target = nil
      local painted_x, painted_y = nil, nil
      local child = Widget:new({
        dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
        getSize = function()
          return Geom:new({ x = 0, y = 0, w = 100, h = 50 })
        end,
        paintTo = function(self, target_bb, x, y)
          painted_target = target_bb
          painted_x = x
          painted_y = y
        end,
      })

      -- Nil child
      local empty_container = MovableContainer:new({})
      empty_container:paintTo(nil, 0, 0)

      -- Without alpha, with anchor
      local container = MovableContainer:new({
        [1] = child,
        anchor = Geom:new({ x = 200, y = 200, w = 50, h = 30 }),
      })
      local target_bb = Blitbuffer.new(400, 400)
      container:paintTo(target_bb, 0, 0)
      assert.is_true(container._anchor_ensured)
      assert.are.equal(target_bb, painted_target)
      assert.are.equal(200, painted_x)

      -- Dirty region calculation
      local dirty = container:dirtyRegion()
      assert.are.equal(200, dirty.x)

      -- With alpha
      local container_alpha = MovableContainer:new({
        [1] = child,
        alpha = 0.7,
        dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }),
      })
      container_alpha:paintTo(target_bb, 10, 10)
      assert.is_not_nil(container_alpha.compose_bb)
      assert.are.equal(400, container_alpha.compose_bb:getWidth())
      assert.are.equal(400, container_alpha.compose_bb:getHeight())
      assert.are.equal(container_alpha.compose_bb, painted_target)

      -- Resizing target blitbuffer forces compose_bb re-creation
      local target_bb_large = Blitbuffer.new(600, 600)
      container_alpha:paintTo(target_bb_large, 10, 10)
      assert.are.equal(600, container_alpha.compose_bb:getWidth())
      assert.are.equal(600, container_alpha.compose_bb:getHeight())

      -- onClose frees compose_bb
      container_alpha:onClose()
      assert.is_nil(container_alpha.compose_bb)

      target_bb:free()
      target_bb_large:free()
    end
  )

  it(
    "should handle _moveBy boundary constraints and hold alpha toggles",
    function()
      local screen_w = Screen:getWidth()
      local screen_h = Screen:getHeight()

      local child = Widget:new({
        dimen = Geom:new({ x = 50, y = 50, w = 100, h = 50 }),
        getSize = function()
          return Geom:new({ x = 50, y = 50, w = 100, h = 50 })
        end,
      })
      local container = MovableContainer:new({
        [1] = child,
      })
      local bb = Blitbuffer.new(screen_w, screen_h)
      finally(function()
        bb:free()
      end)

      assert.has_error(function()
        container:_moveBy(10, 10, false)
      end)
      container:paintTo(bb, 50, 50)

      -- Unconstrained move
      container:_moveBy(25, 35, false)
      assert.are.equal(25, container._moved_offset_x)
      assert.are.equal(35, container._moved_offset_y)
      assert.are.equal(50, container:getSize().x)
      assert.are.equal(50, container:getSize().y)
      assert.are.equal(75, container:getMovedDimen().x)
      assert.are.equal(85, container:getMovedDimen().y)

      -- Move with restrict_to_screen exceeding top-left
      container:_moveBy(-200, -200, true)
      assert.are.equal(-50, container._moved_offset_x)
      assert.are.equal(-50, container._moved_offset_y)

      -- Move with restrict_to_screen exceeding bottom-right
      container:_moveBy(screen_w * 2, screen_h * 2, true)
      assert.are.equal(screen_w - 50 - 100, container._moved_offset_x)
      assert.are.equal(screen_h - 50 - 50, container._moved_offset_y)

      -- Hold with no move while moved -> resets position
      container:_moveBy()
      assert.are.equal(0, container._moved_offset_x)
      assert.are.equal(0, container._moved_offset_y)

      -- Hold with no move while unmoved -> toggles alpha
      container:_moveBy()
      assert.are.equal(0.6, container.alpha)
      container:_moveBy()
      assert.is_nil(container.alpha)
    end
  )

  it("should handle all 8 directions in onMovableSwipe", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 100, y = 100, w = 100, h = 100 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
    })
    local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
    finally(function()
      bb:free()
    end)
    container:paintTo(bb, 100, 100)

    -- Unpainted container returns nil from getMovedDimen() even after getSize() and dirtyRegion().
    local unpainted = MovableContainer:new({ [1] = inner_widget })
    unpainted:getSize()
    unpainted:dirtyRegion()
    assert.is_nil(unpainted:getMovedDimen())
    assert.is_false(
      unpainted:onMovableSwipe(nil, { pos = Geom:new({ x = 10, y = 10 }) })
    )

    -- Swipe outside container
    assert.is_false(container:onMovableSwipe(nil, {
      pos = Geom:new({ x = 10, y = 10 }),
      direction = "east",
      distance = 20,
    }))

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
      container:setMovedOffset(Geom:new({ x = 0, y = 0 }))
      local res = container:onMovableSwipe(nil, {
        pos = Geom:new({ x = 120, y = 120 }),
        direction = dir,
        distance = 30,
      })
      assert.is_true(res)
    end
  end)

  it(
    "should handle onMovableTouch, onMovableHold, onMovableHoldPan, and onMovableHoldRelease",
    function()
      local inner_widget =
        Widget:new({ dimen = Geom:new({ x = 100, y = 100, w = 100, h = 100 }) })
      local container = MovableContainer:new({
        [1] = inner_widget,
      })
      local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
      finally(function()
        bb:free()
      end)
      container:paintTo(bb, 100, 100)

      -- Unpainted container returns false even after getSize().
      local unpainted = MovableContainer:new({ [1] = inner_widget })
      unpainted:getSize()
      assert.is_false(
        unpainted:onMovableTouch(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(
        unpainted:onMovableHold(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(
        unpainted:onMovableHoldPan(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(
        unpainted:onMovableHoldRelease(
          nil,
          { pos = Geom:new({ x = 10, y = 10 }) }
        )
      )

      -- Touch inside and outside
      assert.is_false(
        container:onMovableTouch(nil, { pos = Geom:new({ x = 120, y = 120 }) })
      )
      assert.is_true(container._touch_pre_pan_was_inside)
      assert.is_false(
        container:onMovableTouch(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(container._touch_pre_pan_was_inside)

      -- Hold inside and outside
      assert.is_false(
        container:onMovableHold(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(container._moving)
      assert.is_true(
        container:onMovableHold(nil, { pos = Geom:new({ x = 120, y = 120 }) })
      )
      assert.is_true(container._moving)

      -- HoldPan
      assert.is_true(
        container:onMovableHoldPan(
          nil,
          { pos = Geom:new({ x = 150, y = 150 }) }
        )
      )

      -- HoldRelease with large movement
      assert.is_true(
        container:onMovableHoldRelease(
          nil,
          { pos = Geom:new({ x = 160, y = 170 }) }
        )
      )
      assert.are.equal(40, container._moved_offset_x)
      assert.are.equal(50, container._moved_offset_y)

      -- HoldRelease without moving or prior touch
      assert.is_false(
        container:onMovableHoldRelease(
          nil,
          { pos = Geom:new({ x = 160, y = 170 }) }
        )
      )

      -- HoldRelease with missing relative start coordinates
      container._moving = true
      container._move_relative_x = nil
      assert.is_false(
        container:onMovableHoldRelease(
          nil,
          { pos = Geom:new({ x = 160, y = 170 }) }
        )
      )
      container:resetEventState()

      -- HoldPan with _touch_pre_pan_was_inside
      container._touch_pre_pan_was_inside = true
      assert.is_true(
        container:onMovableHoldPan(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(container._touch_pre_pan_was_inside)
      assert.is_true(container._moving)
      container:resetEventState()

      -- HoldPan outside without moving
      assert.is_false(
        container:onMovableHoldPan(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
    end
  )

  it(
    "should handle onMovablePan, onMovablePanRelease, and resetEventState",
    function()
      local inner_widget =
        Widget:new({ dimen = Geom:new({ x = 100, y = 100, w = 100, h = 100 }) })
      local container = MovableContainer:new({
        [1] = inner_widget,
      })
      local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
      finally(function()
        bb:free()
      end)
      container:paintTo(bb, 100, 100)

      -- Unpainted container returns false even after getSize().
      local unpainted = MovableContainer:new({ [1] = inner_widget })
      unpainted:getSize()
      assert.is_false(
        unpainted:onMovablePan(nil, { pos = Geom:new({ x = 10, y = 10 }) })
      )
      assert.is_false(
        unpainted:onMovablePanRelease(
          nil,
          { pos = Geom:new({ x = 10, y = 10 }) }
        )
      )

      -- Pan outside without prior touch or moving
      assert.is_false(container:onMovablePan(nil, {
        pos = Geom:new({ x = 10, y = 10 }),
        relative = Geom:new({ x = 5, y = 5 }),
      }))

      -- Pan inside
      assert.is_true(container:onMovablePan(nil, {
        pos = Geom:new({ x = 120, y = 120 }),
        relative = Geom:new({ x = 15, y = 25 }),
      }))
      assert.is_true(container._moving)
      assert.are.equal(15, container._move_relative_x)
      assert.are.equal(25, container._move_relative_y)

      -- PanRelease
      assert.is_true(container:onMovablePanRelease(nil, {}))
      assert.is_false(container._moving)
      assert.are.equal(15, container._moved_offset_x)
      assert.are.equal(25, container._moved_offset_y)

      -- PanRelease when not moving
      assert.is_false(container:onMovablePanRelease(nil, {}))

      -- resetEventState
      container._touch_pre_pan_was_inside = true
      container._moving = true
      container:resetEventState()
      assert.is_false(container._touch_pre_pan_was_inside)
      assert.is_false(container._moving)
    end
  )

  describe("Defect verifications", function()
    it("handles onMovableHold testing moved dimen at moved position", function()
      local inner_widget = Widget:new({
        dimen = Geom:new({ x = 100, y = 100, w = 100, h = 100 }),
      })
      local container = MovableContainer:new({
        [1] = inner_widget,
      })
      local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
      finally(function()
        bb:free()
      end)
      container:paintTo(bb, 100, 100)
      container:setMovedOffset(Geom:new({ x = 200, y = 200 }))

      local inside_moved_pos = Geom:new({ x = 350, y = 350 })
      assert.is_true(container:onMovableHold(nil, { pos = inside_moved_pos }))
    end)

    it(
      "returns false from onMovableHold outside moved area in vacated initial area",
      function()
        local inner_widget = Widget:new({
          dimen = Geom:new({ x = 100, y = 100, w = 100, h = 100 }),
        })
        local container = MovableContainer:new({
          [1] = inner_widget,
        })
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        finally(function()
          bb:free()
        end)
        container:paintTo(bb, 100, 100)
        container:setMovedOffset(Geom:new({ x = 200, y = 200 }))

        local vacated_pos = Geom:new({ x = 150, y = 150 })
        assert.is_false(container:onMovableHold(nil, { pos = vacated_pos }))
      end
    )
  end)

  describe("moved dimen and ButtonDialog tap-outside", function()
    local Blitbuffer, ButtonDialog, Screen, UIManager

    setup(function()
      require("document/canvascontext"):init(require("device"))
      Blitbuffer = require("ffi/blitbuffer")
      ButtonDialog = require("ui/widget/buttondialog")
      Screen = require("device").screen
      UIManager = require("ui/uimanager")
    end)

    it(
      "returns getMovedDimen() nil before paint, keeps getSize() unmoved, and returns moved bounds from dirtyRegion() and getMovedDimen()",
      function()
        local container = MovableContainer:new({
          [1] = Widget:new({
            dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
          }),
        })
        container:getSize()
        container:dirtyRegion()
        assert.is_nil(container:getMovedDimen())

        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        finally(function()
          bb:free()
        end)
        container:paintTo(bb, 200, 300)
        assert.is_not_nil(container:getMovedDimen())
        container:setMovedOffset(Geom:new({ x = -50, y = -150 }))
        assert.are.same(
          Geom:new({ x = 200, y = 300, w = 100, h = 50 }),
          container:getSize()
        )
        local moved = container:getMovedDimen()
        assert.are.same(Geom:new({ x = 150, y = 150, w = 100, h = 50 }), moved)
        assert.are.same(moved, container:dirtyRegion())

        -- Own gesture handlers hit the moved rect and miss the old unmoved rect.
        local old_pos = {
          pos = Geom:new({ x = 250, y = 325, w = 1, h = 1 }),
          relative = { x = 5, y = 5 },
        }
        local new_pos = {
          pos = Geom:new({ x = 175, y = 175, w = 1, h = 1 }),
          relative = { x = 5, y = 5 },
        }
        container:onMovableTouch(nil, old_pos)
        assert.is_false(container._touch_pre_pan_was_inside)
        assert.is_false(container:onMovableHold(nil, old_pos))
        assert.is_false(container:onMovableHoldPan(nil, old_pos))
        assert.is_false(container:onMovablePan(nil, old_pos))

        container:onMovableTouch(nil, new_pos)
        assert.is_true(container._touch_pre_pan_was_inside)
        container:resetEventState()
        assert.is_true(container:onMovableHold(nil, new_pos))
        container:resetEventState()
        assert.is_true(container:onMovableHoldPan(nil, new_pos))
        container:resetEventState()
        assert.is_true(container:onMovablePan(nil, new_pos))
      end
    )

    it(
      "dismisses anchored ButtonDialog when tapping unmoved center and keeps it open on moved border",
      function()
        local bb =
          Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        local closed = false
        local tap_closed = false
        local orig_close = UIManager.close
        UIManager.close = function(_, w)
          closed = true
        end
        finally(function()
          UIManager.close = orig_close
          bb:free()
        end)

        local dialog = ButtonDialog:new({
          buttons = {
            { { text = "A", callback = function() end } },
            { { text = "B", callback = function() end } },
          },
          anchor = Geom:new({ x = 30, y = 10, w = 200, h = 20 }),
          tap_close_callback = function()
            tap_closed = true
          end,
        })
        dialog:paintTo(bb, 0, 0)

        local moved = dialog.movable:getMovedDimen()
        local unmoved = dialog.movable:getSize():copy()
        assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

        -- Tap on the moved dialog's own border (outside unmoved center) keeps it open.
        local moved_border = {
          pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
        }
        assert.is_true(moved_border.pos:notIntersectWith(unmoved))
        assert.is_true(dialog:onTapClose(nil, moved_border))
        assert.is_false(closed)
        assert.is_false(tap_closed)

        -- Tap in the phantom unmoved center (outside moved dialog) closes it.
        local old_center_band = {
          pos = Geom:new({
            x = unmoved.x + 10,
            y = unmoved.y + unmoved.h - 5,
            w = 1,
            h = 1,
          }),
        }
        assert.is_true(old_center_band.pos:notIntersectWith(moved))
        assert.is_true(old_center_band.pos:intersectWith(unmoved))
        assert.is_true(dialog:onTapClose(nil, old_center_band))
        assert.is_true(closed)
        assert.is_true(tap_closed)
      end
    )

    it(
      "dismisses swiped ButtonDialog when tapping old position and keeps it open on moved border",
      function()
        local bb =
          Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        local closed = false
        local orig_close = UIManager.close
        UIManager.close = function()
          closed = true
        end
        finally(function()
          UIManager.close = orig_close
          bb:free()
        end)

        local dialog = ButtonDialog:new({
          buttons = {
            { { text = "A", callback = function() end } },
            { { text = "B", callback = function() end } },
          },
        })
        dialog:paintTo(bb, 0, 0)

        local unmoved = dialog.movable:getSize():copy()
        assert.is_true(dialog.movable:onMovableSwipe(nil, {
          pos = Geom:new({
            x = unmoved.x + 10,
            y = unmoved.y + 10,
            w = 1,
            h = 1,
          }),
          direction = "north",
          distance = 250,
        }))
        dialog:paintTo(bb, 0, 0)

        local moved = dialog.movable:getMovedDimen()
        assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

        -- Tap on moved border stays open.
        local moved_border = {
          pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
        }
        assert.is_true(moved_border.pos:notIntersectWith(unmoved))
        assert.is_true(dialog:onTapClose(nil, moved_border))
        assert.is_false(closed)

        -- Tap in old unmoved area closes dialog.
        local old_area = {
          pos = Geom:new({
            x = unmoved.x + 10,
            y = unmoved.y + unmoved.h - 5,
            w = 1,
            h = 1,
          }),
        }
        assert.is_true(old_area.pos:notIntersectWith(moved))
        assert.is_true(dialog:onTapClose(nil, old_area))
        assert.is_true(closed)
      end
    )

    it("dismisses ButtonDialog on tap before first paint even after getSize without error", function()
      local closed = false
      local orig_close = UIManager.close
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.close = orig_close
      end)

      local dialog = ButtonDialog:new({
        buttons = { { { text = "A", callback = function() end } } },
      })
      dialog.movable:getSize()
      dialog.movable:dirtyRegion()
      assert.is_nil(dialog.movable:getMovedDimen())
      assert.is_true(dialog:onTapClose(nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      }))
      assert.is_true(closed)
    end)

    local function assertMovedDialogTapOutside(
      create_widget,
      get_movable,
      tap_method
    )
      local bb =
        Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
      local closed = false
      local orig_close = UIManager.close
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.close = orig_close
        bb:free()
      end)

      -- Pre-paint tap closes even if getSize() and dirtyRegion() populated dimen.
      local pre_paint = create_widget()
      local pre_movable = get_movable(pre_paint)
      pre_movable:getSize()
      pre_movable:dirtyRegion()
      assert.is_nil(pre_movable:getMovedDimen())
      pre_paint[tap_method](pre_paint, nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      })
      assert.is_true(closed)

      -- Painted + moved dialog: border stays open, phantom unmoved center closes.
      closed = false
      local widget = create_widget()
      widget:paintTo(bb, 0, 0)
      local movable = get_movable(widget)
      local unmoved = movable:getSize():copy()
      assert.is_true(movable:onMovableSwipe(nil, {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + 10,
          w = 1,
          h = 1,
        }),
        direction = "north",
        distance = 250,
      }))
      widget:paintTo(bb, 0, 0)

      local moved = movable:getMovedDimen()
      assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

      local moved_border = {
        pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
      }
      assert.is_true(moved_border.pos:notIntersectWith(unmoved))
      widget[tap_method](widget, nil, moved_border)
      assert.is_false(closed)

      local old_area = {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + unmoved.h - 5,
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(old_area.pos:notIntersectWith(moved))
      assert.is_true(old_area.pos:intersectWith(unmoved))
      widget[tap_method](widget, nil, old_area)
      assert.is_true(closed)
    end

    it("uses moved bounds for ConfirmBox onTapClose", function()
      local ConfirmBox = require("ui/widget/confirmbox")
      assertMovedDialogTapOutside(function()
        return ConfirmBox:new({ text = "Confirm?" })
      end, function(w)
        return w.movable
      end, "onTapClose")
    end)

    it("uses moved bounds for MultiConfirmBox onTapClose", function()
      local MultiConfirmBox = require("ui/widget/multiconfirmbox")
      assertMovedDialogTapOutside(function()
        return MultiConfirmBox:new({ text = "Choose?" })
      end, function(w)
        return w[1][1]
      end, "onTapClose")
    end)

    it("uses moved bounds for TweakInfoWidget onTap", function()
      local ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)

      local best_item
      local function findTweakItem(menu_table)
        for _, item in ipairs(menu_table) do
          if item.tweak_id and item.hold_callback then
            if not best_item or item.tweak_id < best_item.tweak_id then
              best_item = item
            end
          elseif item.sub_item_table then
            findTweakItem(item.sub_item_table)
          end
        end
      end
      findTweakItem(tweak.tweaks_table)
      local tweak_item = assert(best_item)

      local orig_show = UIManager.show
      local shown
      UIManager.show = function(_, w)
        shown = w
      end
      local bb =
        Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
      local closed = false
      local orig_close = UIManager.close
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.show = orig_show
        UIManager.close = orig_close
        bb:free()
      end)

      local function createInfoWidget()
        shown = nil
        tweak_item.hold_callback({})
        return assert(shown)
      end

      -- Pre-paint tap outside css_frame closes without crashing.
      local pre_paint = createInfoWidget()
      pre_paint.movable:getSize()
      pre_paint.movable:dirtyRegion()
      assert.is_nil(pre_paint.movable:getMovedDimen())
      local pre_paint_pos = Geom:new({ x = 590, y = 790, w = 1, h = 1 })
      assert.is_true(pre_paint_pos:notIntersectWith(pre_paint.css_frame.dimen))
      assert.is_true(pre_paint:onTap(nil, { pos = pre_paint_pos }))
      assert.is_true(closed)

      -- Painted + moved dialog: border stays open, unmoved center closes.
      closed = false
      local info = createInfoWidget()
      info:paintTo(bb, 0, 0)
      local unmoved = info.movable:getSize():copy()
      assert.is_true(info.movable:onMovableSwipe(nil, {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + 10,
          w = 1,
          h = 1,
        }),
        direction = "north",
        distance = 250,
      }))
      info:paintTo(bb, 0, 0)

      local moved = info.movable:getMovedDimen()
      assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

      local moved_border = {
        pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
      }
      assert.is_true(moved_border.pos:notIntersectWith(unmoved))
      assert.is_true(moved_border.pos:notIntersectWith(info.css_frame.dimen))
      assert.is_false(info:onTap(nil, moved_border))
      assert.is_false(closed)

      local old_area = {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + unmoved.h - 5,
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(old_area.pos:notIntersectWith(moved))
      assert.is_true(old_area.pos:intersectWith(unmoved))
      assert.is_true(info:onTap(nil, old_area))
      assert.is_true(closed)
    end)

    it("uses moved bounds for VocabBuilder WordInfoDialog onTap", function()
      local DataStorage = require("datastorage")
      local db_location = DataStorage:getSettingsDir()
        .. "/vocabulary_builder.sqlite3"
      local DB = require("plugins/vocabbuilder.koplugin/db")
      local VocabBuilder = require("plugins/vocabbuilder.koplugin/main")
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      local bb =
        Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
      local shown
      local closed = false
      UIManager.show = function(_, w)
        shown = w
      end
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.show = orig_show
        UIManager.close = orig_close
        bb:free()
        os.remove(db_location)
      end)

      os.remove(db_location)
      DB:init()
      DB:insertOrUpdate({
        word = "testword",
        book_title = "Test Book",
        time = os.time() - 100,
        due_time = os.time() - 100,
        prev_context = "prefix ",
        next_context = " suffix",
        highlight = "testword",
      })
      local builder = VocabBuilder:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      builder:onShowVocabBuilder()
      local item_widget
      for _, entry in ipairs(builder.widget.main_content) do
        if entry.showMore then
          item_widget = entry
          break
        end
      end
      assert.is_not_nil(item_widget)

      local function createWordInfo()
        shown = nil
        item_widget:showMore()
        return assert(shown)
      end

      -- Pre-paint tap closes without crashing.
      local pre_paint = createWordInfo()
      pre_paint[1][1]:getSize()
      pre_paint[1][1]:dirtyRegion()
      assert.is_nil(pre_paint[1][1]:getMovedDimen())
      assert.is_true(pre_paint:onTap(nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      }))
      assert.is_true(closed)

      -- Painted + moved dialog: border stays open, unmoved center closes.
      closed = false
      local word_info = createWordInfo()
      word_info:paintTo(bb, 0, 0)
      local movable = word_info[1][1]
      local unmoved = movable:getSize():copy()
      assert.is_true(movable:onMovableSwipe(nil, {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + 10,
          w = 1,
          h = 1,
        }),
        direction = "north",
        distance = 250,
      }))
      word_info:paintTo(bb, 0, 0)

      local moved = movable:getMovedDimen()
      assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

      local moved_border = {
        pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
      }
      assert.is_true(moved_border.pos:notIntersectWith(unmoved))
      word_info:onTap(nil, moved_border)
      assert.is_false(closed)

      local old_area = {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + unmoved.h - 5,
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(old_area.pos:notIntersectWith(moved))
      assert.is_true(old_area.pos:intersectWith(unmoved))
      assert.is_true(word_info:onTap(nil, old_area))
      assert.is_true(closed)
    end)
  end)

  describe("moved refresh regions", function()
    local UIManager

    setup(function()
      require("document/canvascontext"):init(require("device"))
      UIManager = require("ui/uimanager")
    end)

    local function assertShowCloseMovedRefresh(create_widget, get_movable)
      local scheduled = {}
      local orig_schedule = UIManager.scheduleRefresh
      local orig_show = UIManager.show
      local widget
      UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
        table.insert(scheduled, { mode = mode, region = region })
        return orig_schedule(self_uim, mode, region, dither)
      end
      finally(function()
        UIManager.scheduleRefresh = orig_schedule
        UIManager.show = orig_show
        if widget then
          UIManager:close(widget)
        end
        UIManager:clearRenderStack()
      end)

      UIManager:clearRenderStack()
      widget = create_widget()
      local movable = get_movable(widget)
      movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))

      scheduled = {}
      UIManager:show(widget)
      UIManager:_repaintDirtyWidgets()
      UIManager:_refreshScreen()

      local moved = movable:getMovedDimen()
      local unmoved = movable:getSize():copy()
      assert.is_not_nil(moved)
      assert.are_not.same(unmoved, moved)
      local found_show = false
      for _, call in ipairs(scheduled) do
        if
          call.region
          and call.region.x == moved.x
          and call.region.y == moved.y
          and call.region.w == moved.w
          and call.region.h == moved.h
        then
          found_show = true
        end
        assert.are_not.same(unmoved, call.region)
      end
      assert.is_true(found_show)

      -- Move again before close and assert onClose refreshes the new moved rect.
      movable:setMovedOffset(Geom:new({ x = 0, y = -180 }))
      UIManager:clearRenderStack()
      scheduled = {}
      UIManager:close(widget)
      widget = nil
      UIManager:_refreshScreen()

      local moved_close = movable:getMovedDimen()
      assert.are_not.same(unmoved, moved_close)
      local found_close = false
      for _, call in ipairs(scheduled) do
        if
          call.region
          and call.region.x == moved_close.x
          and call.region.y == moved_close.y
          and call.region.w == moved_close.w
          and call.region.h == moved_close.h
        then
          found_close = true
        end
        assert.are_not.same(unmoved, call.region)
      end
      assert.is_true(found_close)
    end

    it("refreshes moved region for ConfirmBox onShow and onClose", function()
      local ConfirmBox = require("ui/widget/confirmbox")
      assertShowCloseMovedRefresh(function()
        return ConfirmBox:new({ text = "Confirm refresh?" })
      end, function(w)
        return w.movable
      end)
    end)

    it(
      "refreshes moved region for MultiConfirmBox onShow and onClose",
      function()
        local MultiConfirmBox = require("ui/widget/multiconfirmbox")
        assertShowCloseMovedRefresh(function()
          return MultiConfirmBox:new({ text = "Choose refresh?" })
        end, function(w)
          return w[1][1]
        end)
      end
    )

    it(
      "refreshes moved region for TweakInfoWidget onShow and onClose",
      function()
        local ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
        local mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = require("luasettings"):extend({
            data = {},
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          }),
        }
        local tweak = ReaderStyleTweak:new({ ui = mock_ui })
        tweak:onReadSettings(mock_ui.doc_settings)

        local best_item
        local function findTweakItem(menu_table)
          for _, item in ipairs(menu_table) do
            if item.tweak_id and item.hold_callback then
              if not best_item or item.tweak_id < best_item.tweak_id then
                best_item = item
              end
            elseif item.sub_item_table then
              findTweakItem(item.sub_item_table)
            end
          end
        end
        findTweakItem(tweak.tweaks_table)
        local tweak_item = assert(best_item)

        assertShowCloseMovedRefresh(function()
          local orig_show = UIManager.show
          local shown
          UIManager.show = function(_, w)
            shown = w
          end
          tweak_item.hold_callback({})
          UIManager.show = orig_show
          return assert(shown)
        end, function(w)
          return w.movable
        end)
      end
    )

    it(
      "refreshes moved region for VocabBuilder WordInfoDialog onShow and onClose",
      function()
        local DataStorage = require("datastorage")
        local db_location = DataStorage:getSettingsDir()
          .. "/vocabulary_builder.sqlite3"
        local DB = require("plugins/vocabbuilder.koplugin/db")
        local VocabBuilder = require("plugins/vocabbuilder.koplugin/main")
        local orig_schedule = UIManager.scheduleRefresh
        local orig_show = UIManager.show
        local widget
        local builder
        local set_dirty_spy
        local scheduled = {}
        finally(function()
          if set_dirty_spy then
            set_dirty_spy:revert()
          end
          UIManager.scheduleRefresh = orig_schedule
          UIManager.show = orig_show
          if widget then
            UIManager:close(widget)
          end
          if
            builder
            and builder.widget
            and UIManager:isWindowWidget(builder.widget)
          then
            UIManager:close(builder.widget)
          end
          UIManager:clearRenderStack()
          os.remove(db_location)
        end)

        os.remove(db_location)
        DB:init()
        DB:insertOrUpdate({
          word = "refreshword",
          book_title = "Test Book",
          time = os.time() - 100,
          due_time = os.time() - 100,
          prev_context = "prefix ",
          next_context = " suffix",
          highlight = "refreshword",
        })
        builder = VocabBuilder:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        local shown
        UIManager.show = function(_, w)
          shown = w
        end
        builder:onShowVocabBuilder()
        local item_widget
        for _, entry in ipairs(builder.widget.main_content) do
          if entry.showMore then
            item_widget = entry
            break
          end
        end
        assert.is_not_nil(item_widget)
        shown = nil
        item_widget:showMore()
        UIManager.show = orig_show
        widget = assert(shown)

        UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
          table.insert(scheduled, { mode = mode, region = region })
          return orig_schedule(self_uim, mode, region, dither)
        end

        UIManager:clearRenderStack()
        local movable = widget[1][1]
        movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
        set_dirty_spy = spy.on(UIManager, "setDirty")
        UIManager:show(widget)
        assert.spy(set_dirty_spy).was_called_with(
          match.is_ref(UIManager),
          match.is_ref(widget),
          match.is_function()
        )
        UIManager:_repaintDirtyWidgets()
        scheduled = {}
        UIManager:_refreshScreen()

        local moved = movable:getMovedDimen()
        local unmoved = movable:getSize():copy()
        local found_show = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved then
            found_show = true
          end
          assert.are_not.same(unmoved, call.region)
        end
        assert.is_true(found_show)

        movable:setMovedOffset(Geom:new({ x = 0, y = -180 }))
        UIManager:clearRenderStack()
        scheduled = {}
        UIManager:close(widget)
        widget = nil
        UIManager:_refreshScreen()

        local moved_close = movable:getMovedDimen()
        local found_close = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved_close then
            found_close = true
          end
          assert.are_not.same(unmoved, call.region)
        end
        assert.is_true(found_close)
      end
    )

    it("refreshes moved region for KeyboardLayoutDialog onClose", function()
      local KeyboardLayoutDialog = require("ui/widget/keyboardlayoutdialog")
      local orig_layouts = G_reader_settings:read("keyboard_layouts")
      local orig_schedule = UIManager.scheduleRefresh
      local scheduled = {}
      local dialog
      finally(function()
        UIManager.scheduleRefresh = orig_schedule
        if dialog then
          UIManager:close(dialog)
        end
        UIManager:clearRenderStack()
        if orig_layouts ~= nil then
          G_reader_settings:save("keyboard_layouts", orig_layouts)
        else
          G_reader_settings:delete("keyboard_layouts")
        end
      end)

      G_reader_settings:save("keyboard_layouts", { "en_US" })
      dialog = KeyboardLayoutDialog:new({
        parent = {
          keyboard = {
            lang_to_keyboard_layout = { en_US = {} },
            getKeyboardLayout = function()
              return "en_US"
            end,
          },
        },
        keyboard_state = {},
      })
      dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
      UIManager:show(dialog)
      UIManager:_repaintDirtyWidgets()
      UIManager:clearRenderStack()

      UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
        table.insert(scheduled, { mode = mode, region = region })
        return orig_schedule(self_uim, mode, region, dither)
      end
      UIManager:close(dialog)
      local movable = dialog.movable
      dialog = nil
      UIManager:_refreshScreen()

      local moved = movable:getMovedDimen()
      local unmoved = movable:getSize():copy()
      local found = false
      for _, call in ipairs(scheduled) do
        if call.region and call.region == moved then
          found = true
        end
        assert.are_not.same(unmoved, call.region)
      end
      assert.is_true(found)
    end)

    it(
      "refreshes moved region for ScrollHtmlWidget alpha reset on scrollToRatio and scrollText",
      function()
        local CenterContainer = require("ui/widget/container/centercontainer")
        local Screen = require("device").screen
        local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
        local WidgetContainer = require("ui/widget/container/widgetcontainer")
        local orig_schedule = UIManager.scheduleRefresh
        local scheduled = {}
        local dialog
        finally(function()
          UIManager.scheduleRefresh = orig_schedule
          if dialog then
            UIManager:close(dialog)
          end
          UIManager:clearRenderStack()
        end)

        dialog = WidgetContainer:new({ dimen = Screen:getSize() })
        local scroll = ScrollHtmlWidget:new({
          html_body = string.rep("<p>Paragraph line for scrolling.</p>", 80),
          width = 300,
          height = 120,
          dialog = dialog,
        })
        assert.is_true(scroll.htmlbox_widget.page_count >= 3)
        dialog.movable = MovableContainer:new({
          alpha = 0.7,
          scroll,
        })
        dialog[1] = CenterContainer:new({
          dimen = Screen:getSize(),
          dialog.movable,
        })
        dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
        UIManager:show(dialog)
        UIManager:_repaintDirtyWidgets()
        UIManager:clearRenderStack()

        UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
          table.insert(scheduled, { mode = mode, region = region })
          return orig_schedule(self_uim, mode, region, dither)
        end

        local moved = dialog.movable:getMovedDimen()
        local unmoved = dialog.movable:getSize():copy()
        assert.are_not.same(unmoved, moved)

        -- scrollToRatio alpha reset
        dialog.movable.alpha = 0.7
        scheduled = {}
        scroll:scrollToRatio(0.5)
        UIManager:_refreshScreen()
        local found_ratio = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved then
            found_ratio = true
          end
          assert.are_not.same(unmoved, call.region)
        end
        assert.is_true(found_ratio)

        -- scrollText alpha reset
        dialog.movable.alpha = 0.7
        UIManager:clearRenderStack()
        scheduled = {}
        scroll:scrollText(1)
        UIManager:_refreshScreen()
        local found_text = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved then
            found_text = true
          end
          assert.are_not.same(unmoved, call.region)
        end
        assert.is_true(found_text)
      end
    )

    it(
      "refreshes moved region for CalculatorSettingsDialog onClose",
      function()
        local Calculator = require("plugins/calculator.koplugin/main")
        local CalculatorSettingsDialog =
          require("plugins/calculator.koplugin/calculatorsettingsdialog")
        local calc = Calculator:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        assertShowCloseMovedRefresh(function()
          return CalculatorSettingsDialog:new({ parent = calc })
        end, function(w)
          return w.movable
        end)
      end
    )

    it("refreshes moved region for CalculatorUnitsDialog onClose", function()
      local Calculator = require("plugins/calculator.koplugin/main")
      local CalculatorUnitsDialog =
        require("plugins/calculator.koplugin/calculatorunitsdialog")
      local calc = Calculator:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      assertShowCloseMovedRefresh(function()
        return CalculatorUnitsDialog:new({
          parent = calc,
          units = { { "cm", 0.01 }, { "inch", 254 } },
        })
      end, function(w)
        return w.movable
      end)
    end)

    it(
      "refreshes moved region for Trapper:info fast_refresh",
      function()
        local MockTime = require("mock_time")
        local Screen = require("device").screen
        local Trapper = require("ui/trapper")
        local orig_refreshUI = Screen.refreshUI
        MockTime:install()
        finally(function()
          Screen.refreshUI = orig_refreshUI
          MockTime:uninstall()
          if
            Trapper.current_widget
            and UIManager:isWindowWidget(Trapper.current_widget)
          then
            UIManager:close(Trapper.current_widget)
          end
          Trapper.current_widget = nil
          UIManager:clearRenderStack()
        end)

        local refreshed_rect
        local done = false
        local unmoved
        Screen.refreshUI = function(self_scr, x, y, w, h)
          refreshed_rect = Geom:new({ x = x, y = y, w = w, h = h })
          return orig_refreshUI(self_scr, x, y, w, h)
        end

        assert.is_true(Trapper:wrap(function()
          assert.is_true(Trapper:info("First status message"))
          assert.is_not_nil(Trapper.current_widget)
          Trapper.current_widget.movable:setMovedOffset(
            Geom:new({ x = 0, y = -120 })
          )
          Trapper.current_widget:paintTo(Screen.bb, 0, 0)
          UIManager:_repaintDirtyWidgets()
          unmoved = Trapper.current_widget.movable:getSize():copy()
          assert.is_true(Trapper:info("Second status message", true))
          done = true
        end))

        MockTime:increase(0.2)
        UIManager:handleInput()

        assert.is_true(done)
        local moved = Trapper.current_widget.movable:getMovedDimen()
        unmoved = Trapper.current_widget.movable:getSize():copy()
        assert.are_not.same(unmoved, moved)
        assert.are.same(moved, refreshed_rect)
        assert.are_not.same(unmoved, refreshed_rect)
      end
    )

    it(
      "refreshes both vacated old rect and moved new rect across _moveBy and repaint",
      function()
        local CenterContainer = require("ui/widget/container/centercontainer")
        local Screen = require("device").screen
        local scheduled = {}
        local orig_schedule = UIManager.scheduleRefresh
        local movable = MovableContainer:new({
          Widget:new({ dimen = Geom:new({ w = 120, h = 80 }) }),
        })
        local win = CenterContainer:new({
          dimen = Screen:getSize(),
          movable,
        })
        finally(function()
          UIManager.scheduleRefresh = orig_schedule
          if UIManager:isWindowWidget(win) then
            UIManager:close(win)
          end
          UIManager:clearRenderStack()
        end)

        UIManager:clearRenderStack()
        UIManager:show(win)
        UIManager:forceRepaint()

        local old_rect = movable:getSize():copy()
        UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
          if region then
            table.insert(scheduled, region:copy())
          end
          return orig_schedule(self_uim, mode, region, dither)
        end

        assert.is_true(movable:onMovableSwipe(nil, {
          pos = Geom:new({
            x = old_rect.x + 10,
            y = old_rect.y + 10,
            w = 1,
            h = 1,
          }),
          direction = "north",
          distance = 120,
        }))
        UIManager:forceRepaint()

        local new_rect = movable:dirtyRegion()
        assert.are.same(new_rect, movable:getMovedDimen())
        assert.are.same(old_rect, movable:getSize())
        assert.are.equal(old_rect.y - 120, new_rect.y)

        local saw_old, saw_new = false, false
        for _, rect in ipairs(scheduled) do
          if rect == old_rect then
            saw_old = true
          end
          if rect == new_rect then
            saw_new = true
          end
        end
        assert.is_true(saw_old)
        assert.is_true(saw_new)
      end
    )

    it(
      "returns screen bounds from getSize() and movable covered bounds from dirtyRegion() across all movable dialogs",
      function()
        local Screen = require("device").screen
        local ConfirmBox = require("ui/widget/confirmbox")
        local InfoMessage = require("ui/widget/infomessage")
        local MultiConfirmBox = require("ui/widget/multiconfirmbox")
        local TextViewer = require("ui/widget/textviewer")
        local OpenWithDialog = require("ui/widget/openwithdialog")
        local KeyboardLayoutDialog = require("ui/widget/keyboardlayoutdialog")
        local Calculator = require("plugins/calculator.koplugin/main")
        local CalculatorSettingsDialog =
          require("plugins/calculator.koplugin/calculatorsettingsdialog")
        local CalculatorUnitsDialog =
          require("plugins/calculator.koplugin/calculatorunitsdialog")
        local CalculatorConvertDialog =
          require("plugins/calculator.koplugin/calculatorconvertdialog")
        local DataStorage = require("datastorage")
        local DB = require("plugins/vocabbuilder.koplugin/db")
        local VocabBuilder = require("plugins/vocabbuilder.koplugin/main")
        local ReaderStyleTweak =
          require("apps/reader/modules/readerstyletweak")

        local db_location = DataStorage:getSettingsDir()
          .. "/vocabulary_builder.sqlite3"
        local orig_layouts = G_reader_settings:read("keyboard_layouts")
        local orig_show = UIManager.show
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        local builder
        local shown_dialogs = {}
        finally(function()
          UIManager.show = orig_show
          for _, d in ipairs(shown_dialogs) do
            if d._input_widget and d._input_widget.onClose then
              d._input_widget:onClose()
            end
          end
          if
            builder
            and builder.widget
            and UIManager:isWindowWidget(builder.widget)
          then
            UIManager:close(builder.widget)
          end
          if orig_layouts ~= nil then
            G_reader_settings:save("keyboard_layouts", orig_layouts)
          else
            G_reader_settings:delete("keyboard_layouts")
          end
          os.remove(db_location)
          UIManager:clearRenderStack()
          bb:free()
        end)

        local confirm = ConfirmBox:new({ text = "Size check" })
        local info = InfoMessage:new({ text = "Info check" })
        local multi = MultiConfirmBox:new({ text = "Multi check" })
        local tv = TextViewer:new({
          title = "TV",
          text = "Body",
          width = 300,
          height = 200,
        })
        local ow = OpenWithDialog:new({
          file = "sample.epub",
          radio_buttons = {
            {
              {
                text = "Engine",
                provider = { disable_file = false, disable_type = false },
              },
            },
          },
        })
        table.insert(shown_dialogs, ow)

        G_reader_settings:save("keyboard_layouts", { "en_US" })
        local kld = KeyboardLayoutDialog:new({
          parent = {
            keyboard = {
              lang_to_keyboard_layout = { en_US = {} },
              getKeyboardLayout = function()
                return "en_US"
              end,
            },
          },
          keyboard_state = {},
        })

        local calc = Calculator:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        local calc_settings = CalculatorSettingsDialog:new({ parent = calc })
        local calc_units = CalculatorUnitsDialog:new({
          parent = calc,
          units = { { "cm", 0.01 }, { "inch", 254 } },
        })
        local calc_conv = CalculatorConvertDialog:new({
          formula_parser = calc.formula_parser,
          formula_text = "1",
        })

        local tweak_mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = require("luasettings"):extend({
            data = {},
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          }),
        }
        local tweak = ReaderStyleTweak:new({ ui = tweak_mock_ui })
        tweak:onReadSettings(tweak_mock_ui.doc_settings)
        local best_item
        local function findTweakItem(menu_table)
          for _, item in ipairs(menu_table) do
            if item.tweak_id and item.hold_callback then
              if not best_item or item.tweak_id < best_item.tweak_id then
                best_item = item
              end
            elseif item.sub_item_table then
              findTweakItem(item.sub_item_table)
            end
          end
        end
        findTweakItem(tweak.tweaks_table)

        local intercepted
        UIManager.show = function(_, w)
          intercepted = w
        end
        best_item.hold_callback({})
        local tweak_info = assert(intercepted)

        os.remove(db_location)
        DB:init()
        DB:insertOrUpdate({
          word = "sizecheckword",
          book_title = "Book",
          time = os.time() - 100,
          due_time = os.time() - 100,
          prev_context = "p ",
          next_context = " n",
          highlight = "sizecheckword",
        })
        builder = VocabBuilder:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        builder:onShowVocabBuilder()
        local vocab_item
        for _, entry in ipairs(builder.widget.main_content) do
          if entry.showMore then
            vocab_item = entry
            break
          end
        end
        intercepted = nil
        assert(vocab_item):showMore()
        local word_info = assert(intercepted)
        UIManager.show = orig_show

        local cases = {
          { confirm, confirm.movable },
          { info, info.movable },
          { multi, multi.movable },
          { tv, tv.movable },
          { ow, ow.movable },
          { kld, kld.movable },
          { calc_settings, calc_settings.movable },
          { calc_units, calc_units.movable },
          { calc_conv, calc_conv[1].movable },
          { tweak_info, tweak_info.movable },
          { word_info, word_info.movable },
        }
        for _, entry in ipairs(cases) do
          local widget, movable = entry[1], entry[2]
          assert.is_not_nil(movable)
          assert.is_true(movable:unpainted())
          assert.is_nil(movable:getMovedDimen())
          widget:paintTo(bb, 0, 0)
          assert.is_false(movable:unpainted())
          assert.are.same(Screen:getSize(), widget:getSize())
          assert.are.same(movable:dirtyRegion(), widget:dirtyRegion())
          assert.are.same(movable:getMovedDimen(), widget:dirtyRegion())
          assert.is_true(widget:dirtyRegion().w < Screen:getWidth())
          assert.is_true(widget:dirtyRegion().h < Screen:getHeight())
        end
      end
    )

    it("tracks painted state via unpainted() without _is_painted", function()
      assert.is_nil(MovableContainer._is_painted)
      local empty = MovableContainer:new()
      local bb = Blitbuffer.new(100, 100)
      finally(function()
        bb:free()
      end)
      empty:paintTo(bb, 10, 20)
      assert.is_true(empty:unpainted())
      assert.is_nil(empty:getMovedDimen())

      local child = Widget:new({ dimen = Geom:new({ w = 20, h = 10 }) })
      local movable = MovableContainer:new({ child })
      movable:getSize()
      assert.is_true(movable:unpainted())
      assert.is_nil(rawget(movable, "_is_painted"))
      movable:paintTo(bb, 10, 20)
      assert.is_false(movable:unpainted())
      assert.is_nil(rawget(movable, "_is_painted"))
      assert.are.same(
        Geom:new({ x = 10, y = 20, w = 20, h = 10 }),
        movable:getMovedDimen()
      )
    end)
  end)
end)
