describe("EventListener class", function()
  local EventListener, Event

  setup(function()
    require("commonrequire")
    EventListener = require("ui/widget/eventlistener")
    Event = require("ui/event")
  end)

  it("should route event to string handler function and unpack args", function()
    local received_arg1, received_arg2 = nil, nil
    local el = EventListener:new({
      onMyCustomEvent = function(self, arg1, arg2)
        received_arg1 = arg1
        received_arg2 = arg2
        return true
      end,
    })

    local ev = Event:new("MyCustomEvent", "hello", "world")
    local res = el:handleEvent(ev)

    assert.is_true(res)
    assert.is.same("hello", received_arg1)
    assert.is.same("world", received_arg2)
  end)

  it("should route event to table of handler functions", function()
    local call_count = 0
    local el = EventListener:new({
      onMyCustomEvent = {
        function(self, _event)
          call_count = call_count + 1
          return false
        end,
        function(self, _event)
          call_count = call_count + 1
          return true
        end,
      },
    })

    local ev = Event:new("MyCustomEvent")
    local res = el:handleEvent(ev)

    assert.is_true(res)
    assert.is.same(2, call_count)
  end)

  it("should return false if no handler is registered", function()
    local el = EventListener:new({})
    local ev = Event:new("MyCustomEvent")
    local res = el:handleEvent(ev)

    assert.is_false(res)
  end)

  it(
    "should return true for programmatic event even if handler returns false",
    function()
      local el = EventListener:new({
        onMyCustomEvent = function(self, _event)
          return false
        end,
      })

      local ev = Event:new("MyCustomEvent") -- programmatic event by default
      assert.is_false(ev:isUserInput())

      local res = el:handleEvent(ev)
      assert.is_true(res) -- Overridden to true by EventListener on master!
    end
  )

  it("should respect handler return status for user input event", function()
    local el = EventListener:new({
      onMyCustomEvent = function(self, _event)
        return false
      end,
    })

    local ev = Event:new("MyCustomEvent"):asUserInput()
    assert.is_true(ev:isUserInput())

    local res = el:handleEvent(ev)
    assert.is_false(res) -- Preserves false for user input!
  end)

  it("should call init during instantiation if present", function()
    local initialized = false
    local el = EventListener:new({
      init = function(self)
        initialized = true
      end,
    })
    assert.truthy(el)
    assert.is_true(initialized)
  end)

  it("should check isAlwaysOnTop and isShownModal", function()
    local UIManager = require("ui/uimanager")
    local el_nonmodal = EventListener:new({ modal = false })
    assert.is_false(el_nonmodal:isAlwaysOnTop())
    assert.is_false(el_nonmodal:isShownModal())

    local el_modal = EventListener:new({ modal = true })
    assert.is_true(el_modal:isAlwaysOnTop())

    -- Test when not in window stack vs in window stack
    assert.is_false(el_modal:isShownModal())

    local orig_isWindowWidget = UIManager.isWindowWidget
    UIManager.isWindowWidget = function(_, w)
      return w == el_modal
    end

    assert.is_true(el_modal:isShownModal())

    -- Modal absorbing unhandled user input
    local ev = Event:new("UnhandledEvent"):asUserInput()
    assert.is_true(el_modal:handleEvent(ev))
    assert.is_false(el_nonmodal:handleEvent(ev))

    UIManager.isWindowWidget = orig_isWindowWidget
  end)

  it(
    "should handle broadcastEvent and table handlers with all returning false",
    function()
      local handled_count = 0
      local el = EventListener:new({
        onTableEvent = {
          function()
            handled_count = handled_count + 1
            return false
          end,
          function()
            handled_count = handled_count + 1
            return false
          end,
        },
      })

      local ev_user = Event:new("TableEvent"):asUserInput()
      assert.is_false(el:handleEvent(ev_user))
      assert.are.equal(2, handled_count)

      -- broadcastEvent delegates to handleEvent
      el:broadcastEvent(Event:new("TableEvent"))
      assert.are.equal(4, handled_count)
    end
  )

  it("should invoke callable table handlers including protected metatables and wrapMethod", function()
    local received = {}
    local callable = setmetatable({ tag = "meta" }, {
      __call = function(tbl, self_arg, v)
        table.insert(received, { tbl.tag, self_arg.id, v })
        return true
      end,
    })
    local el = EventListener:new({
      id = "widget1",
      onCallable = callable,
      onProtectedNonCallable = setmetatable({}, { __metatable = true }),
      onProtectedCallable = setmetatable({}, {
        __call = function(_, self_arg, v)
          table.insert(received, { "protected", self_arg.id, v })
          return true
        end,
        __metatable = true,
      }),
      onNonCallableFalse = setmetatable({}, { __call = false }),
      onNonCallableNumber = setmetatable({}, { __call = 123 }),
      onNonCallableTable = setmetatable({}, { __call = {} }),
      onChainedCallable = setmetatable({}, { __call = callable }),
    })

    assert.is_true(el:handleEvent(Event:new("Callable", "arg1"):asUserInput()))
    assert.are.same({ { "meta", "widget1", "arg1" } }, received)
    -- Protected non-callable table has no metatable table and empty array, so user input returns false cleanly.
    assert.is_false(
      el:handleEvent(Event:new("ProtectedNonCallable"):asUserInput())
    )
    -- Protected metatable hides __call; ensure it neither crashes nor breaks dispatch.
    assert.is_false(
      el:handleEvent(Event:new("ProtectedCallable", "arg2"):asUserInput())
    )
    -- Non-function __call metamethods (including chained tables unsupported by LuaJIT) are not callable.
    for _, ev_name in ipairs({
      "NonCallableFalse",
      "NonCallableNumber",
      "NonCallableTable",
      "ChainedCallable",
    }) do
      assert.is_false(el:handleEvent(Event:new(ev_name, "arg"):asUserInput()))
    end
    assert.are.same({ { "meta", "widget1", "arg1" } }, received)

    -- Callable table inside a handler array
    local list_calls = {}
    local el_list = EventListener:new({
      id = "widget2",
      onList = {
        function(self_arg, x)
          table.insert(list_calls, "fn:" .. self_arg.id .. ":" .. x)
          return false
        end,
        setmetatable({ suffix = "tbl" }, {
          __call = function(tbl, self_arg, x)
            table.insert(
              list_calls,
              tbl.suffix .. ":" .. self_arg.id .. ":" .. x
            )
            return true
          end,
        }),
      },
    })
    assert.is_true(el_list:handleEvent(Event:new("List", "v"):asUserInput()))
    assert.are.same({ "fn:widget2:v", "tbl:widget2:v" }, list_calls)

    -- util.wrapMethod callable table
    local util = require("util")
    local wrapped_log = {}
    local el_wrap = EventListener:new({
      id = "widget3",
      onWrapped = function(self_arg, arg)
        table.insert(wrapped_log, "orig:" .. self_arg.id .. ":" .. arg)
        return arg == "consume"
      end,
    })
    util.wrapMethod(el_wrap, "onWrapped", nil, function(target_tbl, recv_self, arg)
      assert.are.equal(el_wrap, target_tbl)
      table.insert(wrapped_log, "before:" .. recv_self.id .. ":" .. arg)
    end)
    assert.is_false(
      el_wrap:handleEvent(Event:new("Wrapped", "pass"):asUserInput())
    )
    assert.is_true(
      el_wrap:handleEvent(Event:new("Wrapped", "consume"):asUserInput())
    )
    assert.are.same({
      "before:widget3:pass",
      "orig:widget3:pass",
      "before:widget3:consume",
      "orig:widget3:consume",
    }, wrapped_log)
  end)

  it("should dispatch TapTextBox wrapped by CJK and Vietnamese keyboards", function()
    local Blitbuffer = require("ffi/blitbuffer")
    local Device = require("device")
    local Geom = require("ui/geometry")
    local InputText = require("ui/widget/inputtext")

    local orig_is_touch = Device.isTouchDevice
    local orig_layout = G_reader_settings:read("keyboard_layout")
    local input
    local bb = Blitbuffer.new(600, 800)

    finally(function()
      if input then
        input:closeKeyboard()
        input:onClose()
        input = nil
      end
      bb:free()
      G_reader_settings:save("keyboard_layout", orig_layout)
      Device.isTouchDevice = orig_is_touch
      InputText.initInputEvents()
    end)

    Device.isTouchDevice = function()
      return true
    end
    InputText.initInputEvents()

    for _, layout in ipairs({ "zh_CN", "zh", "vi", "ja" }) do
      G_reader_settings:save("keyboard_layout", layout)
      input = InputText:new({
        text = "abc",
        parent = {},
        width = 200,
      })
      input:paintTo(bb, 50, 50)
      local dim = input:getSize()
      local tap_ev = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = dim.x + 10, y = dim.y + 10 }),
      }):asUserInput()

      input:showKeyboard()
      assert.is_true(input:isKeyboardVisible(), "open before tap (" .. layout .. ")")
      assert.is_true(input:handleEvent(tap_ev), "tap while open (" .. layout .. ")")

      input:closeKeyboard()
      assert.is_false(input:isKeyboardVisible(), "closed (" .. layout .. ")")
      assert.is_true(input:handleEvent(tap_ev), "tap while closed (" .. layout .. ")")
      assert.is_true(input:isKeyboardVisible(), "reactivated (" .. layout .. ")")

      input:closeKeyboard()
      input:onClose()
      input = nil
    end
  end)

  it(
    "creates and accesses per-widget panThrottle with invariant assertions and post-handler forwarding",
    function()
      local UIManager = require("ui/uimanager")
      local orig_isWindowWidget = UIManager.isWindowWidget
      finally(function()
        UIManager.isWindowWidget = orig_isWindowWidget
      end)

      local empty_el = EventListener:new({})
      assert.has_error(function()
        empty_el:panThrottle()
      end)

      local calls = {}
      local function attach_spied_throttle(el, name, high_pan_rate)
        local throttle = el:newPanThrottle(function(arg)
          table.insert(calls, name .. ":cb:" .. tostring(arg))
        end, high_pan_rate)
        assert.are.equal(throttle, el:panThrottle())
        assert.has_error(function()
          el:newPanThrottle(function() end)
        end)
        local orig_resetOnGesture = throttle.resetOnGesture
        throttle.resetOnGesture = function(t, ges)
          table.insert(calls, name .. ":resetOnGesture:" .. tostring(ges.ges))
          return orig_resetOnGesture(t, ges)
        end
        local orig_reset = throttle.reset
        throttle.reset = function(t)
          table.insert(calls, name .. ":reset")
          return orig_reset(t)
        end
        return throttle
      end

      -- 1. No handler registered (self[event.handler] == nil): preserves non-modal & modal return values
      local el_nil = EventListener:new({ modal = true })
      UIManager.isWindowWidget = function(_, w)
        return w == el_nil
      end
      local t_nil = attach_spied_throttle(el_nil, "nil")
      assert.is_falsy(t_nil.high_pan_rate)
      assert.is_true(
        el_nil:handleEvent(Event:new("Gesture", { ges = "pan" }):asUserInput())
      )
      assert.is_false(
        el_nil:handleEvent(Event:new("Gesture", { ges = "swipe" }))
      )
      assert.is_false(el_nil:handleEvent(Event:new("Close")))
      assert.is_false(el_nil:handleEvent(Event:new("OtherEvent")))

      -- 2. Callable handler: runs handler BEFORE pan_throttle, preserves false/true return semantics
      local el_fn = EventListener:new({
        onGesture = function(_, ges)
          table.insert(calls, "fn:handler:" .. tostring(ges.ges))
          return ges.ges == "pan_release"
        end,
        onClose = function()
          table.insert(calls, "fn:onClose")
          return false
        end,
        onOther = function()
          table.insert(calls, "fn:onOther")
          return true
        end,
      })
      local t_fn = attach_spied_throttle(el_fn, "fn", true)
      assert.is_true(t_fn.high_pan_rate)
      assert.is_false(
        el_fn:handleEvent(Event:new("Gesture", { ges = "tap" }):asUserInput())
      )
      assert.is_true(
        el_fn:handleEvent(
          Event:new("Gesture", { ges = "pan_release" }):asUserInput()
        )
      )
      assert.is_true(el_fn:handleEvent(Event:new("Close")))
      assert.is_true(el_fn:handleEvent(Event:new("Other"):asUserInput()))

      -- 3. Table of handlers: runs all handlers BEFORE pan_throttle
      local el_tbl = EventListener:new({
        onGesture = {
          function(_, ges)
            table.insert(calls, "tbl1:" .. tostring(ges.ges))
            return false
          end,
          function(_, ges)
            table.insert(calls, "tbl2:" .. tostring(ges.ges))
            return ges.ges == "hold_pan"
          end,
        },
      })
      attach_spied_throttle(el_tbl, "tbl")
      assert.is_true(
        el_tbl:handleEvent(
          Event:new("Gesture", { ges = "hold_pan" }):asUserInput()
        )
      )
      assert.is_false(
        el_tbl:handleEvent(
          Event:new("Gesture", { ges = "multiswipe" }):asUserInput()
        )
      )

      assert.are.same({
        "nil:resetOnGesture:pan",
        "nil:resetOnGesture:swipe",
        "nil:reset",
        "nil:reset",
        "fn:handler:tap",
        "fn:resetOnGesture:tap",
        "fn:reset",
        "fn:handler:pan_release",
        "fn:resetOnGesture:pan_release",
        "fn:reset",
        "fn:onClose",
        "fn:reset",
        "fn:onOther",
        "tbl1:hold_pan",
        "tbl2:hold_pan",
        "tbl:resetOnGesture:hold_pan",
        "tbl1:multiswipe",
        "tbl2:multiswipe",
        "tbl:resetOnGesture:multiswipe",
        "tbl:reset",
      }, calls)
    end
  )

  it(
    "notifies registered panThrottle on WidgetContainer even when a child consumes Gesture or Close",
    function()
      local WidgetContainer = require("ui/widget/container/widgetcontainer")
      local UIManager = require("ui/uimanager")
      local time = require("ui/time")
      local now_s = 100.0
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

      local child_events = {}
      local consumed_gestures = { pinch = true, pan = true }
      local child = EventListener:new({
        onGesture = function(_, ges)
          table.insert(child_events, ges.ges)
          return consumed_gestures[ges.ges] == true
        end,
        onClose = function()
          table.insert(child_events, "Close")
          return true
        end,
      })
      local container_triggers = {}
      local container = WidgetContainer:new({ child })
      local throttle = container:newPanThrottle(function(arg)
        table.insert(container_triggers, arg)
      end)
      finally(function()
        throttle:reset()
        rate_stub:revert()
        mono_stub:revert()
      end)

      local function count_tasks(action)
        local n = 0
        for _, task in ipairs(UIManager._task_queue) do
          if task.action == action then
            n = n + 1
          end
        end
        return n
      end

      -- Pan consumed by child preserves pending trailing timer
      throttle:trigger("lead")
      now_s = 100.1
      throttle:trigger("drop_pinch")
      assert.are.equal(1, count_tasks(throttle._flush_cb))
      assert.is_true(
        container:handleEvent(
          Event:new("Gesture", { ges = "pan" }):asUserInput()
        )
      )
      assert.are.equal(1, count_tasks(throttle._flush_cb))

      -- Non-pan Gesture consumed by child resets container throttle and cooldown immediately
      assert.is_true(
        container:handleEvent(
          Event:new("Gesture", { ges = "pinch" }):asUserInput()
        )
      )
      assert.are.equal(0, count_tasks(throttle._flush_cb))
      now_s = 100.2
      throttle:trigger("after_pinch")
      assert.are.same({ "lead", "after_pinch" }, container_triggers)

      -- Close consumed by child during propagateEvent also resets container throttle
      throttle:trigger("drop_close")
      assert.are.equal(1, count_tasks(throttle._flush_cb))
      assert.is_true(container:handleEvent(Event:new("Close")))
      assert.are.equal(0, count_tasks(throttle._flush_cb))
      now_s = 101.0
      UIManager:_checkTasks()
      assert.are.same({ "lead", "after_pinch" }, container_triggers)
      assert.are.same({ "pan", "pinch", "Close" }, child_events)
    end
  )
end)
