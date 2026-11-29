local common = require("plugins/assistant.koplugin/protocols/common")
local gettext = require("gettext")
local json = require("rapidjson")

local Responses = {}

local function buildHeaders(provider)
  local headers = {
    ["Content-Type"] = "application/json",
  }
  if type(provider.api_key) == "string" and provider.api_key ~= "" then
    headers["Authorization"] = "Bearer " .. provider.api_key
  end
  return headers
end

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
    url = common.normalizeBaseUrl(provider.base_url) .. "/responses",
    headers = buildHeaders(provider),
    body = json.encode(body),
  }
end

function Responses.buildTestRequest(provider)
  return Responses.buildRequest(provider, {
    { role = "user", content = common.TEST_PROMPT },
  })
end

function Responses.buildModelsRequest(provider)
  return {
    method = "GET",
    url = provider.models_url
      or (common.normalizeBaseUrl(provider.base_url) .. "/models"),
    headers = buildHeaders(provider),
  }
end

function Responses.parseReply(code, raw_body)
  local decoded = common.decodeJson(raw_body)
  if tonumber(code) ~= 200 then
    return nil, common.formatHttpError(code, raw_body, decoded)
  end
  if not decoded then
    return nil, gettext("Failed to parse API response.")
  end
  local api_err = common.extractError(decoded)
  if api_err then
    return nil, api_err
  end

  local output_text = common.jsonValue(decoded.output_text)
  if type(output_text) == "string" then
    local cleaned = common.stripThinkTags(output_text)
    if cleaned ~= "" then
      return cleaned
    end
  end

  local output = common.jsonValue(decoded.output)
  if type(output) ~= "table" then
    return nil, gettext("API response contained no answer text.")
  end

  local parts = {}
  for _, item in ipairs(output) do
    if type(item) == "table" and item.type == "message" then
      local content = common.jsonValue(item.content)
      if type(content) == "string" and content ~= "" then
        table.insert(parts, content)
      elseif type(content) == "table" then
        for _, block in ipairs(content) do
          if
            type(block) == "table"
            and (block.type == "output_text" or block.type == "text")
            and type(common.jsonValue(block.text)) == "string"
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
