--[[--
Leading-plus-trailing rate throttler scheduled through UIManager.

The first trigger after an idle interval executes immediately; subsequent
triggers within the cooldown window coalesce to the latest argument and flush
once the cooldown elapses.
--]]

local UIManager = require("ui/uimanager")
local time = require("ui/time")

local PanThrottle = {}

--- Creates a new pan throttle.
-- @tparam function rate_fn returns positive frequency in Hz
-- @tparam function callback invoked with the triggered argument
function PanThrottle:new(rate_fn, callback)
  local o = {
    rate_fn = rate_fn,
    callback = callback,
    _last_time = nil,
    _pending_arg = nil,
  }
  o._flush_cb = function()
    o:flush()
  end
  setmetatable(o, self)
  self.__index = self
  return o
end

--- Triggers the callback now if outside the cooldown, or schedules a trailing flush.
function PanThrottle:trigger(arg)
  local rate = self.rate_fn()
  assert(rate > 0)
  local current_time = time.monotonic()
  local min_interval = time.s(1 / rate)
  if not self._last_time or current_time - self._last_time >= min_interval then
    UIManager:unschedule(self._flush_cb)
    self._pending_arg = nil
    self._last_time = current_time
    self.callback(arg)
  else
    if self._pending_arg == nil then
      UIManager:scheduleIn(
        time.to_s(self._last_time + min_interval - current_time),
        self._flush_cb
      )
    end
    self._pending_arg = arg
  end
end

--- Synchronously delivers any pending throttled argument and cancels the timer.
function PanThrottle:flush()
  UIManager:unschedule(self._flush_cb)
  if self._pending_arg ~= nil then
    local arg = self._pending_arg
    self._pending_arg = nil
    self._last_time = time.monotonic()
    self.callback(arg)
    return true
  end
  return false
end

--- Cancels any pending timer and clears trailing state and cooldown tracking.
function PanThrottle:reset()
  UIManager:unschedule(self._flush_cb)
  self._pending_arg = nil
  self._last_time = nil
end

return PanThrottle
