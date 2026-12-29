local spy = require("luassert.spy")

describe("systemstat", function()
  local SystemStatWidget
  local orig_uimanager_show
  local spy_uimanager_show
  local mock_bookinfomanager
  local orig_getPowerDevice

  setup(function()
    require("commonrequire")

    -- Monkey-patch real Device if needed
    local Device = require("device")
    orig_getPowerDevice = Device.getPowerDevice
    Device.getPowerDevice = function()
      return require("device/generic/powerd"):new({
        isCharging = function()
          return true
        end,
        isCharged = function()
          return true
        end,
        isAuxBatteryConnected = function()
          return false
        end,
        isAuxCharging = function()
          return false
        end,
        isAuxCharged = function()
          return false
        end,
      })
    end

    -- Monkey-patch UIManager.show
    local UIManager = require("ui/uimanager")
    orig_uimanager_show = UIManager.show
    spy_uimanager_show = spy.new(function() end)
    UIManager.show = spy_uimanager_show

    -- Mock BookInfoManager
    mock_bookinfomanager = {
      getBookCount = spy.new(function()
        return 123
      end),
    }
    package.loaded["plugins/coverbrowser.koplugin/bookinfomanager"] =
      mock_bookinfomanager

    -- Load SystemStatWidget using dofile to avoid path resolution issues in tests
    SystemStatWidget = dofile("plugins/systemstat.koplugin/main.lua")
  end)

  teardown(function()
    local Device = require("device")
    Device.getPowerDevice = orig_getPowerDevice
    local UIManager = require("ui/uimanager")
    UIManager.show = orig_uimanager_show
    package.loaded["plugins/coverbrowser.koplugin/bookinfomanager"] = nil
  end)

  it("shows indexed files count in statistics", function()
    local menu = {
      registerToMainMenu = spy.new(function() end),
    }
    local widget = SystemStatWidget:new({
      ui = {
        menu = menu,
      },
    })

    -- Trigger statistics display
    widget:onShowSysStatistics()

    -- Verify UIManager:show was called with KeyValuePage
    assert.spy(spy_uimanager_show).was.called(1)
    local key_value_page = spy_uimanager_show.calls[1].refs[2]
    assert.is_not_nil(key_value_page)

    -- Verify KeyValuePage title
    assert.equal("System statistics", key_value_page.title)

    -- Verify "Indexed files" is in kv_pairs with value 123
    local found = false
    for _, pair in ipairs(key_value_page.kv_pairs) do
      if pair[1] == "  Indexed files" then -- Note the leading spaces in gettext
        assert.equal(123, pair[2])
        found = true
        break
      end
    end
    assert.is_true(found, "Indexed files entry not found in system statistics")
  end)

  it("shows current Lua runtime before device model in statistics", function()
    local gettext = require("gettext")
    local orig_arg = _G.arg

    finally(function()
      _G.arg = orig_arg
    end)

    local cases = {
      {
        arg = { [-1] = "./lua", [0] = "reader.lua" },
        expected = "./lua reader.lua",
      },
      {
        arg = { [-1] = "./luajit", [0] = "reader.lua" },
        expected = "./luajit reader.lua",
      },
      {
        arg = { [-2] = "./luajit", [-1] = "-O3", [0] = "./reader.lua" },
        expected = "./luajit -O3 ./reader.lua",
      },
      {
        arg = {
          [-2] = "./luajit",
          [-1] = "-O3",
          [0] = "./reader.lua",
          [1] = "-d",
        },
        expected = "./luajit -O3 ./reader.lua -d",
      },
    }

    local menu = {
      registerToMainMenu = spy.new(function() end),
    }

    for _, c in ipairs(cases) do
      _G.arg = c.arg
      local widget = SystemStatWidget:new({
        ui = {
          menu = menu,
        },
      })
      widget:onShowSysStatistics()

      local key_value_page =
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
      assert.is_not_nil(key_value_page)

      local runtime_idx, model_idx
      for idx, pair in ipairs(key_value_page.kv_pairs) do
        if pair[1] == "  " .. gettext("Runtime") then
          runtime_idx = idx
          assert.are.equal(c.expected, pair[2])
        elseif pair[1] == "  " .. gettext("Device model") then
          model_idx = idx
        end
      end

      assert.is_not_nil(
        runtime_idx,
        "Runtime entry not found in system statistics"
      )
      assert.is_not_nil(
        model_idx,
        "Device model entry not found in system statistics"
      )
      assert.are.equal(
        model_idx - 1,
        runtime_idx,
        "Runtime should appear immediately before Device model"
      )
    end
  end)

  it("shows scheduled tasks count from pluginshare.backgroundJobs", function()
    local gettext = require("gettext")
    local PluginShare = require("pluginshare")
    local orig_jobs = PluginShare.backgroundJobs
    finally(function()
      PluginShare.backgroundJobs = orig_jobs
    end)

    PluginShare.backgroundJobs = { {}, {}, {} }

    SystemStatWidget:new({
      ui = {
        menu = {
          registerToMainMenu = spy.new(function() end),
        },
      },
    }):onShowSysStatistics()

    local scheduled_entry = nil
    for _, pair in
      ipairs(
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
      )
    do
      if pair[1] == "  " .. gettext("Scheduled tasks") then
        scheduled_entry = pair
        break
      end
    end
    assert.is_not_nil(scheduled_entry)
    assert.are.equal(3, scheduled_entry[2])
  end)

  it("shows 0 for worker processes when none are running", function()
    local ffiUtil = require("ffi/util")
    local gettext = require("gettext")
    ffiUtil.subprocesses = {}

    local menu = {
      registerToMainMenu = spy.new(function() end),
    }
    local widget = SystemStatWidget:new({
      ui = {
        menu = menu,
      },
    })
    widget:onShowSysStatistics()

    local key_value_page =
      spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
    local bg_entry = nil
    for _, pair in ipairs(key_value_page.kv_pairs) do
      if pair[1] == "  " .. gettext("Worker processes") then
        bg_entry = pair
        break
      end
    end
    assert.is_not_nil(bg_entry)
    assert.are.equal(0, bg_entry[2])
    assert.is_nil(bg_entry.callback)
  end)

  it("shows count and tap to view for worker processes when running", function()
    local Blitbuffer = require("ffi/blitbuffer")
    local ffiUtil = require("ffi/util")
    local gettext = require("gettext")
    local T = ffiUtil.template

    local start = os.time() - 5
    ffiUtil.subprocesses = {
      [101] = {
        pid = 101,
        cmd = "test_script.lua:10",
        start_time = start,
        output = "hello world",
      },
      [102] = {
        pid = 102,
        cmd = "empty_script.lua:20",
        start_time = start,
        output = "",
      },
    }

    local menu = {
      registerToMainMenu = spy.new(function() end),
    }
    local widget = SystemStatWidget:new({
      ui = {
        menu = menu,
      },
    })
    widget:onShowSysStatistics()

    local key_value_page =
      spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
    local bg_entry = nil
    for _, pair in ipairs(key_value_page.kv_pairs) do
      if pair[1] == "  " .. gettext("Worker processes") then
        bg_entry = pair
        break
      end
    end
    assert.is_not_nil(bg_entry)
    assert.are.equal(T(gettext("%1 (tap to view)"), 2), bg_entry[2])
    assert.is_function(bg_entry.callback)

    -- Tap the worker processes entry
    bg_entry.callback()
    local proc_page =
      spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
    assert.is_not_nil(proc_page)
    assert.are.equal(gettext("Worker processes"), proc_page.title)
    assert.are.equal(2, #proc_page.kv_pairs)

    -- First entry: pid 101 (sorted by pid)
    local p1 = proc_page.kv_pairs[1]
    assert.are.equal("[101] test_script.lua:10", p1[1])
    assert.is_truthy(p1[2]:match("^%d+:%d%d:%d%d$"))
    assert.is_function(p1.callback)

    -- Tap p1 (has output)
    p1.callback()
    local viewer1 = spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
    assert.are.equal("[101] test_script.lua:10", viewer1.title)
    assert.are.equal("hello world", viewer1.text)
    assert.are.equal(Blitbuffer.COLOR_BLACK, viewer1.fgcolor)
    assert.are.equal("code", viewer1.text_type)

    -- Second entry: pid 102 (empty output)
    local p2 = proc_page.kv_pairs[2]
    assert.are.equal("[102] empty_script.lua:20", p2[1])
    assert.is_function(p2.callback)

    -- Tap p2 (empty output -> shows gettext("No output.") in COLOR_DARK_GRAY)
    p2.callback()
    local viewer2 = spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
    assert.are.equal("[102] empty_script.lua:20", viewer2.title)
    assert.are.equal(gettext("No output."), viewer2.text)
    assert.are.equal(Blitbuffer.COLOR_DARK_GRAY, viewer2.fgcolor)
    assert.are.equal("code", viewer2.text_type)

    ffiUtil.subprocesses = {}
  end)

  it(
    "collects system info without popen and normalizes process processor usage",
    function()
      local Device = require("device")
      local gettext = require("gettext")
      local lfs = require("libs/libkoreader-lfs")
      local time = require("ui/time")

      local orig_io_open = io.open
      local orig_io_popen = io.popen
      local orig_lfs_dir = lfs.dir
      local orig_boottime = time.boottime_or_realtime_coarse
      local orig_monotonic = time.monotonic
      local orig_can_suspend = Device.canSuspend
      local orig_total_suspend = Device.total_suspend_time

      finally(function()
        io.open = orig_io_open
        io.popen = orig_io_popen
        lfs.dir = orig_lfs_dir
        time.boottime_or_realtime_coarse = orig_boottime
        time.monotonic = orig_monotonic
        Device.canSuspend = orig_can_suspend
        Device.total_suspend_time = orig_total_suspend
      end)

      local mock_files = {
        ["/proc/stat"] = table.concat({
          "cpu  1000 100 300 5000 200 50 350 0 0 0",
          "cpu0 500 50 150 2500 100 25 175 0 0 0",
          "cpu1 500 50 150 2500 100 25 175 0 0 0",
          "intr 12345",
        }, "\n"),
        ["/proc/meminfo"] = table.concat({
          "MemTotal:        524288 kB",
          "MemFree:         131072 kB",
          "MemAvailable:    262144 kB",
        }, "\n"),
        ["/proc/loadavg"] = "0.25 0.50 0.75 1/120 1234",
        ["/proc/uptime"] = "1000.00 800.00",
        ["/proc/self/stat"] = "4242 (luajit) R 1 4242 4242 0 -1 4194304 100 0 0 0 200 100 30 20 20 0 4 0 12345 10485760 2560",
      }

      local function make_mock_file(content)
        local f = io.tmpfile()
        f:write(content)
        f:seek("set")
        return f
      end

      io.open = function(path, mode)
        if mock_files[path] then
          return make_mock_file(mock_files[path])
        end
        return orig_io_open(path, mode)
      end

      io.popen = function(cmd)
        if cmd:match("^df %-h") then
          return make_mock_file("")
        end
        error("Unexpected io.popen call: " .. tostring(cmd))
      end

      lfs.dir = function(path)
        if path == "/proc" then
          local entries =
            { ".", "..", "self", "1", "2", "100", "4242", "net", "sys" }
          local idx = 0
          return function()
            idx = idx + 1
            return entries[idx]
          end,
            nil
        end
        return orig_lfs_dir(path)
      end

      time.boottime_or_realtime_coarse = function()
        return time.s(1000)
      end
      local fresh_widget_cls = dofile("plugins/systemstat.koplugin/main.lua")

      -- 500s KOReader uptime, 250s suspend -> 250s KOReader awake
      -- 400s OS monotonic awake -> koreader_awake / monotonic = 0.625
      -- Process ticks: 200 + 100 + 30 + 20 = 350; cpu.total = 7000
      -- Normalized usage: 350 / (7000 * 0.625) * 100 = 8.00%
      time.boottime_or_realtime_coarse = function()
        return time.s(1500)
      end
      time.monotonic = function()
        return time.s(400)
      end
      Device.canSuspend = function()
        return true
      end
      Device.total_suspend_time = time.s(250)

      fresh_widget_cls
        :new({
          ui = {
            menu = {
              registerToMainMenu = spy.new(function() end),
            },
          },
        })
        :onShowSysStatistics()

      local key_value_page =
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
      assert.is_not_nil(key_value_page)

      local net_section = "  " .. gettext("Network")
      local section = ""
      local values = {}
      local sections = {}
      for _, pair in ipairs(key_value_page.kv_pairs) do
        if pair[2] == "" and pair[1] ~= net_section and not pair.callback then
          section = pair[1]
          table.insert(sections, section)
        else
          values[section .. "::" .. pair[1]] = pair[2]
          if pair[1] == net_section then
            section = net_section
            table.insert(sections, section)
          end
        end
      end

      local sys_info = gettext("System information")
      local cpu_section = "  " .. gettext("CPU")
      local mem_section = "  " .. gettext("Memory (MB)")
      assert.are.same({
        gettext("Counters"),
        gettext("Process"),
        gettext("Storage information"),
        sys_info,
        cpu_section,
        mem_section,
        net_section,
      }, sections)

      assert.are.equal(
        4,
        values[sys_info .. "::" .. gettext("  Number of processes")]
      )
      assert.is_not_nil(values[sys_info .. "::" .. "  " .. gettext("Up time")])
      assert.is_not_nil(
        values[sys_info .. "::" .. "  " .. gettext("Time spent awake")]
      )
      assert.is_not_nil(
        values[sys_info .. "::" .. "  " .. gettext("Time in suspend")]
      )
      assert.are.equal(
        2,
        values[cpu_section .. "::" .. "    " .. gettext("Number of processors")]
      )
      assert.are.equal(
        "0.01",
        values[cpu_section .. "::" .. "    " .. gettext("Total ticks (million)")]
      )
      assert.are.equal(
        "0.01",
        values[cpu_section .. "::" .. "    " .. gettext("Idle ticks (million)")]
      )
      assert.are.equal(
        "25.00%",
        values[cpu_section .. "::" .. "    " .. gettext("1-min system workload")]
      )
      assert.are.equal(
        "50.00%",
        values[cpu_section .. "::" .. "    " .. gettext("5-min system workload")]
      )
      assert.are.equal(
        "75.00%",
        values[cpu_section .. "::" .. "    " .. gettext(
          "15-min system workload"
        )]
      )
      assert.are.equal(
        "28.57",
        values[cpu_section .. "::" .. "    " .. gettext("Usage % during awake")]
      )
      assert.are.equal(
        "1.00",
        values[cpu_section .. "::" .. "    " .. gettext("Usage % since boot")]
      )
      assert.is_nil(
        values[cpu_section .. "::" .. "    " .. gettext("Processor usage %")]
      )
      assert.is_nil(
        values[cpu_section .. "::" .. "    " .. gettext("5 minutes usage %")]
      )
      assert.is_nil(
        values[cpu_section .. "::" .. "    " .. gettext("15 minutes usage %")]
      )
      assert.are.equal(
        "512.00",
        values[mem_section .. "::" .. "    " .. gettext("Total")]
      )
      assert.are.equal(
        "128.00",
        values[mem_section .. "::" .. "    " .. gettext("Free")]
      )
      assert.are.equal(
        "256.00",
        values[mem_section .. "::" .. "    " .. gettext("Available")]
      )
      assert.are.equal(
        350,
        values[gettext("Process") .. "::" .. "  " .. gettext("Total ticks")]
      )
      assert.are.equal(
        "8.00",
        values[gettext("Process") .. "::" .. gettext("  Processor usage %")]
      )
    end
  )

  it(
    "keeps koreader_awake positive across realtime jumps during suspend",
    function()
      local Device = require("device")
      local gettext = require("gettext")
      local lfs = require("libs/libkoreader-lfs")
      local time = require("ui/time")
      local UIManager = require("ui/uimanager")
      local BasePowerD = require("device/generic/powerd")

      local orig_io_open = io.open
      local orig_io_popen = io.popen
      local orig_lfs_dir = lfs.dir
      local orig_realtime = time.realtime
      local orig_boottime = time.boottime_or_realtime
      local orig_boottime_coarse = time.boottime_or_realtime_coarse
      local orig_monotonic = time.monotonic
      local orig_can_suspend = Device.canSuspend
      local orig_total_suspend = Device.total_suspend_time
      local orig_last_suspend = Device.last_suspend_at
      local orig_last_resume = Device.last_resume_at
      local orig_disable_kr = Device.disableKeyRepeat
      local orig_restore_kr = Device.restoreKeyRepeat
      finally(function()
        io.open = orig_io_open
        io.popen = orig_io_popen
        lfs.dir = orig_lfs_dir
        time.realtime = orig_realtime
        time.boottime_or_realtime = orig_boottime
        time.boottime_or_realtime_coarse = orig_boottime_coarse
        time.monotonic = orig_monotonic
        Device.canSuspend = orig_can_suspend
        Device.total_suspend_time = orig_total_suspend
        Device.last_suspend_at = orig_last_suspend
        Device.last_resume_at = orig_last_resume
        Device.disableKeyRepeat = orig_disable_kr
        Device.restoreKeyRepeat = orig_restore_kr
        package.unload("device/generic/powerd")
      end)

      local mock_files = {
        ["/proc/stat"] = table.concat({
          "cpu  1000 100 300 5000 200 50 350 0 0 0",
          "cpu0 500 50 150 2500 100 25 175 0 0 0",
          "cpu1 500 50 150 2500 100 25 175 0 0 0",
          "intr 12345",
        }, "\n"),
        ["/proc/meminfo"] = table.concat({
          "MemTotal:        524288 kB",
          "MemFree:         131072 kB",
          "MemAvailable:    262144 kB",
        }, "\n"),
        ["/proc/loadavg"] = "0.25 0.50 0.75 1/120 1234",
        ["/proc/uptime"] = "1000.00 800.00",
        ["/proc/self/stat"] = "4242 (luajit) R 1 4242 4242 0 -1 4194304 100 0 0 0 200 100 30 20 20 0 4 0 12345 10485760 2560",
      }
      local function make_mock_file(content)
        local f = io.tmpfile()
        f:write(content)
        f:seek("set")
        return f
      end
      io.open = function(path, mode)
        if mock_files[path] then
          return make_mock_file(mock_files[path])
        end
        return orig_io_open(path, mode)
      end
      io.popen = function(cmd)
        if cmd:match("^df %-h") then
          return make_mock_file("")
        end
        error("Unexpected io.popen call: " .. tostring(cmd))
      end
      lfs.dir = function(path)
        if path == "/proc" then
          local entries = { ".", "..", "self", "4242" }
          local idx = 0
          return function()
            idx = idx + 1
            return entries[idx]
          end,
            nil
        end
        return orig_lfs_dir(path)
      end

      local now_realtime = time.s(100)
      local now_boottime = time.s(1000)
      time.realtime = function()
        return now_realtime
      end
      time.boottime_or_realtime = function()
        return now_boottime
      end
      time.boottime_or_realtime_coarse = function()
        return now_boottime
      end
      time.monotonic = function()
        return time.s(350)
      end

      Device.canSuspend = function()
        return true
      end
      Device.total_suspend_time = 0
      Device.disableKeyRepeat = function() end
      Device.restoreKeyRepeat = function() end

      local fresh_widget_cls = dofile("plugins/systemstat.koplugin/main.lua")
      local powerd = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = Device,
      })
      powerd:UIManagerReady(UIManager)

      -- First suspend with huge forward NTP realtime jump (100s -> 1700000000s) over 200s suspend.
      now_boottime = time.s(1100)
      powerd:beforeSuspend()
      now_boottime = time.s(1300)
      now_realtime = time.s(1700000000)
      powerd:afterResume()

      -- Second suspend with backward realtime jump over 50s suspend.
      now_boottime = time.s(1500)
      powerd:beforeSuspend()
      now_boottime = time.s(1550)
      now_realtime = time.s(1699990000)
      powerd:afterResume()

      -- Total elapsed boottime = 1600 - 1000 = 600s, suspend = 250s, awake = 350s.
      now_boottime = time.s(1600)
      assert.are.equal(time.s(250), Device.total_suspend_time)
      assert.are.equal(time.s(1700000000), Device.last_suspend_at)
      assert.are.equal(time.s(1699990000), Device.last_resume_at)

      fresh_widget_cls
        :new({
          ui = {
            menu = {
              registerToMainMenu = spy.new(function() end),
            },
          },
        })
        :onShowSysStatistics()

      local key_value_page =
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
      local proc_usage
      for _, pair in ipairs(key_value_page.kv_pairs) do
        if pair[1] == gettext("  Processor usage %") then
          proc_usage = pair[2]
          break
        end
      end
      assert.are.equal("5.00", proc_usage)
    end
  )

  it("verifies localized system workload strings in zh_CN and zh_TW", function()
    local gettext = require("gettext")
    finally(function()
      gettext.changeLang("C")
    end)

    gettext.changeLang("zh_CN")
    assert.are.equal(
      "1分钟系统工作负载",
      gettext("1-min system workload")
    )
    assert.are.equal(
      "5分钟系统工作负载",
      gettext("5-min system workload")
    )
    assert.are.equal(
      "15分钟系统工作负载",
      gettext("15-min system workload")
    )
    assert.are.equal("  处理器使用率 %", gettext("  Processor usage %"))

    gettext.changeLang("zh_TW")
    assert.are.equal(
      "1分鐘系統工作負載",
      gettext("1-min system workload")
    )
    assert.are.equal(
      "5分鐘系統工作負載",
      gettext("5-min system workload")
    )
    assert.are.equal(
      "15分鐘系統工作負載",
      gettext("15-min system workload")
    )
    assert.are.equal(
      "  處理器用量百分比",
      gettext("  Processor usage %")
    )
  end)

  describe("network statistics", function()
    local function findKvPairsBySection(kv_pairs)
      local gettext = require("gettext")
      local net_section = "  " .. gettext("Network")
      local top_section = ""
      local section = ""
      local rows = {}
      for _, pair in ipairs(kv_pairs) do
        if pair[1] == net_section then
          rows[top_section .. "::" .. pair[1]] = pair
          section = net_section
        elseif pair[2] == "" and not pair.callback then
          if not pair[1]:match("^  ") then
            top_section = pair[1]
          end
          section = pair[1]
        elseif pair[1] then
          rows[section .. "::" .. pair[1]] = {
            pair[1],
            pair[2],
            callback = pair.callback,
          }
        end
      end
      return rows
    end

    local function installProcMocks(netdev_provider)
      local lfs = require("libs/libkoreader-lfs")
      local orig_io_open = io.open
      local orig_io_popen = io.popen
      local orig_lfs_dir = lfs.dir

      local static_files = {
        ["/proc/stat"] = table.concat({
          "cpu  1000 100 300 5000 200 50 350 0 0 0",
          "cpu0 500 50 150 2500 100 25 175 0 0 0",
          "intr 12345",
        }, "\n"),
        ["/proc/meminfo"] = table.concat({
          "MemTotal:        524288 kB",
          "MemFree:         131072 kB",
          "MemAvailable:    262144 kB",
        }, "\n"),
        ["/proc/loadavg"] = "0.25 0.50 0.75 1/120 1234",
        ["/proc/uptime"] = "1000.00 800.00",
        ["/proc/self/stat"] = "4242 (luajit) R 1 4242 4242 0 -1 4194304 100 0 0 0 200 100 30 20 20 0 4 0 12345 10485760 2560",
      }

      local counts = { opened = 0, closed = 0 }
      local function makeMockHandle(content, on_close)
        local f = io.tmpfile()
        f:write(content)
        f:seek("set")
        if not on_close then
          return f
        end
        return {
          read = function(_, fmt)
            return f:read(fmt)
          end,
          lines = function()
            return f:lines()
          end,
          close = function()
            on_close()
            return f:close()
          end,
        }
      end

      io.open = function(path, mode)
        if path == "/proc/net/dev" then
          counts.opened = counts.opened + 1
          return makeMockHandle(netdev_provider(), function()
            counts.closed = counts.closed + 1
          end)
        end
        if static_files[path] then
          return makeMockHandle(static_files[path])
        end
        return orig_io_open(path, mode)
      end

      io.popen = function(cmd)
        if cmd:match("^df %-h") then
          return makeMockHandle("")
        end
        error("Unexpected io.popen call: " .. tostring(cmd))
      end

      lfs.dir = function(path)
        if path == "/proc" then
          local entries = { ".", "..", "self", "4242" }
          local idx = 0
          return function()
            idx = idx + 1
            return entries[idx]
          end,
            nil
        end
        return orig_lfs_dir(path)
      end

      return counts,
        function()
          io.open = orig_io_open
          io.popen = orig_io_popen
          lfs.dir = orig_lfs_dir
        end
    end

    local NETDEV_HEADER = table.concat({
      "Inter-|   Receive                                                |  Transmit",
      " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed",
    }, "\n")

    it(
      "shows system network stats since boot with interface breakdown and excludes loopback",
      function()
        local ffiUtil = require("ffi/util")
        local gettext = require("gettext")
        local util = require("util")
        local T = ffiUtil.template

        local netdev_content = NETDEV_HEADER
          .. "\n"
          .. table.concat({
            "    lo: 5000000000 1000 0 0 0 0 0 0 5000000000 1000 0 0 0 0 0 0",
            "wlan0:1234567890   100 0 0 0 0 0 0 2500000   200 0 0 0 0 0 0",
            "  eth0:\t500000\t10\t0\t0\t0\t0\t0\t0\t100000\t5\t0\t0\t0\t0\t0\t0",
            "docker0: 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0",
          }, "\n")
        local counts, restore = installProcMocks(function()
          return netdev_content
        end)
        finally(restore)

        local fresh_widget_cls = dofile("plugins/systemstat.koplugin/main.lua")
        assert.are.equal(1, counts.opened)
        assert.are.equal(1, counts.closed)

        local widget = fresh_widget_cls:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        widget:onShowSysStatistics()
        assert.are.equal(2, counts.opened)
        assert.are.equal(2, counts.closed)

        local kv_pairs =
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
        local rows = findKvPairsBySection(kv_pairs)
        local sys_info = gettext("System information")
        local net_section = "  " .. gettext("Network")
        local in_sys_info = false
        local net_header_idx
        for idx, pair in ipairs(kv_pairs) do
          if pair[2] == "" and not pair[1]:match("^  ") then
            in_sys_info = pair[1] == sys_info
          elseif in_sys_info and pair[1] == net_section then
            net_header_idx = idx
            break
          end
        end
        assert.is_not_nil(net_header_idx)
        assert.are.equal(
          "    " .. gettext("Rx since boot"),
          kv_pairs[net_header_idx + 1][1]
        )

        local net_row = rows[sys_info .. "::" .. net_section]
        assert.is_not_nil(net_row)
        assert.are.equal(T(gettext("%1 (tap to view)"), 2), net_row[2])
        assert.is_function(net_row.callback)

        assert.are.same({
          "    " .. gettext("Rx since boot"),
          util.getFriendlySize(1234567890 + 500000),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Rx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Tx since boot"),
          util.getFriendlySize(2500000 + 100000),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Tx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Rx since start"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Rx since start"
        )])
        assert.are.same({
          "    " .. gettext("Tx since start"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Tx since start"
        )])

        local expected_ifaces = {
          { T(gettext("%1 Rx"), "eth0"), util.getFriendlySize(500000) },
          { T(gettext("%1 Tx"), "eth0"), util.getFriendlySize(100000) },
          { T(gettext("%1 Rx"), "wlan0"), util.getFriendlySize(1234567890) },
          { T(gettext("%1 Tx"), "wlan0"), util.getFriendlySize(2500000) },
        }
        local call_count = #spy_uimanager_show.calls
        net_row.callback()
        assert.are.equal(call_count + 1, #spy_uimanager_show.calls)
        local iface_page =
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
        assert.are.equal(gettext("Network interfaces"), iface_page.title)
        assert.are.same(expected_ifaces, iface_page.kv_pairs)
      end
    )

    it(
      "omits tap-to-view breakdown when all non-loopback interfaces have zero traffic",
      function()
        local gettext = require("gettext")
        local util = require("util")

        local netdev_content = NETDEV_HEADER
          .. "\n"
          .. table.concat({
            "    lo: 9999999 50 0 0 0 0 0 0 9999999 50 0 0 0 0 0 0",
            " wlan0: 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0",
          }, "\n")
        local _, restore = installProcMocks(function()
          return netdev_content
        end)
        finally(restore)

        local fresh_widget_cls = dofile("plugins/systemstat.koplugin/main.lua")
        fresh_widget_cls
          :new({
            ui = { menu = { registerToMainMenu = function() end } },
          })
          :onShowSysStatistics()

        local rows = findKvPairsBySection(
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
        )
        local net_section = "  " .. gettext("Network")
        assert.are.same({
          net_section,
          "",
        }, rows[gettext("System information") .. "::" .. net_section])
        assert.are.same({
          "    " .. gettext("Rx since boot"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Rx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Tx since boot"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Tx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Rx since start"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Rx since start"
        )])
        assert.are.same({
          "    " .. gettext("Tx since start"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Tx since start"
        )])
      end
    )

    it(
      "shows single active interface name on Network row without tap-to-view breakdown",
      function()
        local gettext = require("gettext")
        local util = require("util")

        local netdev_content = NETDEV_HEADER
          .. "\n"
          .. table.concat({
            "    lo: 9999999 50 0 0 0 0 0 0 9999999 50 0 0 0 0 0 0",
            " wlan0: 500000 10 0 0 0 0 0 0 100000 5 0 0 0 0 0 0",
            "docker0: 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0",
          }, "\n")
        local _, restore = installProcMocks(function()
          return netdev_content
        end)
        finally(restore)

        local fresh_widget_cls = dofile("plugins/systemstat.koplugin/main.lua")
        fresh_widget_cls
          :new({
            ui = { menu = { registerToMainMenu = function() end } },
          })
          :onShowSysStatistics()

        local rows = findKvPairsBySection(
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
        )
        local net_section = "  " .. gettext("Network")
        assert.are.same({
          net_section,
          "wlan0",
        }, rows[gettext("System information") .. "::" .. net_section])
        assert.are.same({
          "    " .. gettext("Rx since boot"),
          util.getFriendlySize(500000),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Rx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Tx since boot"),
          util.getFriendlySize(100000),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Tx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Rx since start"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Rx since start"
        )])
        assert.are.same({
          "    " .. gettext("Tx since start"),
          util.getFriendlySize(0),
        }, rows[net_section .. "::" .. "    " .. gettext(
          "Tx since start"
        )])
      end
    )

    it(
      "accumulates session network delta across Kobo rmmod/insmod, suspend/resume, and wraps",
      function()
        local Event = require("ui/event")
        local ffiUtil = require("ffi/util")
        local gettext = require("gettext")
        local util = require("util")
        local T = ffiUtil.template

        local netdev_content = NETDEV_HEADER
          .. "\n"
          .. table.concat({
            "    lo: 1000 10 0 0 0 0 0 0 1000 10 0 0 0 0 0 0",
            " wlan0: 1000 10 0 0 0 0 0 0 200 5 0 0 0 0 0 0",
          }, "\n")
        local _, restore = installProcMocks(function()
          return netdev_content
        end)
        finally(restore)

        local fresh_widget_cls = dofile("plugins/systemstat.koplugin/main.lua")
        local widget = fresh_widget_cls:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })

        -- Pre-rmmod traffic captured on NetworkDisconnecting (+3000 RX / +500 TX).
        netdev_content = NETDEV_HEADER
          .. "\n"
          .. table.concat({
            "    lo: 50000 20 0 0 0 0 0 0 50000 20 0 0 0 0 0 0",
            " wlan0: 4000 30 0 0 0 0 0 0 700 15 0 0 0 0 0 0",
          }, "\n")
        assert.is_true(widget:handleEvent(Event:new("NetworkDisconnecting")))

        -- Kobo rmmod removes wlan0; NetworkDisconnected clears its stale baseline.
        netdev_content = NETDEV_HEADER
          .. "\n"
          .. "    lo: 60000 25 0 0 0 0 0 0 60000 25 0 0 0 0 0 0"
        assert.is_true(widget:handleEvent(Event:new("NetworkDisconnected")))

        -- insmod reloads wlan0 at 0 and transfers 6000 / 900 (exceeding old baseline 4000).
        netdev_content = NETDEV_HEADER
          .. "\n"
          .. " wlan0: 6000 40 0 0 0 0 0 0 900 20 0 0 0 0 0 0"
        widget:onShowSysStatistics()

        local net_section = "  " .. gettext("Network")
        local rows1 = findKvPairsBySection(
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
        )
        assert.are.same({
          net_section,
          "wlan0",
        }, rows1[gettext("System information") .. "::" .. net_section])
        assert.are.same({
          "    " .. gettext("Rx since boot"),
          util.getFriendlySize(6000),
        }, rows1[net_section .. "::" .. "    " .. gettext(
          "Rx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Tx since boot"),
          util.getFriendlySize(900),
        }, rows1[net_section .. "::" .. "    " .. gettext(
          "Tx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Rx since start"),
          util.getFriendlySize(9000),
        }, rows1[net_section .. "::" .. "    " .. gettext(
          "Rx since start"
        )])
        assert.are.same({
          "    " .. gettext("Tx since start"),
          util.getFriendlySize(1400),
        }, rows1[net_section .. "::" .. "    " .. gettext(
          "Tx since start"
        )])

        -- Pre-suspend traffic (+2000 / +600 -> 11000 / 2000), then RX resets/wraps to 500 while TX climbs to 1700.
        netdev_content = NETDEV_HEADER
          .. "\n"
          .. " wlan0: 8000 50 0 0 0 0 0 0 1500 30 0 0 0 0 0 0"
        assert.is_true(widget:handleEvent(Event:new("Suspend")))

        netdev_content = NETDEV_HEADER
          .. "\n"
          .. " wlan0: 500 5 0 0 0 0 0 0 1700 35 0 0 0 0 0 0"
        assert.is_true(widget:handleEvent(Event:new("Resume")))

        -- RX climbs past pre-suspend 8000 (proves onResume sampled at 500), while TX wraps below 1700.
        netdev_content = NETDEV_HEADER
          .. "\n"
          .. " wlan0: 9500 12 0 0 0 0 0 0 400 40 0 0 0 0 0 0"
        widget:onShowSysStatistics()

        local rows2 = findKvPairsBySection(
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
        )
        assert.are.same({
          net_section,
          "wlan0",
        }, rows2[gettext("System information") .. "::" .. net_section])
        assert.are.same({
          "    " .. gettext("Rx since boot"),
          util.getFriendlySize(9500),
        }, rows2[net_section .. "::" .. "    " .. gettext(
          "Rx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Tx since boot"),
          util.getFriendlySize(400),
        }, rows2[net_section .. "::" .. "    " .. gettext(
          "Tx since boot"
        )])
        assert.are.same({
          "    " .. gettext("Rx since start"),
          util.getFriendlySize(20500),
        }, rows2[net_section .. "::" .. "    " .. gettext(
          "Rx since start"
        )])
        assert.are.same({
          "    " .. gettext("Tx since start"),
          util.getFriendlySize(2600),
        }, rows2[net_section .. "::" .. "    " .. gettext(
          "Tx since start"
        )])
        assert.is_nil(widget:onNetworkDisconnecting())
        assert.is_nil(widget:onNetworkDisconnected())
        assert.is_nil(widget:onSuspend())
        assert.is_nil(widget:onResume())
      end
    )
  end)

  it("ignores legacy short bookinfomanager package key", function()
    local orig_full =
      package.loaded["plugins/coverbrowser.koplugin/bookinfomanager"]
    local orig_short = package.loaded["bookinfomanager"]
    finally(function()
      package.loaded["plugins/coverbrowser.koplugin/bookinfomanager"] =
        orig_full
      package.loaded["bookinfomanager"] = orig_short
    end)

    package.loaded["plugins/coverbrowser.koplugin/bookinfomanager"] = nil
    package.loaded["bookinfomanager"] = {
      getBookCount = function()
        return 999
      end,
    }
    local before_calls = #spy_uimanager_show.calls
    local widget = SystemStatWidget:new({
      ui = { menu = { registerToMainMenu = function() end } },
    })
    widget:onShowSysStatistics()
    assert.are.equal(before_calls + 1, #spy_uimanager_show.calls)
    local kvp = spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
    local gettext = require("gettext")
    local label = "  " .. gettext("Indexed files")
    for _, pair in ipairs(kvp.kv_pairs) do
      assert.are_not.equal(label, pair[1])
    end
  end)

  describe("battery statistics", function()
    local function extractBatteryRows(kv_pairs)
      local gettext = require("gettext")
      local net_label = "  " .. gettext("Network")
      local batt_label = "  " .. gettext("Battery (kernel; may differ from UI)")
      local net_idx, batt_idx
      local in_batt = false
      local rows = {}
      local row_keys = {}
      for i, pair in ipairs(kv_pairs) do
        if pair[1] == net_label then
          net_idx = i
        elseif pair[1] == batt_label then
          batt_idx = i
          in_batt = true
        elseif in_batt then
          if pair[1] and pair[1]:match("^    ") then
            rows[pair[1]] = pair[2]
            table.insert(row_keys, pair[1])
          else
            in_batt = false
          end
        end
      end
      return net_idx, batt_idx, rows, row_keys
    end

    it("shows battery stats after Network using BasePowerD readBattery*OrNil methods", function()
      local BasePowerD = require("device/generic/powerd")
      local Device = require("device")
      local gettext = require("gettext")
      local saved_get_pd = Device.getPowerDevice
      local saved_has_batt = Device.hasBattery
      finally(function()
        Device.getPowerDevice = saved_get_pd
        Device.hasBattery = saved_has_batt
      end)

      Device.hasBattery = function()
        return true
      end
      Device.getPowerDevice = function()
        return BasePowerD:new({
          readBatteryStatusOrNil = function()
            return "Discharging"
          end,
          readBatteryChargeTypeOrNil = function()
            return "Fast"
          end,
          readBatteryCapacityOrNil = function()
            return 82
          end,
          readBatteryChargeFullDesignMahOrNil = function()
            return 1500
          end,
          readBatteryChargeFullMahOrNil = function()
            return 1350
          end,
          readBatteryChargeNowMahOrNil = function()
            return 1107
          end,
          readBatteryCurrentMaOrNil = function()
            return -125
          end,
          readBatteryCurrentAvgMaOrNil = function()
            return -118.4
          end,
          readBatteryCurrentMaxMaOrNil = function()
            return 500
          end,
          readBatteryVoltageVOrNil = function()
            return 3.95
          end,
          readBatteryVoltageAvgVOrNil = function()
            return 3.924
          end,
          readBatteryVoltageMaxVOrNil = function()
            return 4.35
          end,
          readBatteryVoltageMinVOrNil = function()
            return 3.2
          end,
          readBatteryTempCOrNil = function()
            return 28.5
          end,
          readBatteryTimeToEmptySecOrNil = function()
            return 3661
          end,
          readBatteryTimeToFullSecOrNil = function()
            return 90061
          end,
          readBatteryHealthOrNil = function()
            return "Good"
          end,
          readBatteryCycleCountOrNil = function()
            return 19
          end,
          readBatteryTechnologyOrNil = function()
            return "Li-poly"
          end,
        })
      end

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()
      local kvp = spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
      local net_idx, batt_idx, rows, row_keys = extractBatteryRows(kvp.kv_pairs)

      assert.is_number(net_idx)
      assert.is_number(batt_idx)
      assert.is_true(batt_idx > net_idx)
      assert.are.same({
        "    " .. gettext("Status"),
        "    " .. gettext("Charge type"),
        "    " .. gettext("Level"),
        "    " .. gettext("Designed full capacity"),
        "    " .. gettext("Current full capacity"),
        "    " .. gettext("Current capacity"),
        "    " .. gettext("Current"),
        "    " .. gettext("Average current"),
        "    " .. gettext("Max current"),
        "    " .. gettext("Voltage"),
        "    " .. gettext("Average voltage"),
        "    " .. gettext("Max voltage"),
        "    " .. gettext("Min voltage"),
        "    " .. gettext("Temperature"),
        "    " .. gettext("Time to empty"),
        "    " .. gettext("Time to full"),
        "    " .. gettext("Health"),
        "    " .. gettext("Cycle count"),
        "    " .. gettext("Technology"),
      }, row_keys)
      assert.are.equal("Discharging", rows["    " .. gettext("Status")])
      assert.are.equal("Fast", rows["    " .. gettext("Charge type")])
      assert.are.equal("82%", rows["    " .. gettext("Level")])
      assert.are.equal("1500 mAh", rows["    " .. gettext("Designed full capacity")])
      assert.are.equal("1350 mAh (90%)", rows["    " .. gettext("Current full capacity")])
      assert.are.equal("1107 mAh", rows["    " .. gettext("Current capacity")])
      assert.are.equal("-125.0 mA", rows["    " .. gettext("Current")])
      assert.are.equal("-118.4 mA", rows["    " .. gettext("Average current")])
      assert.are.equal("500.0 mA", rows["    " .. gettext("Max current")])
      assert.are.equal("3.95 V", rows["    " .. gettext("Voltage")])
      assert.are.equal("3.92 V", rows["    " .. gettext("Average voltage")])
      assert.are.equal("4.35 V", rows["    " .. gettext("Max voltage")])
      assert.are.equal("3.20 V", rows["    " .. gettext("Min voltage")])
      assert.are.equal("28.5 °C", rows["    " .. gettext("Temperature")])
      assert.are.equal("01:01:01", rows["    " .. gettext("Time to empty")])
      assert.are.equal("1d01:01:01", rows["    " .. gettext("Time to full")])
      assert.are.equal("Good", rows["    " .. gettext("Health")])
      assert.are.equal("19", rows["    " .. gettext("Cycle count")])
      assert.are.equal("Li-poly", rows["    " .. gettext("Technology")])
    end)

    it("guards -0.0 mA and formats fractional mAh and health percentages", function()
      local BasePowerD = require("device/generic/powerd")
      local Device = require("device")
      local gettext = require("gettext")
      local saved_get_pd = Device.getPowerDevice
      local saved_has_batt = Device.hasBattery
      finally(function()
        Device.getPowerDevice = saved_get_pd
        Device.hasBattery = saved_has_batt
      end)

      Device.hasBattery = function()
        return true
      end
      local design_mah = 1500
      local cur_ma = -0.049
      Device.getPowerDevice = function()
        return BasePowerD:new({
          readBatteryChargeFullDesignMahOrNil = function()
            return design_mah
          end,
          readBatteryChargeFullMahOrNil = function()
            return 1344.6
          end,
          readBatteryCurrentMaOrNil = function()
            return cur_ma
          end,
        })
      end

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()
      local _, batt_idx, rows = extractBatteryRows(
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
      )
      assert.is_number(batt_idx)
      assert.are.equal("0.0 mA", rows["    " .. gettext("Current")])
      assert.are.equal("1345 mAh (90%)", rows["    " .. gettext("Current full capacity")])

      design_mah = 0
      cur_ma = -0.1
      widget:onShowSysStatistics()
      _, batt_idx, rows = extractBatteryRows(
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
      )
      assert.is_number(batt_idx)
      assert.are.equal("-0.1 mA", rows["    " .. gettext("Current")])
      assert.are.equal("1345 mAh", rows["    " .. gettext("Current full capacity")])
    end)

    it("omits nil battery metrics while rendering present fields from BasePowerD mock", function()
      local BasePowerD = require("device/generic/powerd")
      local Device = require("device")
      local gettext = require("gettext")
      local saved_get_pd = Device.getPowerDevice
      local saved_has_batt = Device.hasBattery
      finally(function()
        Device.getPowerDevice = saved_get_pd
        Device.hasBattery = saved_has_batt
      end)

      Device.hasBattery = function()
        return true
      end
      Device.getPowerDevice = function()
        return BasePowerD:new({
          readBatteryStatusOrNil = function()
            return "Charging"
          end,
          readBatteryCurrentMaOrNil = function()
            return 0
          end,
          readBatteryVoltageMaxVOrNil = function()
            return 4.35
          end,
          readBatteryTechnologyOrNil = function()
            return "Li-ion"
          end,
        })
      end

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()
      local kvp = spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
      local _, batt_idx, rows, keys = extractBatteryRows(kvp.kv_pairs)
      assert.is_number(batt_idx)
      assert.are.same({
        "    " .. gettext("Status"),
        "    " .. gettext("Current"),
        "    " .. gettext("Max voltage"),
        "    " .. gettext("Technology"),
      }, keys)
      assert.are.equal("Charging", rows["    " .. gettext("Status")])
      assert.are.equal("0.0 mA", rows["    " .. gettext("Current")])
      assert.are.equal("4.35 V", rows["    " .. gettext("Max voltage")])
      assert.are.equal("Li-ion", rows["    " .. gettext("Technology")])
    end)

    it("omits Battery section when hasBattery is false or all battery methods return nil", function()
      local BasePowerD = require("device/generic/powerd")
      local Device = require("device")
      local saved_get_pd = Device.getPowerDevice
      local saved_has_batt = Device.hasBattery
      finally(function()
        Device.getPowerDevice = saved_get_pd
        Device.hasBattery = saved_has_batt
      end)

      local has_batt = false
      local mock_pd = BasePowerD:new({
        readBatteryStatusOrNil = function()
          return "Charging"
        end,
      })
      Device.hasBattery = function()
        return has_batt
      end
      Device.getPowerDevice = function()
        return mock_pd
      end

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })

      widget:onShowSysStatistics()
      local _, batt_idx1 = extractBatteryRows(
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
      )
      assert.is_nil(batt_idx1)

      has_batt = true
      mock_pd = BasePowerD:new({})
      widget:onShowSysStatistics()
      local _, batt_idx2 = extractBatteryRows(
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
      )
      assert.is_nil(batt_idx2)
    end)

    it("reads battery sysfs end-to-end through real BasePowerD", function()
      local BasePowerD = require("device/generic/powerd")
      local Device = require("device")
      local ffiUtil = require("ffi/util")
      local lfs = require("libs/libkoreader-lfs")
      local gettext = require("gettext")

      local tmp_dir = "/tmp/test_sysstat_batt_" .. ffiUtil.getpid() .. "_" .. os.time()
      assert(lfs.mkdir(tmp_dir))
      local files = {}
      local function writeAttr(name, val)
        local path = tmp_dir .. "/" .. name
        local f = assert(io.open(path, "wb"))
        f:write(val)
        f:close()
        table.insert(files, path)
      end

      local saved_get_pd = Device.getPowerDevice
      local saved_has_batt = Device.hasBattery
      finally(function()
        Device.getPowerDevice = saved_get_pd
        Device.hasBattery = saved_has_batt
        for _, path in ipairs(files) do
          os.remove(path)
        end
        lfs.rmdir(tmp_dir)
      end)

      writeAttr("status", "Charging\n")
      writeAttr("charge_type", "Fast\n")
      writeAttr("capacity", "100\n")
      writeAttr("charge_full_design", "2000000\n")
      writeAttr("charge_full", "1900000\n")
      writeAttr("charge_now", "1900000\n")
      writeAttr("current_now", "250000\n")
      writeAttr("current_avg", "240000\n")
      writeAttr("current_max", "500000\n")
      writeAttr("voltage_now", "4200000\n")
      writeAttr("voltage_avg", "4180000\n")
      writeAttr("voltage_max", "4350000\n")
      writeAttr("voltage_min", "3200000\n")
      writeAttr("temp", "285\n")
      writeAttr("time_to_empty_now", "3600\n")
      writeAttr("time_to_full_now", "1800\n")
      writeAttr("health", "Good\n")
      writeAttr("cycle_count", "19\n")
      writeAttr("technology", "Li-ion\n")

      local real_powerd = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = Device,
        battery_sysfs = tmp_dir,
      })
      Device.hasBattery = function()
        return true
      end
      Device.getPowerDevice = function()
        return real_powerd
      end

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()

      local _, batt_idx, rows = extractBatteryRows(
        spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2].kv_pairs
      )
      assert.is_number(batt_idx)
      assert.are.equal("Charging", rows["    " .. gettext("Status")])
      assert.are.equal("Fast", rows["    " .. gettext("Charge type")])
      assert.are.equal("100%", rows["    " .. gettext("Level")])
      assert.are.equal("2000 mAh", rows["    " .. gettext("Designed full capacity")])
      assert.are.equal("1900 mAh (95%)", rows["    " .. gettext("Current full capacity")])
      assert.are.equal("1900 mAh", rows["    " .. gettext("Current capacity")])
      assert.are.equal("250.0 mA", rows["    " .. gettext("Current")])
      assert.are.equal("240.0 mA", rows["    " .. gettext("Average current")])
      assert.are.equal("500.0 mA", rows["    " .. gettext("Max current")])
      assert.are.equal("4.20 V", rows["    " .. gettext("Voltage")])
      assert.are.equal("4.18 V", rows["    " .. gettext("Average voltage")])
      assert.are.equal("4.35 V", rows["    " .. gettext("Max voltage")])
      assert.are.equal("3.20 V", rows["    " .. gettext("Min voltage")])
      assert.are.equal("28.5 °C", rows["    " .. gettext("Temperature")])
      assert.are.equal("01:00:00", rows["    " .. gettext("Time to empty")])
      assert.are.equal("00:30:00", rows["    " .. gettext("Time to full")])
      assert.are.equal("Good", rows["    " .. gettext("Health")])
      assert.are.equal("19", rows["    " .. gettext("Cycle count")])
      assert.are.equal("Li-ion", rows["    " .. gettext("Technology")])
    end)
  end)

  describe("refresh button", function()
    local function findRowValue(kv_pairs, key)
      for _, pair in ipairs(kv_pairs) do
        if pair[1] == key then
          return pair[2]
        end
      end
      return nil
    end

    it(
      "places Tap to refresh item after a separator at the end of kv_pairs",
      function()
        local gettext = require("gettext")
        local widget = SystemStatWidget:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        widget:onShowSysStatistics()

        local kvp =
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
        assert.is_true(#kvp.kv_pairs >= 2)
        local prev_row = kvp.kv_pairs[#kvp.kv_pairs - 1]
        local refresh_row = kvp.kv_pairs[#kvp.kv_pairs]
        assert.is_true(prev_row.separator)
        assert.are.equal(gettext("Tap to refresh."), refresh_row[1])
        assert.are.equal("", refresh_row[2])
        assert.is_function(refresh_row.callback)
        assert.has.errors(function()
          refresh_row.callback(nil)
        end)
      end
    )

    it(
      "refreshes statistics in place via KeyValueItem:onTap while preserving last page and supporting repeated taps",
      function()
        local gettext = require("gettext")
        local orig_kpp = G_reader_settings:readInt("keyvalues_per_page")
        local orig_get_book_count = mock_bookinfomanager.getBookCount
        finally(function()
          if orig_kpp ~= nil then
            G_reader_settings:save("keyvalues_per_page", orig_kpp)
          else
            G_reader_settings:delete("keyvalues_per_page")
          end
          mock_bookinfomanager.getBookCount = orig_get_book_count
        end)

        G_reader_settings:save("keyvalues_per_page", 10)
        local book_count = 123
        mock_bookinfomanager.getBookCount = function()
          return book_count
        end

        local widget = SystemStatWidget:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        local show_calls_before = #spy_uimanager_show.calls
        widget:onShowSysStatistics()
        assert.are.equal(show_calls_before + 1, #spy_uimanager_show.calls)

        local kvp =
          spy_uimanager_show.calls[#spy_uimanager_show.calls].refs[2]
        assert.is_true(kvp.pages > 1)
        kvp:goToPage(kvp.pages)
        local last_page = kvp.show_page

        local indexed_label = "  " .. gettext("Indexed files")
        local wakeup_label = gettext("  Wake-ups")
          .. " / "
          .. gettext("  sleeps"):gsub("^%s+", "")
        assert.are.equal(123, findRowValue(kvp.kv_pairs, indexed_label))
        local initial_wakeups = findRowValue(kvp.kv_pairs, wakeup_label)
        assert.is_number(initial_wakeups)

        local refresh_item = kvp.layout[#kvp.layout][1]
        assert.is_not_nil(refresh_item)
        assert.are.equal(gettext("Tap to refresh."), refresh_item.key)

        book_count = 456
        widget:onResume()
        refresh_item:onTap()

        assert.are.equal(show_calls_before + 1, #spy_uimanager_show.calls)
        assert.are.equal(last_page, kvp.show_page)
        assert.are.equal(456, findRowValue(kvp.kv_pairs, indexed_label))
        assert.are.equal(
          initial_wakeups + 1,
          findRowValue(kvp.kv_pairs, wakeup_label)
        )

        book_count = 789
        widget:onResume()
        local second_refresh_item = kvp.layout[#kvp.layout][1]
        assert.is_not_nil(second_refresh_item)
        assert.are.equal(gettext("Tap to refresh."), second_refresh_item.key)
        second_refresh_item:onTap()

        assert.are.equal(show_calls_before + 1, #spy_uimanager_show.calls)
        assert.are.equal(last_page, kvp.show_page)
        assert.are.equal(789, findRowValue(kvp.kv_pairs, indexed_label))
        assert.are.equal(
          initial_wakeups + 2,
          findRowValue(kvp.kv_pairs, wakeup_label)
        )
      end
    )
  end)
end)
