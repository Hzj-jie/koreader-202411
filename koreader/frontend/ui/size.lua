--[[--
This module provides a standardized set of sizes for use in widgets.

There are values for borders, margins, paddings, radii, and lines. Have a look
at the code for full details. If you are considering to deviate from one of the
defaults, please take a second to consider:

1. Why you want to differ in the first place. We consciously strive toward
   consistency in the UI, which is typically valued higher than one pixel more
   or less in a specific context.
2. If there really isn't anything close to what you want, whether it should be
   added to the arsenal of default sizes rather than as a local exception.

@usage
    local Size = require("ui/size")
    local frame -- just an example widget
    frame = FrameContainer:new{
        radius = Size.radius.window,
        bordersize = Size.border.window,
        padding = Size.padding.default,
        margin = Size.margin.default,
        VerticalGroup:new{
            -- etc
        }
    }
]]

local dbg = require("dbg")
local Screen = require("device").screen

local Size = {
  border = {
    default = Screen:scaleByDPI(1),
    thin = Screen:scaleByDPI(0.5),
    button = Screen:scaleByDPI(1.5),
    window = Screen:scaleByDPI(1.5),
    thick = Screen:scaleByDPI(2),
    inputtext = Screen:scaleByDPI(2),
  },
  margin = {
    default = Screen:scaleByDPI(5),
    tiny = Screen:scaleByDPI(1),
    small = Screen:scaleByDPI(2),
    title = Screen:scaleByDPI(2),
    fine_tune = Screen:scaleByDPI(3),
    fullscreen_popout = Screen:scaleByDPI(3), -- Size.border.window * 2
    button = 0,
  },
  padding = {
    default = Screen:scaleByDPI(5),
    tiny = Screen:scaleByDPI(1),
    small = Screen:scaleByDPI(2),
    large = Screen:scaleByDPI(10),
    button = Screen:scaleByDPI(2),
    buttontable = Screen:scaleByDPI(4),
    fullscreen = Screen:scaleByDPI(15),
  },
  radius = {
    default = Screen:scaleByDPI(2),
    window = Screen:scaleByDPI(7),
    button = Screen:scaleByDPI(7),
  },
  line = {
    thin = Screen:scaleByDPI(0.5),
    medium = Screen:scaleByDPI(1),
    thick = Screen:scaleByDPI(1.5),
    focus_indicator = Screen:scaleByDPI(5),
    progress = Screen:scaleByDPI(7),
  },
  item = {
    height_default = Screen:scaleByDPI(30),
    height_big = Screen:scaleByDPI(40),
    height_large = Screen:scaleByDPI(50),
  },
  span = {
    horizontal_default = Screen:scaleByDPI(10),
    horizontal_small = Screen:scaleByDPI(5),
    vertical_default = Screen:scaleByDPI(2),
    vertical_large = Screen:scaleByDPI(5),
  },
}

if dbg.is_on then
  local mt = {
    __index = function(t, k)
      local prop_value = rawget(t, k)
      local prop_exists = prop_value ~= nil
      if not prop_exists then
        local warning = rawget(t, "_name")
            and string.format("Size.%s.%s", rawget(t, "_name"), k)
          or string.format("Size.%s", k)
        error("Size: this property does not exist: " .. warning)
      end
      assert(prop_exists)
      return prop_value
    end,
  }
  setmetatable(Size, mt)
  for el, table in pairs(Size) do
    table._name = el
    setmetatable(Size[el], mt)
  end
end

return Size
