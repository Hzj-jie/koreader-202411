describe("AlphaContainer widget", function()
  local AlphaContainer, Blitbuffer, Geom, Widget

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    AlphaContainer = require("ui/widget/container/alphacontainer")
    Blitbuffer = require("ffi/blitbuffer")
    Geom = require("ui/geometry")
    Widget = require("ui/widget/widget")
  end)

  it("should initialize alpha container", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 0, y = 0, w = 50, h = 50 }) })
    local container = AlphaContainer:new({
      [1] = inner_widget,
      alpha = 0.5,
    })

    assert.is_table(container)
    assert.are.equal(0.5, container.alpha)
  end)

  it(
    "should paint child and nested descendants at target coordinates and manage private blitbuffer",
    function()
      local WidgetContainer = require("ui/widget/container/widgetcontainer")
      local paint_rel_x = 0
      local grandchild = Widget:new({
        dimen = Geom:new({ w = 50, h = 50 }),
        paintTo = function(self, target_bb, x, y)
          self:mergePosition(x, y)
          target_bb:paintRect(x + paint_rel_x, y, 20, 20, Blitbuffer.COLOR_BLACK)
        end,
      })
      local child = WidgetContainer:new({
        dimen = Geom:new({ w = 100, h = 100 }),
        grandchild,
      })

      local container = AlphaContainer:new({
        [1] = child,
        alpha = 0.8,
      })

      local target_bb = Blitbuffer.new(200, 200)
      target_bb:fill(Blitbuffer.COLOR_WHITE)
      finally(function()
        target_bb:free()
        container:onClose()
      end)

      container:paintTo(target_bb, 10, 20)
      local first_private_bb = container.private_bb

      assert.is_not_nil(first_private_bb)
      assert.are.equal(200, first_private_bb:getWidth())
      assert.are.equal(200, first_private_bb:getHeight())
      assert.is_false(child:unpainted())
      assert.are.equal(10, child.dimen.x)
      assert.are.equal(20, child.dimen.y)
      assert.is_false(grandchild:unpainted())
      assert.are.equal(10, grandchild.dimen.x)
      assert.are.equal(20, grandchild.dimen.y)
      assert.are.equal(Blitbuffer.COLOR_WHITE, target_bb:getPixel(5, 5))
      assert.are_not.equal(Blitbuffer.COLOR_WHITE, target_bb:getPixel(15, 25))

      -- Repaint at shifted overlapping coordinates reusing private_bb without ghosting.
      target_bb:fill(Blitbuffer.COLOR_WHITE)
      paint_rel_x = 25
      container:paintTo(target_bb, 15, 25)
      assert.are.equal(first_private_bb, container.private_bb)
      assert.are.equal(15, child.dimen.x)
      assert.are.equal(25, child.dimen.y)
      assert.are.equal(Blitbuffer.COLOR_WHITE, target_bb:getPixel(20, 30))
      assert.are_not.equal(Blitbuffer.COLOR_WHITE, target_bb:getPixel(45, 30))

      -- Close container and free private blitbuffer
      container:onClose()
      assert.is_nil(container.private_bb)
    end
  )
end)
