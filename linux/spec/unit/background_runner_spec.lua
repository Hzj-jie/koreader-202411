describe("BackgroundRunner widget tests", function()
  local Device, PluginShare, MockTime, UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    -- Device needs to be loaded before UIManager.
    Device = require("device")
    Device.input.waitEvent = function() end
    PluginShare = require("pluginshare")
    MockTime = require("mock_time")
    MockTime:install()
    UIManager = require("ui/uimanager")
    UIManager:setRunForeverMode()
    requireBackgroundRunner()
  end)

  teardown(function()
    MockTime:uninstall()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    stopBackgroundRunner()
  end)

  before_each(function()
    require("util").clearTable(PluginShare.backgroundJobs)
  end)

  after_each(function()
    requireBackgroundRunner():allowBlockingJobs(false)
  end)

  local function getBackgroundRunner()
    local widget = requireBackgroundRunner()
    local i = 1
    while true do
      local name, val = debug.getupvalue(widget.onBackgroundJobsUpdated, i)
      if not name then
        break
      end
      if name == "BackgroundRunner" then
        return val
      end
      i = i + 1
    end
  end

  it("should start job", function()
    local executed = false
    table.insert(PluginShare.backgroundJobs, {
      when = 10,
      executable = function()
        executed = true
      end,
    })
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()
    assert.is_false(executed)
    MockTime:increase(9)
    UIManager:handleInput()
    assert.is_false(executed)
    MockTime:increase(2)
    UIManager:handleInput()
    assert.is_true(executed)
  end)

  it("should repeat job", function()
    local executed = 0
    table.insert(PluginShare.backgroundJobs, {
      when = 1,
      repeated = function()
        return executed < 10
      end,
      executable = function()
        executed = executed + 1
      end,
    })
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()

    for i = 1, 10 do
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(i, executed)
    end
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(10, executed)
  end)

  it("should repeat job for predefined times", function()
    local executed = 0
    table.insert(PluginShare.backgroundJobs, {
      when = 1,
      repeated = 10,
      executable = function()
        executed = executed + 1
      end,
    })
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()

    for i = 1, 10 do
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(i, executed)
    end
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(10, executed)
  end)

  it("should block long job", function()
    requireBackgroundRunner():allowBlockingJobs(true)
    local executed = 0
    local job = {
      when = 1,
      repeated = true,
      executable = function()
        executed = executed + 1
        MockTime:increase(2)
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(1, executed)
    assert.is_true(job.timeout)
    assert.is_true(job.blocked)
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(1, executed)
  end)

  it("should execute callback", function()
    local executed = 0
    table.insert(PluginShare.backgroundJobs, {
      when = 1,
      repeated = 10,
      executable = function() end,
      callback = function()
        executed = executed + 1
      end,
    })
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()

    for i = 1, 10 do
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(i, executed)
    end
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(10, executed)
  end)

  it("should execute all ready jobs in the same tick", function()
    local executed = 0
    table.insert(PluginShare.backgroundJobs, {
      when = 1,
      executable = function()
        executed = executed + 1
      end,
    })
    table.insert(PluginShare.backgroundJobs, {
      when = 1,
      executable = function()
        executed = executed + 1
      end,
    })
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(2, executed)
  end)

  it("should stop executing when suspending", function()
    local executed = 0
    local job = {
      when = 1,
      repeated = true,
      executable = function()
        executed = executed + 1
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(1, executed)
    -- Simulate a suspend event.
    requireBackgroundRunner():onSuspend()
    for i = 1, 10 do
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(1, executed)
    end
    -- Simulate a resume event.
    requireBackgroundRunner():onResume()
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(2, executed)
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(3, executed)
  end)

  it(
    "preserves insert_time across suspend/resume so long numeric and best-effort jobs accumulate awake time",
    function()
      local runner = requireBackgroundRunner():new({
        dimen = Device.screen:getSize(),
      })
      UIManager:show(runner)
      finally(function()
        UIManager:close(runner)
        require("util").clearTable(PluginShare.backgroundJobs)
        PluginShare.stopBackgroundRunner = nil
      end)

      local best_effort_runs = 0
      local long_runs = 0
      require("background_jobs").insert({
        when = "best-effort",
        executable = function()
          best_effort_runs = best_effort_runs + 1
        end,
      })
      require("background_jobs").insert({
        when = 900,
        repeated = true,
        executable = function()
          long_runs = long_runs + 1
        end,
      })

      -- First tick stamps insert_time for both jobs at t + 1.
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(0, best_effort_runs)
      assert.are.equal(0, long_runs)

      -- 30s awake before suspend, then resume with CLOCK_MONOTONIC frozen during sleep.
      MockTime:increase(30)
      UIManager:handleInput()
      assert.are.equal(0, best_effort_runs)
      UIManager:broadcastEvent("Suspend")
      UIManager:broadcastEvent("Resume")
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(0, best_effort_runs)
      assert.are.equal(0, long_runs)

      -- Best-effort fires at 60s cumulative awake time (59s not yet, +1s runs).
      MockTime:increase(28)
      UIManager:handleInput()
      assert.are.equal(0, best_effort_runs)
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(1, best_effort_runs)
      assert.are.equal(0, long_runs)

      -- Long job continues accumulating across additional short awake sessions.
      MockTime:increase(240)
      UIManager:handleInput()
      UIManager:broadcastEvent("Suspend")
      UIManager:broadcastEvent("Resume")
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(0, long_runs)

      MockTime:increase(300)
      UIManager:handleInput()
      UIManager:broadcastEvent("Suspend")
      UIManager:broadcastEvent("Resume")
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(0, long_runs)

      -- 899s total awake time must not run; 900s must run once.
      MockTime:increase(297)
      UIManager:handleInput()
      assert.are.equal(0, long_runs)
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(1, long_runs)

      -- Freshly repeated clone starts a new 900s cycle rather than firing on next resume.
      UIManager:broadcastEvent("Suspend")
      UIManager:broadcastEvent("Resume")
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(1, long_runs)
    end
  )

  it("does not run inserted jobs while suspended", function()
    local runner = requireBackgroundRunner():new({
      dimen = Device.screen:getSize(),
    })
    UIManager:show(runner)
    finally(function()
      UIManager:close(runner)
      require("util").clearTable(PluginShare.backgroundJobs)
      PluginShare.stopBackgroundRunner = nil
    end)

    UIManager:broadcastEvent("Suspend")

    local executed = 0
    require("background_jobs").insert({
      when = "asap",
      executable = function()
        executed = executed + 1
      end,
    })

    for _ = 1, 5 do
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(0, executed)
    end

    UIManager:broadcastEvent("Resume")
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(1, executed)
  end)

  it("should not start multiple times after multiple onResume", function()
    local executed = 0
    local job = {
      when = 1,
      repeated = true,
      executable = function()
        executed = executed + 1
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    for i = 1, 10 do
      requireBackgroundRunner():onResume()
    end

    MockTime:increase(2)
    UIManager:handleInput()
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(1, executed)
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(2, executed)
    MockTime:increase(2)
    UIManager:handleInput()
    assert.are.equal(3, executed)
  end)

  it("should support fork executable lambda in subprocess", function()
    local result_val
    local job = {
      when = 1,
      executable = "fork",
      action = function()
        return 0
      end,
      callback = function(j)
        result_val = j.result
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.are.equal(0, result_val)
    assert.are.equal(0, job.result)
    assert.is_false(job.timeout)
  end)

  it("should support multiple concurrent background tasks", function()
    local done1, done2 = false, false
    local function task_action()
      return 0
    end
    local job1 = {
      when = 1,
      executable = "fork",
      action = task_action,
      callback = function()
        done1 = true
      end,
    }
    local job2 = {
      when = 1,
      executable = "fork",
      action = task_action,
      callback = function()
        done2 = true
      end,
    }
    table.insert(PluginShare.backgroundJobs, job1)
    table.insert(PluginShare.backgroundJobs, job2)
    notifyBackgroundJobsUpdated()

    while not (done1 and done2) do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.is_true(done1)
    assert.is_true(done2)
    assert.are.equal(0, job1.result)
    assert.are.equal(0, job2.result)
  end)

  it("should validate job support via CommandRunner:isJobSupported", function()
    local CommandRunner =
      require("plugins/backgroundrunner.koplugin/commandrunner")
    assert.is_false(
      CommandRunner:isJobSupported({ executable = "ping -c 1 www.google.com" })
    )
    assert.is_true(CommandRunner:isJobSupported({
      executable = "fork",
      action = function()
        return 0
      end,
    }))
    assert.is_false(CommandRunner:isJobSupported({ executable = "fork" }))
    assert.is_false(CommandRunner:isJobSupported({
      executable = "fork",
      action = "not_a_func",
    }))
    assert.is_false(
      CommandRunner:isJobSupported({ executable = function() end })
    )
  end)

  it("should handle error in fork action and return false result", function()
    local error_job = {
      when = 1,
      executable = "fork",
      action = function()
        error("something went wrong")
      end,
    }
    table.insert(PluginShare.backgroundJobs, error_job)
    notifyBackgroundJobsUpdated()

    while error_job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.is_false(error_job.result)
  end)

  it("should return integer result from fork action", function()
    local ret_val_job = {
      when = 1,
      executable = "fork",
      action = function()
        return 42
      end,
    }
    table.insert(PluginShare.backgroundJobs, ret_val_job)
    notifyBackgroundJobsUpdated()

    while ret_val_job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.are.equal(42, ret_val_job.result)
  end)

  it("should return boolean results from fork action", function()
    local false_job = {
      when = 1,
      executable = "fork",
      action = function()
        return false
      end,
    }
    local true_job = {
      when = 1,
      executable = "fork",
      action = function()
        return true
      end,
    }
    table.insert(PluginShare.backgroundJobs, false_job)
    table.insert(PluginShare.backgroundJobs, true_job)
    notifyBackgroundJobsUpdated()

    while false_job.end_time == nil or true_job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.is_false(false_job.result)
    assert.is_true(true_job.result)
  end)

  it("should support repeating fork mode jobs with cloned action", function()
    local callback_count = 0
    local job = {
      when = 1,
      repeated = 2,
      executable = "fork",
      action = function()
        return 0
      end,
      callback = function()
        callback_count = callback_count + 1
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while callback_count < 2 do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.are.equal(2, callback_count)
  end)

  it(
    "should respect MAX_JOBS capacity limit and keep excess jobs queued",
    function()
      local completed_count = 0
      local jobs = {}
      for i = 1, 12 do
        local j = {
          when = 1,
          executable = "fork",
          action = function()
            return 0
          end,
          callback = function()
            completed_count = completed_count + 1
          end,
        }
        table.insert(jobs, j)
        table.insert(PluginShare.backgroundJobs, j)
      end
      notifyBackgroundJobsUpdated()

      while completed_count < 12 do
        MockTime:increase(2)
        UIManager:handleInput()
      end

      assert.are.equal(12, completed_count)
    end
  )

  it(
    "should execute fork job in isolated subprocess and deliver result and timestamps to callback",
    function()
      local parent_state = "unmodified"
      local callback_job = nil

      local job = {
        when = 1,
        executable = "fork",
        action = function()
          parent_state = "modified_in_subprocess"
          return true
        end,
        callback = function(j)
          callback_job = j
        end,
      }
      table.insert(PluginShare.backgroundJobs, job)
      notifyBackgroundJobsUpdated()

      while callback_job == nil do
        MockTime:increase(2)
        UIManager:handleInput()
      end

      -- Memory in parent process is not modified by child
      assert.are.equal("unmodified", parent_state)
      -- Result was communicated through pipe
      assert.is_true(callback_job.result)
      assert.is_false(callback_job.timeout)
      assert.is_not_nil(callback_job.start_time)
      assert.is_not_nil(callback_job.end_time)
      assert.is_true(callback_job.end_time >= callback_job.start_time)
    end
  )

  it(
    "should kill hung fork job exceeding timeout and deliver timeout result to callback",
    function()
      local ffi = require("ffi")
      local ffiUtil = require("ffi/util")
      local lfs = require("libs/libkoreader-lfs")
      require("ffi/posix_h")
      local pid_file =
        string.format("/tmp/hung_fork_job_test.%d.pid", ffiUtil.getpid())
      os.remove(pid_file)
      local child_pid = nil
      local CommandRunner =
        package.loaded["plugins/backgroundrunner.koplugin/commandrunner"]
      finally(function()
        os.remove(pid_file)
        -- entry.pid is nil on a CommandRunner without the fork timeout; child_pid below still cleans up.
        for _, entry in ipairs(CommandRunner.running_jobs) do
          if entry.pid and not ffiUtil.isSubProcessDone(entry.pid) then
            ffi.C.kill(entry.pid, 9)
            ffiUtil.isSubProcessDone(entry.pid, true)
          end
        end
        require("util").clearTable(CommandRunner.running_jobs)
        if child_pid and not ffiUtil.isSubProcessDone(child_pid) then
          ffi.C.kill(child_pid, 9)
          ffiUtil.isSubProcessDone(child_pid, true)
        end
      end)

      local callback_job = nil
      local job = {
        when = 1,
        executable = "fork",
        action = function()
          local util = require("ffi/util")
          local f = io.open(pid_file, "w")
          f:write(tostring(util.getpid()))
          f:close()
          while true do
            util.usleep(100000)
          end
        end,
        callback = function(j)
          callback_job = j
        end,
      }
      table.insert(PluginShare.backgroundJobs, job)
      notifyBackgroundJobsUpdated()

      -- Wait for subprocess to start and record its PID
      for _ = 1, 300 do
        if #CommandRunner.running_jobs == 0 then
          MockTime:increase(1)
        end
        UIManager:handleInput()
        local f = io.open(pid_file, "r")
        if f then
          local content = f:read("*a")
          f:close()
          child_pid = tonumber(content)
          if child_pid then
            break
          end
        end
        ffiUtil.usleep(10000)
      end

      assert.is_not_nil(child_pid)
      -- Verify child process is running via /proc/<pid>
      assert.is_equal(
        "directory",
        lfs.attributes("/proc/" .. child_pid, "mode")
      )

      -- Before timeout (e.g. at 1800s), job is still running and not timed out
      MockTime:increase(1800)
      UIManager:handleInput()
      assert.is_nil(callback_job)
      assert.is_equal(
        "directory",
        lfs.attributes("/proc/" .. child_pid, "mode")
      )

      -- Advance time past the 1-hour fork timeout (3600 seconds total)
      MockTime:increase(1800)
      UIManager:handleInput()

      -- Job should have been terminated and callback invoked with timeout result
      assert.is_not_nil(callback_job)
      assert.is_equal(255, callback_job.result)
      assert.is_true(callback_job.timeout)
      assert.is_not_nil(callback_job.end_time)

      -- Verify child process has been killed and reaped (no longer in /proc)
      assert.is_nil(lfs.attributes("/proc/" .. child_pid))
    end
  )

  it("should broadcast ForkedProcess event in subprocess", function()
    local Widget = require("ui/widget/widget")
    local Geom = require("ui/geometry")
    local device_fork_called = false
    local test_widget = Widget:extend({
      dimen = Geom:new({ w = 100, h = 100 }),
      onForkedProcess = function()
        device_fork_called = true
      end,
    })
    local widget_instance = test_widget:new({})
    UIManager:show(widget_instance)

    local child_saw_fork_called = false
    local job = {
      when = 1,
      executable = "fork",
      action = function()
        -- In the child subprocess, onForkedProcess was executed on widget
        return device_fork_called
      end,
      callback = function(j)
        child_saw_fork_called = j.result
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.is_true(child_saw_fork_called)
    -- In parent, onForkedProcess was not called
    assert.is_false(device_fork_called)

    UIManager:close(widget_instance)
  end)

  it("should return string result from fork action", function()
    local str_job = {
      when = 1,
      executable = "fork",
      action = function()
        return "hello world"
      end,
    }
    table.insert(PluginShare.backgroundJobs, str_job)
    notifyBackgroundJobsUpdated()

    while str_job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.are.equal("hello world", str_job.result)
  end)

  it("should return table result from fork action", function()
    local tbl_job = {
      when = 1,
      executable = "fork",
      action = function()
        return { count = 5, status = "ok", items = { 1, 2, 3 } }
      end,
    }
    table.insert(PluginShare.backgroundJobs, tbl_job)
    notifyBackgroundJobsUpdated()

    while tbl_job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.are.same(
      { count = 5, status = "ok", items = { 1, 2, 3 } },
      tbl_job.result
    )
  end)

  it("should return nil result from fork action", function()
    local nil_job = {
      when = 1,
      executable = "fork",
      action = function()
        return nil
      end,
    }
    table.insert(PluginShare.backgroundJobs, nil_job)
    notifyBackgroundJobsUpdated()

    while nil_job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.is_nil(nil_job.result)
  end)

  it(
    "should handle invalid child output gracefully in CommandRunner",
    function()
      local CommandRunner =
        require("plugins/backgroundrunner.koplugin/commandrunner")
      UIManager:preventStandby()
      local mock_job = {
        executable = "fork",
      }
      table.insert(CommandRunner.running_jobs, {
        job = mock_job,
        poll = function()
          return true
        end,
        readAll = function()
          return "this is not valid lua code !!!"
        end,
        close = function() end,
      })

      local completed = CommandRunner:poll()
      assert.is_not_nil(completed)
      assert.are.equal(1, #completed)
      assert.are.equal(222, completed[1].result)
    end
  )

  it(
    "should catch exception by default when function executable fails",
    function()
      local callback_job = nil
      table.insert(PluginShare.backgroundJobs, {
        when = 1,
        executable = function()
          error("something broke in job")
        end,
        callback = function(j)
          callback_job = j
        end,
      })
      notifyBackgroundJobsUpdated()

      MockTime:increase(2)
      UIManager:handleInput()
      MockTime:increase(2)
      UIManager:handleInput()

      assert.is_not_nil(callback_job)
      assert.are.equal(1, callback_job.result)
      assert.is_not_nil(callback_job.exception)
      assert.is_not_nil(callback_job.end_time)
    end
  )

  it("should raise exception if catch_exception is false", function()
    table.insert(PluginShare.backgroundJobs, {
      when = 1,
      catch_exception = false,
      executable = function()
        error("fatal job error")
      end,
    })
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()
    assert.has_error(function()
      MockTime:increase(2)
      UIManager:handleInput()
    end)
  end)

  it(
    "should preserve catch_exception across repeating function executions",
    function()
      local results = {}
      table.insert(PluginShare.backgroundJobs, {
        when = 1,
        repeated = 2,
        executable = function()
          error("repeating job error")
        end,
        callback = function(j)
          table.insert(results, { result = j.result, exception = j.exception })
        end,
      })
      notifyBackgroundJobsUpdated()

      -- First execution
      MockTime:increase(2)
      UIManager:handleInput()
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(1, #results)
      assert.are.equal(1, results[1].result)
      assert.is_not_nil(results[1].exception)

      -- Second execution of the cloned repeating job
      MockTime:increase(2)
      UIManager:handleInput()
      MockTime:increase(2)
      UIManager:handleInput()
      assert.are.equal(2, #results)
      assert.are.equal(1, results[2].result)
      assert.is_not_nil(results[2].exception)
    end
  )

  it(
    "should use doubled 2-second timeout threshold for idle function executable",
    function()
      UIManager.DeviceIdling = true
      finally(function()
        UIManager.DeviceIdling = nil
      end)

      local job_pass = {
        when = "idle",
        executable = function()
          MockTime:increase(1.5)
        end,
      }
      table.insert(PluginShare.backgroundJobs, job_pass)
      notifyBackgroundJobsUpdated()

      MockTime:increase(2)
      UIManager:handleInput()
      MockTime:increase(60)
      UIManager:handleInput()
      assert.is_false(job_pass.timeout)

      local job_timeout = {
        when = "idle",
        executable = function()
          MockTime:increase(2.5)
        end,
      }
      table.insert(PluginShare.backgroundJobs, job_timeout)
      notifyBackgroundJobsUpdated()

      MockTime:increase(2)
      UIManager:handleInput()
      MockTime:increase(60)
      UIManager:handleInput()
      assert.is_true(job_timeout.timeout)
    end
  )

  it(
    "should assert in BackgroundRunner:_executeJob when job.executable is an invalid type or unsupported",
    function()
      local BackgroundRunner = getBackgroundRunner()
      assert.has_error(function()
        BackgroundRunner:_executeJob({ executable = 123 })
      end)
      assert.has_error(function()
        BackgroundRunner:_executeJob({ executable = true })
      end)
      assert.has_error(function()
        BackgroundRunner:_executeJob({ executable = {} })
      end)
      assert.has_error(function()
        BackgroundRunner:_executeJob({})
      end)
      assert.has_error(function()
        BackgroundRunner:_executeJob({ executable = "fork" })
      end)
      assert.has_error(function()
        BackgroundRunner:_executeJob({ executable = "ping -c 1 www.google.com" })
      end)
    end
  )

  it(
    "should assert in BackgroundRunner:_execute when job.when is invalid",
    function()
      local BackgroundRunner = getBackgroundRunner()
      assert.has_error(function()
        table.insert(PluginShare.backgroundJobs, {
          when = -1,
          executable = function() end,
        })
        BackgroundRunner:_execute()
      end)
      PluginShare.backgroundJobs = {}

      assert.has_error(function()
        table.insert(PluginShare.backgroundJobs, {
          when = "invalid_string",
          executable = function() end,
        })
        BackgroundRunner:_execute()
      end)
      PluginShare.backgroundJobs = {}

      assert.has_error(function()
        table.insert(PluginShare.backgroundJobs, {
          when = {},
          executable = function() end,
        })
        BackgroundRunner:_execute()
      end)
      PluginShare.backgroundJobs = {}

      assert.has_error(function()
        table.insert(PluginShare.backgroundJobs, {
          executable = function() end,
        })
        BackgroundRunner:_execute()
      end)
      PluginShare.backgroundJobs = {}
    end
  )

  it(
    "should propagate errors in job.repeated function in BackgroundRunner:_shouldRepeat",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local error_repeat_job = {
        repeated = function()
          error("repeated evaluation error")
        end,
      }
      assert.has_error(function()
        BackgroundRunner:_shouldRepeat(error_repeat_job)
      end, "repeated evaluation error")
    end
  )

  it(
    "should propagate callback failure in BackgroundRunner:_finishJob",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local error_cb_job = {
        callback = function()
          error("callback failure")
        end,
      }
      assert.has_error(function()
        BackgroundRunner:_finishJob(error_cb_job)
      end, "callback failure")
    end
  )

  it(
    "should repeat 1 time when repeated is 2 in BackgroundRunner:_shouldRepeat",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local job = { repeated = 2 }
      -- repeated = 2 specifies 2 total executions (repeats 1 time after the initial run).
      assert.is_true(BackgroundRunner:_shouldRepeat(job))
      assert.is_false(BackgroundRunner:_shouldRepeat(job))
    end
  )

  it("terminates subprocess if not done when entry:close is called", function()
    local CommandRunner =
      require("plugins/backgroundrunner.koplugin/commandrunner")
    local ffiUtil = require("ffi/util")
    local terminate_called = false
    local done_blocking_called = false

    local old_runInSubProcess = ffiUtil.runInSubProcess
    local old_isSubProcessDone = ffiUtil.isSubProcessDone
    local old_terminateSubProcess = ffiUtil.terminateSubProcess

    ffiUtil.runInSubProcess = function()
      return 12345, nil
    end

    ffiUtil.isSubProcessDone = function(pid, blocking)
      if blocking then
        done_blocking_called = true
        return true
      end
      return false
    end

    ffiUtil.terminateSubProcess = function(pid)
      assert.is_false(done_blocking_called)
      terminate_called = true
      return true
    end

    CommandRunner.running_jobs = {}
    CommandRunner:start({
      executable = "fork",
      action = function() end,
    })
    local entry = CommandRunner.running_jobs[#CommandRunner.running_jobs]
    assert.is_table(entry)
    entry:close()

    assert.is_true(terminate_called)
    assert.is_true(done_blocking_called)

    ffiUtil.runInSubProcess = old_runInSubProcess
    ffiUtil.isSubProcessDone = old_isSubProcessDone
    ffiUtil.terminateSubProcess = old_terminateSubProcess
    CommandRunner.running_jobs = {}
  end)

  it("logs error when forked background job action fails", function()
    local logger = require("logger")
    local old_warn = logger.warn
    local warn_msg, warn_err
    logger.warn = function(msg, err)
      warn_msg = msg
      warn_err = err
    end

    local CommandRunner =
      require("plugins/backgroundrunner.koplugin/commandrunner")
    local ffiUtil = require("ffi/util")
    local old_runInSubProcess = ffiUtil.runInSubProcess
    local old_writeToFD = ffiUtil.writeToFD
    local child_func = nil
    ffiUtil.runInSubProcess = function(fn)
      child_func = fn
      return 12345, 100
    end

    finally(function()
      logger.warn = old_warn
      ffiUtil.runInSubProcess = old_runInSubProcess
      ffiUtil.writeToFD = old_writeToFD
      CommandRunner.running_jobs = {}
    end)

    CommandRunner.running_jobs = {}
    CommandRunner:start({
      executable = "fork",
      action = function()
        error("simulated fork error")
      end,
    })

    assert.is_function(child_func)
    local written_output
    ffiUtil.writeToFD = function(fd, data)
      written_output = data
    end

    child_func(12345, 101)

    assert.are.equal("CommandRunner: fork action failed:", warn_msg)
    assert.truthy(tostring(warn_err):find("simulated fork error"))
    assert.truthy(written_output:find("result = false"))
  end)

  it("cleans up running jobs when BackgroundRunnerWidget exits", function()
    local BackgroundRunnerWidget = requireBackgroundRunner()
    local CommandRunner =
      require("plugins/backgroundrunner.koplugin/commandrunner")
    local ffiUtil = require("ffi/util")

    local orig_standby = UIManager._prevent_standby_count
    local orig_terminateSubProcess = ffiUtil.terminateSubProcess
    local orig_isSubProcessDone = ffiUtil.isSubProcessDone
    finally(function()
      ffiUtil.terminateSubProcess = orig_terminateSubProcess
      ffiUtil.isSubProcessDone = orig_isSubProcessDone
      CommandRunner.running_jobs = {}
      PluginShare.stopBackgroundRunner = false
      UIManager._prevent_standby_count = orig_standby
    end)

    PluginShare.stopBackgroundRunner = false
    CommandRunner.running_jobs = {}

    local terminated_pids = {}
    ffiUtil.terminateSubProcess = function(pid)
      table.insert(terminated_pids, pid)
      return true
    end

    ffiUtil.isSubProcessDone = function(pid, blocking)
      return true
    end

    local closed_entries = 0
    local mock_entry = {
      pid = 9999,
      close = function(self)
        ffiUtil.terminateSubProcess(self.pid)
        closed_entries = closed_entries + 1
      end,
    }
    UIManager:preventStandby()
    table.insert(CommandRunner.running_jobs, mock_entry)

    local widget = BackgroundRunnerWidget:new()
    assert.is_nil(BackgroundRunnerWidget.onExit)
    widget:onExitKOReader()

    assert.is_true(PluginShare.stopBackgroundRunner)
    assert.are.equal(1, #terminated_pids)
    assert.are.equal(9999, terminated_pids[1])
    assert.are.equal(1, closed_entries)
    assert.are.equal(0, #CommandRunner.running_jobs)
    assert.are.equal(orig_standby, UIManager._prevent_standby_count)
  end)

  it("cleans up running jobs on onRestart event", function()
    local CommandRunner =
      require("plugins/backgroundrunner.koplugin/commandrunner")
    local ffiUtil = require("ffi/util")

    local orig_standby = UIManager._prevent_standby_count
    local orig_terminateSubProcess = ffiUtil.terminateSubProcess
    local orig_isSubProcessDone = ffiUtil.isSubProcessDone
    finally(function()
      ffiUtil.terminateSubProcess = orig_terminateSubProcess
      ffiUtil.isSubProcessDone = orig_isSubProcessDone
      CommandRunner.running_jobs = {}
      PluginShare.stopBackgroundRunner = false
      UIManager._prevent_standby_count = orig_standby
    end)

    PluginShare.stopBackgroundRunner = false
    CommandRunner.running_jobs = {}

    local terminated_pids = {}
    ffiUtil.terminateSubProcess = function(pid)
      table.insert(terminated_pids, pid)
      return true
    end

    ffiUtil.isSubProcessDone = function(pid, blocking)
      return true
    end

    local closed_entries = 0
    local mock_entry = {
      pid = 8888,
      close = function(self)
        ffiUtil.terminateSubProcess(self.pid)
        closed_entries = closed_entries + 1
      end,
    }
    UIManager:preventStandby()
    table.insert(CommandRunner.running_jobs, mock_entry)

    local widget = requireBackgroundRunner():new()
    assert.is_function(widget.onRestart)
    widget:onRestart()

    assert.is_true(PluginShare.stopBackgroundRunner)
    assert.are.equal(1, #terminated_pids)
    assert.are.equal(8888, terminated_pids[1])
    assert.are.equal(1, closed_entries)
    assert.are.equal(0, #CommandRunner.running_jobs)
    assert.are.equal(orig_standby, UIManager._prevent_standby_count)
  end)

  it(
    "releases standby lock in CommandRunner:cleanup only when jobs are active",
    function()
      local CommandRunner =
        require("plugins/backgroundrunner.koplugin/commandrunner")
      local ffiUtil = require("ffi/util")
      local orig_standby = UIManager._prevent_standby_count
      local orig_run = ffiUtil.runInSubProcess
      local orig_terminate = ffiUtil.terminateSubProcess
      local orig_done = ffiUtil.isSubProcessDone
      local orig_read_all = ffiUtil.readAllFromFD
      local allow_spy = spy.on(UIManager, "allowStandby")

      finally(function()
        allow_spy:revert()
        ffiUtil.runInSubProcess = orig_run
        ffiUtil.terminateSubProcess = orig_terminate
        ffiUtil.isSubProcessDone = orig_done
        ffiUtil.readAllFromFD = orig_read_all
        CommandRunner.running_jobs = {}
        UIManager._prevent_standby_count = orig_standby
      end)

      CommandRunner.running_jobs = {}
      CommandRunner:cleanup()
      assert.spy(allow_spy).was_not_called()
      assert.are.equal(orig_standby, UIManager._prevent_standby_count)

      ffiUtil.runInSubProcess = function()
        return 7777, nil
      end
      ffiUtil.isSubProcessDone = function()
        return true
      end
      ffiUtil.terminateSubProcess = function()
        return true
      end
      ffiUtil.readAllFromFD = function()
        return ""
      end

      CommandRunner:start({ executable = "fork", action = function() end })
      assert.are.equal(1, #CommandRunner.running_jobs)
      assert.are.equal(orig_standby + 1, UIManager._prevent_standby_count)

      CommandRunner:cleanup()
      assert.are.equal(0, #CommandRunner.running_jobs)
      assert.spy(allow_spy).was_called(1)
      assert.are.equal(orig_standby, UIManager._prevent_standby_count)

      CommandRunner:cleanup()
      assert.spy(allow_spy).was_called(1)
    end
  )

  it(
    "sets SCHED_IDLE and nice 19 for background subprocess on Linux",
    function()
      local ffi = require("ffi")
      if ffi.os ~= "Linux" then
        return
      end
      local ffiUtil = require("ffi/util")
      local C = ffi.C

      local pid, rfd = ffiUtil.runInSubProcess(function(child_pid, write_fd)
        local policy = C.sched_getscheduler(0)
        local prio = C.getpriority(0, 0)
        local out = string.format("%d,%d\n", policy, prio)
        ffiUtil.writeToFD(write_fd, out, true)
      end, true)

      assert.is_number(pid)
      local result = ffiUtil.readAllFromFD(rfd)
      ffiUtil.isSubProcessDone(pid, true)

      assert.is_string(result)
      local p, pr = result:match("(%d+),(%d+)")
      assert.are.equal(C.SCHED_IDLE, tonumber(p))
      assert.are.equal(19, tonumber(pr))
    end
  )

  it(
    "asserts when ffiUtil.runInSubProcess fails in CommandRunner:start",
    function()
      local CommandRunner =
        require("plugins/backgroundrunner.koplugin/commandrunner")
      local ffiUtil = require("ffi/util")
      local old_runInSubProcess = ffiUtil.runInSubProcess
      ffiUtil.runInSubProcess = function()
        return false, "fork failed"
      end

      CommandRunner.running_jobs = {}
      assert.has_error(function()
        CommandRunner:start({
          executable = "fork",
          action = function() end,
        })
      end)
      assert.are.equal(0, #CommandRunner.running_jobs)

      ffiUtil.runInSubProcess = old_runInSubProcess
    end
  )

  it("asserts when job is unsupported in CommandRunner:start", function()
    local CommandRunner =
      require("plugins/backgroundrunner.koplugin/commandrunner")

    CommandRunner.running_jobs = {}
    assert.has_error(function()
      CommandRunner:start({
        executable = "dummy_command",
      })
    end)
    assert.has_error(function()
      CommandRunner:start({
        executable = "fork",
      })
    end)
    assert.are.equal(0, #CommandRunner.running_jobs)
  end)

  it(
    "transitions DeviceIdling and DeviceBusy and executes when = 'idle' jobs",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local UIManager = require("ui/uimanager")
      local time = require("ui/time")

      local orig_idle = UIManager.timeSinceLastUserAction
      local orig_device_idling = UIManager.DeviceIdling
      local orig_val = G_reader_settings:read("autodim_starttime_minutes")

      local idle_seconds = 100
      local broadcasted_events = {}
      local orig_broadcast = UIManager.broadcastEvent
      UIManager.broadcastEvent = function(self, ev)
        local name = type(ev) == "table"
            and (ev.handler and ev.handler:gsub("^on", "") or ev.action)
          or ev
        table.insert(broadcasted_events, name)
        return orig_broadcast(self, ev)
      end

      UIManager.timeSinceLastUserAction = function()
        return time.s(idle_seconds)
      end

      G_reader_settings:save("autodim_starttime_minutes", 5)
      UIManager.DeviceIdling = false

      finally(function()
        UIManager.timeSinceLastUserAction = orig_idle
        UIManager.broadcastEvent = orig_broadcast
        UIManager.DeviceIdling = orig_device_idling
        if orig_val ~= nil then
          G_reader_settings:save("autodim_starttime_minutes", orig_val)
        else
          G_reader_settings:delete("autodim_starttime_minutes")
        end
        PluginShare.backgroundJobs = {}
      end)

      local executed_count = 0
      local test_job = {
        when = "idle",
        repeated = true,
        executable = function()
          executed_count = executed_count + 1
        end,
      }
      table.insert(PluginShare.backgroundJobs, test_job)

      -- 1. Device not idle (<300s and DeviceIdling=false): should not run even after 60s
      idle_seconds = 200
      BackgroundRunner:_execute()
      assert.are.equal(0, executed_count)
      assert.is_false(UIManager.DeviceIdling)
      assert.are.equal(0, #broadcasted_events)

      MockTime:increase(60)
      BackgroundRunner:_execute()
      assert.are.equal(0, executed_count)
      assert.is_false(UIManager.DeviceIdling)
      assert.are.equal(0, #broadcasted_events)

      -- 2. Device reaches idle threshold (>=300s) and runs the already-aged (>=60s) job
      idle_seconds = 301
      BackgroundRunner:_execute()
      assert.are.equal(1, executed_count)
      assert.is_true(UIManager.DeviceIdling)
      assert.are.equal(1, #broadcasted_events)
      assert.are.equal("DeviceIdling", broadcasted_events[1])

      -- 3. Repeated idle job throttles for 60s while idling before running again
      MockTime:increase(59)
      BackgroundRunner:_execute()
      assert.are.equal(1, executed_count)
      MockTime:increase(1)
      BackgroundRunner:_execute()
      assert.are.equal(2, executed_count)
      assert.is_true(UIManager.DeviceIdling)

      -- 4. User action resets DeviceIdling to false and broadcasts DeviceBusy
      UIManager:updateLastUserActionTime()
      assert.is_false(UIManager.DeviceIdling)
      assert.are.equal("DeviceBusy", broadcasted_events[#broadcasted_events])

      -- 5. Next execution pass while not idle does not run idle job even past 60s
      idle_seconds = 50
      MockTime:increase(60)
      BackgroundRunner:_execute()
      assert.are.equal(2, executed_count)
      assert.is_false(UIManager.DeviceIdling)
    end
  )

  it(
    "throttles all when = 'idle' jobs to at least 60s from insert_time while idling",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local UIManager = require("ui/uimanager")
      local orig_device_idling = UIManager.DeviceIdling
      UIManager.DeviceIdling = true

      finally(function()
        UIManager.DeviceIdling = orig_device_idling
        PluginShare.backgroundJobs = {}
      end)

      local oneshot_count = 0
      table.insert(PluginShare.backgroundJobs, {
        when = "idle",
        executable = function()
          oneshot_count = oneshot_count + 1
        end,
      })

      local repeat_count = 0
      table.insert(PluginShare.backgroundJobs, {
        when = "idle",
        repeated = true,
        executable = function()
          repeat_count = repeat_count + 1
        end,
      })

      -- Initial tick stamps insert_time; neither runs before 60s even while already idling.
      BackgroundRunner:_execute()
      assert.are.equal(0, oneshot_count)
      assert.are.equal(0, repeat_count)

      MockTime:increase(59)
      BackgroundRunner:_execute()
      assert.are.equal(0, oneshot_count)
      assert.are.equal(0, repeat_count)

      -- At 60s both run; a newly inserted idle job stamps its own insert_time and waits 60s too.
      local late_oneshot_count = 0
      table.insert(PluginShare.backgroundJobs, {
        when = "idle",
        executable = function()
          late_oneshot_count = late_oneshot_count + 1
        end,
      })
      MockTime:increase(1)
      BackgroundRunner:_execute()
      assert.are.equal(1, oneshot_count)
      assert.are.equal(1, repeat_count)
      assert.are.equal(0, late_oneshot_count)

      MockTime:increase(59)
      BackgroundRunner:_execute()
      assert.are.equal(0, late_oneshot_count)
      assert.are.equal(1, repeat_count)

      MockTime:increase(1)
      BackgroundRunner:_execute()
      assert.are.equal(1, oneshot_count)
      assert.are.equal(1, late_oneshot_count)
      assert.are.equal(2, repeat_count)
    end
  )

  it(
    "respects configurable autodim_starttime_minutes and falls back to 5 minutes when unset",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local UIManager = require("ui/uimanager")
      local time = require("ui/time")

      local orig_idle = UIManager.timeSinceLastUserAction
      local orig_device_idling = UIManager.DeviceIdling
      local orig_val = G_reader_settings:read("autodim_starttime_minutes")

      local idle_seconds = 0
      UIManager.timeSinceLastUserAction = function()
        return time.s(idle_seconds)
      end

      finally(function()
        UIManager.timeSinceLastUserAction = orig_idle
        UIManager.DeviceIdling = orig_device_idling
        if orig_val ~= nil then
          G_reader_settings:save("autodim_starttime_minutes", orig_val)
        else
          G_reader_settings:delete("autodim_starttime_minutes")
        end
        PluginShare.backgroundJobs = {}
      end)

      -- 1. Non-default: 10 minutes (600s)
      G_reader_settings:save("autodim_starttime_minutes", 10)
      UIManager.DeviceIdling = false
      idle_seconds = 301
      BackgroundRunner:_execute()
      assert.is_false(UIManager.DeviceIdling)
      idle_seconds = 601
      BackgroundRunner:_execute()
      assert.is_true(UIManager.DeviceIdling)

      -- 2. Fallback: unset falls back to default 5 minutes (300s)
      G_reader_settings:delete("autodim_starttime_minutes")
      UIManager.DeviceIdling = false
      idle_seconds = 299
      BackgroundRunner:_execute()
      assert.is_false(UIManager.DeviceIdling)
      idle_seconds = 301
      BackgroundRunner:_execute()
      assert.is_true(UIManager.DeviceIdling)
    end
  )

  it(
    "pauses when queue is empty and idling and resumes on DeviceBusy",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local UIManager = require("ui/uimanager")
      local time = require("ui/time")

      local runner = requireBackgroundRunner():new({
        dimen = Device.screen:getSize(),
      })
      UIManager:show(runner)

      local orig_idle = UIManager.timeSinceLastUserAction
      local orig_device_idling = UIManager.DeviceIdling
      local orig_val = G_reader_settings:read("autodim_starttime_minutes")

      local idle_seconds = 0
      UIManager.timeSinceLastUserAction = function()
        return time.s(idle_seconds)
      end

      G_reader_settings:save("autodim_starttime_minutes", 5)

      finally(function()
        UIManager:close(runner)
        UIManager.timeSinceLastUserAction = orig_idle
        UIManager.DeviceIdling = orig_device_idling
        if orig_val ~= nil then
          G_reader_settings:save("autodim_starttime_minutes", orig_val)
        else
          G_reader_settings:delete("autodim_starttime_minutes")
        end
        PluginShare.backgroundJobs = {}
      end)

      PluginShare.backgroundJobs = {}
      UIManager.DeviceIdling = false

      -- When not idle and empty queue, schedule() schedules for the idle threshold
      BackgroundRunner:schedule()
      assert.is_true(BackgroundRunner.scheduled)

      -- Execute tick: becomes idle with empty queue -> pauses until new work or DeviceBusy
      idle_seconds = 301
      BackgroundRunner:_execute()
      assert.is_true(UIManager.DeviceIdling)
      assert.is_false(BackgroundRunner.scheduled)

      -- Waking back up via DeviceBusy restarts scheduling for the next idle window
      idle_seconds = 0
      UIManager:updateLastUserActionTime()
      assert.is_false(UIManager.DeviceIdling)
      assert.is_true(BackgroundRunner.scheduled)
      assert.is_nil(runner:onDeviceBusy())
    end
  )

  it(
    "sleeps until next job deadline instead of waking every second and shortens sleep for asap jobs",
    function()
      local BackgroundRunner = getBackgroundRunner()
      local orig_idle = UIManager.timeSinceLastUserAction
      local orig_device_idling = UIManager.DeviceIdling
      local orig_val = G_reader_settings:read("autodim_starttime_minutes")
      local schedule_spy = spy.on(UIManager, "scheduleIn")

      UIManager.timeSinceLastUserAction = function()
        return require("ui/time").s(0)
      end
      G_reader_settings:save("autodim_starttime_minutes", 5)
      UIManager.DeviceIdling = false

      finally(function()
        schedule_spy:revert()
        UIManager.timeSinceLastUserAction = orig_idle
        UIManager.DeviceIdling = orig_device_idling
        if orig_val ~= nil then
          G_reader_settings:save("autodim_starttime_minutes", orig_val)
        else
          G_reader_settings:delete("autodim_starttime_minutes")
        end
        PluginShare.backgroundJobs = {}
      end)

      local periodic_runs = 0
      table.insert(PluginShare.backgroundJobs, {
        when = 60,
        repeated = true,
        executable = function()
          periodic_runs = periodic_runs + 1
        end,
      })

      -- First tick stamps insert_time and schedules the full ~60s sleep.
      BackgroundRunner:_execute()
      local last_call = schedule_spy.calls[#schedule_spy.calls]
      assert.is_true(last_call.vals[2] >= 59)

      -- At +30s: zero wakeups / runs so far.
      local calls_before = #schedule_spy.calls
      MockTime:increase(30)
      UIManager:handleInput()
      assert.are.equal(0, periodic_runs)
      assert.are.equal(calls_before, #schedule_spy.calls)

      -- New asap job arrives while 30s remain: must shorten timer to 1s.
      local asap_ran = false
      table.insert(PluginShare.backgroundJobs, {
        when = "asap",
        executable = function()
          asap_ran = true
        end,
      })
      notifyBackgroundJobsUpdated()
      assert.are.equal(1, schedule_spy.calls[#schedule_spy.calls].vals[2])

      MockTime:increase(1)
      UIManager:handleInput()
      assert.is_true(asap_ran)
      assert.are.equal(0, periodic_runs)

      -- Advancing the remaining 29s triggers the 60s periodic job once.
      MockTime:increase(29)
      UIManager:handleInput()
      assert.are.equal(1, periodic_runs)
    end
  )

  it("schedules queued jobs on module load without init() or notify", function()
    stopBackgroundRunner()
    MockTime:increase(2)
    UIManager:handleInput()

    local executed = false
    table.insert(PluginShare.backgroundJobs, {
      when = "asap",
      executable = function()
        executed = true
      end,
    })

    assert.is_nil(requireBackgroundRunner().init)

    MockTime:increase(2)
    UIManager:handleInput()
    assert.is_true(executed)
  end)
end)
