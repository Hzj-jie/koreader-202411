local common = require("plugins/assistant.koplugin/protocols/common")
local Schema = require("schema")
local gettext = require("gettext")
local json = require("rapidjson")

local CHOICE_SCHEMA = Schema.record({
  message = Schema.record({
    content = Schema.str(),
  }, { allow_unknown = true }),
}, { allow_unknown = true })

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
  local decoded, reply_err = common.decodeReplyJson(code, raw_body)
  if not decoded then
    return nil, reply_err
  end
  local choice = type(decoded.choices) == "table"
    and Schema.parse(decoded.choices[1], CHOICE_SCHEMA)
  if choice then
    local cleaned = common.stripThinkTags(choice.message.content)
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
