describe("InputContainer widget", function()
  local InputContainer, Geom, Widget

  setup(function()
    require("commonrequire")
    InputContainer = require("ui/widget/container/inputcontainer")
    Geom = require("ui/geometry")
    Widget = require("ui/widget/widget")
  end)

  it("should initialize input container widget", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 0, y = 0, w = 50, h = 50 }) })
    local container = InputContainer:new({
      [1] = inner_widget,
    })

    assert.is_table(container)
  end)

  it("should forward scale in registerTouchZones to GestureRange", function()
    local handled = false
    local container = InputContainer:new({
      ges_events = {},
    })
    container:registerTouchZones({
      {
        id = "scaled_swipe",
        ges = "swipe",
        priority = 1,
        scale = { 300, 1000 },
        screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
        handler = function()
          handled = true
          return true
        end,
      },
    })

    local zone = container._zones.scaled_swipe
    assert.are.same({ 300, 1000 }, zone.gs_range.scale)
    assert.is_false(zone.gs_range:match({
      ges = "swipe",
      pos = Geom:new({ x = 1, y = 1 }),
      distance = 299,
    }))
    assert.is_false(zone.gs_range:match({
      ges = "swipe",
      pos = Geom:new({ x = 1, y = 1 }),
      distance = 1001,
    }))
    assert.is_true(zone.gs_range:match({
      ges = "swipe",
      pos = Geom:new({ x = 1, y = 1 }),
      distance = 300,
    }))
    assert.is_true(container:onGesture({
      ges = "swipe",
      pos = Geom:new({ x = 1, y = 1 }),
      distance = 500,
    }))
    assert.is_true(handled)
  end)
end)
