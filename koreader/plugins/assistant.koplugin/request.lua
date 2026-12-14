local UIManager = require("ui/uimanager")
local Schema = require("schema")
local ffi = require("ffi")
local ffiUtil = require("ffi/util")
local gettext = require("gettext")
local http = require("socket.http")
local json = require("rapidjson")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")
local time = require("ui/time")
require("ffi/posix_h")

local TOTAL_TIMEOUT = 120
local POLL_INTERVAL = 0.15

local SUBPROCESS_RESULT_SCHEMA = Schema.union(
  Schema.record({
    code = Schema.union(Schema.int(), Schema.str()),
    body = Schema.opt(Schema.str(), ""),
  }),
  Schema.record({
    code = Schema.opt(Schema.union(Schema.int(), Schema.str())),
    body = Schema.str(),
  })
)

local Request = {}

function Request.execute(req)
  assert(type(req) == "table" and type(req.url) == "string")
  local headers = {}
  if type(req.headers) == "table" then
    for k, v in pairs(req.headers) do
      headers[k] = v
    end
  end

  local source
  if req.body ~= nil then
    assert(type(req.body) == "string")
    headers["Content-Length"] = tostring(#req.body)
    source = ltn12.source.string(req.body)
  end

  socketutil:set_timeout(60, TOTAL_TIMEOUT)
  local chunks = {}
  local code = socket.skip(
    1,
    http.request({
      url = req.url,
      method = req.method or (req.body and "POST" or "GET"),
      headers = headers,
      source = source,
      sink = socketutil.table_sink(chunks),
    })
  )
  socketutil:reset_timeout()
  return {
    code = code,
    body = table.concat(chunks),
  }
end

function Request.send(req, on_done)
  assert(type(req) == "table" and type(req.url) == "string")
  assert(type(on_done) == "function")

  local pid, parent_read_fd = assert(
    ffiUtil.runInSubProcess(function(_, child_write_fd)
      local res = Request.execute(req)
      assert(type(res) == "table", "subprocess action must return a table")
      ffiUtil.writeToFD(child_write_fd, json.encode(res), true)
    end, true)
  )

  UIManager:preventStandby()

  local finished = false
  local deadline = time.s(TOTAL_TIMEOUT + 5)
  local start_time = time.monotonic()
  local poll_fn

  local function cleanup()
    UIManager:unschedule(poll_fn)
    if parent_read_fd then
      ffi.C.close(parent_read_fd)
      parent_read_fd = nil
    end
    ffiUtil.terminateSubProcess(pid)
    ffiUtil.isSubProcessDone(pid, true)
    UIManager:allowStandby()
  end

  poll_fn = function()
    if
      (ffiUtil.getNonBlockingReadSize(parent_read_fd) or 0) > 0
      or ffiUtil.isSubProcessDone(pid)
    then
      finished = true
      local raw = ffiUtil.readAllFromFD(parent_read_fd) or ""
      parent_read_fd = nil
      cleanup()

      local decoded = raw ~= ""
          and Schema.decodeJson(raw, SUBPROCESS_RESULT_SCHEMA)
        or nil
      if decoded then
        on_done(decoded.code, decoded.body)
      else
        on_done(gettext("Background request failed unexpectedly."), "")
      end
    elseif time.since(start_time) >= deadline then
      finished = true
      cleanup()
      on_done(gettext("Request timed out."), "")
    else
      UIManager:scheduleIn(POLL_INTERVAL, poll_fn)
    end
  end

  UIManager:scheduleIn(POLL_INTERVAL, poll_fn)

  return {
    cancel = function()
      assert(not finished, "request handle already finished or cancelled")
      finished = true
      cleanup()
    end,
  }
end

return Request
