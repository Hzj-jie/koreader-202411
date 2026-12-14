local common = require("plugins/assistant.koplugin/protocols/common")
local Schema = require("schema")
local gettext = require("gettext")
local json = require("rapidjson")
local util = require("util")

local CANDIDATE_SCHEMA = Schema.record({
  content = Schema.record({
    parts = common.JSON_ARRAY_SCHEMA,
  }, { allow_unknown = true }),
}, { allow_unknown = true })

local PART_SCHEMA = Schema.record({
  thought = Schema.opt(Schema.bool()),
  text = Schema.opt(Schema.str()),
}, { allow_unknown = true })

local GEMINI_MODEL_SCHEMA = Schema.record({
  name = Schema.str({ nonempty = true }),
  supportedGenerationMethods = Schema.opt(Schema.array(Schema.str())),
}, { allow_unknown = true })

local Gemini = {}

local function buildHeaders(provider)
  local headers = {
    ["Content-Type"] = "application/json",
  }
  if type(provider.api_key) == "string" and provider.api_key ~= "" then
    headers["x-goog-api-key"] = provider.api_key
  end
  return headers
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
    url = string.format("%s/%s:generateContent", provider.base_url, provider.model),
    headers = buildHeaders(provider),
    body = json.encode(body),
  }
end

function Gemini.buildModelsRequest(provider)
  return common.buildModelsRequest(
    provider,
    "?pageSize=1000",
    buildHeaders(provider)
  )
end

function Gemini.parseReply(code, raw_body)
  local decoded, reply_err = common.decodeReplyJson(code, raw_body)
  if not decoded then
    return nil, reply_err
  end

  local cand = type(decoded.candidates) == "table"
    and Schema.parse(decoded.candidates[1], CANDIDATE_SCHEMA)
  local parts_in = cand and decoded.candidates[1].content.parts
  if not parts_in then
    return nil,
      common.extractError(decoded)
        or gettext("API response contained no answer text.")
  end

  local parts = {}
  for _, part in ipairs(Schema.filterArray(parts_in, PART_SCHEMA)) do
    if not part.thought and part.text and part.text ~= "" then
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
  return common.extractModels(
    code,
    raw_body,
    "models",
    GEMINI_MODEL_SCHEMA,
    function(entry)
      local methods = entry.supportedGenerationMethods
      if methods and util.arrayContains(methods, "generateContent") then
        return (entry.name:gsub("^models/", ""))
      end
      return nil
    end
  )
end

return Gemini
