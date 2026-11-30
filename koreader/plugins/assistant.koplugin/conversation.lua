local T = require("ffi/util").template
local gettext = require("gettext")
local md = require("apps/filemanager/lib/md")
local util = require("util")

local Conversation = {}
Conversation.__index = Conversation

local function escapeParagraphs(text)
  return (util.htmlEscape(text):gsub("\r?\n", "<br/>"))
end

local function renderMarkdown(text)
  local html = md(text)
  if type(html) == "string" and html ~= "" then
    return html
  end
  return "<p>" .. escapeParagraphs(text) .. "</p>"
end

function Conversation:new(opts)
  assert(type(opts) == "table", "conversation opts must be a table")
  assert(
    opts.mode == "highlight" or opts.mode == "book",
    "conversation mode must be highlight or book"
  )
  assert(
    type(opts.system_prompt) == "string" and opts.system_prompt ~= "",
    "system_prompt is required"
  )

  local chapters = {}
  if type(opts.chapters) == "table" then
    for _, entry in ipairs(opts.chapters) do
      if type(entry) == "string" then
        local trimmed = util.trim(entry)
        if trimmed ~= "" then
          table.insert(chapters, trimmed)
        end
      end
    end
  end

  return setmetatable({
    mode = opts.mode,
    system_prompt = opts.system_prompt,
    title = type(opts.title) == "string" and util.trim(opts.title) or "",
    authors = type(opts.authors) == "string" and util.trim(opts.authors) or "",
    language = type(opts.language) == "string" and util.trim(opts.language)
      or "",
    chapters = chapters,
    highlighted_text = type(opts.highlighted_text) == "string"
        and util.trim(opts.highlighted_text)
      or "",
    turns = {},
  }, Conversation)
end

function Conversation:buildContextText()
  local parts = {}
  if self.title ~= "" and self.authors ~= "" then
    table.insert(
      parts,
      string.format('Book: "%s" by %s', self.title, self.authors)
    )
  elseif self.title ~= "" then
    table.insert(parts, string.format('Book: "%s"', self.title))
  elseif self.authors ~= "" then
    table.insert(parts, string.format("Author: %s", self.authors))
  end

  if self.language ~= "" then
    table.insert(parts, string.format("Language: %s", self.language))
  end

  if self.mode == "highlight" and #self.chapters > 0 then
    table.insert(
      parts,
      string.format("Chapter: %s", table.concat(self.chapters, " > "))
    )
  end

  if self.mode == "highlight" and self.highlighted_text ~= "" then
    table.insert(parts, "Highlighted passage:\n" .. self.highlighted_text)
  end

  return table.concat(parts, "\n\n")
end

function Conversation:buildMessages(next_prompt)
  assert(
    type(next_prompt) == "string" and util.trim(next_prompt) ~= "",
    "next_prompt must be a non-empty string"
  )
  local context = self:buildContextText()
  local system_content = self.system_prompt
  if context ~= "" then
    system_content = system_content .. "\n\n" .. context
  end

  local messages = {
    { role = "system", content = system_content },
  }
  for _, turn in ipairs(self.turns) do
    table.insert(messages, {
      role = turn.role,
      content = turn.content,
    })
  end
  table.insert(messages, {
    role = "user",
    content = next_prompt,
  })
  return messages
end

function Conversation:addExchange(prompt, reply, label)
  assert(type(prompt) == "string" and prompt ~= "")
  assert(type(reply) == "string" and reply ~= "")
  table.insert(self.turns, {
    role = "user",
    label = label,
    content = prompt,
  })
  table.insert(self.turns, {
    role = "assistant",
    content = reply,
  })
end

function Conversation:hasAnswer()
  return #self.turns >= 2
end

function Conversation:renderHtml(pending)
  local chunks = {}

  if self.title ~= "" or self.authors ~= "" then
    local meta = {}
    if self.title ~= "" then
      table.insert(meta, "<strong>" .. util.htmlEscape(self.title) .. "</strong>")
    end
    if self.authors ~= "" then
      table.insert(meta, (util.htmlEscape(self.authors)))
    end
    table.insert(
      chunks,
      '<div class="context">' .. table.concat(meta, " — ") .. "</div>"
    )
  end

  if self.mode == "highlight" and self.highlighted_text ~= "" then
    table.insert(
      chunks,
      "<blockquote>" .. escapeParagraphs(self.highlighted_text) .. "</blockquote>"
    )
  end

  if #self.turns == 0 and not pending then
    table.insert(
      chunks,
      '<p class="hint">'
        .. util.htmlEscape(
          gettext("Choose a quick prompt below or tap Ask…")
        )
        .. "</p>"
    )
  end

  for _, turn in ipairs(self.turns) do
    if turn.role == "user" then
      table.insert(
        chunks,
        '<div class="turn user"><div class="label">'
          .. util.htmlEscape(gettext("You"))
          .. "</div><p>"
          .. escapeParagraphs(turn.label or turn.content)
          .. "</p></div>"
      )
    else
      table.insert(
        chunks,
        '<div class="turn assistant"><div class="label">'
          .. util.htmlEscape(gettext("Assistant"))
          .. '</div><div class="answer">'
          .. renderMarkdown(turn.content)
          .. "</div></div>"
      )
    end
  end

  if pending then
    if pending.label and pending.label ~= "" then
      table.insert(
        chunks,
        '<div class="turn user"><div class="label">'
          .. util.htmlEscape(gettext("You"))
          .. "</div><p>"
          .. escapeParagraphs(pending.label)
          .. "</p></div>"
      )
    end
    if pending.status then
      table.insert(
        chunks,
        '<div class="turn status"><p><em>'
          .. util.htmlEscape(pending.status)
          .. "</em></p></div>"
      )
    end
    if pending.error then
      table.insert(
        chunks,
        '<div class="turn error"><p>'
          .. escapeParagraphs(T(gettext("Error: %1"), pending.error))
          .. "</p></div>"
      )
    end
  end

  return table.concat(chunks, "\n")
end

return Conversation
