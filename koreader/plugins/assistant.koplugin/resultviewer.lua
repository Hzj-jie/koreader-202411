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
local Settings = require("plugins/assistant.koplugin/settings")
local Size = require("ui/size")
local T = require("ffi/util").template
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
.hint {
  font-style: italic;
  margin: 0.2em 0 0.5em 0;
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
  assert(type(self.quick_prompts) == "table", "quick_prompts is required")
  if self.on_annotate then
    assert(type(self.on_annotate) == "function")
    assert(
      type(self.annotate_prompt) == "string" and self.annotate_prompt ~= "",
      "annotate_prompt is required when on_annotate is provided"
    )
  end
  self.closed = false
  self.in_flight = false
  self._queued_token = nil
  self.request = nil
  self.ask_draft = nil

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
        text = gettext("Save conversation as note"),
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

function ResultViewer:updateContent(html_body, target_page)
  self.scroll_html:free()
  self.scroll_html = self:buildScrollHtml(html_body)
  self.body_frame[1] = self.scroll_html
  self.scroll_html:scrollToRatio(
    (target_page - 0.5) / self.scroll_html.htmlbox_widget.page_count
  )
  UIManager:setDirty(self, function()
    return "partial", self.frame.dimen
  end)
end

function ResultViewer:updateButtons()
  local idle = not self.in_flight
  local function set_state(id, enabled)
    local btn = assert(self.button_table:getButtonById(id))
    if enabled then
      btn:enable()
    else
      btn:disable()
    end
    btn:refresh()
  end
  for i = 1, #self.quick_prompts do
    set_state("quick_" .. i, idle)
  end
  set_state("ask", idle)
  if self.on_annotate then
    set_state("annotate", idle and self.conversation:hasAnswer())
  end
end

function ResultViewer:openAskDialog()
  assert(not self.in_flight, "cannot open Ask dialog while request is in flight")
  if self._queued_token then
    self._queued_token = nil
    self:updateContent(
      self.conversation:renderHtml(),
      self.scroll_html.htmlbox_widget.page_number
    )
  end
  local dialog
  dialog = InputDialog:new({
    title = gettext("Ask"),
    input = self.ask_draft or "",
    allow_newline = true,
    text_height = math.floor(Screen:getHeight() * 0.2),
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
            local raw_input = dialog:getInputText()
            local prompt = util.trim(raw_input)
            if prompt == "" then
              Notification:notify(gettext("Please enter a question."))
              return
            end
            UIManager:close(dialog)
            self.ask_draft = raw_input
            self:send(prompt, nil, true)
          end,
        },
      },
    },
  })
  UIManager:show(dialog)
end

function ResultViewer:runRequest(prompt, display_label, on_reply)
  assert(not self.closed, "cannot send on a closed ResultViewer")
  assert(not self.in_flight, "request already in flight")

  local function render_error(err_msg, target_page)
    self:updateContent(
      self.conversation:renderHtml({
        label = display_label or prompt,
        error = err_msg,
        hint = T(
          gettext("You can tap %1 again to resend the request."),
          display_label or gettext("Ask…")
        ),
      }),
      target_page
    )
  end

  local token = {}
  self._queued_token = token

  local ran = NetworkMgr:runWhenOnline(function()
    if self._queued_token ~= token then
      return
    end
    self._queued_token = nil
    assert(not self.closed, "queued callback fired after ResultViewer closed")
    assert(not self.in_flight, "queued callback fired while request in flight")

    local req_provider, key_err = Settings.resolveProvider(self.provider)
    if not req_provider then
      render_error(key_err, math.huge)
      return
    end

    local proto = protocols.get(req_provider.protocol)
    local req = proto.buildRequest(
      req_provider,
      self.conversation:buildMessages(prompt)
    )
    self.in_flight = true
    self:updateButtons()
    self:updateContent(
      self.conversation:renderHtml({
        label = display_label or prompt,
        status = gettext("Thinking…"),
      }),
      math.huge
    )
    local thinking_page = self.scroll_html.htmlbox_widget.page_number

    self.request = Request.send(req, function(code, body)
      self.request = nil
      self.in_flight = false
      assert(not self.closed, "reply callback fired after ResultViewer closed")
      local reply, err = proto.parseReply(code, body)
      if reply then
        on_reply(reply, thinking_page)
      else
        render_error(err, thinking_page)
        self:updateButtons()
      end
    end)
  end)

  if not ran then
    self:updateContent(
      self.conversation:renderHtml({
        label = display_label or prompt,
        status = gettext("Waiting for network…"),
      }),
      math.huge
    )
  end
end

function ResultViewer:send(prompt, display_label, from_ask)
  self:runRequest(prompt, display_label, function(reply, thinking_page)
    if from_ask then
      self.ask_draft = nil
    end
    self.conversation:addExchange(prompt, reply, display_label)
    self:updateContent(self.conversation:renderHtml(), thinking_page)
    self:updateButtons()
  end)
end

function ResultViewer:summarizeAndAnnotate()
  assert(type(self.on_annotate) == "function")
  assert(self.conversation:hasAnswer(), "cannot annotate without an answer")
  self:runRequest(
    self.annotate_prompt,
    gettext("Save conversation as note"),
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
  if self.quick_prompts[1] then
    self:send(self.quick_prompts[1].prompt, self.quick_prompts[1].text)
  end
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
  self._queued_token = nil
  if self.request then
    local handle = self.request
    self.request = nil
    handle.cancel()
  end
  UIManager:setDirty(nil, function()
    return "partial", self.frame.dimen
  end)
end

return ResultViewer
