local NetworkMgr = require("ui/network/manager")
local Schema = require("schema")
local logger = require("logger")
local socketutil = require("socketutil")

-- Push/Pull
local PROGRESS_TIMEOUTS = { 2, 5 }
-- Login/Register
local AUTH_TIMEOUTS = { 5, 10 }

local SUCCESS_BODY_SCHEMA = Schema.record({}, { allow_unknown = true })
local ERROR_BODY_SCHEMA = Schema.union(
  Schema.str(),
  Schema.record({ message = Schema.opt(Schema.str()) }, { allow_unknown = true })
)

local KOSyncClient = {
  service_spec = nil,
  custom_url = nil,
}

local function callSpore(
  self,
  label,
  timeouts,
  auth,
  expected_status,
  require_table_body,
  request_fn
)
  if not NetworkMgr:isOnline() then
    return false, "offline"
  end
  self.client:reset_middlewares()
  self.client:enable("Format.JSON")
  self.client:enable("GinClient")
  if auth then
    self.client:enable("KOSyncAuth", auth)
  end
  socketutil:set_timeout(timeouts[1], timeouts[2])
  local ok, res = pcall(request_fn)
  socketutil:reset_timeout()
  if not ok or type(res) ~= "table" then
    logger.dbg("KOSyncClient:" .. label .. " failure:", res)
    return false, nil
  end
  if res.status == expected_status then
    if require_table_body then
      local parsed = Schema.parse(res.body, SUCCESS_BODY_SCHEMA)
      if parsed == nil then
        return false, nil
      end
      return true, parsed
    end
    return true, res.body
  end
  return false, Schema.parse(res.body, ERROR_BODY_SCHEMA)
end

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
  return callSpore(self, "register", AUTH_TIMEOUTS, nil, 201, false, function()
    return self.client:register({
      username = username,
      password = password,
    })
  end)
end

function KOSyncClient:authorize(username, password)
  return callSpore(
    self,
    "authorize",
    AUTH_TIMEOUTS,
    { username = username, userkey = password },
    200,
    false,
    function()
      return self.client:authorize()
    end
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
  return callSpore(
    self,
    "update_progress",
    PROGRESS_TIMEOUTS,
    { username = username, userkey = password },
    200,
    false,
    function()
      return self.client:update_progress({
        document = document,
        progress = tostring(progress),
        percentage = percentage,
        device = device,
        device_id = device_id,
      })
    end
  )
end

function KOSyncClient:get_progress(username, password, document)
  return callSpore(
    self,
    "get_progress",
    PROGRESS_TIMEOUTS,
    { username = username, userkey = password },
    200,
    true,
    function()
      return self.client:get_progress({
        document = document,
      })
    end
  )
end

return KOSyncClient
