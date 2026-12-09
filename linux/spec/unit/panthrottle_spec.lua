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

  local function count_tasks(action)
    local n = 0
    for _, task in ipairs(UIManager._task_queue) do
      if task.action == action then
        n = n + 1
      end
    end
    return n
  end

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
      assert.are.equal(1, count_tasks(throttle._flush_cb))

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

      -- Exact boundary (elapsed == min_interval) triggers immediately again
      now_s = 1.55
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
    assert.are.equal(0, count_tasks(throttle._flush_cb))
    assert.is_false(throttle:flush())

    -- New throttled call after flush uses the flush deadline (10.7), not old (10.5)
    now_s = 10.3
    throttle:trigger("d")
    now_s = 10.55
    UIManager:_checkTasks()
    assert.are.same({ "a", "c" }, calls)

    now_s = 10.75
    UIManager:_checkTasks()
    assert.are.same({ "a", "c", "d" }, calls)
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
      assert.are.equal(1, count_tasks(throttle._flush_cb))
      throttle:reset()
      assert.are.equal(0, count_tasks(throttle._flush_cb))

      -- Reset cleared cooldown so triggering inside old window fires immediately,
      -- and canceled timer never fires later
      now_s = 20.2
      throttle:trigger(3)
      assert.are.same({ 1, 3 }, calls)

      now_s = 22.0
      UIManager:_checkTasks()
      assert.are.same({ 1, 3 }, calls)

      -- Dynamic rate increase makes an in-window follow-up fire immediately and unschedules old timer
      now_s = 22.1
      throttle:trigger(4)
      now_s = 22.2
      throttle:trigger("pending")
      assert.are.equal(1, count_tasks(throttle._flush_cb))
      rate = 20
      now_s = 22.3
      throttle:trigger(5)
      assert.are.same({ 1, 3, 4, 5 }, calls)
      assert.are.equal(0, count_tasks(throttle._flush_cb))
    end
  )

  it("rejects non-positive rates and nil arguments", function()
    local zero_throttle = PanThrottle:new(function()
      return 0
    end, function() end)
    assert.has.errors(function()
      zero_throttle:trigger("x")
    end)

    local nil_arg_throttle = PanThrottle:new(function()
      return 2
    end, function() end)
    assert.has.errors(function()
      nil_arg_throttle:trigger(nil)
    end)
  end)
end)
