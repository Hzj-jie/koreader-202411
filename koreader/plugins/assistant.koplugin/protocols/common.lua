local gettext = require("gettext")
local json = require("rapidjson")
local util = require("util")

local M = {}

function M.buildBearerHeaders(provider)
  local headers = {
    ["Content-Type"] = "application/json",
  }
  if type(provider.api_key) == "string" and provider.api_key ~= "" then
    headers["Authorization"] = "Bearer " .. provider.api_key
  end
  return headers
end

function M.buildModelsRequest(provider, default_path, headers)
  return {
    method = "GET",
    url = provider.models_url or (provider.base_url .. default_path),
    headers = headers,
  }
end

function M.jsonValue(value)
  if value == nil or value == json.null then
    return nil
  end
  return value
end

function M.decodeJson(raw_body)
  if type(raw_body) ~= "string" or raw_body == "" then
    return nil
  end
  local decoded = json.decode(raw_body)
  if type(decoded) == "table" then
    return decoded
  end
  return nil
end

local function pickString(value)
  value = M.jsonValue(value)
  if type(value) == "string" then
    local trimmed = util.trim(value)
    if trimmed ~= "" then
      return trimmed
    end
  end
  return nil
end

function M.extractError(decoded)
  if type(decoded) ~= "table" then
    return nil
  end
  return pickString(util.tableGetValue(decoded, "error", "message"))
    or pickString(decoded.error)
    or pickString(util.tableGetValue(decoded, "detail", "error", "message"))
    or pickString(util.tableGetValue(decoded, "detail", "error"))
    or pickString(util.tableGetValue(decoded, "detail", "message"))
    or pickString(decoded.detail)
    or pickString(decoded.message)
end

function M.formatHttpError(code, raw_body, decoded)
  local detail = M.extractError(decoded)
  if not detail and type(raw_body) == "string" then
    local trimmed = util.trim(raw_body)
    if trimmed ~= "" then
      detail = #trimmed > 200 and (trimmed:sub(1, 200) .. "...") or trimmed
    end
  end
  local num = tonumber(code)
  if num then
    return string.format("[%d] %s", num, detail or gettext("Request failed."))
  end
  return detail or tostring(code or gettext("Request failed."))
end

function M.stripThinkTags(text)
  local cleaned = text:gsub("<think>.-</think>%s*", "")
  return util.trim(cleaned)
end

function M.parseOpenAIModels(code, raw_body)
  local decoded = M.decodeJson(raw_body)
  if tonumber(code) ~= 200 then
    return nil, M.formatHttpError(code, raw_body, decoded)
  end
  local data = decoded and M.jsonValue(decoded.data)
  if type(data) ~= "table" then
    return nil, gettext("Failed to parse model list.")
  end
  local ids = {}
  for _, entry in ipairs(data) do
    local id = type(entry) == "table" and M.jsonValue(entry.id) or nil
    if type(id) == "string" and id ~= "" then
      table.insert(ids, id)
    end
  end
  table.sort(ids)
  if #ids == 0 then
    return nil, gettext("No models returned by provider.")
  end
  return ids
end

function M.get(protocol_name)
  return require("plugins/assistant.koplugin/protocols/" .. protocol_name)
end

return M
