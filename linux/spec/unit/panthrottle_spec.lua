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

  local function restore_setting(key, orig)
    if orig ~= nil then
      G_reader_settings:save(key, orig)
    else
      G_reader_settings:delete(key)
    end
  end

  it(
    "allows leading call immediately and drops in-cooldown calls without scheduling timers",
    function()
      -- Start near 0 to verify first allow() returns true even when monotonic() < min_interval.
      local now_s = 0.05
      local orig_low_pan = G_reader_settings:read("low_pan_rate")
      local orig_hold_pan = G_reader_settings:read("hold_pan_rate")
      local throttle = PanThrottle:new()
      local mono_stub = stub(time, "monotonic", function()
        return time.s(now_s)
      end)
      local sched_stub = stub(UIManager, "schedule")
      finally(function()
        throttle:reset()
        sched_stub:revert()
        mono_stub:revert()
        restore_setting("low_pan_rate", orig_low_pan)
        restore_setting("hold_pan_rate", orig_hold_pan)
      end)

      assert.is_nil(throttle.flush)
      assert.is_nil(throttle.resetOnGesture)

      G_reader_settings:save("low_pan_rate", true)
      -- Falsy high_pan_rate ignores hold_pan_rate and uses low_pan_rate_or_scroll() (2 Hz).
      G_reader_settings:save("hold_pan_rate", 1)

      assert.is_true(throttle:allow())

      now_s = 0.15
      assert.is_false(throttle:allow())
      now_s = 0.25
      assert.is_false(throttle:allow())
      now_s = 0.50
      assert.is_false(throttle:allow())
      assert.stub(sched_stub).was_not_called()

      -- Exact boundary (elapsed == 0.5s) allows again and restarts cooldown from 0.55
      now_s = 0.55
      assert.is_true(throttle:allow())
      now_s = 0.60
      assert.is_false(throttle:allow())

      -- Switching low_pan_rate off raises scroll rate from 2 Hz (0.5s) to 5 Hz (0.2s)
      G_reader_settings:save("low_pan_rate", false)
      now_s = 0.70
      assert.is_false(throttle:allow())
      now_s = 0.76
      assert.is_true(throttle:allow())
      now_s = 0.85
      assert.is_false(throttle:allow())
      now_s = 0.96
      assert.is_true(throttle:allow())
      assert.stub(sched_stub).was_not_called()
    end
  )

  it(
    "clears cooldown on reset and adapts dynamically to hold_pan_rate and low_pan_rate",
    function()
      local now_s = 20.0
      local orig_low_pan = G_reader_settings:read("low_pan_rate")
      local orig_hold_pan = G_reader_settings:read("hold_pan_rate")
      local throttle = PanThrottle:new(true)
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
      assert.is_true(throttle:allow())
      now_s = 20.1
      assert.is_false(throttle:allow())

      -- Reset clears active cooldown so an immediate follow-up succeeds
      throttle:reset()
      now_s = 20.2
      assert.is_true(throttle:allow())
      now_s = 20.3
      assert.is_false(throttle:allow())

      -- Increasing hold_pan_rate dynamically shortens cooldown immediately
      G_reader_settings:save("hold_pan_rate", 20)
      assert.is_true(throttle:allow())
      now_s = 20.31
      assert.is_false(throttle:allow())
      now_s = 20.36
      assert.is_true(throttle:allow())

      -- Clearing hold_pan_rate falls back to low_pan_rate_or_full(5.0)
      G_reader_settings:delete("hold_pan_rate")
      G_reader_settings:save("low_pan_rate", true)
      now_s = 21.0
      assert.is_true(throttle:allow())
      now_s = 21.15
      assert.is_false(throttle:allow())
      now_s = 21.21
      assert.is_true(throttle:allow())

      G_reader_settings:save("low_pan_rate", false)
      now_s = 22.0
      assert.is_true(throttle:allow())
      now_s = 22.01
      assert.is_false(throttle:allow())
      now_s = 22.05
      assert.is_true(throttle:allow())
    end
  )

  it("rejects non-positive rates", function()
    local orig_hold_pan = G_reader_settings:read("hold_pan_rate")
    local zero_throttle = PanThrottle:new(true)
    finally(function()
      zero_throttle:reset()
      restore_setting("hold_pan_rate", orig_hold_pan)
    end)

    G_reader_settings:save("hold_pan_rate", 0)
    assert.has.errors(function()
      zero_throttle:allow()
    end)
  end)
end)
