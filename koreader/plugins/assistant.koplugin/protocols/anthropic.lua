local common = require("plugins/assistant.koplugin/protocols/common")
local Schema = require("schema")
local gettext = require("gettext")
local json = require("rapidjson")

local CONTENT_BLOCK_SCHEMA = Schema.record({
  type = Schema.str({ nonempty = true }),
  text = Schema.opt(Schema.str()),
}, { allow_unknown = true })

local Anthropic = {}

local function buildHeaders(provider)
  local headers = {
    ["Content-Type"] = "application/json",
    ["anthropic-version"] = "2023-06-01",
  }
  if type(provider.api_key) == "string" and provider.api_key ~= "" then
    headers["x-api-key"] = provider.api_key
  end
  return headers
end

function Anthropic.buildRequest(provider, messages)
  local system_parts = {}
  local wire_messages = {}
  for _, msg in ipairs(messages) do
    if msg.role == "system" then
      table.insert(system_parts, msg.content)
    else
      table.insert(wire_messages, {
        role = msg.role,
        content = msg.content,
      })
    end
  end
  local body = {
    model = provider.model,
    max_tokens = 2048,
    messages = wire_messages,
  }
  if #system_parts > 0 then
    body.system = table.concat(system_parts, "\n\n")
  end
  return {
    method = "POST",
    url = provider.base_url .. "/messages",
    headers = buildHeaders(provider),
    body = json.encode(body),
  }
end

function Anthropic.buildModelsRequest(provider)
  return common.buildModelsRequest(
    provider,
    "/models?limit=1000",
    buildHeaders(provider)
  )
end

function Anthropic.parseReply(code, raw_body)
  local decoded, reply_err = common.decodeReplyJson(code, raw_body)
  if not decoded then
    return nil, reply_err
  end

  local blocks = decoded.content
  if type(blocks) ~= "table" or not Schema.parse(blocks, common.JSON_ARRAY_SCHEMA) then
    return nil,
      common.extractError(decoded)
        or gettext("API response contained no answer text.")
  end

  local parts = {}
  for _, block in ipairs(Schema.filterArray(blocks, CONTENT_BLOCK_SCHEMA)) do
    if block.type == "text" and block.text and block.text ~= "" then
      table.insert(parts, block.text)
    end
  end
  if #parts > 0 then
    local cleaned = common.stripThinkTags(table.concat(parts))
    if cleaned ~= "" then
      return cleaned
    end
  end
  return nil, gettext("API response contained no answer text.")
end

Anthropic.parseModels = common.parseOpenAIModels

return Anthropic
