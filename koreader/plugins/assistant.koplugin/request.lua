local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local ffiUtil = require("ffi/util")
local gettext = require("gettext")
local http = require("socket.http")
local https = require("ssl.https")
local json = require("rapidjson")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")
local time = require("ui/time")
require("ffi/posix_h")

local Request = {
  DEFAULT_BLOCK_TIMEOUT = 60,
  DEFAULT_TOTAL_TIMEOUT = 120,
  POLL_INTERVAL = 0.15,
}

function Request.execute(req, block_timeout, total_timeout)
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

  socketutil:set_timeout(
    block_timeout or Request.DEFAULT_BLOCK_TIMEOUT,
    total_timeout or Request.DEFAULT_TOTAL_TIMEOUT
  )
  local chunks = {}
  local transport = req.url:sub(1, 8) == "https://" and https or http
  local code = socket.skip(
    1,
    transport.request({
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

function Request.runSubProcess(action_fn, on_done, opts)
  assert(type(action_fn) == "function")
  assert(type(on_done) == "function")
  opts = opts or {}

  local pid, parent_read_fd = assert(
    ffiUtil.runInSubProcess(function(_pid, child_write_fd)
      local res = action_fn()
      assert(type(res) == "table", "subprocess action must return a table")
      ffiUtil.writeToFD(child_write_fd, json.encode(res), true)
    end, true)
  )

  UIManager:preventStandby()

  local finished = false
  local poll_interval = opts.poll_interval or Request.POLL_INTERVAL
  local deadline = time.s(
    opts.deadline_sec
      or ((opts.total_timeout or Request.DEFAULT_TOTAL_TIMEOUT) + 5)
  )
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

      local ok, decoded = pcall(json.decode, raw)
      if ok and type(decoded) == "table" then
        on_done(decoded.code, decoded.body or "")
      else
        on_done(nil, "", gettext("Background request failed unexpectedly."))
      end
    elseif time.since(start_time) >= deadline then
      finished = true
      cleanup()
      on_done(nil, "", gettext("Request timed out."))
    else
      UIManager:scheduleIn(poll_interval, poll_fn)
    end
  end

  UIManager:scheduleIn(poll_interval, poll_fn)

  return {
    pid = pid,
    cancel = function()
      assert(not finished, "request handle already finished or cancelled")
      finished = true
      cleanup()
    end,
  }
end

function Request.send(req, on_done, opts)
  opts = opts or {}
  local block_timeout = opts.block_timeout or Request.DEFAULT_BLOCK_TIMEOUT
  local total_timeout = opts.total_timeout or Request.DEFAULT_TOTAL_TIMEOUT
  return Request.runSubProcess(function()
    return Request.execute(req, block_timeout, total_timeout)
  end, on_done, opts)
end

return Request
