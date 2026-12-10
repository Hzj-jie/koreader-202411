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
-- @tparam function callback invoked with the triggered argument
-- @tparam[opt=false] bool high_pan_rate use hold_pan_rate or low_pan_rate_or_full(5.0)
function PanThrottle:new(callback, high_pan_rate)
  local o = {
    callback = callback,
    high_pan_rate = high_pan_rate,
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
  assert(arg ~= nil)
  local rate
  if self.high_pan_rate then
    rate = G_reader_settings:readFloat("hold_pan_rate")
      or G_named_settings.low_pan_rate_or_full(5.0)
  else
    rate = G_named_settings.low_pan_rate_or_scroll()
  end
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
      UIManager:schedule(self._last_time + min_interval, self._flush_cb)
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

--- Resets any pending throttled update when a non-pan gesture arrives.
function PanThrottle:resetOnGesture(ges)
  if ges.ges ~= "pan" and ges.ges ~= "hold_pan" then
    self:reset()
  end
end

--- Cancels any pending timer and clears trailing state and cooldown tracking.
function PanThrottle:reset()
  UIManager:unschedule(self._flush_cb)
  self._pending_arg = nil
  self._last_time = nil
end

return PanThrottle
