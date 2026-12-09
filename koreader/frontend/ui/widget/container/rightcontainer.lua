--[[--
RightContainer aligns its content (1 widget) at the right of its own dimensions
--]]

local BD = require("ui/bidi")
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local RightContainer = WidgetContainer:extend({
  allow_mirroring = true,
})

function RightContainer:paintTo(bb, x, y)
  self:getSize()
  self:mergePosition(x, y)
  local contentSize = self[1]:getSize()
  --- @fixme
  -- if contentSize.w > self:getSize().w or contentSize.h > self:getSize().h then
  -- throw error? paint to scrap buffer and blit partially?
  -- for now, we ignore this
  -- end
  if not BD.mirroredUILayout() or not self.allow_mirroring then
    x = x + (self:getSize().w - contentSize.w)
    -- else: keep x, as in LeftContainer
  end
  self[1]:paintTo(bb, x, y + math.floor((self:getSize().h - contentSize.h) / 2))
end

function RightContainer:dirtyRegion()
  return self[1]:dirtyRegion()
end

return RightContainer
