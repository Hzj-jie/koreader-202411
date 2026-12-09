local stub = require("luassert.stub")

describe("PanThrottle module", function()
  local PanThrottle, UIManager, time

  setup(function()
    require("commonrequire")
    package.unloadAll()
    PanThrottle = require("ui/panthrottle")
    UIManager = require("ui/uimanager")
    time = require("ui/time")
  end)

  it(
    "delivers leading update immediately and coalesces trailing updates",
    function()
      -- Start near 0 to verify first trigger fires even when monotonic() < min_interval.
      local now_s = 0.05
      local calls = {}
      local throttle = PanThrottle:new(function()
        return 2
      end, function(arg)
        table.insert(calls, arg)
      end)
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      finally(function()
        throttle:reset()
        mono_stub:revert()
      end)

      throttle:trigger("first")
      assert.are.same({ "first" }, calls)

      now_s = 0.15
      throttle:trigger("second")
      now_s = 0.25
      throttle:trigger("third")
      assert.are.same({ "first" }, calls)

      -- Still inside cooldown (0.5s from t = 0.05 -> due at 0.55)
      now_s = 0.50
      UIManager:_checkTasks()
      assert.are.same({ "first" }, calls)

      now_s = 0.55
      UIManager:_checkTasks()
      assert.are.same({ "first", "third" }, calls)

      -- Subsequent call right after flush waits until 1.05
      now_s = 0.60
      throttle:trigger("fourth")
      assert.are.same({ "first", "third" }, calls)

      now_s = 1.05
      UIManager:_checkTasks()
      assert.are.same({ "first", "third", "fourth" }, calls)

      -- Idle interval >= min_interval triggers immediately again
      now_s = 1.60
      throttle:trigger("fifth")
      assert.are.same({ "first", "third", "fourth", "fifth" }, calls)
    end
  )

  it("flushes pending update synchronously without double firing", function()
    local now_s = 10.0
    local calls = {}
    local throttle = PanThrottle:new(function()
      return 2
    end, function(arg)
      table.insert(calls, arg)
    end)
    local mono_stub = stub(time, "monotonic", function()
      return time.s(now_s)
    end)
    finally(function()
      throttle:reset()
      mono_stub:revert()
    end)

    assert.is_false(throttle:flush())

    throttle:trigger("a")
    now_s = 10.1
    throttle:trigger("b")
    now_s = 10.2
    throttle:trigger("c")
    assert.are.same({ "a" }, calls)

    assert.is_true(throttle:flush())
    assert.are.same({ "a", "c" }, calls)
    assert.is_false(throttle:flush())

    now_s = 11.0
    UIManager:_checkTasks()
    assert.are.same({ "a", "c" }, calls)
  end)

  it(
    "cancels pending updates on reset and adapts to dynamic rate changes",
    function()
      local now_s = 20.0
      local rate = 1
      local calls = {}
      local throttle = PanThrottle:new(function()
        return rate
      end, function(arg)
        table.insert(calls, arg)
      end)
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      finally(function()
        throttle:reset()
        mono_stub:revert()
      end)

      throttle:trigger(1)
      now_s = 20.1
      throttle:trigger(2)
      throttle:reset()

      now_s = 22.0
      UIManager:_checkTasks()
      assert.are.same({ 1 }, calls)

      -- Reset cleared cooldown, so triggering immediately fires cleanly
      throttle:trigger(3)
      assert.are.same({ 1, 3 }, calls)

      -- Dynamic rate increase makes an in-window follow-up fire immediately
      now_s = 22.1
      throttle:trigger(4)
      rate = 20
      now_s = 22.2
      throttle:trigger(5)
      assert.are.same({ 1, 3, 5 }, calls)

      now_s = 24.0
      UIManager:_checkTasks()
      assert.are.same({ 1, 3, 5 }, calls)
    end
  )

  it("rejects non-positive rates", function()
    local throttle = PanThrottle:new(function()
      return 0
    end, function() end)
    assert.has.errors(function()
      throttle:trigger("x")
    end)
  end)
end)
