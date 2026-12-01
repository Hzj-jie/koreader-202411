describe("MovableContainer widget", function()
  local MovableContainer, Geom, Widget

  setup(function()
    require("commonrequire")
    MovableContainer = require("ui/widget/container/movablecontainer")
    Geom = require("ui/geometry")
    Widget = require("ui/widget/widget")
  end)

  it("should initialize with default parameters", function()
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
  end)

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

    container:setMovedOffset(Geom:new({ x = 0, y = 0 }))
    offset = container:getMovedOffset()
    assert.are.equal(0, offset.x)
    assert.are.equal(0, offset.y)
  end)

  it("should toggle alpha on hold gesture when unmoved", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
      dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }),
    })

    container:onMovableHold(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    container:onMovableHoldRelease(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    assert.are.equal(0.6, container.alpha)

    container:onMovableHold(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    container:onMovableHoldRelease(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    assert.is_nil(container.alpha)
  end)

  it("should handle swipe gestures to move offset within bounds", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
      dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }),
    })

    local handled = container:onMovableSwipe(nil, {
      pos = Geom:new({ x = 15, y = 15 }),
      direction = "east",
      distance = 30,
    })
    assert.is_true(handled)
    local offset = container:getMovedOffset()
    assert.is_true(offset.x > 0)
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
      "returns nil from getMovedDimen before paint and moved bounds after move",
      function()
        local container = MovableContainer:new({
          [1] = Widget:new({
            dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
          }),
        })
        assert.is_nil(container:getMovedDimen())

        container.dimen = Geom:new({ x = 200, y = 300, w = 100, h = 50 })
        container:setMovedOffset(Geom:new({ x = -50, y = -150 }))
        local moved = container:getMovedDimen()
        assert.are.same(Geom:new({ x = 150, y = 150, w = 100, h = 50 }), moved)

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

        local unmoved = dialog.movable.dimen
        local moved = dialog.movable:getMovedDimen()
        assert.is_not_nil(unmoved)
        assert.is_not_nil(moved)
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

        local unmoved = dialog.movable.dimen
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

    it("dismisses ButtonDialog on tap before first paint without error", function()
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
      assert.is_nil(dialog.movable.dimen)
      assert.is_true(dialog:onTapClose(nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      }))
      assert.is_true(closed)
    end)
  end)
end)
