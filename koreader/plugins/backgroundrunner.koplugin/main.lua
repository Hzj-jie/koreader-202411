local Device = require("device")

-- disable on android, since it breaks expect behaviour of an activity.
-- it is also unused by other plugins.
-- See https://github.com/koreader/koreader/issues/6297
if Device:isAndroid() then
  return { disabled = true }
end

local ALLOW_BLOCKING_JOBS = false

local CommandRunner = require("plugins/backgroundrunner.koplugin/commandrunner")
local PluginShare = require("pluginshare")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")

-- BackgroundRunner is an experimental feature to execute non-critical jobs in
-- the background.
-- A job is defined as a table in PluginShare.backgroundJobs table.
-- It contains at least following items:
-- when: number, string or function
--   number: the delay in seconds
--   string: "asap"        - the job will be executed as soon as possible.
--           "best-effort" - the job will be started when there is no other jobs
--                           to be executed and was not executed during the last
--                           minute.
--           "idle"        - the job will be started when there is no other jobs
--                           to be executed and the device is idle.
--   function: if the return value of the function is true, the job will be
--             executed immediately.
--
-- repeated: boolean or function or nil or number
--   boolean: true to repeat the job once it finished.
--   function: if the return value of the function is true, repeat the job
--             once it finishes. If the function throws an error, it equals to
--             return false.
--   nil: same as false.
--   number: times to repeat.
--
-- executable: "fork" or function
--   "fork": executes `job.action` in a forked subprocess at lowest priority
--           (SCHED_IDLE / nice 19). The subprocess is killed if it executes
--           for over 1 hour.
--   function: the action to be executed. The execution cannot be killed, but it
--             will be considered as timeout if it executes for more than 1
--             second.
--   If the executable times out, the job will be blocked, i.e. the repeated
--   field will be ignored.
--
-- action: function (required when executable == "fork")
--   function: the Lua action executed inside the forked subprocess. Its return
--             value becomes `job.result` (or `false` if the action raises).
--
-- callback: function or nil
--   function: the action to be executed when executable has been finished.
--             Errors thrown from this function will be ignored.
--   nil: ignore.
--
-- catch_exception: boolean
--   allow capturing the exception instead of crashing. Default true.
--
-- If a job does not contain enough information, it will be ignored.
--
-- Once the job is finished, several items will be added to the table:
-- result: any (for "fork") or number (for function executable)
--         For function executable, 0 means succeeded, 1 if the function throws
--         an error.
--         For "fork", `result` holds the serialized return value of
--         `job.action`, `false` if `job.action` throws, 222 if child output is
--         invalid, or 255 if the subprocess timed out.
-- exception: error, the error returned from function executable. Not available
--            for "fork".
-- timeout: boolean, whether the job times out.
-- blocked: boolean, whether the job is blocked.
-- start_time: number, the time (fts) when the job was started.
-- end_time: number, the time (fts) when the job was stopped.
-- insert_time: number, the time (fts) when the job was inserted into queue.
-- (All of them in the monotonic time scale, like the main event loop & task
-- queue).
--
-- Since each time, the job table itself will be cloned, querying the results of
-- the inserted job may return inaccurate results, always use the parameter of
-- the callback function.

-- @return a string to represent the job for logging purpose.
local function _debugJobStr(job)
  return "[" .. require("dump")(job) .. "]"
end

--- Copies required fields from |job|.
-- @return a new table with required fields of a valid job.
local function _clone(job)
  assert(job ~= nil)
  local result = {}
  result.when = job.when
  result.repeated = job.repeated
  result.executable = job.executable
  result.action = job.action
  result.callback = job.callback
  result.catch_exception = job.catch_exception
  result.insert_time = time.monotonic()
  result.idle_repeat = true
  return result
end

local BackgroundRunner = {
  scheduled = false,
  _scheduled_deadline = nil,
}
BackgroundRunner._scheduled_task = function()
  BackgroundRunner:_execute()
end

function BackgroundRunner:_shouldRepeat(job)
  if type(job.repeated) == "nil" then
    return false
  end
  if type(job.repeated) == "boolean" then
    return job.repeated
  end
  if type(job.repeated) == "function" then
    return job.repeated()
  end
  if type(job.repeated) == "number" then
    job.repeated = job.repeated - 1
    return job.repeated > 0
  end

  return false
end

function BackgroundRunner:_finishJob(job)
  -- Fork jobs are timed out by CommandRunner;
  -- only function executables are checked here.
  if type(job.executable) == "function" then
    local time_diff = job.end_time - job.start_time
    local threshold = time.s(1)
    if job.when == "best-effort" then
      threshold = threshold * 2
    elseif job.when == "idle" then
      threshold = threshold * 2
    end
    job.timeout = (time_diff > threshold)
  end
  if ALLOW_BLOCKING_JOBS then
    job.blocked = job.timeout
  else
    job.blocked = false
  end
  if job.blocked or job.timeout then
    logger.warn(
      "BackgroundRunner: job [",
      _debugJobStr(job),
      "] may be blocked due to timeout"
    )
  end
  if not job.blocked and self:_shouldRepeat(job) then
    table.insert(PluginShare.backgroundJobs, _clone(job))
  elseif G_defaults:isTrue("DEV_MODE") then
    assert(not job.blocked)
  end
  if job.callback ~= nil then
    assert(type(job.callback) == "function")
    job.callback(job)
  end
end

--- Executes |job|.
-- @treturn boolean true if job is valid.
function BackgroundRunner:_executeJob(job)
  assert(job ~= nil)
  assert(job.executable == "fork" or type(job.executable) == "function")

  if job.executable == "fork" then
    assert(CommandRunner:isJobSupported(job))
    CommandRunner:start(job)
    return true
  else
    job.start_time = time.monotonic()
    local status, err = pcall(job.executable)
    if status then
      job.result = 0
    else
      logger.warn(
        "BackgroundRunner: _executeJob ",
        _debugJobStr(job),
        " failed, ",
        err
      )
      job.result = 1
      job.exception = err
      -- trigger the exception at the end to preserve the logs.
      assert(job.catch_exception ~= false, err)
    end
    job.end_time = time.monotonic()
    self:_finishJob(job)
    return true
  end
end

--- Polls the status of the pending CommandRunner.
function BackgroundRunner:_poll()
  if not CommandRunner:pending() then
    return
  end
  local results = CommandRunner:poll()
  if results then
    for _, res in ipairs(results) do
      self:_finishJob(res)
    end
  end
end

function BackgroundRunner:_execute()
  logger.dbg("BackgroundRunner: _execute()")
  -- The BackgroundRunner always needs to be rescheduled after running an
  -- _execute.
  self:_unschedule()
  if PluginShare.stopBackgroundRunner == true then
    logger.dbg("BackgroundRunnerWidget: skip running")
    return
  end
  self:_poll()

  if
    not UIManager.DeviceIdling
    and UIManager:timeSinceLastUserAction()
      >= time.s(G_named_settings.autodim_starttime_minutes() * 60)
  then
    UIManager.DeviceIdling = true
    UIManager:broadcastEvent("DeviceIdling")
  end

  -- Change of #PluginShare.backgroundJobs during the loop is very rare, make it
  -- simple.
  for _ = 1, #PluginShare.backgroundJobs do
    local job = table.remove(PluginShare.backgroundJobs, 1)
    if job.insert_time == nil then
      job.insert_time = time.monotonic()
    end
    local should_execute = false
    assert(
      type(job.when) == "function"
        or type(job.when) == "number"
        or type(job.when) == "string",
      "Invalid job.when"
    )
    if type(job.when) == "function" then
      should_execute = job.when()
    elseif type(job.when) == "number" then
      assert(job.when >= 0)
      -- Interval of two runs is 1 sec.
      if job.when < 1 then
        logger.warn(
          "job.when is less than 1 seconds, ",
          "changing to 1 seconds, ",
          _debugJobStr(job)
        )
        job.when = 1
      end
      should_execute = (time.since(job.insert_time) >= time.s(job.when))
    elseif type(job.when) == "string" then
      assert(
        job.when == "asap" or job.when == "best-effort" or job.when == "idle"
      )
      if job.when == "asap" then
        should_execute = true
      elseif job.when == "best-effort" then
        -- TODO: Implement a better best-effort strategy.
        should_execute = (time.monotonic() - job.insert_time >= time.s(60))
      else
        should_execute = UIManager.DeviceIdling
          and (not job.idle_repeat or time.since(job.insert_time) >= time.s(60))
      end
    end

    -- Gated check: fork jobs also require available CommandRunner slots
    if should_execute and job.executable == "fork" then
      should_execute = CommandRunner:canStart()
    end

    if should_execute then
      logger.dbg("BackgroundRunner: run job ", _debugJobStr(job))
      self:_executeJob(job)
    else
      -- _finishJob would insert a clone, so this insert is only needed if the
      -- job wasn't executed.
      table.insert(PluginShare.backgroundJobs, job)
    end
  end

  self:schedule()
end

function BackgroundRunner:_unschedule()
  if self.scheduled then
    UIManager:unschedule(self._scheduled_task)
    self.scheduled = false
    self._scheduled_deadline = nil
  end
end

function BackgroundRunner:schedule()
  if PluginShare.stopBackgroundRunner == true then
    logger.dbg("BackgroundRunnerWidget: skip scheduling while stopped")
    return
  end

  local now = time.monotonic()
  local min_delay = time.huge

  if CommandRunner:pending() then
    min_delay = time.s(1)
  else
    if not UIManager.DeviceIdling then
      local idle_delay = time.s(
        G_named_settings.autodim_starttime_minutes() * 60
      ) - UIManager:timeSinceLastUserAction()
      min_delay = math.min(min_delay, idle_delay)
    end

    for _, job in ipairs(PluginShare.backgroundJobs) do
      if
        job.insert_time == nil
        or job.when == "asap"
        or type(job.when) == "function"
      then
        min_delay = time.s(1)
        break
      elseif type(job.when) == "number" then
        min_delay = math.min(
          min_delay,
          time.s(math.max(1, job.when)) - (now - job.insert_time)
        )
      elseif job.when == "best-effort" then
        min_delay = math.min(min_delay, time.s(60) - (now - job.insert_time))
      elseif job.when == "idle" and UIManager.DeviceIdling then
        if not job.idle_repeat then
          min_delay = time.s(1)
          break
        end
        min_delay = math.min(min_delay, time.s(60) - (now - job.insert_time))
      end
    end
  end

  if min_delay == time.huge then
    self:_unschedule()
    logger.dbg("BackgroundRunnerWidget: no pending work while idling")
    return
  end

  local delay_s = math.max(1, math.ceil(time.to_s(min_delay)))
  local target_deadline = now + time.s(delay_s)
  if self.scheduled and self._scheduled_deadline <= target_deadline then
    logger.dbg("BackgroundRunnerWidget: a schedule is pending")
    return
  end

  self:_unschedule()
  logger.dbg("BackgroundRunnerWidget: start running in", delay_s, "s")
  self.scheduled = true
  self._scheduled_deadline = target_deadline
  UIManager:scheduleIn(delay_s, self._scheduled_task)
end

function BackgroundRunner:resetInsertTime()
  for _, job in ipairs(PluginShare.backgroundJobs) do
    job.insert_time = nil
  end
end

local BackgroundRunnerWidget = WidgetContainer:extend({
  name = "backgroundrunner",
})

function BackgroundRunnerWidget:onSuspend()
  logger.dbg("BackgroundRunnerWidget:onSuspend()")
  PluginShare.stopBackgroundRunner = true
  BackgroundRunner:_unschedule()
end

function BackgroundRunnerWidget:onResume()
  logger.dbg("BackgroundRunnerWidget:onResume()")
  -- Avoid jobs being executed right after resume, treat all the jobs as freshly
  -- inserted.
  BackgroundRunner:resetInsertTime()
  PluginShare.stopBackgroundRunner = false
  BackgroundRunner:schedule()
end

function BackgroundRunnerWidget:onBackgroundJobsUpdated()
  logger.dbg("BackgroundRunnerWidget:onBackgroundJobsUpdated()")
  BackgroundRunner:schedule()
end

function BackgroundRunnerWidget:onDeviceBusy()
  logger.dbg("BackgroundRunnerWidget:onDeviceBusy()")
  BackgroundRunner:schedule()
end

function BackgroundRunnerWidget:onExitKOReader()
  logger.dbg("BackgroundRunnerWidget:onExitKOReader()")
  PluginShare.stopBackgroundRunner = true
  BackgroundRunner:_unschedule()
  CommandRunner:cleanup()
end

BackgroundRunnerWidget.onRestart = BackgroundRunnerWidget.onExitKOReader

if util.isTesting() then
  function BackgroundRunnerWidget:allowBlockingJobs(v)
    ALLOW_BLOCKING_JOBS = v
  end
end

BackgroundRunner:schedule()

return BackgroundRunnerWidget
