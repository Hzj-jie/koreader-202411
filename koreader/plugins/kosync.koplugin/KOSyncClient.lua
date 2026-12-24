local NetworkMgr = require("ui/network/manager")
local Schema = require("schema")
local T = require("ffi/util").template
local gettext = require("gettext")
local http = require("socket.http")
local json = require("rapidjson")
local logger = require("logger")
local ltn12 = require("ltn12")
local socketutil = require("socketutil")
local url = require("socket.url")

-- Push/Pull
local PROGRESS_TIMEOUTS = { 2, 5 }
-- Login/Register
local AUTH_TIMEOUTS = { 5, 10 }

local SUCCESS_BODY_SCHEMA = Schema.map(Schema.str(), Schema.any())
local ERROR_BODY_SCHEMA = Schema.union(
  Schema.str(),
  Schema.record({ message = Schema.opt(Schema.str()) }, { allow_unknown = true })
)

local function escapePathSegment(s)
  return (s:gsub("[^-._~%w]", function(c)
    return string.format("%%%02X", c:byte())
  end))
end

local function extractRetryAfter(code, headers)
  if code ~= 429 or type(headers) ~= "table" then
    return nil
  end
  for k, v in pairs(headers) do
    if type(k) == "string" and k:lower() == "retry-after" and type(v) == "string" then
      local secs = v:match("^%s*(%d+)%s*$")
      if secs then
        return secs
      end
    end
  end
  return nil
end

local function appendRetryAfter(msg, retry_after)
  if retry_after then
    return T(gettext("%1 (retry in %2s)"), msg, retry_after)
  end
  return msg
end

local function extractError(code, headers, raw_body, has_body, decoded, decode_err)
  local candidate
  if decode_err == nil then
    candidate = decoded
  elseif has_body then
    candidate = raw_body
  end
  local parsed = Schema.parse(candidate, ERROR_BODY_SCHEMA)
  local retry_after = extractRetryAfter(code, headers)
  if type(parsed) == "table" and type(parsed.message) == "string" and parsed.message:match("%S") then
    if not retry_after then
      return parsed
    end
    local copy = {}
    for k, v in pairs(parsed) do
      copy[k] = v
    end
    copy.message = appendRetryAfter(parsed.message, retry_after)
    return copy
  elseif type(parsed) == "string" and parsed:match("%S") then
    return appendRetryAfter(parsed, retry_after)
  end
  return appendRetryAfter("HTTP " .. tostring(code), retry_after)
end

local KOSyncClient = {
  custom_url = nil,
}

function KOSyncClient:new(o)
  if o == nil then
    o = {}
  end
  setmetatable(o, self)
  self.__index = self
  if o.init then
    o:init()
  end
  return o
end

function KOSyncClient:init()
  local raw_url = self.custom_url or "https://kosync-server.duckdns.org/"
  assert(
    type(raw_url) == "string" and raw_url ~= "",
    "KOSyncClient: base_url is invalid"
  )
  local uri = url.parse(raw_url)
  assert(uri, "KOSyncClient: base_url is invalid")
  assert(
    uri.scheme == "http" or uri.scheme == "https",
    "KOSyncClient: base_url scheme must be http or https"
  )
  assert(
    type(uri.host) == "string" and uri.host ~= "",
    "KOSyncClient: base_url without host"
  )
  assert(
    uri.query == nil and uri.fragment == nil,
    "KOSyncClient: base_url cannot contain query or fragment"
  )
  assert(
    uri.port == nil or uri.port:match("^%d+$") ~= nil,
    "KOSyncClient: base_url port is invalid"
  )
  self.base_url = raw_url:gsub("/+$", "")
end

function KOSyncClient:_request(
  op,
  method,
  path,
  timeouts,
  username,
  password,
  payload,
  expected_status,
  require_table_body
)
  if not NetworkMgr:isOnline() then
    return false, "offline"
  end
  assert(self.base_url, "KOSyncClient: not initialized")

  local headers = {
    ["accept"] = "application/vnd.koreader.v1+json",
  }
  if username ~= nil or password ~= nil then
    headers["x-auth-user"] = username
    headers["x-auth-key"] = password
  end
  local req = {
    url = self.base_url .. path,
    method = method,
    headers = headers,
    redirect = false,
  }
  if payload ~= nil then
    local body = json.encode(payload)
    headers["content-type"] = "application/json"
    headers["content-length"] = tostring(#body)
    req.source = ltn12.source.string(body)
  end

  local sink = {}
  socketutil:set_timeout(timeouts[1], timeouts[2])
  req.sink = socketutil.table_sink(sink)
  local ok, res, code, resp_headers = pcall(http.request, req)
  socketutil:reset_timeout()
  if not ok then
    error(res)
  end

  if res == nil or type(code) ~= "number" then
    logger.dbg("KOSyncClient:" .. op .. " failure:", code)
    return false, type(code) == "string" and code:match("%S") and code or nil
  end

  local raw_body = table.concat(sink)
  local has_body = raw_body:match("%S") ~= nil
  local decoded, decode_err
  if has_body then
    decoded, decode_err = json.decode(raw_body)
  end

  if code == expected_status then
    if decode_err ~= nil then
      logger.dbg("KOSyncClient:" .. op .. " failure:", decode_err)
      return false, gettext("Invalid server response")
    end
    local body = has_body and decoded or ""
    if require_table_body then
      local parsed = Schema.parse(body, SUCCESS_BODY_SCHEMA)
      if parsed == nil then
        return false, gettext("Invalid server response")
      end
      return true, parsed
    end
    return true, body
  end

  logger.dbg("KOSyncClient:" .. op .. " failure:", code, raw_body)
  return false, extractError(code, resp_headers, raw_body, has_body, decoded, decode_err)
end

function KOSyncClient:register(username, password)
  return self:_request(
    "register",
    "POST",
    "/users/create",
    AUTH_TIMEOUTS,
    nil,
    nil,
    {
      username = username,
      password = password,
    },
    201
  )
end

function KOSyncClient:authorize(username, password)
  return self:_request(
    "authorize",
    "GET",
    "/users/auth",
    AUTH_TIMEOUTS,
    username,
    password,
    nil,
    200
  )
end

function KOSyncClient:update_progress(
  username,
  password,
  document,
  progress,
  percentage,
  device,
  device_id
)
  return self:_request(
    "update_progress",
    "PUT",
    "/syncs/progress",
    PROGRESS_TIMEOUTS,
    username,
    password,
    {
      document = document,
      progress = tostring(progress),
      percentage = percentage,
      device = device,
      device_id = device_id,
    },
    200
  )
end

function KOSyncClient:get_progress(username, password, document)
  assert(
    type(document) == "string" and document ~= "",
    "KOSyncClient: document is required"
  )
  return self:_request(
    "get_progress",
    "GET",
    "/syncs/progress/" .. escapePathSegment(document),
    PROGRESS_TIMEOUTS,
    username,
    password,
    nil,
    200,
    true
  )
end

return KOSyncClient
