describe("InputContainer widget", function()
  local InputContainer, Screen
  setup(function()
    require("commonrequire")
    InputContainer = require("ui/widget/container/inputcontainer")
    Screen = require("device").screen
  end)

  it("should register touch zones", function()
    local ic = InputContainer:new({})
    assert.is.same(#ic._ordered_touch_zones, 0)

    ic:registerTouchZones({
      {
        id = "foo",
        ges = "swipe",
        priority = 1,
        screen_zone = {
          ratio_x = 0,
          ratio_y = 0,
          ratio_w = 1,
          ratio_h = 1,
        },
        handler = function() end,
      },
      {
        id = "bar",
        ges = "tap",
        priority = 0,
        screen_zone = {
          ratio_x = 0,
          ratio_y = 0.1,
          ratio_w = 0.5,
          ratio_h = 1,
        },
        handler = function() end,
      },
    })

    local screen_width, screen_height = Screen:getWidth(), Screen:getHeight()
    assert.is.same(#ic._ordered_touch_zones, 2)
    assert.is.same("foo", ic._ordered_touch_zones[1].def.id)
    assert.is.same(
      ic._ordered_touch_zones[1].def.handler,
      ic._ordered_touch_zones[1].handler
    )
    assert.is.same("bar", ic._ordered_touch_zones[2].def.id)
    assert.is.same("tap", ic._ordered_touch_zones[2].gs_range.ges)
    assert.is.same(0, ic._ordered_touch_zones[2].gs_range.range.x)
    assert.is.same(
      math.floor(screen_height * 0.1),
      ic._ordered_touch_zones[2].gs_range.range.y
    )
    assert.is.same(
      screen_width / 2,
      ic._ordered_touch_zones[2].gs_range.range.w
    )
    assert.is.same(screen_height, ic._ordered_touch_zones[2].gs_range.range.h)
  end)

  it(
    "should order touch zones by descending priority and id and require numeric priority",
    function()
      local ic = InputContainer:new({})
      local screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 }
      local noop = function() end
      assert.has_error(function()
        ic:registerTouchZones({
          {
            id = "missing_priority",
            ges = "tap",
            screen_zone = screen_zone,
            handler = noop,
          },
        })
      end)
      assert.has_error(function()
        ic:registerTouchZones({
          {
            id = "string_priority",
            ges = "tap",
            priority = "10",
            screen_zone = screen_zone,
            handler = noop,
          },
        })
      end)

      ic:registerTouchZones({
        {
          id = "foo",
          ges = "tap",
          priority = 0,
          screen_zone = screen_zone,
          handler = noop,
        },
        {
          id = "bar",
          ges = "tap",
          priority = 0,
          screen_zone = {
            ratio_x = 0,
            ratio_y = 0,
            ratio_w = 0.5,
            ratio_h = 1,
          },
          handler = noop,
        },
        {
          id = "qux",
          ges = "tap",
          priority = -5,
          screen_zone = screen_zone,
          handler = noop,
        },
        {
          id = "baz",
          ges = "tap",
          priority = 10,
          screen_zone = {
            ratio_x = 0,
            ratio_y = 0,
            ratio_w = 0.5,
            ratio_h = 1,
          },
          handler = noop,
        },
      })
      assert.is.same("baz", ic._ordered_touch_zones[1].def.id)
      assert.is.same("bar", ic._ordered_touch_zones[2].def.id)
      assert.is.same("foo", ic._ordered_touch_zones[3].def.id)
      assert.is.same("qux", ic._ordered_touch_zones[4].def.id)

      -- Re-registering an existing zone id updates its priority and ordering
      ic:registerTouchZones({
        {
          id = "foo",
          ges = "tap",
          priority = 20,
          screen_zone = screen_zone,
          handler = noop,
        },
      })
      assert.is.same("foo", ic._ordered_touch_zones[1].def.id)
      assert.is.same("baz", ic._ordered_touch_zones[2].def.id)
      assert.is.same("bar", ic._ordered_touch_zones[3].def.id)
      assert.is.same("qux", ic._ordered_touch_zones[4].def.id)
    end
  )

  it("should order touch zones by priority across modules", function()
    local ic = InputContainer:new({})
    local screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 }
    local noop = function() end
    ic:registerTouchZones({
      {
        id = "readerfooter_tap",
        ges = "tap",
        priority = 30,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "readerfooter_hold",
        ges = "hold",
        priority = 20,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "readerhighlight_tap",
        ges = "tap",
        priority = 50,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "readerhighlight_hold",
        ges = "hold",
        priority = 10,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "readerhighlight_hold_release",
        ges = "hold_release",
        priority = 0,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "readerhighlight_hold_pan",
        ges = "hold_pan",
        priority = 0,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "tap_forward",
        ges = "tap",
        priority = 0,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "tap_backward",
        ges = "tap",
        priority = -10,
        screen_zone = screen_zone,
        handler = noop,
      },
      {
        id = "readermenu_tap",
        ges = "tap",
        priority = 10,
        screen_zone = screen_zone,
        handler = noop,
      },
    })

    assert.is.same("readerhighlight_tap", ic._ordered_touch_zones[1].def.id)
    assert.is.same("readerfooter_tap", ic._ordered_touch_zones[2].def.id)
    assert.is.same("readerfooter_hold", ic._ordered_touch_zones[3].def.id)
    assert.is.same("readerhighlight_hold", ic._ordered_touch_zones[4].def.id)
    assert.is.same("readermenu_tap", ic._ordered_touch_zones[5].def.id)
    assert.is.same(
      "readerhighlight_hold_pan",
      ic._ordered_touch_zones[6].def.id
    )
    assert.is.same(
      "readerhighlight_hold_release",
      ic._ordered_touch_zones[7].def.id
    )
    assert.is.same("tap_forward", ic._ordered_touch_zones[8].def.id)
    assert.is.same("tap_backward", ic._ordered_touch_zones[9].def.id)

    -- Zone rate parameter is ignored by registerTouchZones / GestureRange
    ic:registerTouchZones({
      {
        id = "ignored_rate_zone",
        ges = "pan",
        priority = 0,
        rate = 2.0,
        screen_zone = screen_zone,
        handler = noop,
      },
    })
    assert.is_nil(ic._zones.ignored_rate_zone.gs_range.rate)
  end)

  it("should unregister touch zones and clean up memory", function()
    local ic = InputContainer:new({})
    local zones = {
      {
        id = "foo",
        ges = "tap",
        priority = 10,
        screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
        handler = function() end,
      },
      {
        id = "bar",
        ges = "tap",
        priority = 0,
        screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 0.5, ratio_h = 1 },
        handler = function() end,
      },
    }
    ic:registerTouchZones(zones)
    assert.is.same(#ic._ordered_touch_zones, 2)
    assert.is.same("foo", ic._ordered_touch_zones[1].def.id)
    assert.is_not_nil(ic._zones["foo"])
    assert.is_not_nil(ic._zones["bar"])

    -- Unregister "foo"
    ic:unRegisterTouchZones({ zones[1] })

    assert.is.same(#ic._ordered_touch_zones, 1)
    assert.is.same("bar", ic._ordered_touch_zones[1].def.id)
    assert.is_nil(ic._zones["foo"]) -- Verify memory cleanup!
    assert.is_not_nil(ic._zones["bar"])
  end)

  it(
    "should consume unhandled user input events if it is modal and in the window stack",
    function()
      local Event = require("ui/event")
      local UIManager = require("ui/uimanager")
      local ic = InputContainer:new({ modal = true })

      local old_stack = UIManager._window_stack
      UIManager._window_stack = { { widget = ic } }

      local ev = Event:new("CustomUserInput"):asUserInput()
      local res = ic:handleEvent(ev)

      UIManager._window_stack = old_stack

      assert.is_true(res)
    end
  )

  it(
    "should not consume unhandled user input events if it is modal but not in the window stack",
    function()
      local Event = require("ui/event")
      local ic = InputContainer:new({ modal = true })

      local ev = Event:new("CustomUserInput"):asUserInput()
      assert.is_false(ic:handleEvent(ev))
    end
  )

  it("should handle key press mapping", function()
    local triggered_event = nil
    local ic = InputContainer:new({
      key_events = {
        MyAction = {
          { "Ctrl", "A" },
          event = "CustomEventName",
          args = { foo = "bar" },
        },
      },
      handleEvent = function(self, event)
        triggered_event = event
        return true
      end,
    })

    -- Mock a key matching Ctrl+A
    local mock_key = {
      match = function(self, seq)
        return seq[1] == "Ctrl" and seq[2] == "A"
      end,
    }

    local res = ic:onKeyPress(mock_key)

    assert.is_true(res)
    assert.is_not_nil(triggered_event)
    assert.is.same("onCustomEventName", triggered_event.handler)
    assert.is.same("bar", triggered_event.args[1].foo)
  end)

  it("should respect event blocking on gesture match failure", function()
    local UIManager = require("ui/uimanager")
    local ic_no_stop = InputContainer:new({})
    local ic_with_stop = InputContainer:new({
      stop_events_propagation = true,
      modal = true,
    })

    local old_stack = UIManager._window_stack
    UIManager._window_stack = { { widget = ic_with_stop } }

    local ev = {
      ges = "tap",
    }

    local no_stop_res = ic_no_stop:onGesture(ev)
    local with_stop_res = ic_with_stop:onGesture(ev)

    UIManager._window_stack = old_stack

    assert.is_falsy(no_stop_res)
    assert.is_true(with_stop_res)
  end)

  it(
    "should consume gestures inside window widget bounds and propagate outside",
    function()
      local UIManager = require("ui/uimanager")
      local Geom = require("ui/geometry")
      local ic = InputContainer:new({
        dimen = Geom:new({ x = 100, y = 100, w = 200, h = 200 }),
      })

      local old_stack = UIManager._window_stack
      UIManager._window_stack = { { widget = ic } }

      -- Tap inside
      local ev_inside = {
        ges = "tap",
        pos = Geom:new({ x = 150, y = 150, w = 0, h = 0 }),
      }
      -- Tap outside
      local ev_outside = {
        ges = "tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
      }

      local res_inside = ic:onGesture(ev_inside)
      local res_outside = ic:onGesture(ev_outside)

      UIManager._window_stack = old_stack

      assert.is_true(res_inside)
      assert.is_falsy(res_outside)
    end
  )

  it("should return dimensions via getSize", function()
    local Geom = require("ui/geometry")
    local ic = InputContainer:new({
      dimen = Geom:new({ x = 0, y = 0, w = 300, h = 400 }),
    })
    local size = ic:getSize()
    assert.is_not_nil(size)
    assert.are.equal(300, size.w)
    assert.are.equal(400, size.h)
  end)

  it("should update dimensions with mergeSize and mergePosition", function()
    local Geom = require("ui/geometry")
    local ic = InputContainer:new({
      dimen = Geom:new({ x = 0, y = 0, w = 300, h = 400 }),
    })
    ic:mergeSize(350, 450)
    assert.are.equal(350, ic:getSize().w)
    assert.are.equal(450, ic:getSize().h)

    ic:mergePosition(10, 20)
    assert.are.equal(10, ic:getSize().x)
    assert.are.equal(20, ic:getSize().y)
  end)

  it("should return dirtyRegion for input container", function()
    local Geom = require("ui/geometry")
    local ic = InputContainer:new({
      dimen = Geom:new({ x = 0, y = 0, w = 300, h = 400 }),
    })
    local region = ic:dirtyRegion()
    assert.is_not_nil(region)
  end)
end)
