local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local gettext = require("gettext")

local Screen = Device.screen

local Generator = require("plugins/mathpuzzle.koplugin/mathpuzzle_generator")

local MathPuzzleScreen = InputContainer:extend({
  name = "mathpuzzle_screen",
  plugin = nil,
  mode = nil,
  focused_idx = 1,
  round_correct = 0,
  round_wrong = 0,
})

function MathPuzzleScreen:init()
  assert(self.plugin, "MathPuzzleScreen requires a plugin instance")

  self.dimen = Geom:new({
    w = Screen:getWidth(),
    h = Screen:getHeight(),
  })

  if Device:hasKeys() then
    self.key_events.Back = { { Device.input.group.Back } }
  end

  if not self.mode then
    self.mode = Generator.getModeById("add_sub_100")
  end
  self.problems = Generator.generateProblems(self.mode)

  if not self.plugin.session_start_time then
    self.plugin.session_start_time = os.time()
  end

  self:_buildUI()
end

function MathPuzzleScreen:getHeaderStatsText()
  local session_correct = self.plugin.session_correct
  local session_wrong = self.plugin.session_wrong
  local total_attempted = session_correct + session_wrong
  local score_str = "-"
  if total_attempted > 0 then
    local pct = math.floor((session_correct / total_attempted) * 100)
    score_str = string.format("%d%%", pct)
  end
  return string.format(
    gettext("Correct: %d  ·  Wrong: %d  ·  Score: %s"),
    session_correct,
    session_wrong,
    score_str
  )
end

function MathPuzzleScreen:getTimeText()
  local start_time = self.plugin.session_start_time
  local mins = math.floor(math.max(0, os.time() - start_time) / 60)
  return string.format(
    gettext("Time: %s"),
    gettext.T_N("%1 minute", "%1 minutes", mins)
  )
end

function MathPuzzleScreen:onTimesChange_1M()
  if self.time_widget:setText(self:getTimeText()) then
    self.time_container:scheduleRepaint()
  end
end

function MathPuzzleScreen:selectField(idx)
  if idx == self.focused_idx then
    return
  end
  local prev_idx = self.focused_idx
  self.focused_idx = idx

  self:_updateInputButton(prev_idx)
  self:_updateInputButton(idx)
end

function MathPuzzleScreen:_updateInputButton(idx)
  local btn = self.input_buttons[idx]
  local is_focused = (idx == self.focused_idx)
  local val = btn:getText()
  local display_text = val ~= "" and val or (is_focused and "_" or " ")
  local border = is_focused and Size.border.thick or Size.border.thin
  local pad_delta = Size.border.thick - border

  Button.setText(btn, display_text, btn.width)
  btn.bordersize = border
  btn.padding_h = btn.base_padding_h + pad_delta
  btn.padding_v = btn.base_padding_v + pad_delta
  btn.background = is_focused and Blitbuffer.COLOR_LIGHT_GRAY
    or Blitbuffer.COLOR_WHITE
  if btn.frame then
    btn.frame.bordersize = btn.bordersize
    btn.frame.padding_left = btn.padding_h
    btn.frame.padding_right = btn.padding_h
    btn.frame.padding_top = btn.padding_v
    btn.frame.padding_bottom = btn.padding_v
    btn.frame.background = btn.background
  end
  btn:scheduleRepaint()
end

function MathPuzzleScreen:_clearMark(idx)
  local prob = self.problems[idx]
  if not prob.checked then
    assert(prob.is_correct == nil)
    return
  end
  prob.checked = false
  prob.is_correct = nil
  self.mark_widgets[idx]:setText("")
  self.mark_containers[idx]:scheduleRepaint()
end

function MathPuzzleScreen:inputDigit(digit_char)
  local btn = self.input_buttons[self.focused_idx]
  local current = btn:getText()
  if #current < 6 then
    btn:setText(current .. digit_char)
  end
end

function MathPuzzleScreen:backspace()
  local btn = self.input_buttons[self.focused_idx]
  local current = btn:getText()
  if #current > 0 then
    btn:setText(current:sub(1, -2))
  end
end

function MathPuzzleScreen:nextField()
  if self.focused_idx < #self.input_buttons then
    self:selectField(self.focused_idx + 1)
  else
    self:selectField(1)
  end
end

function MathPuzzleScreen:prevField()
  if self.focused_idx <= 1 then
    self:selectField(#self.input_buttons)
  else
    self:selectField(self.focused_idx - 1)
  end
end

function MathPuzzleScreen:_handleKey(key)
  local key_str
  if type(key) == "table" then
    key_str = key.key or key.symbol or tostring(key)
  else
    key_str = tostring(key)
  end

  if key_str:match("^[0-9]$") then
    self:inputDigit(key_str)
    return true
  elseif key_str == "BackSpace" or key_str == "Delete" then
    self:backspace()
    return true
  elseif key_str == "Return" or key_str == "KP_Enter" or key_str == "Enter" then
    self:nextField()
    return true
  elseif key_str == "Tab" then
    self:nextField()
    return true
  elseif key_str == "Up" or key_str == "Left" then
    self:prevField()
    return true
  elseif key_str == "Down" or key_str == "Right" then
    self:nextField()
    return true
  elseif key_str == "Escape" or key_str == "Close" or key_str == "Back" then
    self:confirmExit()
    return true
  end
  return false
end

function MathPuzzleScreen:onKeyPress(key)
  if self:_handleKey(key) then
    return true
  end
  return InputContainer.onKeyPress(self, key)
end

function MathPuzzleScreen:onKeyRepeat(key)
  if self:_handleKey(key) then
    return true
  end
  return InputContainer.onKeyRepeat(self, key)
end

function MathPuzzleScreen:onTextInput(text)
  if type(text) == "string" and text:match("^[0-9]$") then
    self:inputDigit(text)
    return true
  end
  return false
end

function MathPuzzleScreen:_buildUI()
  local screen_w = Screen:getWidth()

  self.input_buttons = {}
  self.mark_widgets = {}
  self.mark_containers = {}

  self.title_bar = TitleBar:new({
    width = screen_w,
    title = self.mode.title,
    subtitle = self:getHeaderStatsText(),
    subtitle_face = Font:getFace("smallinfofont"),
    fullscreen = true,
    left_icon = "chevron.left",
    left_icon_tap_callback = function()
      self:confirmExit(function()
        self:_showModeMenu()
      end)
    end,
    close_callback = function()
      self:confirmExit()
    end,
  })
  self.title_bar_container = FrameContainer:new({
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = 0,
    margin = 0,
    self.title_bar,
  })

  self.time_widget = TextWidget:new({
    text = self:getTimeText(),
    face = Font:getFace("smallinfofont"),
    alignment = "center",
  })
  self.time_container = FrameContainer:new({
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = 0,
    margin = 0,
    self.time_widget,
  })

  local count = #self.problems
  local is_single_column = (count <= 5) or self.mode.single_column

  local avail_col_w = Screen:getWidth() - 2 * Size.padding.default
  local col_scale = math.min(
    1,
    avail_col_w
      / Screen:scaleByDPI(
        is_single_column and (175 + 6 + 80 + 4 + 25)
          or (2 * (150 + 6 + 80 + 4 + 25) + 28)
      )
  )
  local col_gap = math.floor(Screen:scaleByDPI(28) * col_scale)
  local expr_width =
    math.floor(Screen:scaleByDPI(is_single_column and 175 or 150) * col_scale)
  local input_width = math.floor(Screen:scaleByDPI(80) * col_scale)
  local mark_width = math.floor(Screen:scaleByDPI(25) * col_scale)
  local row_padding = Screen:scaleByDPI(is_single_column and 16 or 22)

  local left_col = VerticalGroup:new({
    align = is_single_column
        and (self.problems[1].inline_blanks and "center" or "right")
      or "left",
  })
  local right_col = VerticalGroup:new({ align = "left" })

  local font_face = Font:getFace("cfont")

  local function createAnswerButton(
    i,
    prob,
    width,
    height,
    pad_v,
    pad_h,
    blank_idx
  )
    local btn_idx = #self.input_buttons + 1
    local is_focused = (btn_idx == self.focused_idx)
    local val = blank_idx and prob.user_answers[blank_idx] or prob.user_answer

    local border = is_focused and Size.border.thick or Size.border.thin
    local pad_delta = Size.border.thick - border

    local input_btn = Button:new({
      text = val ~= "" and val or (is_focused and "_" or " "),
      width = width,
      height = height,
      bordersize = border,
      background = is_focused and Blitbuffer.COLOR_LIGHT_GRAY
        or Blitbuffer.COLOR_WHITE,
      padding_v = pad_v + pad_delta,
      padding_h = pad_h + pad_delta,
      margin = 0,
      feedback_highlight = false,
      callback = function()
        self:selectField(btn_idx)
      end,
    })

    input_btn.base_padding_v = pad_v
    input_btn.base_padding_h = pad_h
    input_btn.prob_id = i
    input_btn.blank_idx = blank_idx
    input_btn.getText = function()
      if blank_idx then
        return prob.user_answers[blank_idx]
      end
      return prob.user_answer
    end
    input_btn.setText = function(_, txt)
      if blank_idx then
        prob.user_answers[blank_idx] = tostring(txt)
      else
        prob.user_answer = tostring(txt)
      end
      self:_clearMark(i)
      self:_updateInputButton(btn_idx)
    end

    self.input_buttons[btn_idx] = input_btn
    return input_btn
  end

  local function buildRow(i)
    local prob = self.problems[i]

    local mark_widget = TextWidget:new({
      text = "",
      face = font_face,
      max_width = mark_width,
    })
    local mark_container = FrameContainer:new({
      width = mark_width,
      background = Blitbuffer.COLOR_WHITE,
      bordersize = 0,
      padding = 0,
      margin = 0,
      mark_widget,
    })
    self.mark_widgets[i] = mark_widget
    self.mark_containers[i] = mark_container

    if prob.inline_blanks then
      local row_group = HorizontalGroup:new({ align = "center" })
      local btn_w = Screen:scaleByDPI(44)
      local btn_h = Screen:scaleByDPI(34)
      local span_w = Screen:scaleByDPI(3)

      for k = 1, #prob.terms do
        if prob.blanks[k] then
          table.insert(
            row_group,
            createAnswerButton(
              i,
              prob,
              btn_w,
              btn_h,
              Screen:scaleByDPI(2),
              Screen:scaleByDPI(2),
              k
            )
          )
        else
          local num_widget = TextWidget:new({
            text = tostring(prob.terms[k]),
            face = font_face,
          })
          table.insert(row_group, num_widget)
        end

        if k < #prob.terms then
          local comma_widget = TextWidget:new({
            text = ",",
            face = font_face,
          })
          table.insert(row_group, comma_widget)
          table.insert(row_group, HorizontalSpan:new({ width = span_w }))
        end
      end

      table.insert(
        row_group,
        HorizontalSpan:new({ width = Screen:scaleByDPI(8) })
      )
      table.insert(row_group, mark_container)

      return row_group
    elseif prob.text:find("___") then
      local prefix, suffix = prob.text:match("^(.-)___(.*)$")
      local row_group = HorizontalGroup:new({ align = "center" })

      prefix = prefix:match("^(.-)%s*$")
      if prefix ~= "" then
        table.insert(
          row_group,
          TextWidget:new({
            text = prefix,
            face = font_face,
          })
        )
        table.insert(
          row_group,
          HorizontalSpan:new({ width = Screen:scaleByDPI(4) })
        )
      end

      table.insert(
        row_group,
        createAnswerButton(
          i,
          prob,
          Screen:scaleByDPI(44),
          Screen:scaleByDPI(34),
          Screen:scaleByDPI(2),
          Screen:scaleByDPI(2)
        )
      )

      suffix = suffix:match("^%s*(.-)$")
      if suffix ~= "" then
        table.insert(
          row_group,
          HorizontalSpan:new({ width = Screen:scaleByDPI(4) })
        )
        table.insert(
          row_group,
          TextWidget:new({
            text = suffix,
            face = font_face,
          })
        )
      end

      table.insert(
        row_group,
        HorizontalSpan:new({ width = Screen:scaleByDPI(8) })
      )
      table.insert(row_group, mark_container)

      return row_group
    else
      return HorizontalGroup:new({
        TextWidget:new({
          text = prob.text,
          face = font_face,
          width = expr_width,
          alignment = "right",
        }),
        HorizontalSpan:new({ width = Screen:scaleByDPI(6) }),
        createAnswerButton(
          i,
          prob,
          input_width,
          nil,
          Screen:scaleByDPI(4),
          Screen:scaleByDPI(4)
        ),
        HorizontalSpan:new({ width = Screen:scaleByDPI(4) }),
        mark_container,
      })
    end
  end

  local function createTopMarkSlot(i, width, height, face)
    local mark_widget = TextWidget:new({
      text = "",
      face = face,
      max_width = width,
    })
    local mark_container = FrameContainer:new({
      width = width,
      height = height,
      background = Blitbuffer.COLOR_WHITE,
      bordersize = 0,
      padding = 0,
      margin = 0,
      CenterContainer:new({
        dimen = Geom:new({ w = width, h = height }),
        mark_widget,
      }),
    })
    self.mark_widgets[i] = mark_widget
    self.mark_containers[i] = mark_container
    return mark_container
  end

  local columns_group
  if self.mode.type == "math_snake" then
    local cols = 4
    assert((count + 1) % cols == 0)
    local num_rows = (count + 1) / cols
    local mark_face = Font:getFace("x_smallinfofont")
    local snake_scale =
      math.min(1, avail_col_w / Screen:scaleByDPI(cols * 64 + (cols - 1) * 70))
    local node_w = math.floor(Screen:scaleByDPI(64) * snake_scale)
    local h_conn_w = math.floor(Screen:scaleByDPI(70) * snake_scale)
    local node_h = Screen:scaleByDPI(34)
    local mark_h = TextWidget:new({ text = " ✓", face = mark_face })
      :getSize().h

    local function buildConnector(text, w, h)
      return CenterContainer:new({
        dimen = Geom:new({ w = w, h = h }),
        TextWidget:new({
          text = text,
          face = mark_face,
        }),
      })
    end

    local step_slots = {}
    for i = 1, count do
      step_slots[i] = VerticalGroup:new({
        align = "center",
        createTopMarkSlot(i, node_w, mark_h, mark_face),
        createAnswerButton(
          i,
          self.problems[i],
          node_w,
          node_h,
          Screen:scaleByDPI(2),
          Screen:scaleByDPI(2)
        ),
      })
    end

    columns_group = VerticalGroup:new({ align = "center" })
    for r = 1, num_rows do
      local is_ltr = (r % 2 == 1)
      local row_group = HorizontalGroup:new({
        align = "center",
        allow_mirroring = false,
      })
      for c = 1, cols do
        local p = is_ltr and ((r - 1) * cols + c) or (r * cols - c + 1)
        table.insert(row_group, p == 1 and VerticalGroup:new({
          align = "center",
          VerticalSpan:new({ height = mark_h }),
          Button:new({
            text = tostring(self.problems[1].a),
            width = node_w,
            height = node_h,
            bordersize = Size.border.thin,
            background = Blitbuffer.COLOR_WHITE,
            padding_v = Screen:scaleByDPI(2)
              + (Size.border.thick - Size.border.thin),
            padding_h = Screen:scaleByDPI(2)
              + (Size.border.thick - Size.border.thin),
            margin = 0,
          }),
        }) or step_slots[p - 1])
        if c < cols then
          local conn_prob = self.problems[is_ltr and p or (p - 1)]
          table.insert(
            row_group,
            VerticalGroup:new({
              align = "center",
              VerticalSpan:new({ height = mark_h }),
              buildConnector(
                is_ltr and string.format("%s %d →", conn_prob.op, conn_prob.b)
                  or string.format("← %s %d", conn_prob.op, conn_prob.b),
                h_conn_w,
                node_h
              ),
            })
          )
        end
      end
      table.insert(columns_group, row_group)

      if r < num_rows then
        local turn_prob = self.problems[r * cols]
        local turn_conn = buildConnector(
          string.format("%s %d ↓", turn_prob.op, turn_prob.b),
          node_w,
          mark_h
        )
        local turn_spacer =
          HorizontalSpan:new({ width = (cols - 1) * (node_w + h_conn_w) })
        table.insert(columns_group, is_ltr and HorizontalGroup:new({
          align = "center",
          allow_mirroring = false,
          turn_spacer,
          turn_conn,
        }) or HorizontalGroup:new({
          align = "center",
          allow_mirroring = false,
          turn_conn,
          turn_spacer,
        }))
      end
    end
  elseif self.mode.type == "math_equato" then
    local node_w = Screen:scaleByDPI(68)
    local h_conn_w = Screen:scaleByDPI(34)
    local node_h = Screen:scaleByDPI(32)
    local pad = Screen:scaleByDPI(2)
    local small_face = Font:getFace("xx_smallinfofont")
    local op_face = Font:getFace("x_smallinfofont")
    local given_face = Font:getFace("cfont", 20)
    local mark_h = TextWidget:new({ text = " ✓", face = small_face })
      :getSize().h
    local v_op_h = TextWidget:new({ text = "=", face = op_face }):getSize().h

    local bank = {}
    local blank_at = { {}, {}, {} }
    local blank_buttons = {}
    for i, prob in ipairs(self.problems) do
      table.insert(bank, prob.answer)
      blank_at[prob.row][prob.col] = i
      blank_buttons[i] = createAnswerButton(i, prob, node_w, node_h, pad, pad)
    end
    table.sort(bank)
    local box_h = blank_buttons[1]:getSize().h

    columns_group = VerticalGroup:new({
      align = "center",
      TextWidget:new({
        text = string.format(
          gettext("Number bank: %s"),
          table.concat(bank, "  ")
        ),
        face = small_face,
      }),
      VerticalSpan:new({ height = Screen:scaleByDPI(6) }),
    })

    for r = 1, 3 do
      local row_group = HorizontalGroup:new({
        align = "center",
        allow_mirroring = false,
      })
      for c = 1, 3 do
        local blank_idx = blank_at[r][c]
        if blank_idx then
          table.insert(
            row_group,
            VerticalGroup:new({
              align = "center",
              createTopMarkSlot(blank_idx, node_w, mark_h, small_face),
              blank_buttons[blank_idx],
            })
          )
        else
          table.insert(
            row_group,
            VerticalGroup:new({
              align = "center",
              VerticalSpan:new({ height = mark_h }),
              CenterContainer:new({
                dimen = Geom:new({ w = node_w, h = box_h }),
                TextWidget:new({
                  text = tostring(self.problems.grid[r][c]),
                  face = given_face,
                  bold = true,
                }),
              }),
            })
          )
        end
        if c < 3 then
          table.insert(
            row_group,
            VerticalGroup:new({
              align = "center",
              VerticalSpan:new({ height = mark_h }),
              CenterContainer:new({
                dimen = Geom:new({ w = h_conn_w, h = box_h }),
                TextWidget:new({
                  text = self.problems.row_ops[r][c],
                  face = op_face,
                }),
              }),
            })
          )
        end
      end
      table.insert(columns_group, row_group)

      if r < 3 then
        local v_row = HorizontalGroup:new({
          align = "center",
          allow_mirroring = false,
        })
        for c = 1, 3 do
          table.insert(
            v_row,
            CenterContainer:new({
              dimen = Geom:new({ w = node_w, h = v_op_h }),
              TextWidget:new({
                text = self.problems.col_ops[c][r],
                face = op_face,
              }),
            })
          )
          if c < 3 then
            table.insert(v_row, HorizontalSpan:new({ width = h_conn_w }))
          end
        end
        table.insert(columns_group, v_row)
      end
    end
  elseif is_single_column then
    for i = 1, count do
      table.insert(left_col, buildRow(i))
      if i < count then
        table.insert(left_col, VerticalSpan:new({ height = row_padding }))
      end
    end
    columns_group = HorizontalGroup:new({
      align = "center",
      left_col,
    })
  else
    local half = math.ceil(count / 2)
    for i = 1, half do
      table.insert(left_col, buildRow(i))
      if i < half then
        table.insert(left_col, VerticalSpan:new({ height = row_padding }))
      end
    end

    for i = half + 1, count do
      table.insert(right_col, buildRow(i))
      if i < count then
        table.insert(right_col, VerticalSpan:new({ height = row_padding }))
      end
    end

    columns_group = HorizontalGroup:new({
      align = "top",
      left_col,
      HorizontalSpan:new({ width = col_gap }),
      right_col,
    })
  end

  local keypad_width =
    math.min(screen_w - Screen:scaleByDPI(30), Screen:scaleByDPI(480))
  local btn_gap_h = Screen:scaleByDPI(10)
  local btn_gap_v = Screen:scaleByDPI(8)
  local action_btn_w = math.floor((keypad_width - btn_gap_h) / 2)
  local num_btn_w = math.floor((keypad_width - 2 * btn_gap_h) / 3)
  local btn_h = Screen:scaleByDPI(50)

  local function createButton(text, callback, w)
    return Button:new({
      text = text,
      bordersize = Size.border.thin,
      background = Blitbuffer.COLOR_WHITE,
      width = w,
      height = btn_h,
      text_font_face = "smalltfont",
      text_font_size = 20,
      text_font_bold = true,
      margin = 0,
      padding = 0,
      feedback_highlight = false,
      callback = callback,
    })
  end

  local keypad_group = VerticalGroup:new({
    align = "center",
    HorizontalGroup:new({
      align = "center",
      createButton(gettext("Check"), function()
        self:checkAnswers()
      end, action_btn_w),
      HorizontalSpan:new({ width = btn_gap_h }),
      createButton(gettext("New"), function()
        self:generateNewProblems()
      end, action_btn_w),
    }),
    VerticalSpan:new({ height = btn_gap_v + Screen:scaleByDPI(4) }),
  })
  local keypad_rows = {
    { "1", "2", "3" },
    { "4", "5", "6" },
    { "7", "8", "9" },
    { false, "0", "⌫" },
  }
  for r, row in ipairs(keypad_rows) do
    local row_group = HorizontalGroup:new({ align = "center" })
    for c, label in ipairs(row) do
      if c > 1 then
        table.insert(row_group, HorizontalSpan:new({ width = btn_gap_h }))
      end
      if not label then
        table.insert(row_group, HorizontalSpan:new({ width = num_btn_w }))
      elseif label == "⌫" then
        table.insert(
          row_group,
          createButton("⌫", function()
            self:backspace()
          end, num_btn_w)
        )
      else
        table.insert(
          row_group,
          createButton(label, function()
            self:inputDigit(label)
          end, num_btn_w)
        )
      end
    end
    table.insert(keypad_group, row_group)
    if r < #keypad_rows then
      table.insert(keypad_group, VerticalSpan:new({ height = btn_gap_v }))
    end
  end

  self.columns_container = FrameContainer:new({
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = 0,
    margin = 0,
    columns_group,
  })

  self[1] = FrameContainer:new({
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = 0,
    margin = 0,
    width = Screen:getWidth(),
    height = Screen:getHeight(),
    VerticalGroup:new({
      align = "center",
      self.title_bar_container,
      VerticalSpan:new({ height = Screen:scaleByDPI(4) }),
      self.time_container,
      VerticalSpan:new({ height = Screen:scaleByDPI(16) }),
      self.columns_container,
      VerticalSpan:new({ height = Screen:scaleByDPI(24) }),
      keypad_group,
      VerticalSpan:new({ height = Screen:scaleByDPI(16) }),
    }),
  })
end

function MathPuzzleScreen:checkAnswers()
  local result = Generator.checkAnswers(self.problems)

  local any_mark_changed = false
  for i, prob in ipairs(self.problems) do
    if self.mark_widgets[i]:setText(prob.is_correct and " ✓" or " ✗") then
      any_mark_changed = true
    end
  end
  if any_mark_changed then
    self.columns_container:scheduleRepaint()
  end

  local wrong_count = result.total - result.correct_count
  if
    result.correct_count ~= self.round_correct
    or wrong_count ~= self.round_wrong
  then
    assert(self.plugin.session_correct >= self.round_correct)
    assert(self.plugin.session_wrong >= self.round_wrong)
    self.plugin.session_correct = self.plugin.session_correct
      + result.correct_count
      - self.round_correct
    self.plugin.session_wrong = self.plugin.session_wrong
      + wrong_count
      - self.round_wrong
    self.round_correct = result.correct_count
    self.round_wrong = wrong_count

    self.title_bar:setSubTitle(self:getHeaderStatsText(), true)
    self.title_bar_container:scheduleRepaint()
  end
end

function MathPuzzleScreen:generateNewProblems()
  self.problems = Generator.generateProblems(self.mode)
  self.round_correct = 0
  self.round_wrong = 0
  self.focused_idx = 1
  self:_buildUI()
  self:scheduleRepaint()
end

function MathPuzzleScreen:setMode(mode)
  self.mode = mode
  self:generateNewProblems()
end

function MathPuzzleScreen:_showModeMenu()
  self.plugin:showModeSelection(self)
end

function MathPuzzleScreen:hasUncheckedProgress()
  for _, prob in ipairs(self.problems) do
    if not prob.checked then
      if prob.inline_blanks then
        for _, ans in pairs(prob.user_answers) do
          if ans ~= "" then
            return true
          end
        end
      elseif prob.user_answer ~= "" then
        return true
      end
    end
  end
  return false
end

function MathPuzzleScreen:confirmExit(callback)
  if not self:hasUncheckedProgress() then
    if callback then
      callback()
    else
      UIManager:close(self)
    end
    return
  end

  UIManager:show(ConfirmBox:new({
    text = gettext(
      "Your progress will be lost if you exit. Are you sure you want to exit?"
    ),
    ok_text = gettext("Exit"),
    ok_callback = function()
      if callback then
        callback()
      else
        UIManager:close(self)
      end
    end,
  }))
end

function MathPuzzleScreen:onBack()
  self:confirmExit()
  return true
end

function MathPuzzleScreen:onClose()
  self.plugin.screen = nil
  self.plugin.session_start_time = nil
end

return MathPuzzleScreen
