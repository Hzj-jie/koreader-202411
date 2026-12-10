--[[--
The EventListener is an interface that handles events. This is the base class
for @{ui.widget.widget|Widget}

EventListeners have a rudimentary event handler/dispatcher that
will call a method "onEventName" for an event with name
"EventName"
]]

local util = require("util")

local EventListener = {}

function EventListener:extend(subclass_prototype)
  local o = subclass_prototype or {}
  setmetatable(o, self)
  self.__index = self
  return o
end

function EventListener:new(o)
  o = self:extend(o)
  if o.init then
    o:init()
  end
  return o
end

function EventListener:_runEvent(f, event)
  assert(util.isCallable(f))
  return f(self, unpack(event.args, 1, event.args.n))
end

--- Creates and registers a PanThrottle for this widget.
-- @tparam function callback invoked with the triggered argument
-- @tparam[opt=false] bool high_pan_rate use hold_pan_rate or low_pan_rate_or_full(5.0)
-- @treturn ui.panthrottle.PanThrottle
function EventListener:newPanThrottle(callback, high_pan_rate)
  assert(self._pan_throttle == nil)
  self._pan_throttle = require("ui/panthrottle"):new(callback, high_pan_rate)
  return self._pan_throttle
end

--- Returns the PanThrottle registered on this widget.
-- @treturn ui.panthrottle.PanThrottle
function EventListener:panThrottle()
  assert(self._pan_throttle ~= nil)
  return self._pan_throttle
end

--- Notifies the registered pan throttle after handling a Gesture or Close event.
-- @tparam ui.event.Event event
function EventListener:notifyPanThrottle(event)
  if self._pan_throttle then
    if event.handler == "onGesture" then
      self._pan_throttle:resetOnGesture(event.args[1])
    elseif event.handler == "onClose" then
      self._pan_throttle:reset()
    end
  end
end

--[[--
Invoke handler method for an event.

Handler method name is determined by @{ui.event.Event}'s handler field.
By default, it's `"on"..Event.name`.

Note, anything explicitly calls handleEvent should send in an
Event:asUserInput() / Event:isUserInput(); meanwhile broadcastEvent also uses
the same logic to process the non-user-input events.
Note, explicitly calling this function is less common, most of the user inputs
should come from UIManager:userInput(). broadcastEvent is usually the right
choice in most of the cases, especially when the return value of the function
call is ignored.

@tparam ui.event.Event event
@treturn bool return true if event is consumed successfully.
]]
function EventListener:handleEvent(event)
  local ret
  local handler = self[event.handler]
  if handler == nil then
    ret = self:isShownModal() and event:isUserInput()
  else
    if util.isCallable(handler) then
      if self:_runEvent(handler, event) then
        ret = true
      end
    else
      assert(type(handler) == "table")
      for _, v in ipairs(handler) do
        if self:_runEvent(v, event) then
          ret = true
        end
      end
    end
    if not ret then
      ret = not event:isUserInput() or self:isShownModal()
    end
  end

  self:notifyPanThrottle(event)

  return ret
end

-- Checks if the widget belongs in the topmost visual layer (above standard widgets).
-- Note: Multiple always-on-top widgets can coexist in the stack; they will be
-- layered sequentially relative to one another in the order they are shown.
function EventListener:isAlwaysOnTop()
  return self.modal == true
end

function EventListener:isShownModal()
  -- Coerce to boolean explicitly to avoid returning nil if self.modal is undefined.
  return (self.modal == true) and require("ui/uimanager"):isWindowWidget(self)
end

function EventListener:broadcastEvent(event) --> void
  self:handleEvent(event)
end

return EventListener
