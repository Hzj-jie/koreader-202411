local common = require("plugins/assistant.koplugin/protocols/common")
local gettext = require("gettext")
local json = require("rapidjson")
local util = require("util")

local Gemini = {}

local function buildHeaders(provider)
  return {
    ["Content-Type"] = "application/json",
    ["x-goog-api-key"] = provider.api_key,
  }
end

function Gemini.buildRequest(provider, messages)
  local system_parts = {}
  local contents = {}
  for _, msg in ipairs(messages) do
    if msg.role == "system" then
      table.insert(system_parts, msg.content)
    else
      table.insert(contents, {
        role = msg.role == "assistant" and "model" or "user",
        parts = { { text = msg.content } },
      })
    end
  end
  local body = {
    contents = contents,
  }
  if #system_parts > 0 then
    body.system_instruction = {
      parts = { { text = table.concat(system_parts, "\n\n") } },
    }
  end
  return {
    method = "POST",
    url = string.format(
      "%s/%s:generateContent",
      common.normalizeBaseUrl(provider.base_url),
      provider.model
    ),
    headers = buildHeaders(provider),
    body = json.encode(body),
  }
end

function Gemini.buildTestRequest(provider)
  return Gemini.buildRequest(provider, {
    { role = "user", content = common.TEST_PROMPT },
  })
end

function Gemini.buildModelsRequest(provider)
  return {
    method = "GET",
    url = provider.models_url or common.normalizeBaseUrl(provider.base_url),
    headers = buildHeaders(provider),
  }
end

function Gemini.parseReply(code, raw_body)
  local decoded = common.decodeJson(raw_body)
  if tonumber(code) ~= 200 then
    return nil, common.formatHttpError(code, raw_body, decoded)
  end
  if not decoded then
    return nil, gettext("Failed to parse API response.")
  end

  local parts_in =
    common.jsonValue(util.tableGetValue(decoded, "candidates", 1, "content", "parts"))
  if type(parts_in) ~= "table" then
    return nil,
      common.extractError(decoded)
        or gettext("API response contained no answer text.")
  end

  local parts = {}
  for _, part in ipairs(parts_in) do
    if
      type(part) == "table"
      and not common.jsonValue(part.thought)
      and type(common.jsonValue(part.text)) == "string"
      and part.text ~= ""
    then
      table.insert(parts, part.text)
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

function Gemini.parseModels(code, raw_body)
  local decoded = common.decodeJson(raw_body)
  if tonumber(code) ~= 200 then
    return nil, common.formatHttpError(code, raw_body, decoded)
  end
  local models = decoded and common.jsonValue(decoded.models)
  if type(models) ~= "table" then
    return nil, gettext("Failed to parse model list.")
  end
  local ids = {}
  for _, entry in ipairs(models) do
    if
      type(entry) == "table"
      and type(common.jsonValue(entry.name)) == "string"
      and type(entry.supportedGenerationMethods) == "table"
      and util.arrayContains(entry.supportedGenerationMethods, "generateContent")
    then
      table.insert(ids, (entry.name:gsub("^models/", "")))
    end
  end
  table.sort(ids)
  if #ids == 0 then
    return nil, gettext("No models returned by provider.")
  end
  return ids
end

return Gemini
