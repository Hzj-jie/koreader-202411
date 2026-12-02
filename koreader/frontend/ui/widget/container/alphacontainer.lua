--[[--
AlphaContainer will paint its content (a single widget) at the specified opacity level (0..1)

Example:

    local alpha
    alpha = AlphaContainer:new{
        alpha = 0.7,

        FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            bordersize = Size.border.default,
            margin = 0,
            padding = Size.padding.default
        }
    }
--]]

local Blitbuffer = require("ffi/blitbuffer")
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local AlphaContainer = WidgetContainer:extend({
  alpha = 1,
  -- we cache a blitbuffer object for reuse here:
  private_bb = nil,
})

function AlphaContainer:paintTo(bb, x, y)
  if self[1] == nil then
    return
  end
  local size = self[1]:getSize()
  self:mergeSize(size)
  self:mergePosition(x, y)

  if
    not self.private_bb
    or self.private_bb:getWidth() ~= bb:getWidth()
    or self.private_bb:getHeight() ~= bb:getHeight()
  then
    if self.private_bb then
      self.private_bb:free() -- free the one we're going to replace
    end
    -- create a private blitbuffer matching bb so children receive real coordinates
    self.private_bb =
      Blitbuffer.new(bb:getWidth(), bb:getHeight(), bb:getType())
    self.private_bb:fill(Blitbuffer.COLOR_WHITE)
  else
    self.private_bb:paintRect(x, y, size.w, size.h, Blitbuffer.COLOR_WHITE)
  end

  -- now, compose our child widget's content on our private blitbuffer canvas
  self[1]:paintTo(self.private_bb, x, y)

  -- and finally blit the private blitbuffer to the target blitbuffer at the requested opacity level
  bb:addblitFrom(
    self.private_bb,
    x,
    y,
    x,
    y,
    size.w,
    size.h,
    self.alpha
  )
end

function AlphaContainer:onClose()
  if self.private_bb then
    self.private_bb:free()
    self.private_bb = nil
  end
end

return AlphaContainer
