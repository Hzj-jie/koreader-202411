--[[--
Widget for taking multiple user inputs.

Example for input of two strings and a number:

    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local @{ui.uimanager|UIManager} = require("ui/uimanager")
    local @{gettext|_} = require("gettext")

    local sample_input
    sample_input = MultiInputDialog:new{
        title = gettext("Title to show"),
        fields = {
            {
                description = gettext("Describe this field"),
                -- input_type = nil, -- default for text
                text = gettext("First input"),
                hint = gettext("Name"),
            },
            {
                text = "",
                hint = gettext("Address"),
            },
            {
                description = gettext("Enter a number"),
                input_type = "number",
                text = 666,
                hint = 123,
            },
        },
        buttons = {
            {
                {
                    text = gettext("Cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(sample_input)
                    end
                },
                {
                    text = gettext("Info"),
                    callback = function()
                        -- do something
                    end
                },
                {
                    text = gettext("Use settings"),
                    callback = function(menu)
                        local fields = sample_input:getFields()
                        -- check for user input
                        if fields[1] ~= "" and fields[2] ~= ""
                            and fields[3] ~= 0 then
                            -- insert code here
                            UIManager:close(sample_input)
                            -- If we have a touch menu: Update menu entries,
                            -- when called from a menu
                            if menu then
                                menu:updateItems()
                            end
                        else
                            -- not all fields where entered
                        end
                    end
                },
            },
        },
    }
    UIManager:show(sample_input)
    sample_input:showKeyboard()
It is strongly recommended to use a text describing the action to be
executed, as demonstrated in the example above. If the resulting phrase would be
longer than three words it should just read "OK".
--]]
--

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InputDialog = require("ui/widget/inputdialog")
local InputText = require("ui/widget/inputtext")
local MovableContainer = require("ui/widget/container/movablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Screen = Device.screen

local MultiInputDialog = InputDialog:extend({
  fields = nil, -- array, mandatory
  input_fields = nil, -- array
  focused_field_idx = 1,
  description_padding = Size.padding.default,
  description_margin = Size.margin.small,
  bottom_v_padding = Size.padding.default,
  enter_callback = nil, -- applied to all fields
})

function MultiInputDialog:init()
  -- In case of reinit, murder our previous input widgets before InputDialog.init
  -- so stale VK instances are cleaned up without closing _input_widget twice.
  if self.input_fields then
    assert(self._input_widget ~= nil)
    for _, widget in ipairs(self.input_fields) do
      widget:onClose()
    end
    self.input_fields = nil
    self._input_widget = nil
  end
  -- init title and buttons in base class
  InputDialog.init(self)
  -- Kick InputDialog's own field out of the layout, we're not using it
  table.remove(self.layout, 1)
  -- Also murder said input field *and* its VK, or we get two of them and shit gets hilariously broken real fast...
  self._input_widget:onClose()
  self._should_show_keyboard = true

  local VerticalGroupData = VerticalGroup:new({
    align = "left",
    self.title_bar,
  })
  local content_width = math.floor(self.width * 0.9)

  self.input_fields = {}
  local input_description = {}
  for i, field in ipairs(self.fields) do
    if field.text_type == "password" then
      field.is_password_type = true
    end
    local input_field_tmp = InputText:new({
      text = field.text,
      hint = field.hint,
      input_type = field.input_type,
      text_type = field.text_type,
      is_password_type = field.is_password_type,
      face = self.input_face,
      width = content_width,
      idx = i,
      focused = i == self.focused_field_idx,
      scroll = false,
      parent = self,
      padding = field.padding,
      margin = field.margin,
      -- Allow these to be specified per field if needed
      alignment = field.alignment or self.alignment,
      justified = field.justified or self.justified,
      lang = field.lang or self.lang,
      para_direction_rtl = field.para_direction_rtl or self.para_direction_rtl,
      auto_para_direction = field.auto_para_direction
        or self.auto_para_direction,
      alignment_strict = field.alignment_strict or self.alignment_strict,
      enter_callback = self.enter_callback,
    })
    table.insert(self.input_fields, input_field_tmp)
    --- @fixme: This is semi-broken when text_type is password, as we actually end up with the checkbox instead of the field,
    --          and a "Press" on the checkbox will actually focus the password field and *not* check the box.
    -- addWidget may have added stuff below us, so make sure we insert above that...
    table.insert(self.layout, i, { input_field_tmp })
    if field.description then
      input_description[i] = FrameContainer:new({
        padding = self.description_padding,
        margin = self.description_margin,
        bordersize = 0,
        TextBoxWidget:new({
          text = field.description,
          face = Font:getFace("x_smallinfofont"),
          width = content_width,
        }),
      })
      table.insert(
        VerticalGroupData,
        CenterContainer:new({
          dimen = Geom:new({
            w = self.title_bar:getSize().w,
            h = input_description[i]:getSize().h,
          }),
          input_description[i],
        })
      )
    end
    table.insert(
      VerticalGroupData,
      CenterContainer:new({
        dimen = Geom:new({
          w = self.title_bar:getSize().w,
          h = input_field_tmp:getSize().h,
        }),
        input_field_tmp,
      })
    )
  end

  -- Add same vertical space after than before InputText
  table.insert(
    VerticalGroupData,
    CenterContainer:new({
      dimen = Geom:new({
        w = self.title_bar:getSize().w,
        h = self.description_padding + self.description_margin,
      }),
      VerticalSpan:new({
        height = self.description_padding + self.description_margin,
      }),
    })
  )
  -- buttons
  table.insert(
    VerticalGroupData,
    CenterContainer:new({
      dimen = Geom:new({
        w = self.title_bar:getSize().w,
        h = self.button_table:getSize().h,
      }),
      self.button_table,
    })
  )

  self.dialog_frame = FrameContainer:new({
    radius = Size.radius.window,
    bordersize = Size.border.window,
    padding = 0,
    margin = 0,
    background = Blitbuffer.COLOR_WHITE,
    VerticalGroupData,
  })

  self._input_widget = self.input_fields[self.focused_field_idx]

  local frame = self.dialog_frame
  if self.is_movable then
    self.movable = MovableContainer:new({
      self.dialog_frame,
    })
    if self._moved_offset then
      self.movable:setMovedOffset(self._moved_offset)
    end
    frame = self.movable
  end

  self[1] = CenterContainer:new({
    dimen = Geom:new({
      w = Screen:getWidth(),
      h = Screen:getHeight() - self._input_widget:getKeyboardDimen().h,
    }),
    ignore_if_over = "height",
    frame,
  })

  if self._added_widgets then
    for _, widget in ipairs(self._added_widgets) do
      self:addWidget(widget, true)
    end
  end

  self:setDirty(function()
    return "ui", self.dialog_frame.dimen
  end)
end

function MultiInputDialog:getFields()
  local fields = {}
  for i, field in ipairs(self.input_fields) do
    table.insert(fields, field:getText())
  end
  return fields
end

function MultiInputDialog:onSwitchFocus(inputbox)
  -- unfocus current inputbox and close its existing keyboard
  self:_closeKeyboard()

  UIManager:setDirty(nil, function()
    return "ui", self.dialog_frame.dimen
  end)

  -- focus new inputbox
  self._input_widget = inputbox
  self.focused_field_idx = inputbox.idx

  self._should_show_keyboard = true
  self:showKeyboard()
end

function MultiInputDialog:onKeyboardHeightChanged()
  local visible = self:isKeyboardVisible()
  local fields = self.input_fields -- backup entered text
  self:saveViewPos()
  if self._added_widgets then
    -- prevent these externally added widgets from being freed as :init() will re-add them
    local vgroup = self.dialog_frame[1]
    for i = 1, #self._added_widgets do
      table.remove(vgroup, #vgroup - 2)
    end
  end
  self:free()
  self._should_show_keyboard = visible
  for i, field in ipairs(self.fields) do -- restore entered text and type
    field.text = fields[i].text
    field.text_type = fields[i].text_type
  end
  self:init()
  if self._should_show_keyboard then
    self:showKeyboard()
  end
  UIManager:setDirty("all", "flashui")
end

function MultiInputDialog:addWidget(widget, re_init)
  table.insert(self.layout, #self.layout, { widget })
  if not re_init then -- backup widget for re-init
    widget = CenterContainer:new({
      dimen = Geom:new({
        w = self.width,
        h = widget:getSize().h,
      }),
      widget,
    })
    if not self._added_widgets then
      self._added_widgets = {}
    end
    table.insert(self._added_widgets, widget)
  end
  -- insert widget before the bottom buttons and their previous vspan
  local vgroup = self.dialog_frame[1]
  table.insert(vgroup, #vgroup - 1, widget)
end

return MultiInputDialog
