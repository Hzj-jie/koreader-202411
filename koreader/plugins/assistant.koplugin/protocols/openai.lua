local common = require("plugins/assistant.koplugin/protocols/common")
local gettext = require("gettext")
local json = require("rapidjson")
local util = require("util")

local OpenAI = {}

function OpenAI.buildRequest(provider, messages)
  local wire_messages = {}
  for _, msg in ipairs(messages) do
    table.insert(wire_messages, {
      role = msg.role,
      content = msg.content,
    })
  end
  return {
    method = "POST",
    url = provider.base_url .. "/chat/completions",
    headers = common.buildBearerHeaders(provider),
    body = json.encode({
      model = provider.model,
      messages = wire_messages,
    }),
  }
end

function OpenAI.buildModelsRequest(provider)
  return common.buildModelsRequest(
    provider,
    "/models",
    common.buildBearerHeaders(provider)
  )
end

function OpenAI.parseReply(code, raw_body)
  local decoded = common.decodeJson(raw_body)
  if tonumber(code) ~= 200 then
    return nil, common.formatHttpError(code, raw_body, decoded)
  end
  if not decoded then
    return nil, gettext("Failed to parse API response.")
  end
  local content =
    common.jsonValue(util.tableGetValue(decoded, "choices", 1, "message", "content"))
  if type(content) == "string" then
    local cleaned = common.stripThinkTags(content)
    if cleaned ~= "" then
      return cleaned
    end
  end
  local api_err = common.extractError(decoded)
  if api_err then
    return nil, api_err
  end
  return nil, gettext("API response contained no answer text.")
end

OpenAI.parseModels = common.parseOpenAIModels

return OpenAI
