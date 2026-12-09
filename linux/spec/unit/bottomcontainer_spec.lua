describe("BottomContainer widget", function()
  local BottomContainer, Geom, Widget

  setup(function()
    require("commonrequire")
    BottomContainer = require("ui/widget/container/bottomcontainer")
    Geom = require("ui/geometry")
    Widget = require("ui/widget/widget")
  end)

  it("should initialize bottom container", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 0, y = 0, w = 50, h = 50 }) })
    local container = BottomContainer:new({
      dimen = Geom:new({ x = 0, y = 0, w = 100, h = 100 }),
      [1] = inner_widget,
    })

    assert.is_table(container)
  end)

  it("computes size and aligns child when painted without prior getSize", function()
    local painted_x, painted_y
    local inner_widget = Widget:new({
      dimen = Geom:new({ w = 50, h = 20 }),
      paintTo = function(self, bb, x, y)
        painted_x = x
        painted_y = y
        self:mergePosition(x, y)
      end,
    })
    local container = BottomContainer:new({
      [1] = inner_widget,
    })
    assert.is_true(container:unpainted())
    container:paintTo(nil, 10, 20)
    assert.is_false(container:unpainted())
    assert.are.equal(50, container.dimen.w)
    assert.are.equal(20, container.dimen.h)
    assert.are.equal(10, painted_x)
    assert.are.equal(20, painted_y)
  end)
end)
