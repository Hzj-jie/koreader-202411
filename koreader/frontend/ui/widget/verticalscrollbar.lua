local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local PanThrottle = require("ui/panthrottle")
local Size = require("ui/size")

local VerticalScrollBar = InputContainer:extend({
  enable = true,
  low = 0,
  high = 1,
  width = Size.padding.default,
  height = Size.item.height_large,
  bordersize = Size.border.thin,
  radius = 0,
  -- minimal height of the thumb/knob/grip (usually showing the current
  -- view size and position relative to the whole scrollable height):
  min_thumb_size = Size.line.thick,
  scroll_callback = nil,
  SAFETY_MARGIN = 5,
})

function VerticalScrollBar:init()
  self._pan_throttle = PanThrottle:new()
  if Device:isTouchDevice() then
    self.ges_events = {
      TapScroll = {
        GestureRange:new({
          ges = "tap",
          range = function()
            return self.touch_dimen
          end,
        }),
      },
      HoldScroll = {
        GestureRange:new({
          ges = "hold",
          range = function()
            return self.touch_dimen
          end,
        }),
      },
      HoldPanScroll = {
        GestureRange:new({
          ges = "hold_pan",
          range = function()
            return self.touch_dimen
          end,
        }),
      },
      HoldReleaseScroll = {
        GestureRange:new({
          ges = "hold_release",
          range = function()
            return self.touch_dimen
          end,
        }),
      },
      PanScroll = {
        GestureRange:new({
          ges = "pan",
          range = function()
            return self.touch_dimen
          end,
        }),
      },
      PanScrollRelease = {
        GestureRange:new({
          ges = "pan_release",
          range = function()
            return self.touch_dimen
          end,
        }),
      },
    }
  end
end

function VerticalScrollBar:_applyScroll(ges)
  self.scroll_callback((ges.pos.y - self.touch_dimen.y) / self.height)
end

function VerticalScrollBar:onTapScroll(arg, ges)
  if self.enable and self.scroll_callback then
    self._pan_throttle:reset()
    self:_applyScroll(ges)
    return true
  end
end
VerticalScrollBar.onHoldScroll = VerticalScrollBar.onTapScroll
VerticalScrollBar.onHoldReleaseScroll = VerticalScrollBar.onTapScroll
VerticalScrollBar.onPanScrollRelease = VerticalScrollBar.onTapScroll

function VerticalScrollBar:onPanScroll(_, ges)
  if self.enable and self.scroll_callback then
    if self._pan_throttle:allow() then
      self:_applyScroll(ges)
    end
    return true
  end
end
VerticalScrollBar.onHoldPanScroll = VerticalScrollBar.onPanScroll

function VerticalScrollBar:set(low, high)
  self.low = low > 0 and low or 0
  self.high = high < 1 and high or 1
end

function VerticalScrollBar:getRequiredWidth()
  -- We need to reserve space for the scrollbar itself (1x width),
  -- the touch zone extensions on both sides (2x width),
  -- and a safety margin (SAFETY_MARGIN) on the inner side next to the content.
  return 3 * self.width
    + Device.screen:scaleByDPI(VerticalScrollBar.SAFETY_MARGIN)
end

function VerticalScrollBar:paintTo(bb, x, y)
  self:mergePosition(x, y)
  self.touch_dimen = self.enable
      and Geom:new({
        x = x - self.width,
        y = y,
        w = 3 * self.width,
        h = self.height,
      })
    or nil
  local bordercolor = self.enable and Blitbuffer.COLOR_BLACK
    or Blitbuffer.COLOR_GRAY
  if self.width > 0 and self.bordersize > 0 then
    local line_x
    if BD.mirroredUILayout() then
      line_x = x + 2 * self.width - self.bordersize
    else
      line_x = x - self.width
    end
    bb:paintRect(line_x, y, self.bordersize, self.height, bordercolor)
  end
  -- Reset the area first.
  bb:paintRect(x, y, self.width, self.height, Blitbuffer.COLOR_WHITE)
  bb:paintBorder(
    x,
    y,
    self.width,
    self.height,
    self.bordersize,
    bordercolor,
    self.radius
  )
  if self.enable then
    bb:paintRect(
      x + self.bordersize,
      y + self.bordersize + self.low * self.height,
      self.width - 2 * self.bordersize,
      math.max(
        (self.height - 2 * self.bordersize) * (self.high - self.low),
        self.min_thumb_size
      ),
      Blitbuffer.COLOR_BLACK
    )
  end
end

return VerticalScrollBar
