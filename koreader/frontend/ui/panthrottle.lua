--[[--
Leading-only rate throttler.

The first check after an idle interval returns true and restarts the cooldown;
subsequent checks within the cooldown return false so callers can drop work
while still consuming the gesture.
--]]

local time = require("ui/time")

local PanThrottle = {}

--- Creates a new leading-only pan throttle.
-- @tparam[opt=false] bool high_pan_rate use hold_pan_rate or low_pan_rate_or_full(5.0)
function PanThrottle:new(high_pan_rate)
  local o = {
    high_pan_rate = high_pan_rate,
    _last_time = nil,
  }
  setmetatable(o, self)
  self.__index = self
  return o
end

--- Returns true once per cooldown interval, updating the cooldown timestamp.
function PanThrottle:allow()
  local rate
  if self.high_pan_rate then
    rate = G_reader_settings:readFloat("hold_pan_rate")
      or G_named_settings.low_pan_rate_or_full(5.0)
  else
    rate = G_named_settings.low_pan_rate_or_scroll()
  end
  assert(rate > 0)
  local current_time = time.monotonic()
  if
    not self._last_time or current_time - self._last_time >= time.s(1 / rate)
  then
    self._last_time = current_time
    return true
  end
  return false
end

--- Clears the active cooldown interval.
function PanThrottle:reset()
  self._last_time = nil
end

return PanThrottle
