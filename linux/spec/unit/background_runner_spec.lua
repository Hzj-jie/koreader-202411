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

  it("should execute binary", function()
    local executed = false
    local job = {
      when = 1,
      executable = "ls | grep this-should-not-be-a-file",
      callback = function()
        executed = true
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    -- grep should return 1 when there is no match.
    assert.are.equal(1, job.result)
    assert.is_false(job.timeout)
    assert.is_false(job.bad_command)
    assert.is_true(executed)
  end)

  it("should forward string environment to the executable", function()
    local job = {
      when = 1,
      repeated = false,
      executable = "echo $ENV1 | grep $ENV2",
      environment = {
        ENV1 = "yes",
        ENV2 = "yes",
      },
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    -- grep should return 0 when there is a match.
    assert.are.equal(0, job.result)
    assert.is_false(job.timeout)
    assert.is_false(job.bad_command)

    job.environment = {
      ENV1 = "yes",
      ENV2 = "no",
    }
    job.end_time = nil
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    -- grep should return 1 when there is no match.
    assert.are.equal(1, job.result)
    assert.is_false(job.timeout)
    assert.is_false(job.bad_command)

    assert.are.not_equal(os.getenv("ENV1"), "yes")
    assert.are.not_equal(os.getenv("ENV2"), "yes")
    assert.are.not_equal(os.getenv("ENV2"), "no")
  end)

  it("should forward function environment to the executable", function()
    local env2 = "yes"
    local job = {
      when = 1,
      repeated = false,
      executable = "echo $ENV1 | grep $ENV2",
      environment = function()
        return {
          ENV1 = "yes",
          ENV2 = env2,
        }
      end,
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    -- grep should return 0 when there is a match.
    assert.are.equal(0, job.result)
    assert.is_false(job.timeout)
    assert.is_false(job.bad_command)

    job.end_time = nil
    env2 = "no"
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    -- grep should return 1 when there is no match.
    assert.are.equal(1, job.result)
    assert.is_false(job.timeout)
    assert.is_false(job.bad_command)
  end)

  it("should block long binary job", function()
    requireBackgroundRunner():allowBlockingJobs(true)
    local job = {
      when = 1,
      repeated = true,
      executable = "sleep 1h",
      environment = {
        TIMEOUT = 1,
      },
    }
    table.insert(PluginShare.backgroundJobs, job)
    notifyBackgroundJobsUpdated()

    while job.end_time == nil do
      MockTime:increase(2)
      UIManager:handleInput()
    end

    assert.are.equal(255, job.result)
    assert.is_true(job.timeout)
    assert.is_true(job.blocked)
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
