local NetworkMgr = require("ui/network/manager")
local T = require("ffi/util").template
local gettext = require("gettext")
local logger = require("logger")
local socketutil = require("socketutil")

-- Push/Pull
local PROGRESS_TIMEOUTS = { 2, 5 }
-- Login/Register
local AUTH_TIMEOUTS = { 5, 10 }

local function extractRetryAfter(response)
  if response.status ~= 429 or type(response.headers) ~= "table" then
    return nil
  end
  for k, v in pairs(response.headers) do
    if
      type(k) == "string"
      and k:lower() == "retry-after"
      and type(v) == "string"
    then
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

local function extractError(response, fallback)
  if type(response) == "table" then
    local retry_after = extractRetryAfter(response)
    local body = response.body
    if
      type(body) == "table"
      and type(body.message) == "string"
      and body.message:match("%S")
    then
      if not retry_after then
        return body
      end
      local copy = {}
      for k, v in pairs(body) do
        copy[k] = v
      end
      copy.message = appendRetryAfter(body.message, retry_after)
      return copy
    elseif type(body) == "string" and body:match("%S") then
      return appendRetryAfter(body, retry_after)
    elseif type(response.status) == "number" then
      return appendRetryAfter("HTTP " .. tostring(response.status), retry_after)
    elseif type(response.status) == "string" and response.status:match("%S") then
      return response.status
    end
  end
  if type(fallback) == "string" and fallback:match("%S") then
    return fallback
  end
  return nil
end

local function handleResponse(op, expected_status, ok, res)
  if ok then
    if res.status == expected_status then
      return true, res.body
    end
    logger.dbg("KOSyncClient:" .. op .. " failure:", res)
    return false, extractError(res)
  end
  logger.dbg("KOSyncClient:" .. op .. " failure:", res)
  if type(res) == "table" then
    return false, extractError(res.response or res, res.reason)
  end
  return false, extractError(nil, type(res) == "string" and res or nil)
end

local KOSyncClient = {
  service_spec = nil,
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
  local Spore = require("Spore")
  self.client = Spore.new_from_spec(self.service_spec, {
    base_url = self.custom_url,
  })
  package.loaded["Spore.Middleware.GinClient"] = {}
  require("Spore.Middleware.GinClient").call = function(_, req)
    req.headers["accept"] = "application/vnd.koreader.v1+json"
  end
  package.loaded["Spore.Middleware.KOSyncAuth"] = {}
  require("Spore.Middleware.KOSyncAuth").call = function(args, req)
    req.headers["x-auth-user"] = args.username
    req.headers["x-auth-key"] = args.userkey
  end
end

function KOSyncClient:register(username, password)
  if not NetworkMgr:isOnline() then
    return false, "offline"
  end
  self.client:reset_middlewares()
  self.client:enable("Format.JSON")
  self.client:enable("GinClient")
  socketutil:set_timeout(AUTH_TIMEOUTS[1], AUTH_TIMEOUTS[2])
  local ok, res = pcall(function()
    return self.client:register({
      username = username,
      password = password,
    })
  end)
  socketutil:reset_timeout()
  return handleResponse("register", 201, ok, res)
end

function KOSyncClient:authorize(username, password)
  if not NetworkMgr:isOnline() then
    return false, "offline"
  end
  self.client:reset_middlewares()
  self.client:enable("Format.JSON")
  self.client:enable("GinClient")
  self.client:enable("KOSyncAuth", {
    username = username,
    userkey = password,
  })
  socketutil:set_timeout(AUTH_TIMEOUTS[1], AUTH_TIMEOUTS[2])
  local ok, res = pcall(function()
    return self.client:authorize()
  end)
  socketutil:reset_timeout()
  return handleResponse("authorize", 200, ok, res)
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
  if not NetworkMgr:isOnline() then
    return false, "offline"
  end
  self.client:reset_middlewares()
  self.client:enable("Format.JSON")
  self.client:enable("GinClient")
  self.client:enable("KOSyncAuth", {
    username = username,
    userkey = password,
  })
  -- Set *very* tight timeouts to avoid blocking for too long...
  socketutil:set_timeout(PROGRESS_TIMEOUTS[1], PROGRESS_TIMEOUTS[2])
  local ok, res = pcall(function()
    return self.client:update_progress({
      document = document,
      progress = tostring(progress),
      percentage = percentage,
      device = device,
      device_id = device_id,
    })
  end)
  socketutil:reset_timeout()
  return handleResponse("update_progress", 200, ok, res)
end

function KOSyncClient:get_progress(username, password, document)
  if not NetworkMgr:isOnline() then
    return false, "offline"
  end
  self.client:reset_middlewares()
  self.client:enable("Format.JSON")
  self.client:enable("GinClient")
  self.client:enable("KOSyncAuth", {
    username = username,
    userkey = password,
  })
  socketutil:set_timeout(PROGRESS_TIMEOUTS[1], PROGRESS_TIMEOUTS[2])
  local ok, res = pcall(function()
    return self.client:get_progress({
      document = document,
    })
  end)
  socketutil:reset_timeout()
  return handleResponse("get_progress", 200, ok, res)
end

return KOSyncClient
