--[[--
This is a generic Widget interface, which is the base class for all other widgets.

Widgets can be queried about their size and can be painted on screen.
that's it for now. Probably we need something more elaborate
later.

If the table that was given to us as parameter has an "init"
method, it will be called. use this to set _instance_ variables
rather than class variables.
]]

local CACHE_WINDOW_REF = false

local EventListener = require("ui/widget/eventlistener")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")

--- Widget base class
-- @table Widget
local Widget = EventListener:extend({})
Widget.__index = Widget

--[[--
Use this method to define a widget subclass that's inherited from a base class widget.
It only setups the metatable (or prototype chain) and will not initiate a real instance, i.e. call self:init().

@tparam table subclass
@treturn Widget
]]
function Widget:extend(subclass_prototype)
  local o = subclass_prototype or {}
  setmetatable(o, self)
  self.__index = self
  o.__index = o
  return o
end

--[[--
Use this method to initiate an instance of a class.
Do NOT use it for class definitions because it also calls self:init().

@tparam table o
@treturn Widget
]]
function Widget:new(o)
  o = o or {}
  setmetatable(o, self)
  self.__index = self
  -- Both o._init and o.init are called on object creation.
  -- But o._init is used for base widget initialization (basic components used to build other widgets).
  -- While o.init is for higher level widgets, for example Menu.
  if o._init then
    o:_init()
  end
  if o.init then
    o:init()
  end
  return o
end

--[[
FIXME: Enable this doc section once we've verified all self.dimen are Geom objects
       so we can return self.dimen:copy() instead of a live ref.

Return size of the widget.

Most of the implementations shouldn't override this function, but setting the
self.dimen instead.

@treturn ui.geometry.Geom
--]]
function Widget:getSize()
  self:mayMergeWidthAndHeight()
  assert(self.dimen ~= nil)
  return self.dimen
end

-- TODO: This function is for WidgetContainer and should be removed after being
-- migrated. Investigate the use of this function, e.g. if Widget:getSize() ever
-- reachs the if condition.
function Widget:mayMergeWidthAndHeight()
  if self.width ~= nil or self.height ~= nil then
    self:mergeSize(self.width or 0, self.height or 0)
  end
end

function Widget:mergeSize(w, h)
  if type(w) == "table" then
    assert(h == nil)
    h = w.h
    w = w.w
  end
  assert(w ~= nil)
  assert(h ~= nil)
  if self.dimen ~= nil then
    self.dimen.w = w
    self.dimen.h = h
  else
    self.dimen = Geom:new({ w = w, h = h })
  end
end

function Widget:mergePosition(x, y)
  if self.dimen ~= nil then
    -- Keep the same reference.
    self.dimen.x = x
    self.dimen.y = y
  else
    self.dimen = Geom:new({ x = x, y = y })
  end
end

--[[--
Return whether this widget has been painted at least once.
@treturn boolean
--]]
function Widget:unpainted()
  return self.dimen == nil
    or rawget(self.dimen, "x") == nil
    or rawget(self.dimen, "y") == nil
end

--[[--
Paint widget to a BlitBuffer.

@tparam BlitBuffer bb BlitBuffer to paint to.
If it's the screen BlitBuffer, then widget will show up on screen refresh.
@int x x offset within the BlitBuffer
@int y y offset within the BlitBuffer
]]
function Widget:paintTo(_bb, _x, _y) end

function Widget:refreshMode()
  return self._refresh_mode or "ui"
end

-- Region covering the painted widget on screen; containers or moving widgets
-- may override this when their painted bounds differ from getSize().
function Widget:dirtyRegion()
  return self:getSize()
end

function Widget:scheduleRepaint() -- final
  if self:isInWindowStack() then
    -- Otherwise the widget hasn't been shown yet and will be paintTo later.
    require("ui/uimanager"):scheduleWidgetRepaint(self)
  end
end

function Widget:scheduleRefresh() -- final
  if self:isInWindowStack() then
    -- Otherwise the widget hasn't been shown yet and will be paintTo later.
    require("ui/uimanager"):scheduleRefresh(
      self:refreshMode(),
      self:dirtyRegion()
    )
  end
end

-- Use with caution, UIManager:setDirty is a deprecated function.
function Widget:setDirty(...) -- final
  if self:isInWindowStack() then
    require("ui/uimanager"):setDirty(self, ...)
  end
end

-- This function doesn't really mean the Widget has been painted, but it may be
-- in the queue of being painted immediately. UIManager uses it as a very quick
-- test to ensure it won't schedule a repaint on anything which isn't in the
-- window stack yet, i.e. will be painted in random places and / or cover other
-- elements.
function Widget:isInWindowStack() -- final
  return self:window() ~= nil
end

function Widget:showWidget(widget, ...)
  assert(
    rawget(self, "__index") == nil,
    "Widget:showWidget must be called on a widget instance, not a class"
  )
  local shown = rawget(self, "_shown_widgets")
  if not shown then
    shown = setmetatable({}, { __mode = "k" })
    self._shown_widgets = shown
  end
  shown[widget] = true
  require("ui/uimanager"):show(widget, ...)
end

-- Get the show(widget) of current widget, using this function should be careful
-- due to it's slowness.
function Widget:showParent() -- final
  local window = self:window()
  return window ~= nil and window.widget or nil
end

-- Returns the z-index in the window, not the entire ui stack.
function Widget:window_z_index() -- final
  -- Ensure the self._window_z_index is calculated.
  if self:window() == nil then
    -- But it's still possible to return a nil if 1) window is closed, 2) widget
    -- hasn't been shown yet.
    self._window_z_index = nil
  end
  return self._window_z_index
end

function Widget:_window() -- final
  local UIManager = require("ui/uimanager")
  -- A fast loop to avoid dfs.
  for w in UIManager:topdown_windows_iter() do
    if w.widget == self then
      self._window_z_index = 1
      return w
    end
  end

  for w in UIManager:topdown_windows_iter() do
    local r, d = require("util").arrayDfSearch(w.widget, self)
    if r then
      -- d == 1 should be handled above.
      assert(d > 1)
      self._window_z_index = d
      return w
    end
  end

  -- This is unfortunate, it would trigger the recalculation each time.
  return nil
end

function Widget:debugStr()
  return self.name or self.id or require("util").tableDebugIdentity(self)
end

local function _windowDebugStr(window)
  if window == nil then
    return "(window)nil"
  end
  if window.widget == nil then
    return "(widget)nil"
  end
  return window.widget:debugStr()
end

-- Get the window of current widget, use this function should be careful due
-- to it's slowness.
function Widget:window() -- final
  if not CACHE_WINDOW_REF then
    return self:_window()
  end

  if self._window_ref == nil then
    self._window_ref = self:_window()
  elseif require("ui/uimanager"):findWindow(self._window_ref) == false then
    -- The window has been closed, it may trigger another self:_window() call
    -- later, but components shouldn't use a closed window anymore.
    self._window_ref = nil
  elseif G_defaults:isTrue("DEV_MODE") then
    if self._window_ref ~= self:_window() then
      -- Unfortunately, nothing else can be used to identify the widget.
      require("logger").warn(
        "FixMe: self._window_ref ~= self:_window(), "
          .. tostring(self._window_ref)
          .. " vs "
          .. tostring(self._window())
          .. " for "
          .. self:debugStr()
          .. ", _window_ref.widget "
          .. _windowDebugStr(self._window_ref)
          .. ", _window().widget "
          .. _windowDebugStr(self:_window())
      )
    end
  end
  return self._window_ref
end

function Widget:myRange(ges)
  return GestureRange:new({
    ges = ges,
    range = function()
      return self:getSize()
    end,
  })
end

-- WARNING: Do not override, shadow, or call this method directly.
-- This method is internally orchestrated by UIManager to recursively clean up
-- and dereference active widgets and their children upon closing, preventing
-- memory and event propagation leaks.
function Widget:uimanagedCleanUp() -- final
  local shown = rawget(self, "_shown_widgets")
  if shown then
    self._shown_widgets = nil
    local UIManager = require("ui/uimanager")
    for w in pairs(shown) do
      UIManager:closeIfShown(w)
    end

    -- Dereference the closed child widgets from the parent to prevent memory leaks
    -- and stale-reference bugs (especially important when the parent widget is
    -- reused, such as in unit tests).
    --
    -- Note on layout children (e.g., self[1]):
    -- If a developer calls showWidget(self[1]) on a layout child, it gets promoted
    -- to a top-level window in the UIManager stack. When the parent is closed,
    -- we MUST close this child window in the first loop to prevent it from leaking
    -- on the screen.
    -- However, in this second loop, we MUST skip nilling the array portion
    -- (type(k) ~= "number") so that the layout child remains in the parent's
    -- array. Nilling it would create "holes" and corrupt the layout structure,
    -- causing guaranteed crashes if the parent widget is ever reused.
    for k, v in pairs(self) do
      if type(k) ~= "number" and shown[v] then
        self[k] = nil
      end
    end
  end

  for _, v in ipairs(self) do
    if
      (not shown or not shown[v])
      and type(v) == "table"
      and v.uimanagedCleanUp
    then
      v:uimanagedCleanUp()
    end
  end
end

return Widget
