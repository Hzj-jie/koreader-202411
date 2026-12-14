local common = require("plugins/assistant.koplugin/protocols/common")
local Schema = require("schema")
local gettext = require("gettext")
local json = require("rapidjson")

local CONTENT_BLOCK_SCHEMA = Schema.record({
  type = Schema.str({ nonempty = true }),
  text = Schema.opt(Schema.str()),
}, { allow_unknown = true })

local OUTPUT_ITEM_SCHEMA = Schema.record({
  type = Schema.str({ nonempty = true }),
  content = Schema.opt(Schema.union(Schema.str(), Schema.table())),
}, { allow_unknown = true })

local Responses = {}

function Responses.buildRequest(provider, messages)
  local instructions = {}
  local input_items = {}
  for _, msg in ipairs(messages) do
    if msg.role == "system" then
      table.insert(instructions, msg.content)
    elseif type(msg.content) == "string" and msg.content ~= "" then
      table.insert(input_items, {
        role = msg.role == "assistant" and "assistant" or "user",
        content = msg.content,
      })
    end
  end
  local body = {
    model = provider.model,
    input = input_items,
  }
  if #instructions > 0 then
    body.instructions = table.concat(instructions, "\n\n")
  end
  return {
    method = "POST",
    url = provider.base_url .. "/responses",
    headers = common.buildBearerHeaders(provider),
    body = json.encode(body),
  }
end

function Responses.buildModelsRequest(provider)
  return common.buildModelsRequest(
    provider,
    "/models",
    common.buildBearerHeaders(provider)
  )
end

function Responses.parseReply(code, raw_body)
  local decoded, reply_err = common.decodeReplyJson(code, raw_body)
  if not decoded then
    return nil, reply_err
  end
  local api_err = common.extractError(decoded)
  if api_err then
    return nil, api_err
  end

  local output_text = decoded.output_text
  if type(output_text) == "string" then
    local cleaned = common.stripThinkTags(output_text)
    if cleaned ~= "" then
      return cleaned
    end
  end

  local output = decoded.output
  if type(output) ~= "table" or not Schema.parse(output, common.JSON_ARRAY_SCHEMA) then
    return nil, gettext("API response contained no answer text.")
  end

  local parts = {}
  for _, item in ipairs(Schema.filterArray(output, OUTPUT_ITEM_SCHEMA)) do
    if item.type == "message" then
      local content = item.content
      if type(content) == "string" and content ~= "" then
        table.insert(parts, content)
      elseif type(content) == "table" and Schema.parse(content, common.JSON_ARRAY_SCHEMA) then
        for _, block in ipairs(Schema.filterArray(content, CONTENT_BLOCK_SCHEMA)) do
          if
            (block.type == "output_text" or block.type == "text")
            and block.text
            and block.text ~= ""
          then
            table.insert(parts, block.text)
          end
        end
      end
    end
  end

  if #parts > 0 then
    local cleaned = common.stripThinkTags(table.concat(parts, "\n\n"))
    if cleaned ~= "" then
      return cleaned
    end
  end
  return nil, gettext("API response contained no answer text.")
end

Responses.parseModels = common.parseOpenAIModels

return Responses
