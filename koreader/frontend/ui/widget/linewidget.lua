--[[--
Widget that displays a line.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Widget = require("ui/widget/widget")

local LineWidget = Widget:extend({
  style = "solid",
  background = Blitbuffer.COLOR_BLACK,
  dimen = nil,
  --- @todo Replay dirty hack here  13.03 2013 (houqp).
  empty_segments = nil,
})

function LineWidget:paintTo(bb, x, y)
  local size = self:getSize()
  self:mergePosition(x, y)
  if self.style == "none" then
    return
  end
  if self.style == "dashed" then
    for i = 0, size.w - 20, 20 do
      bb:paintRect(x + i, y, 16, size.h, self.background)
    end
  else
    if self.empty_segments then
      bb:paintRect(
        x,
        y,
        self.empty_segments[1].s,
        size.h,
        self.background
      )
      bb:paintRect(
        x + self.empty_segments[1].e,
        y,
        size.w - x - self.empty_segments[1].e,
        size.h,
        self.background
      )
    else
      bb:paintRect(x, y, size.w, size.h, self.background)
    end
  end
end

return LineWidget
