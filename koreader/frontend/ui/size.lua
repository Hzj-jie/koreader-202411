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

local Schema = require("schema")
local Screen = require("device").screen

local Size = {
  border = {
    default = Screen:scaleBySize(1),
    thin = Screen:scaleBySize(0.5),
    button = Screen:scaleBySize(1.5),
    window = Screen:scaleBySize(1.5),
    thick = Screen:scaleBySize(2),
    inputtext = Screen:scaleBySize(2),
  },
  margin = {
    default = Screen:scaleBySize(5),
    tiny = Screen:scaleBySize(1),
    small = Screen:scaleBySize(2),
    title = Screen:scaleBySize(2),
    fine_tune = Screen:scaleBySize(3),
    fullscreen_popout = Screen:scaleBySize(3), -- Size.border.window * 2
    button = 0,
  },
  padding = {
    default = Screen:scaleBySize(5),
    tiny = Screen:scaleBySize(1),
    small = Screen:scaleBySize(2),
    large = Screen:scaleBySize(10),
    button = Screen:scaleBySize(2),
    buttontable = Screen:scaleBySize(4),
    fullscreen = Screen:scaleBySize(15),
  },
  radius = {
    default = Screen:scaleBySize(2),
    window = Screen:scaleBySize(7),
    button = Screen:scaleBySize(7),
  },
  line = {
    thin = Screen:scaleBySize(0.5),
    medium = Screen:scaleBySize(1),
    thick = Screen:scaleBySize(1.5),
    focus_indicator = Screen:scaleBySize(5),
    progress = Screen:scaleBySize(7),
  },
  item = {
    height_default = Screen:scaleBySize(30),
    height_big = Screen:scaleBySize(40),
    height_large = Screen:scaleBySize(50),
  },
  span = {
    horizontal_default = Screen:scaleBySize(10),
    horizontal_small = Screen:scaleBySize(5),
    vertical_default = Screen:scaleBySize(2),
    vertical_large = Screen:scaleBySize(5),
  },
}

return Schema.const(Size, "Size")
