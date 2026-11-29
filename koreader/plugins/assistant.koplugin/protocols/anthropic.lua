local common = require("plugins/assistant.koplugin/protocols/common")
local gettext = require("gettext")
local json = require("rapidjson")

local Anthropic = {}

local function buildHeaders(provider)
  return {
    ["Content-Type"] = "application/json",
    ["x-api-key"] = provider.api_key,
    ["anthropic-version"] = "2023-06-01",
  }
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
    url = common.normalizeBaseUrl(provider.base_url) .. "/messages",
    headers = buildHeaders(provider),
    body = json.encode(body),
  }
end

function Anthropic.buildTestRequest(provider)
  return Anthropic.buildRequest(provider, {
    { role = "user", content = common.TEST_PROMPT },
  })
end

function Anthropic.buildModelsRequest(provider)
  return {
    method = "GET",
    url = provider.models_url
      or (common.normalizeBaseUrl(provider.base_url) .. "/models"),
    headers = buildHeaders(provider),
  }
end

function Anthropic.parseReply(code, raw_body)
  local decoded = common.decodeJson(raw_body)
  if tonumber(code) ~= 200 then
    return nil, common.formatHttpError(code, raw_body, decoded)
  end
  if not decoded then
    return nil, gettext("Failed to parse API response.")
  end

  local blocks = common.jsonValue(decoded.content)
  if type(blocks) ~= "table" then
    return nil,
      common.extractError(decoded)
        or gettext("API response contained no answer text.")
  end

  local parts = {}
  for _, block in ipairs(blocks) do
    if
      type(block) == "table"
      and block.type == "text"
      and type(common.jsonValue(block.text)) == "string"
      and block.text ~= ""
    then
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
