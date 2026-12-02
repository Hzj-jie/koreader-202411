--[[--
This widget displays a keyboard layout dialog.
]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FFIUtil = require("ffi/util")
local FocusManager = require("ui/widget/focusmanager")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local Language = require("ui/language")
local MovableContainer = require("ui/widget/container/movablecontainer")
local RadioButtonTable = require("ui/widget/radiobuttontable")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local gettext = require("gettext")
local util = require("util")
local Screen = Device.screen

local KeyboardLayoutDialog = FocusManager:extend({
  modal = true,
  keyboard_state = nil,
  width = nil,
})

function KeyboardLayoutDialog:init()
  self.layout = {}
  self.width = self.width
    or math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.8)
  self.title_bar = TitleBar:new({
    width = self.width,
    with_bottom_line = true,
    title = gettext("Keyboard layout"),
    bottom_v_padding = 0,
  })

  local buttons = {}
  local radio_buttons = {}

  local keyboard_layouts = G_reader_settings:readTableRef("keyboard_layouts")
  local default_layout = G_reader_settings:read("keyboard_layout_default")
  self.keyboard_state.force_current_layout = true
  local current_layout = self.parent.keyboard:getKeyboardLayout()
  self.keyboard_state.force_current_layout = false
  for k, _ in FFIUtil.orderedPairs(self.parent.keyboard.lang_to_keyboard_layout) do
    local text = Language:getLanguageName(k)
      .. "  ("
      .. string.sub(k, 1, 2)
      .. ")"
    if util.arrayContains(keyboard_layouts, k) then
      text = text .. "  ✓"
    end
    if k == default_layout then
      text = text .. "  ★"
    end
    table.insert(radio_buttons, {
      {
        text = text,
        checked = k == current_layout,
        provider = k,
      },
    })
  end

  table.insert(buttons, {
    {
      text = gettext("Cancel"),
      id = "close",
      callback = function()
        UIManager:close(self)
      end,
    },
    {
      text = gettext("Switch to layout"),
      is_enter_default = true,
      callback = function()
        local provider = self.radio_button_table.checked_button.provider
        self.parent.keyboard:setKeyboardLayout(provider)
        UIManager:close(self)
      end,
    },
  })

  -- (RadioButtonTable's width and padding setup is a bit fishy: we get
  -- this to look ok by using a CenterContainer to ensure some padding)
  local scroll_container_inner_width = self.width
    - ScrollableContainer:getScrollbarWidth()
  self.radio_button_table = RadioButtonTable:new({
    radio_buttons = radio_buttons,
    width = scroll_container_inner_width - 2 * Size.padding.large,
    focused = true,
    parent = self,
  })
  self:mergeLayoutInVertical(self.radio_button_table)

  -- Buttons Table
  self.button_table = ButtonTable:new({
    width = self.width - 2 * Size.padding.default,
    buttons = buttons,
    zero_sep = true,
  })
  self:mergeLayoutInVertical(self.button_table)

  local max_radio_button_container_height = math.floor(
    Screen:getHeight() * 0.9
      - self.title_bar:getHeight()
      - Size.span.vertical_large * 4
      - self.button_table:getSize().h
  )
  local radio_button_container_height = math.min(
    self.radio_button_table:getSize().h,
    max_radio_button_container_height
  )

  -- Our scrollable container needs to be known as widget.cropping_widget in
  -- the widget that is passed to UIManager:show() for UIManager to ensure
  -- proper interception of inner widget self repainting/invert (mostly used
  -- when flashing for UI feedback that we want to limit to the cropped area).
  self.cropping_widget = ScrollableContainer:new({
    dimen = Geom:new({
      w = self.width,
      h = radio_button_container_height,
    }),
    step_scroll_grid = self.radio_button_table:getStepScrollGrid(),
    hide_truncated_grid_items = true,
    CenterContainer:new({
      dimen = Geom:new({
        w = scroll_container_inner_width,
        h = self.radio_button_table:getSize().h,
      }),
      self.radio_button_table,
    }),
  })
  self.radio_button_table.scroll_container = self.cropping_widget
  self.dialog_frame = FrameContainer:new({
    radius = Size.radius.window,
    bordersize = Size.border.window,
    padding = 0,
    margin = 0,
    background = Blitbuffer.COLOR_WHITE,
    VerticalGroup:new({
      align = "center",
      self.title_bar,
      VerticalSpan:new({
        height = Size.span.vertical_large * 2,
      }),
      self.cropping_widget, -- our ScrollableContainer
      VerticalSpan:new({
        height = Size.span.vertical_large * 2,
      }),
      -- buttons
      CenterContainer:new({
        dimen = Geom:new({
          w = self.width,
          h = self.button_table:getSize().h,
        }),
        self.button_table,
      }),
    }),
  })

  self.movable = MovableContainer:new({
    self.dialog_frame,
  })
  self[1] = CenterContainer:new({
    dimen = Geom:new({
      w = Screen:getWidth(),
      h = Screen:getHeight(),
    }),
    self.movable,
  })
  self.key_events.ExitDialog = { { Device.input.group.Back } }
end

function KeyboardLayoutDialog:onClose()
  if self.parent then
    self.parent.keyboard_layout_dialog = nil
  end
end

function KeyboardLayoutDialog:onCloseDialog()
  local close_button = self.button_table:getButtonById("close")
  if close_button and close_button.enabled then
    close_button.callback()
    return true
  end
  return false
end

function KeyboardLayoutDialog:onFocusMove(args)
  local ret = FocusManager.onFocusMove(self, args)
  if self.cropping_widget then
    local step_grid = self.radio_button_table:getStepScrollGrid()
    if self.selected and self.selected.y <= #step_grid then
      local grid_row = step_grid[self.selected.y]
      local offset_y = self.cropping_widget:getScrolledOffset().y
      local visible_h = self.cropping_widget:getCropRegion().h
      if grid_row.top < offset_y or grid_row.bottom >= offset_y + visible_h then
        self.cropping_widget:_scrollBy(0, grid_row.top - offset_y, true)
      end
    end
  end
  return ret
end

return KeyboardLayoutDialog
