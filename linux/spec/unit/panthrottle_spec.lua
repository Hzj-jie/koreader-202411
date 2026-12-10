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

  local function restore_setting(key, orig)
    if orig ~= nil then
      G_reader_settings:save(key, orig)
    else
      G_reader_settings:delete(key)
    end
  end

  it(
    "delivers leading update immediately and coalesces trailing updates",
    function()
      -- Start near 0 to verify first trigger fires even when monotonic() < min_interval.
      local now_s = 0.05
      local calls = {}
      local orig_low_pan = G_reader_settings:read("low_pan_rate")
      local orig_hold_pan = G_reader_settings:read("hold_pan_rate")
      local throttle = PanThrottle:new(function(arg)
        table.insert(calls, arg)
      end)
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      finally(function()
        throttle:reset()
        mono_stub:revert()
        restore_setting("low_pan_rate", orig_low_pan)
        restore_setting("hold_pan_rate", orig_hold_pan)
      end)

      G_reader_settings:save("low_pan_rate", true)
      -- Falsy high_pan_rate ignores hold_pan_rate and uses low_pan_rate_or_scroll() (2 Hz).
      G_reader_settings:save("hold_pan_rate", 1)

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

      -- Switching low_pan_rate off raises scroll rate from 2 Hz (0.5s) to 5 Hz (0.2s)
      G_reader_settings:save("low_pan_rate", false)
      now_s = 1.60
      throttle:trigger("sixth")
      assert.are.same({ "first", "third", "fourth", "fifth" }, calls)

      now_s = 1.70
      UIManager:_checkTasks()
      assert.are.same({ "first", "third", "fourth", "fifth" }, calls)

      now_s = 1.76
      UIManager:_checkTasks()
      assert.are.same({ "first", "third", "fourth", "fifth", "sixth" }, calls)
    end
  )

  it("flushes pending update synchronously without double firing", function()
    local now_s = 10.0
    local calls = {}
    local orig_low_pan = G_reader_settings:read("low_pan_rate")
    local throttle = PanThrottle:new(function(arg)
      table.insert(calls, arg)
    end, false)
    local mono_stub = stub(time, "monotonic", function()
      return time.s(now_s)
    end)
    finally(function()
      throttle:reset()
      mono_stub:revert()
      restore_setting("low_pan_rate", orig_low_pan)
    end)

    G_reader_settings:save("low_pan_rate", true)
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
    "cancels pending updates on reset and adapts to hold_pan_rate and low_pan_rate",
    function()
      local now_s = 20.0
      local calls = {}
      local orig_low_pan = G_reader_settings:read("low_pan_rate")
      local orig_hold_pan = G_reader_settings:read("hold_pan_rate")
      local throttle = PanThrottle:new(function(arg)
        table.insert(calls, arg)
      end, true)
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      finally(function()
        throttle:reset()
        mono_stub:revert()
        restore_setting("low_pan_rate", orig_low_pan)
        restore_setting("hold_pan_rate", orig_hold_pan)
      end)

      G_reader_settings:save("hold_pan_rate", 1)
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

      -- Dynamic hold_pan_rate increase makes an in-window follow-up fire immediately and unschedules old timer
      now_s = 22.1
      throttle:trigger(4)
      now_s = 22.2
      throttle:trigger("pending")
      assert.are.equal(1, count_tasks(throttle._flush_cb))
      G_reader_settings:save("hold_pan_rate", 20)
      now_s = 22.3
      throttle:trigger(5)
      assert.are.same({ 1, 3, 4, 5 }, calls)
      assert.are.equal(0, count_tasks(throttle._flush_cb))

      -- Clearing hold_pan_rate falls back to low_pan_rate_or_full(5.0)
      G_reader_settings:delete("hold_pan_rate")
      G_reader_settings:save("low_pan_rate", true)
      now_s = 23.0
      throttle:trigger(6)
      now_s = 23.1
      throttle:trigger(7)
      assert.are.same({ 1, 3, 4, 5, 6 }, calls)
      now_s = 23.15
      UIManager:_checkTasks()
      assert.are.same({ 1, 3, 4, 5, 6 }, calls)
      now_s = 23.21
      UIManager:_checkTasks()
      assert.are.same({ 1, 3, 4, 5, 6, 7 }, calls)

      G_reader_settings:save("low_pan_rate", false)
      now_s = 24.0
      throttle:trigger(8)
      now_s = 24.01
      throttle:trigger(9)
      assert.are.same({ 1, 3, 4, 5, 6, 7, 8 }, calls)
      now_s = 24.05
      UIManager:_checkTasks()
      assert.are.same({ 1, 3, 4, 5, 6, 7, 8, 9 }, calls)
    end
  )

  it("rejects non-positive rates and nil arguments", function()
    local orig_hold_pan = G_reader_settings:read("hold_pan_rate")
    local zero_throttle = PanThrottle:new(function() end, true)
    local nil_arg_throttle = PanThrottle:new(function() end)
    finally(function()
      zero_throttle:reset()
      nil_arg_throttle:reset()
      restore_setting("hold_pan_rate", orig_hold_pan)
    end)

    G_reader_settings:save("hold_pan_rate", 0)
    assert.has.errors(function()
      zero_throttle:trigger("x")
    end)

    assert.has.errors(function()
      nil_arg_throttle:trigger(nil)
    end)
  end)

  it(
    "keeps cooldown on pan/hold_pan and resets on other gestures in resetOnGesture",
    function()
      local now_s = 30.0
      local calls = {}
      local orig_low_pan = G_reader_settings:read("low_pan_rate")
      local throttle = PanThrottle:new(function(arg)
        table.insert(calls, arg)
      end)
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      finally(function()
        throttle:reset()
        mono_stub:revert()
        restore_setting("low_pan_rate", orig_low_pan)
      end)

      G_reader_settings:save("low_pan_rate", true)
      throttle:trigger("leading")
      now_s = 30.1
      throttle:trigger("pending")
      assert.are.equal(1, count_tasks(throttle._flush_cb))

      assert.is_nil(throttle.onGesture)
      -- pan and hold_pan must preserve the pending trailing timer and cooldown
      throttle:resetOnGesture({ ges = "pan" })
      throttle:resetOnGesture({ ges = "hold_pan" })
      assert.are.equal(1, count_tasks(throttle._flush_cb))

      for _, ges_name in ipairs({
        "swipe",
        "multiswipe",
        "pan_release",
        "hold_release",
        "tap",
        "hold",
      }) do
        now_s = now_s + 1.0
        throttle:trigger(ges_name .. "_1")
        now_s = now_s + 0.1
        throttle:trigger(ges_name .. "_dropped")
        assert.are.equal(1, count_tasks(throttle._flush_cb))

        throttle:resetOnGesture({ ges = ges_name })
        assert.are.equal(0, count_tasks(throttle._flush_cb))

        -- Advancing past the original deadline must not fire stale update
        now_s = now_s + 0.6
        UIManager:_checkTasks()
        assert.are.equal(ges_name .. "_1", calls[#calls])

        -- Cooldown is cleared immediately so a trigger inside 0.5s fires right away
        throttle:trigger(ges_name .. "_2")
        now_s = now_s + 0.1
        throttle:trigger(ges_name .. "_dropped2")
        assert.are.equal(1, count_tasks(throttle._flush_cb))
        throttle:resetOnGesture({ ges = ges_name })
        now_s = now_s + 0.1
        throttle:trigger(ges_name .. "_next")
        assert.are.equal(ges_name .. "_next", calls[#calls])
        assert.are.equal(ges_name .. "_2", calls[#calls - 1])
        assert.are.equal(0, count_tasks(throttle._flush_cb))
      end
    end
  )
end)
