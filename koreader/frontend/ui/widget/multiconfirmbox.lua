--[[--
Widget that shows a message and cancel/choice1/choice2 buttons

Example:

    UIManager:show(MultiConfirmBox:new{
        text = T( gettext("Set %1 as fallback font?"), face),
        choice1_text = gettext("Default"),
        choice1_callback = function()
            -- set as default font
        end,
        choice2_text = gettext("Fallback"),
        choice2_callback = function()
            -- set as fallback font
        end,
    })
]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local MovableContainer = require("ui/widget/container/movablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local gettext = require("gettext")
local Screen = require("device").screen

local MultiConfirmBox = InputContainer:extend({
  modal = true,
  text = gettext("no text"),
  face = Font:getFace("infofont"),
  icon = "notice-question",
  choice1_text = gettext("Choice 1"),
  choice1_text_func = nil,
  choice2_text = gettext("Choice 2"),
  choice2_text_func = nil,
  cancel_text = gettext("Cancel"),
  choice1_callback = function() end,
  choice2_callback = function() end,
  cancel_callback = function() end,
  choice1_enabled = true,
  choice2_enabled = true,
  margin = Size.margin.default,
  padding = Size.padding.default,
  dismissable = true, -- set to false if any button callback is required
})

function MultiConfirmBox:init()
  if self.dismissable then
    if Device:isTouchDevice() then
      self.ges_events.TapClose = {
        GestureRange:new({
          ges = "tap",
          range = Geom:new({
            x = 0,
            y = 0,
            w = Screen:getWidth(),
            h = Screen:getHeight(),
          }),
        }),
      }
    end
    self.key_events.Exit = { { Device.input.group.Back } }
  end
  local content = HorizontalGroup:new({
    align = "center",
    IconWidget:new({
      icon = self.icon,
      alpha = true,
    }),
    HorizontalSpan:new({ width = Size.span.horizontal_default }),
    TextBoxWidget:new({
      text = self.text,
      face = self.face,
      width = math.floor(
        math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3
      ),
    }),
  })

  local button_table = ButtonTable:new({
    width = content:getSize().w,
    buttons = {
      {
        {
          text = self.cancel_text,
          callback = function()
            self.cancel_callback()
            UIManager:close(self)
          end,
        },
        {
          text = self.choice1_text,
          text_func = self.choice1_text_func,
          enabled = self.choice1_enabled,
          callback = function()
            self.choice1_callback()
            UIManager:close(self)
          end,
        },
        {
          text = self.choice2_text,
          text_func = self.choice2_text_func,
          enabled = self.choice2_enabled,
          callback = function()
            self.choice2_callback()
            UIManager:close(self)
          end,
        },
      },
    },
    zero_sep = true,
  })

  self.movable = MovableContainer:new({
    FrameContainer:new({
      background = Blitbuffer.COLOR_WHITE,
      radius = Size.radius.window,
      padding = self.padding,
      padding_bottom = 0, -- no padding below buttontable
      VerticalGroup:new({
        align = "left",
        content,
        -- Add same vertical space after than before content
        VerticalSpan:new({ height = self.margin + self.padding }),
        button_table,
      }),
    }),
  })
  self[1] = CenterContainer:new({
    dimen = Screen:getSize(),
    self.movable,
  })
end

function MultiConfirmBox:getSize()
  return self.movable:getSize()
end

function MultiConfirmBox:onShow()
  UIManager:setDirty(self, function()
    return "ui", self.movable:getSize()
  end)
end

function MultiConfirmBox:onClose()
  UIManager:setDirty(nil, function()
    return "ui", self.movable:getSize()
  end)
end

function MultiConfirmBox:onExit()
  UIManager:close(self)
  return true
end

function MultiConfirmBox:onTapClose(arg, ges)
  if
    not self.movable:isPainted()
    or ges.pos:notIntersectWith(self:getSize())
  then
    self:onExit()
    return true
  end
  return false
end

return MultiConfirmBox
