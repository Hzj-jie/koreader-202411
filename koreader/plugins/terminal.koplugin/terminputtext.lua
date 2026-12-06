--[[--
module used for terminal emulator to override InputText

@module koplugin.terminal
]]

local InputText = require("ui/widget/inputtext")
local UIManager = require("ui/uimanager")
local dbg = require("dbg")
local logger = require("logger")
local util = require("util")

local esc = "\027"
local backspace = "\008"

local esc_seq = {
  cursor_left = "\027[D",
  cursor_right = "\027[C",
  cursor_up = "\027[A",
  cursor_down = "\027[B",
  cursor_pos1 = "\027[7~",
  cursor_end = "\027[8~",
  page_up = "\027[5~",
  page_down = "\027[6~",
}

local function getCharWidth(c)
  if type(c) ~= "string" or c == "" or c == "\n" then
    return 0
  end
  if util.isCJKChar(c) then
    return 2
  else
    return 1
  end
end

local function getVisualWidth(charlist, start_idx, end_idx)
  local width = 0
  for i = start_idx, end_idx do
    width = width + getCharWidth(charlist[i])
  end
  return width
end

local function getCharposAtVisualColumn(
  charlist,
  line_start_idx,
  target_visual_col
)
  local cur_visual_col = 0
  local i = line_start_idx
  while charlist[i] and charlist[i] ~= "\n" do
    if cur_visual_col >= target_visual_col then
      return i
    end
    local w = getCharWidth(charlist[i])
    if cur_visual_col + w > target_visual_col then
      return i
    end
    cur_visual_col = cur_visual_col + w
    i = i + 1
  end
  return i
end

local function isNum(char)
  if #char ~= 1 then
    return
  end
  if char:byte() >= ("0"):byte() and char:byte() <= ("9"):byte() then
    return true
  end
end

local function isPrintable(ch)
  return ch:byte() >= 32
    or ch == "\010"
    or ch == "\013"
    or ch == "\009"
    or ch == "\011"
end

local TermInputText = InputText:extend({
  maxr = 40,
  maxc = 80,
  min_buffer_size = 2 * 40 * 80, -- minimal size of scrollback buffer
  strike_callback = nil,
  sequence_state = "",

  store_pos_dec = nil,
  store_pos_sco = nil,
  store_position = nil, -- when entered alternate keypad

  scroll_region_bottom = nil,
  scroll_region_top = nil,
  scroll_region_line = nil,

  wrap = true,
  no_line_breaking_rules = true,
  text_scroll_span = 0,

  alternate_buffer = nil, -- table
  save_buffer = nil, -- table
})

function TermInputText:init()
  self.alternate_buffer = {}
  self.save_buffer = {}
  InputText.init(self)
  local textbox = self.text_widget.text_widget
  assert(
    textbox,
    "TermInputText: TextBoxWidget not found inside ScrollTextWidget"
  )
  -- Override scrollViewToCharPos to prevent page-jumping scroll.
  -- By default, scrollViewToCharPos aligns the view to page boundaries.
  -- For a terminal, we want smooth line-by-line scrolling, which is handled
  -- by moveCursorToCharPos. We only need to clamp virtual_line_num here
  -- to keep it valid if the buffer was trimmed.
  textbox.scrollViewToCharPos = function(this)
    local max_virtual_line_num = #this.vertical_string_list
      - this.lines_per_page
      + 1
    if this.virtual_line_num > max_virtual_line_num then
      this.virtual_line_num = max_virtual_line_num
      if this.virtual_line_num < 1 then
        this.virtual_line_num = 1
      end
    end
  end
  if self.keyboard then
    -- Disallow layout change for the same reason.
    self.keyboard.lang_to_keyboard_layout = {
      en = "en_keyboard",
    }
    -- Disallow long-press popups and swipe, they enter non-ascii characters.
    self.keyboard.tap_only = true
    -- Force en layout to avoid crashing. Calling this function will
    -- re-initialize the keyboard and take effect of the above change.
    if self.keyboard.setKeyboardLayout then
      self.keyboard:setKeyboardLayout("en")
    end
  end
end

-- Override onTapTextBox to do nothing (just return true).
-- This prevents the text cursor from jumping when tapping the text box,
-- which is disallowed because cursor position is managed by the shell.
-- (Note: preventing keyboard from closing on tap outside is handled
-- by overriding onTap to no-op in the parent InputDialog instead).
function TermInputText:onTapTextBox(arg, _ges)
  return true
end

function TermInputText:resize(maxr, maxc)
  self.maxr = maxr
  self.maxc = maxc
  self.min_buffer_size = 2 * self.maxr * self.maxc
end

-- reduce the size of the buffer,
function TermInputText:trimBuffer(new_size)
  if not new_size or new_size < self.min_buffer_size then
    new_size = self.min_buffer_size
  end
  if #self.charlist > new_size then
    -- delete whole lines from beginning
    local n = #self.charlist - new_size
    while self.charlist[n + 1] and self.charlist[n + 1] ~= "\n" do
      n = n + 1
    end
    if self.charlist[n + 1] == "\n" then
      n = n + 1
    end
    -- remove first n chars
    table.move(self.charlist, n + 1, #self.charlist, 1)
    for _ = 1, n do
      self.charlist[#self.charlist] = nil
    end

    self.charpos = math.max(1, self.charpos - n)

    -- update stored positions
    if self.store_position then
      self.store_position = math.max(1, self.store_position - n)
    end
    if self.store_pos_dec then
      self.store_pos_dec = math.max(1, self.store_pos_dec - n)
    end
    if self.store_pos_sco then
      self.store_pos_sco = math.max(1, self.store_pos_sco - n)
    end

    self:initTextBox(table.concat(self.charlist), true)
  end
end

function TermInputText:saveBuffer(buffer)
  table.insert(self[buffer], {
    self.charlist,
    self.charpos,
    self.store_pos_dec,
    self.store_pos_sco,
    self.store_position,
    self.scroll_region_bottom,
    self.scroll_region_top,
    self.scroll_region_line,
    self.wrap,
  })
  self.charlist = {}
  self.charpos = 1
  self.store_pos_dec = nil
  self.store_pos_sco = nil
  self.store_position = nil
  self.scroll_region_bottom = nil
  self.scroll_region_top = nil
  self.scroll_region_line = nil
  self.wrap = true
end

function TermInputText:restoreBuffer(buffer)
  local former_buffer = table.remove(self[buffer])
  if former_buffer and type(former_buffer[1]) == "table" then
    self.charlist, self.charpos, self.store_pos_dec, self.store_pos_sco, self.store_position, self.scroll_region_bottom, self.scroll_region_top, self.scroll_region_line, self.wrap =
      unpack(former_buffer)
  end
end

function TermInputText:_updateCharPos(pos)
  if pos then
    self.charpos = math.max(1, pos)
  end
end

function TermInputText:_findNextNewline(pos)
  while pos <= #self.charlist and self.charlist[pos] ~= "\n" do
    pos = pos + 1
  end
  return pos
end

function TermInputText:_findPreviousNewline(pos)
  while pos > 0 and self.charlist[pos] ~= "\n" do
    pos = pos - 1
  end
  return pos
end

function TermInputText:_removeLineEndingAt(end_pos)
  -- Find the start of this line by looking backwards
  local pos = self:_findPreviousNewline(end_pos - 1) + 1

  -- Shift remaining elements down to fill the gap of the deleted line
  table.move(self.charlist, end_pos + 1, #self.charlist, pos)

  -- Cleanly remove the trailing duplicate elements
  local deleted_len = end_pos - pos + 1
  for _ = 1, deleted_len do
    table.remove(self.charlist)
  end

  -- Update cursor position mathematically
  if self.charpos > end_pos then
    self.charpos = self.charpos - deleted_len
  elseif self.charpos >= pos then
    self.charpos = pos
  end
end

function TermInputText:_helperVT52VT100(cmd, mode, param1, param2, _param3)
  if cmd == "A" then -- cursor up
    param1 = param1 == 0 and 1 or param1
    for _ = 1, param1 do
      if self.scroll_region_line then
        self:scrollRegionDown()
      end
      self:moveCursorUp(true)
    end
    return true
  elseif cmd == "B" then -- cursor down
    param1 = param1 == 0 and 1 or param1
    for _ = 1, param1 do
      self:moveCursorDown(true)
    end
    return true
  elseif cmd == "C" then -- cursor right
    param1 = param1 == 0 and 1 or param1
    for _ = 1, param1 do
      self:rightChar(true)
    end
    return true
  elseif cmd == "D" then -- cursor left
    param1 = param1 == 0 and 1 or param1
    for _ = 1, param1 do
      self:leftChar(true)
    end
    return true
  elseif cmd == "H" then -- cursor home
    param1 = param1 == 0 and 1 or param1
    param2 = param2 == 0 and 1 or param2
    self:moveCursorToRowCol(param1, param2)
    if
      self.scroll_region_line
      and param1 <= self.scroll_region_bottom
      and param1 >= self.scroll_region_top
    then
      self.scroll_region_line = param1
    end
    return true
  elseif cmd == "J" then -- clear to end of screen
    if param1 == 0 then
      self:clearToEndOfScreen()
    elseif param1 == 1 then
      return false --- @todo not implemented
    elseif param1 == 2 then
      local saved_pos = self.charpos
      self:moveCursorToRowCol(1, 1)
      self:clearToEndOfScreen()
      self:_updateCharPos(saved_pos)
    end
    return true
  elseif cmd == "K" then -- clear to end of line
    self:delToEndOfLine()
    return true
  elseif cmd == "L" then
    if self.scroll_region_line then
      self:scrollRegionDown()
    end
    return true
  elseif cmd == "h" and mode == "?" then --
    --- if param2 == 25 then set cursor visible
    if param2 == 7 then -- enable wrap around
      self.wrap = true
    elseif param2 == 47 then -- save screen
      self:saveBuffer("save_buffer")
    elseif param2 == 1049 then -- enable alternate buffer
      self:saveBuffer("alternate_buffer")
    end
    return true
  elseif cmd == "l" and mode == "?" then --
    --- if param2 == 25 then set cursor invisible
    if param2 == 7 then -- enable wrap around
      self.wrap = false
    elseif param2 == 47 then -- restore screen
      self:restoreBuffer("save_buffer")
    elseif param2 == 1049 then -- disable alternate buffer
      self:restoreBuffer("alternate_buffer")
    end
    return true
  elseif cmd == "m" then
    -- graphics mode not supported yet(?)
    return true
  elseif cmd == "n" then
    --- @todo
    return true
  elseif cmd == "r" then
    if param2 > 0 and param2 < self.maxr then
      self.scroll_region_bottom = param2
    else
      self.scroll_region_bottom = nil
    end

    if
      self.scroll_region_bottom
      and param1 < self.maxr
      and param1 <= param2
      and param1 > 0
    then
      self.scroll_region_top = param1
      self.scroll_region_line = 1
    else
      self.scroll_region_bottom = nil
      self.scroll_region_top = nil
      self.scroll_region_line = nil
    end
    logger.dbg(
      "Terminal: set scroll region",
      param1,
      param2,
      self.scroll_region_top,
      self.scroll_region_bottom,
      self.scroll_region_line
    )
    return true
  end
  return false
end

function TermInputText:interpretAnsiSeq(text)
  local pos = 1
  local param1, param2, param3 = 0, 0, 0

  while pos <= #text do
    local next_byte = text:sub(pos, pos)
    if self.sequence_state == "" then
      if next_byte == esc then
        self.sequence_state = "esc"
      elseif isPrintable(next_byte) then
        local printable_ends = pos
        while
          printable_ends < #text
          and isPrintable(text:sub(printable_ends + 1, printable_ends + 1))
        do
          printable_ends = printable_ends + 1
        end
        self:addChars(text:sub(pos, printable_ends), true, true)
        pos = printable_ends
      elseif next_byte == backspace then
        self:leftChar(true)
      end
    elseif self.sequence_state == "esc" then
      self.sequence_state = ""
      if next_byte == "A" then -- cursor up
        self:moveCursorUp(true)
      elseif next_byte == "B" then -- cursor down
        self:moveCursorDown(true)
      elseif next_byte == "C" then -- cursor right
        self:rightChar(true)
      elseif next_byte == "D" then -- cursor left
        self:leftChar(true)
      elseif next_byte == "F" then -- enter graphics mode
        logger.dbg("Terminal: enter graphics mode not supported")
      elseif next_byte == "G" then -- exit graphics mod
        logger.dbg("Terminal: leave graphics mode not supported")
      elseif next_byte == "H" then -- cursor home
        self:moveCursorToRowCol(1, 1)
      elseif next_byte == "I" then -- reverse line feed (cursor up and insert line)
        self:reverseLineFeed(true)
      elseif next_byte == "J" then -- clear to end of screen
        self:clearToEndOfScreen()
      elseif next_byte == "K" then -- clear to end of line
        self:delToEndOfLine()
      elseif next_byte == "L" then -- insert line
        logger.dbg("Terminal: insert not supported")
      elseif next_byte == "M" then -- remove line
        logger.dbg("Terminal: remove line not supported")
      elseif next_byte == "Y" then -- set cursor pos (row, col)
        self.sequence_state = "escY"
      elseif next_byte == "Z" then -- ident(ify)
        self.strike_callback("\027/K") -- identify as VT52 without printer
      elseif next_byte == "=" then -- alternate keypad
        self:enterAlternateKeypad()
      elseif next_byte == ">" then -- exit alternate keypad
        self:exitAlternateKeypad()
      elseif next_byte == "[" then
        self.sequence_state = "CSI1"
      elseif next_byte == "7" then
        self.store_pos_dec = self.charpos
      elseif next_byte == "8" then
        self:_updateCharPos(self.store_pos_dec)
      end
    elseif self.sequence_state == "escY" then
      param1 = next_byte
      self.sequence_state = "escYrow"
    elseif self.sequence_state == "escYrow" then
      param2 = next_byte
      -- row and column are offsetted with 32 (' ')
      if param1 ~= 0 and param2 ~= 0 then
        local row = param1 and (param1:byte() - (" "):byte() + 1) or 1
        local col = param2 and (param2:byte() - (" "):byte() + 1) or 1
        self:moveCursorToRowCol(row, col)
        param1, param2, param3 = 0, 0, 0
      end
      self.sequence_state = ""
    elseif self.sequence_state == "CSI1" then
      if next_byte == "s" then -- save cursor pos
        self.store_pos_sco = self.charpos
        self.sequence_state = ""
      elseif next_byte == "u" then -- restore cursor pos
        self:_updateCharPos(self.store_pos_sco)
        self.sequence_state = ""
      elseif next_byte == "?" then
        self.sequence_mode = "?"
        self.sequence_state = "escParam2"
      elseif isNum(next_byte) then
        param1 = param1 * 10 + next_byte:byte() - ("0"):byte()
      else
        if next_byte == ";" then
          self.sequence_state = "escParam2"
        else
          pos = pos - 1
          self.sequence_state = "escOtherCmd"
        end
      end
    elseif self.sequence_state == "escParam2" then
      if isNum(next_byte) then
        param2 = param2 * 10 + next_byte:byte() - ("0"):byte()
      else
        if next_byte == ";" then
          self.sequence_state = "escParam3"
        else
          pos = pos - 1
          self.sequence_state = "escOtherCmd"
        end
      end
    elseif self.sequence_state == "escParam3" then
      if isNum(next_byte) then
        param3 = param3 * 10 + next_byte:byte() - ("0"):byte()
      else
        pos = pos - 1
        self.sequence_state = "escOtherCmd"
      end
    elseif self.sequence_state == "escOtherCmd" then
      if
        not self:_helperVT52VT100(
          next_byte,
          self.sequence_mode,
          param1,
          param2,
          param3
        )
      then
        -- drop other VT100 sequences
        logger.info(
          "Terminal: ANSI-final: not supported",
          next_byte,
          next_byte:byte(),
          next_byte,
          param1,
          param2,
          param3
        )
      end
      param1, param2, param3 = 0, 0, 0
      self.sequence_state = ""
      self.sequence_mode = ""
    else
      logger.dbg("Terminal: detected error in esc sequence, not my fault.")
      self.sequence_state = ""
    end -- self.sequence_state

    pos = pos + 1
  end

  self:initTextBox(table.concat(self.charlist), true)
end

function TermInputText:scrollRegionDown(column)
  column = column or 1
  if self.scroll_region_line > self.scroll_region_top then
    self.scroll_region_line = self.scroll_region_line - 1
  else -- scroll down
    local pos = self.charpos
    for _ = self.scroll_region_line, self.scroll_region_bottom do
      pos = self:_findNextNewline(pos)
      if pos < #self.charlist then
        pos = pos + 1
      end
    end
    self:_removeLineEndingAt(pos - 1)

    pos = self.charpos
    for _ = column, self.maxc - column + 1 do
      table.insert(self.charlist, pos, " ")
      pos = pos + 1
    end
    table.insert(self.charlist, pos, "\n")
  end
end

function TermInputText:scrollRegionUp(column)
  column = column or 1
  if self.scroll_region_line < self.scroll_region_bottom then
    self.scroll_region_line = self.scroll_region_line + 1
  else -- scroll up
    local pos = self.charpos
    for _ = self.scroll_region_line, self.scroll_region_top + 1, -1 do
      pos = self:_findPreviousNewline(pos - 1)
    end
    self:_removeLineEndingAt(pos)

    pos = self.charpos + 1
    for _ = column, self.maxc - column do
      table.insert(self.charlist, pos, " ")
      pos = pos + 1
    end
    table.insert(self.charlist, pos, "\n")
    for _ = 1, column - 1 do
      table.insert(self.charlist, pos, " ")
      pos = pos + 1
    end
  end
end

-- @fixme: This interacts badly with the wrapping of addChars in e.g. ja_keyboard.
function TermInputText:addChars(chars, skip_callback, skip_table_concat)
  -- the same as in inputtext.lua
  if not chars then
    -- VirtualKeyboard:addChar(key) gave us 'nil' once (?!)
    -- which would crash table.concat()
    return
  end
  if self.enter_callback and chars == "\n" and not skip_callback then
    UIManager:nextTick(self.enter_callback)
    return
  end

  -- this is an addon to inputtext.lua
  if self.strike_callback and not skip_callback then
    self.strike_callback(chars)
    return
  end

  -- the same as in inputtext.lua
  if self.readonly or not self:isTextEditable(true) then
    return
  end

  self.is_text_edited = true
  if #self.charlist == 0 then -- widget text is empty or a hint text is displayed
    self.charpos = 1 -- move cursor to the first position
  else
    self:_updateCharPos(self.charpos)
  end

  -- this is a modification of inputtext.lua
  local chars_list = util.splitToChars(chars) -- for UTF8
  for i = 1, #chars_list do
    if chars_list[i] == "\n" then
      -- detect current column
      local pos = self.charpos - 1
      while pos > 0 and self.charlist[pos] ~= "\n" do
        pos = pos - 1
      end
      local column = self.charpos - pos

      if self.scroll_region_line then
        self:scrollRegionUp(column)
      end

      -- go to EOL
      while
        self.charlist[self.charpos] and self.charlist[self.charpos] ~= "\n"
      do
        self.charpos = self.charpos + 1
      end

      if self.charlist[self.charpos] == "\n" then
        self.charpos = self.charpos + 1
      elseif not self.charlist[self.charpos] then
        table.insert(self.charlist, self.charpos, "\n")
        self.charpos = self.charpos + 1
      end

      -- go to column in next line
      if
        not self.charlist[self.charpos] or self.charlist[self.charpos] == "\n"
      then
        local n = column - 1
        if n > 0 then
          table.move(
            self.charlist,
            self.charpos,
            #self.charlist,
            self.charpos + n
          )
          for j = self.charpos, self.charpos + n - 1 do
            self:_setChar(j, " ")
          end
          self.charpos = self.charpos + n
        end
      end

      -- fill line (just insert newline, no padding)
      if not self.charlist[self.charpos] then
        table.insert(self.charlist, self.charpos, "\n")
      end
    elseif chars_list[i] == "\r" then
      if self.charlist[self.charpos] == "\n" then
        self.charpos = self.charpos - 1
      end
      while self.charpos >= 1 and self.charlist[self.charpos] ~= "\n" do
        self.charpos = self.charpos - 1
      end
      self.charpos = self.charpos + 1
    elseif chars_list[i] == "\b" then
      self:leftChar(true)
    elseif chars_list[i] == nil then
      logger.warn("TermInputText: new_char is nil at index", i)
    else
      local new_char = chars_list[i]
      local new_w = getCharWidth(new_char)

      -- 1. Check visual column and wrap if necessary
      local pos = self.charpos - 1
      while pos > 0 and self.charlist[pos] ~= "\n" do
        pos = pos - 1
      end
      local current_line_start = pos + 1
      local current_visual_col =
        getVisualWidth(self.charlist, current_line_start, self.charpos - 1)

      if self.wrap then
        if current_visual_col + new_w > self.maxc then
          -- Wrap to next line
          -- Find end of current line
          local eol = self.charpos
          while self.charlist[eol] and self.charlist[eol] ~= "\n" do
            eol = eol + 1
          end
          self:_setChar(eol, "\n")
          self.charpos = eol + 1 -- move past \n
          if not self.charlist[self.charpos] then
            table.insert(self.charlist, self.charpos, "\n")
          end
        end
      else
        -- not self.wrap
        if current_visual_col + new_w > self.maxc then
          self.charpos = getCharposAtVisualColumn(
            self.charlist,
            current_line_start,
            self.maxc - new_w
          )
        end
      end
      -- 2. Overwrite logic with width adjustment
      local idx = self.charpos
      local old_char = self.charlist[idx]

      if old_char == "\n" then
        table.insert(self.charlist, idx, new_char)
        self.charpos = self.charpos + 1
      else
        local old_w = getCharWidth(old_char)
        self:_setChar(idx, new_char)
        self.charpos = self.charpos + 1

        local diff = new_w - old_w
        if diff > 0 then
          local target_remove = diff
          local next_idx = idx + 1
          while
            target_remove > 0
            and self.charlist[next_idx]
            and self.charlist[next_idx] ~= "\n"
          do
            local next_w = getCharWidth(self.charlist[next_idx])
            table.remove(self.charlist, next_idx)
            target_remove = target_remove - next_w
          end
          if target_remove < 0 then
            for _ = 1, -target_remove do
              table.insert(self.charlist, next_idx, " ")
            end
          end
        elseif diff < 0 then
          for _ = 1, -diff do
            table.insert(self.charlist, idx + 1, " ")
          end
        end
      end
    end
  end

  -- the same as in inputtext.lua
  if not skip_table_concat then
    self:initTextBox(table.concat(self.charlist), true)
  end
end
dbg:guard(TermInputText, "addChars", function(self, chars)
  assert(
    type(chars) == "string",
    "TermInputText: Wrong chars value type (expected string)!"
  )
end)

-- @fixme: this secondary buffer mode has nothing to do with the meaning of
-- escape codes ^[= and ^[> according to VT52/VT100 documentation. Delete?
function TermInputText:enterAlternateKeypad()
  self.store_position = self.charpos
  self:formatTerminal(true)
end

function TermInputText:exitAlternateKeypad()
  if self.store_position then
    self:_updateCharPos(self.store_position)
    self.store_position = nil
    -- clear the alternate keypad buffer
    while self.charlist[self.charpos] do
      table.remove(self.charlist, self.charpos)
    end
  end
end

--- generates a "tty-matrix"
-- @param maxr number of rows
-- @param maxc number of columns
-- @param clear if true, fill the matrix ' '
function TermInputText:formatTerminal(clear)
  local i = self.store_position or 1
  -- so we end up in a maxr x maxc array for positioning
  for _ = 1, self.maxr do
    local cur_c = 0
    while cur_c < self.maxc do
      if not self.charlist[i] then -- end of text
        table.insert(self.charlist, i, "\n")
      end

      if self.charlist[i] ~= "\n" then
        if clear then
          self:_setChar(i, " ")
          cur_c = cur_c + 1
        else
          cur_c = cur_c + getCharWidth(self.charlist[i])
        end
      else
        table.insert(self.charlist, i, " ")
        cur_c = cur_c + 1
      end
      i = i + 1
    end
    if self.charlist[i] ~= "\n" then
      table.insert(self.charlist, i, "\n")
    end
    i = i + 1 -- skip newline
  end
  --  table.remove(self.charlist, i - 1)
end

function TermInputText:moveCursorToRowCol(r, c)
  self:formatTerminal()

  local cur_r, cur_c = 1, 0
  local i = self.store_position or 1
  while i < #self.charlist do
    if self.charlist[i] == "\n" then
      if cur_r == r then
        self.charpos = i
        break
      end
      cur_c = 0
      cur_r = cur_r + 1
    else
      local c_w = getCharWidth(self.charlist[i])
      cur_c = cur_c + c_w
    end
    self.charpos = i
    if cur_r == r and cur_c >= c then
      break
    end
    i = i + 1
  end
  self:moveCursorToCharPos(self.charpos)
end

function TermInputText:clearToEndOfScreen()
  local pos = self.charpos
  while pos <= #self.charlist do
    if self.charlist[pos] ~= "\n" then
      self:_setChar(pos, " ")
    end
    pos = pos + 1
  end
  self.is_text_edited = true
  --  self:moveCursorToCharPos(self.charpos)
end

function TermInputText:delToEndOfLine()
  if self.readonly or not self:isTextEditable(true) then
    return
  end
  local cur_pos = self.charpos
  -- self.charlist[self.charpos] is the char after the cursor
  while self.charlist[cur_pos] and self.charlist[cur_pos] ~= "\n" do
    self:_setChar(cur_pos, " ")
    cur_pos = cur_pos + 1
  end
end

-- @fixme This function doesn't implement the documented behaviour of ^[I.
-- According to the DECscope User's Manual EK-VT5X-OP-001:
-- "The cursor is moved up one character position to the same column of the
-- line above the one it was on. If the cursor was on the top line to begin
-- with, it stays where it was, but all the information on the screen appears
-- to move down one line. The information that was on the bottom line of the
-- screen is lost; a new blank line appears at the top line."
function TermInputText:reverseLineFeed(skip_callback)
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.page_down)
    return
  end
  if self.charpos > 1 and self.charlist[self.charpos] == "\n" then
    self.charpos = self.charpos - 1
  end
  local cur_col = 0
  while self.charpos > 1 and self.charlist[self.charpos] ~= "\n" do
    self.charpos = self.charpos - 1
    cur_col = cur_col + 1
  end
  if self.charpos > 1 then
    self.charpos = self.charpos + 1
  end
  for _ = 1, 80 do
    table.insert(self.charlist, self.charpos, " ")
  end
end

------------------------------------------------------------------
--        overridden InputText methods          --
------------------------------------------------------------------

function TermInputText:leftChar(skip_callback)
  if self.charpos == 1 then
    return
  end
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.cursor_left)
    return
  end
  local left_char = self.charlist[self.charpos - 1]
  if not left_char or left_char == "\n" then
    return
  end
  --InputText.leftChar(self)
  self.charpos = self.charpos - 1
end

function TermInputText:rightChar(skip_callback)
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.cursor_right)
    return
  end
  if self.charpos > #self.charlist then
    return
  end
  local cur_char = self.charlist[self.charpos]
  if not cur_char or cur_char == "\n" then
    return
  end
  InputText.rightChar(self)
end

function TermInputText:moveCursorUp()
  local pos = self.charpos - 1
  while pos > 0 and self.charlist[pos] ~= "\n" do
    pos = pos - 1
  end
  local current_line_start = pos + 1
  local visual_column =
    getVisualWidth(self.charlist, current_line_start, self.charpos - 1)

  pos = pos - 1 -- move before \n
  if pos < 1 then
    return -- no previous line
  end
  while pos > 0 and self.charlist[pos] ~= "\n" do
    pos = pos - 1
  end
  local prev_line_start = pos + 1

  self.charpos =
    getCharposAtVisualColumn(self.charlist, prev_line_start, visual_column)
  self:moveCursorToCharPos(self.charpos)
end

function TermInputText:moveCursorDown()
  local pos = self.charpos - 1
  while pos > 0 and self.charlist[pos] ~= "\n" do
    pos = pos - 1
  end
  local current_line_start = pos + 1
  local visual_column =
    getVisualWidth(self.charlist, current_line_start, self.charpos - 1)

  -- Move to next line
  while self.charlist[self.charpos] and self.charlist[self.charpos] ~= "\n" do
    self.charpos = self.charpos + 1
  end
  if not self.charlist[self.charpos] then
    return -- no next line
  end
  self.charpos = self.charpos + 1 -- move past \n

  local next_line_start = self.charpos
  self.charpos =
    getCharposAtVisualColumn(self.charlist, next_line_start, visual_column)
  self:moveCursorToCharPos(self.charpos)
end

function TermInputText:delChar()
  if self.readonly or not self:isTextEditable(true) then
    return
  end
  if self.charpos == 1 then
    return
  end

  if self.strike_callback then
    self.strike_callback(backspace)
    return
  end
  InputText.delChar(self)
end

function TermInputText:delToStartOfLine()
  return
end

function TermInputText:scrollDown(skip_callback)
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.page_down)
    return
  end
  InputText.scrollDown(self)
end

function TermInputText:scrollUp(skip_callback)
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.page_up)
    return
  end
  InputText.scrollUp(self)
end

function TermInputText:goToStartOfLine(skip_callback)
  if self.strike_callback then
    if not skip_callback then
      self.strike_callback(esc_seq.cursor_pos1)
    else
      if self.charlist[self.charpos] == "\n" then
        self.charpos = self.charpos - 1
      end
      while self.charpos >= 1 and self.charlist[self.charpos] ~= "\n" do
        self.charpos = self.charpos - 1
      end
      self.charpos = self.charpos + 1
      self.text_widget:moveCursorToCharPos(self.charpos)
    end
    return
  end
  InputText.goToStartOfLine(self)
end

function TermInputText:goToEndOfLine(skip_callback)
  if self.strike_callback then
    if not skip_callback then
      self.strike_callback(esc_seq.cursor_end)
    else
      while
        self.charpos <= #self.charlist and self.charlist[self.charpos] ~= "\n"
      do
        self.charpos = self.charpos + 1
      end
    end
    self.text_widget:moveCursorToCharPos(self.charpos)
    return
  end
  InputText.goToEndOfLine(self)
end

function TermInputText:upLine(skip_callback)
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.cursor_up)
    return
  end
  InputText.upLine(self)
end

function TermInputText:downLine(skip_callback)
  if #self.charlist == 0 then
    return
  end -- Avoid cursor moving within a hint.
  if self.strike_callback and not skip_callback then
    self.strike_callback(esc_seq.cursor_down)
    return
  end
  InputText.downLine(self)
end

function TermInputText:onKeyPress(key)
  if not self.focused then
    return false
  end
  if self.strike_callback then
    if not key:hasModifiers() and key["Tab"] then
      self.strike_callback("\009")
      return true
    end
    if key["Ctrl"] and key:hasSingleModifier() and #key.key == 1 then
      local char_byte = key.key:upper():byte()
      if char_byte >= 65 and char_byte <= 95 then -- 'A'..'Z', '[', '\', ']', '^', '_' -> 0x01..0x1F
        self.strike_callback(string.char(char_byte - 64))
        return true
      end
    end
  end
  return InputText.onKeyPress(self, key)
end

return TermInputText
