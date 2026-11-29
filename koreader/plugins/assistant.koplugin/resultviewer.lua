local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local MovableContainer = require("ui/widget/container/movablecontainer")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local Request = require("plugins/assistant.koplugin/request")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local Size = require("ui/size")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local gettext = require("gettext")
local protocols = require("plugins/assistant.koplugin/protocols/common")
local util = require("util")

local Screen = Device.screen

local CSS = [[
body {
  margin: 0;
  padding: 0;
  color: #000000;
  line-height: 1.35;
}
.context {
  font-size: 0.9em;
  margin-bottom: 0.6em;
}
blockquote {
  margin: 0 0 0.8em 0;
  padding: 0.4em 0.7em;
  border-left: 3px solid #444444;
  font-style: italic;
}
.hint {
  font-style: italic;
}
.turn {
  margin-top: 0.7em;
}
.label {
  font-weight: bold;
  font-size: 0.85em;
  margin-bottom: 0.2em;
}
.turn p {
  margin: 0.2em 0 0.5em 0;
}
.error {
  font-weight: bold;
}
]]

local ResultViewer = InputContainer:extend({
  modal = true,
  provider = nil,
  conversation = nil,
  quick_prompts = nil,
  annotate_prompt = nil,
  on_annotate = nil,
  width = nil,
  height = nil,
})

function ResultViewer:init()
  assert(type(self.provider) == "table", "provider is required")
  assert(type(self.conversation) == "table", "conversation is required")
  if self.on_annotate then
    assert(type(self.on_annotate) == "function")
    assert(
      type(self.annotate_prompt) == "string" and self.annotate_prompt ~= "",
      "annotate_prompt is required when on_annotate is provided"
    )
  end
  self.quick_prompts = self.quick_prompts or {}
  self.closed = false
  self.in_flight = false
  self.request = nil

  local screen_w = Screen:getWidth()
  local screen_h = Screen:getHeight()
  self.region = Geom:new({ w = screen_w, h = screen_h })
  self.width = self.width or (screen_w - Screen:scaleBySize(30))
  self.height = self.height or (screen_h - Screen:scaleBySize(30))
  self.title = string.format("%s (%s)", self.provider.name, self.provider.model)

  self.key_events.Exit = { { Device.input.group.Back } }
  if Device:isTouchDevice() then
    self.ges_events = {
      TapClose = {
        GestureRange:new({
          ges = "tap",
          range = self.region,
        }),
      },
      MultiSwipe = {
        GestureRange:new({
          ges = "multiswipe",
          range = self.region,
        }),
      },
    }
  end

  self.titlebar = TitleBar:new({
    width = self.width,
    align = "left",
    with_bottom_line = true,
    title = self.title,
    close_callback = function()
      self:onExit()
    end,
  })

  local rows = {}
  local quick_row = {}
  for i, entry in ipairs(self.quick_prompts) do
    table.insert(quick_row, {
      id = "quick_" .. i,
      text = entry.text,
      callback = function()
        self:send(entry.prompt, entry.text)
      end,
    })
    if #quick_row == 3 or i == #self.quick_prompts then
      table.insert(rows, quick_row)
      quick_row = {}
    end
  end

  if self.on_annotate then
    table.insert(rows, {
      {
        id = "annotate",
        text = gettext("Summarize and annotate"),
        enabled = self.conversation:hasAnswer(),
        callback = function()
          self:summarizeAndAnnotate()
        end,
      },
    })
  end

  table.insert(rows, {
    {
      id = "ask",
      text = gettext("Ask…"),
      callback = function()
        self:openAskDialog()
      end,
    },
    {
      id = "close",
      text = gettext("Close"),
      callback = function()
        self:onExit()
      end,
    },
  })

  local button_padding = Size.padding.default
  self.button_table = ButtonTable:new({
    width = self.width - 2 * button_padding,
    buttons = rows,
    zero_sep = true,
  })

  local body_padding = Size.padding.large
  local body_height = self.height
    - self.titlebar:getHeight()
    - self.button_table:getSize().h
  self._html_width = self.width - 2 * body_padding
  self._html_height = body_height - 2 * body_padding

  self.scroll_html = self:buildScrollHtml(self.conversation:renderHtml())
  self.body_frame = FrameContainer:new({
    padding = body_padding,
    margin = 0,
    bordersize = 0,
    self.scroll_html,
  })

  self.frame = FrameContainer:new({
    radius = Size.radius.window,
    padding = 0,
    margin = 0,
    background = Blitbuffer.COLOR_WHITE,
    VerticalGroup:new({
      self.titlebar,
      CenterContainer:new({
        dimen = Geom:new({
          w = self.width,
          h = self.body_frame:getSize().h,
        }),
        self.body_frame,
      }),
      CenterContainer:new({
        dimen = Geom:new({
          w = self.width,
          h = self.button_table:getSize().h,
        }),
        self.button_table,
      }),
    }),
  })

  self.movable = MovableContainer:new({ self.frame })
  self[1] = WidgetContainer:new({
    align = "center",
    dimen = self.region,
    self.movable,
  })
end

function ResultViewer:buildScrollHtml(html_body)
  return ScrollHtmlWidget:new({
    html_body = html_body,
    css = CSS,
    default_font_size = Screen:scaleBySize(20),
    width = self._html_width,
    height = self._html_height,
    dialog = self,
  })
end

function ResultViewer:updateContent(html_body, scroll_to_bottom)
  self.scroll_html:free()
  self.scroll_html = self:buildScrollHtml(html_body)
  self.body_frame[1] = self.scroll_html
  if scroll_to_bottom then
    self.scroll_html:scrollToRatio(1)
  end
  UIManager:setDirty(self, function()
    return "partial", self.frame.dimen
  end)
end

function ResultViewer:isBusy()
  return self.in_flight
end

function ResultViewer:updateButtons()
  local idle = not self:isBusy()
  local function set_state(id, enabled)
    local btn = self.button_table:getButtonById(id)
    if btn then
      if enabled then
        btn:enable()
      else
        btn:disable()
      end
      btn:refresh()
    end
  end
  for i = 1, #self.quick_prompts do
    set_state("quick_" .. i, idle)
  end
  set_state("ask", idle)
  set_state("annotate", idle and self.conversation:hasAnswer())
end

function ResultViewer:openAskDialog()
  if self:isBusy() then
    return
  end
  local dialog
  dialog = InputDialog:new({
    title = gettext("Ask"),
    input = "",
    input_multiline = true,
    allow_newline = true,
    buttons = {
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            UIManager:close(dialog)
          end,
        },
        {
          text = gettext("Send"),
          is_enter_default = true,
          callback = function()
            local prompt = util.trim(dialog:getInputText())
            if prompt == "" then
              Notification:notify(gettext("Please enter a question."))
              return
            end
            UIManager:close(dialog)
            self:send(prompt)
          end,
        },
      },
    },
  })
  UIManager:show(dialog)
end

function ResultViewer:runRequest(prompt, display_label, on_reply)
  assert(not self.closed, "cannot send on a closed ResultViewer")
  if self.in_flight then
    return
  end

  local proto = protocols.get(self.provider.protocol)
  local req = proto.buildRequest(
    self.provider,
    self.conversation:buildMessages(prompt)
  )

  NetworkMgr:runWhenOnline(function()
    if self.closed or self.in_flight then
      return
    end
    self.in_flight = true
    self:updateButtons()
    self:updateContent(
      self.conversation:renderHtml({
        label = display_label or prompt,
        status = gettext("Thinking…"),
      }),
      true
    )

    self.request = Request.send(req, function(code, body)
      self.request = nil
      self.in_flight = false
      assert(not self.closed, "reply callback fired after ResultViewer closed")
      local reply, err = proto.parseReply(code, body)
      if reply then
        on_reply(reply)
      else
        self:updateContent(
          self.conversation:renderHtml({
            label = display_label or prompt,
            error = err,
          }),
          true
        )
        self:updateButtons()
      end
    end)
  end)
end

function ResultViewer:send(prompt, display_label)
  self:runRequest(prompt, display_label, function(reply)
    self.conversation:addExchange(prompt, reply, display_label)
    self:updateContent(self.conversation:renderHtml(), true)
    self:updateButtons()
  end)
end

function ResultViewer:summarizeAndAnnotate()
  assert(type(self.on_annotate) == "function")
  if not self.conversation:hasAnswer() then
    return
  end
  self:runRequest(
    self.annotate_prompt,
    gettext("Summarize and annotate"),
    function(summary)
      self.on_annotate(summary)
      self:onExit()
    end
  )
end

function ResultViewer:onShow()
  UIManager:setDirty(self, function()
    return "partial", self.frame.dimen
  end)
  return true
end

function ResultViewer:onTapClose(_, ges_ev)
  if ges_ev.pos:notIntersectWith(self.frame.dimen) then
    self:onExit()
  end
  return true
end

function ResultViewer:onMultiSwipe()
  self:onExit()
  return true
end

function ResultViewer:onExit()
  UIManager:close(self)
  return true
end

function ResultViewer:onClose()
  self.closed = true
  if self.request then
    local handle = self.request
    self.request = nil
    handle.cancel()
  end
  if self.scroll_html then
    self.scroll_html:free()
  end
  UIManager:setDirty(nil, function()
    return "partial", self.frame.dimen
  end)
end

return ResultViewer
