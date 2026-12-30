local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local rapidjson = require("rapidjson")

local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local data = f:read("*a")
  f:close()
  return data
end

local function writeFile(path, content)
  local f = assert(io.open(path, "wb"))
  f:write(content)
  f:close()
end

describe("battery_calibrate tool and launchers #nocov", function()
  local BatteryCalibrate
  local gettext
  local workspace_dir

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    gettext = require("gettext")
    BatteryCalibrate = require("tools/battery_calibrate")
    workspace_dir =
      assert(os.getenv("KO_WORKSPACE_DIR"), "KO_WORKSPACE_DIR must be set")
  end)

  teardown(function()
    package.unload("tools/battery_calibrate")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  describe("CLI args, CPU core counting, and status formatting", function()
    it("parses --confirmed, --help, and rejects unknown options", function()
      local opts, err = BatteryCalibrate.parseArgs({})
      assert.is_nil(err)
      assert.is_false(opts.confirmed)
      assert.is_false(opts.help)

      opts, err = BatteryCalibrate.parseArgs({ "--confirmed" })
      assert.is_nil(err)
      assert.is_true(opts.confirmed)

      opts, err = BatteryCalibrate.parseArgs({ "--help" })
      assert.is_nil(err)
      assert.is_true(opts.help)

      opts, err = BatteryCalibrate.parseArgs({ "--bad-flag" })
      assert.is_nil(opts)
      assert.truthy(err:find("unknown argument", 1, true))
    end)

    it(
      "parses cpulist strings and falls back through online, possible, cpu dirs, and 1",
      function()
        assert.are.equal(1, BatteryCalibrate.parseCpuList("0\n"))
        assert.are.equal(4, BatteryCalibrate.parseCpuList("0-3"))
        assert.are.equal(3, BatteryCalibrate.parseCpuList("0,2-3"))
        assert.is_nil(BatteryCalibrate.parseCpuList("3-1"))
        assert.is_nil(BatteryCalibrate.parseCpuList("0,3-1"))
        assert.is_nil(BatteryCalibrate.parseCpuList(""))
        assert.is_nil(BatteryCalibrate.parseCpuList("invalid"))

        assert.are.equal(
          2,
          BatteryCalibrate.countOnlineCores(function(p)
            if p == "/sys/devices/system/cpu/online" then
              return "0-1\n"
            end
          end)
        )

        assert.are.equal(
          4,
          BatteryCalibrate.countOnlineCores(function(p)
            if p == "/sys/devices/system/cpu/possible" then
              return "0-3\n"
            end
          end)
        )

        assert.are.equal(
          3,
          BatteryCalibrate.countOnlineCores(function()
            return nil
          end, function(dir)
            if dir == "/sys/devices/system/cpu" then
              return { ".", "..", "cpu0", "cpu1", "cpu2", "cpufreq", "online" }
            end
          end)
        )

        assert.are.equal(
          1,
          BatteryCalibrate.countOnlineCores(function()
            return nil
          end, function()
            return nil
          end)
        )
      end
    )

    it("formats elapsed time and localized status text cleanly", function()
      assert.are.equal("00:00", BatteryCalibrate.formatElapsed(-10))
      assert.are.equal("00:02", BatteryCalibrate.formatElapsed(125))
      assert.are.equal("01:05", BatteryCalibrate.formatElapsed(3905))

      local T = ffiUtil.template
      local draining_txt = BatteryCalibrate.formatStatusText({
        charging = false,
        capacity = 74.8,
        elapsed_s = 3665,
      }, gettext, T)
      assert.are.equal(
        table.concat({
          gettext("Draining battery..."),
          "",
          T(gettext("Battery: %1%"), "74"),
          T(gettext("Elapsed time: %1"), "01:01"),
        }, "\n"),
        draining_txt
      )

      local charging_txt = BatteryCalibrate.formatStatusText({
        charging = true,
        capacity = nil,
        elapsed_s = 120,
      }, gettext, T)
      assert.are.equal(
        table.concat({
          gettext("Paused during charging - unplug to continue"),
          "",
          T(gettext("Battery: %1%"), "?"),
          T(gettext("Elapsed time: %1"), "00:02"),
        }, "\n"),
        charging_txt
      )

      local full_txt = BatteryCalibrate.formatStatusText({
        charging = false,
        capacity = 74,
        voltage_v = 3.854,
        current_ma = 142.34,
        has_current = true,
        has_voltage = true,
        drained_mah = 123.6,
        est_capacity_pct_mah = 1450.2,
        est_capacity_voltage_mah = 1410.7,
        hw_full_mah = 1480.4,
        elapsed_s = 1800,
      }, gettext, T)
      assert.are.equal(
        table.concat({
          gettext("Draining battery..."),
          "",
          T(gettext("Battery: %1%"), "74"),
          T(gettext("Voltage: %1 V  Current: %2 mA"), "3.85", "142.3"),
          T(gettext("Drained: %1 mAh"), "124"),
          T(gettext("Est. capacity (percentage): %1 mAh"), "1450"),
          T(gettext("Est. capacity (voltage): %1 mAh"), "1411"),
          T(gettext("Hardware gauge full capacity: %1 mAh"), "1480"),
          T(gettext("Elapsed time: %1"), "00:30"),
        }, "\n"),
        full_txt
      )

      local calc_txt = BatteryCalibrate.formatStatusText({
        charging = false,
        capacity = 99,
        voltage_v = 4.12,
        current_ma = 100.0,
        has_current = true,
        has_voltage = true,
        drained_mah = 15,
        elapsed_s = 600,
      }, gettext, T)
      assert.are.equal(
        table.concat({
          gettext("Draining battery..."),
          "",
          T(gettext("Battery: %1%"), "99"),
          T(gettext("Voltage: %1 V  Current: %2 mA"), "4.12", "100.0"),
          T(gettext("Drained: %1 mAh"), "15"),
          gettext("Est. capacity (percentage): waiting for 5% drop..."),
          gettext("Est. capacity (voltage): waiting for 5% drop..."),
          T(gettext("Elapsed time: %1"), "00:10"),
        }, "\n"),
        calc_txt
      )

      local cur_only_txt = BatteryCalibrate.formatStatusText({
        charging = false,
        capacity = 90,
        current_ma = 120.0,
        has_current = true,
        has_voltage = false,
        drained_mah = 50,
        elapsed_s = 1500,
      }, gettext, T)
      assert.are.equal(
        table.concat({
          gettext("Draining battery..."),
          "",
          T(gettext("Battery: %1%"), "90"),
          T(gettext("Current: %1 mA"), "120.0"),
          T(gettext("Drained: %1 mAh"), "50"),
          gettext("Est. capacity (percentage): waiting for 5% drop..."),
          T(gettext("Elapsed time: %1"), "00:25"),
        }, "\n"),
        cur_only_txt
      )
    end)

    it(
      "builds BusyBox-safe worker and ping commands and kills only valid worker PIDs",
      function()
        local cmd = BatteryCalibrate.buildWorkerCommand(
          "./lua",
          2,
          "/tmp/cal dir/worker.pids"
        )
        assert.is_nil(cmd:find("printf", 1, true))
        local _, nice_count = cmd:gsub("nice %-n 10", "")
        assert.are.equal(2, nice_count)
        assert.truthy(cmd:find("echo \"$!\" >> '/tmp/cal dir/worker.pids'", 1, true))

        assert.are.equal(
          "ping -c 1 -w 1 '192.168.1.1' </dev/null >/dev/null 2>&1 & echo \"$!\"",
          BatteryCalibrate.buildPingCommand("192.168.1.1")
        )
        assert.are.equal(
          "ping -c 1 '192.168.1.1' </dev/null >/dev/null 2>&1 & echo \"$!\"",
          BatteryCalibrate.buildPingCommand("192.168.1.1", true)
        )
        assert.is_nil(BatteryCalibrate.buildPingCommand("192.168.1.1; rm -rf /"))

        local pid_path = "/tmp/test_batt_cal_pids_" .. ffiUtil.getpid()
        local worker_pid_path = "/tmp/test_batt_cal_w_pids_" .. ffiUtil.getpid()
        local stub_vm = "/tmp/test_batt_cal_vm_" .. ffiUtil.getpid() .. ".sh"
        local real_pid
        local worker_pids = {}
        finally(function()
          for _, pid in ipairs(worker_pids) do
            os.execute(string.format("kill -9 %d >/dev/null 2>&1", pid))
          end
          for _, pid in ipairs(BatteryCalibrate.readPidFile(worker_pid_path)) do
            os.execute(string.format("kill -9 %d >/dev/null 2>&1", pid))
          end
          if real_pid then
            os.execute(string.format("kill -9 %d >/dev/null 2>&1", real_pid))
          end
          os.remove(pid_path)
          os.remove(worker_pid_path)
          os.remove(stub_vm)
        end)
        writeFile(pid_path, "0\n1\n12345\nbad\n23456\n")
        assert.are.same({ 12345, 23456 }, BatteryCalibrate.readPidFile(pid_path))

        local sent = {}
        local alive_map = { [12345] = true, [23456] = true }
        BatteryCalibrate.terminatePids(
          { 1, 12345, 23456 },
          function(pid, sig)
            table.insert(sent, { pid = pid, sig = sig })
            if sig == 15 and pid == 12345 then
              alive_map[pid] = false
            end
            return true
          end,
          function(pid)
            return alive_map[pid] == true
          end,
          function() end
        )
        assert.are.same({
          { pid = 12345, sig = 15 },
          { pid = 23456, sig = 15 },
          { pid = 23456, sig = 9 },
        }, sent)

        assert.is_false(BatteryCalibrate.defaultPidAlive(0))
        assert.is_false(BatteryCalibrate.defaultPidAlive(-1))
        assert.is_false(BatteryCalibrate.defaultPidAlive(1))
        local sp_pipe = assert(
          io.popen('sleep 30 </dev/null >/dev/null 2>&1 & echo "$!"', "r")
        )
        real_pid = tonumber((sp_pipe:read("*a") or ""):match("(%d+)"))
        sp_pipe:close()
        assert.is_number(real_pid)
        assert.is_true(BatteryCalibrate.defaultPidAlive(real_pid))
        BatteryCalibrate.terminatePids({ real_pid })
        assert.is_false(BatteryCalibrate.defaultPidAlive(real_pid))
        real_pid = nil

        writeFile(stub_vm, "#!/bin/sh\nexec sleep 30\n")
        assert.are.same(0, os.execute(string.format("chmod +x %q", stub_vm)))
        local worker_cmd = BatteryCalibrate.buildWorkerCommand(
          stub_vm,
          2,
          worker_pid_path
        )
        assert.are.same(
          0,
          os.execute(
            "timeout 10 sh -c " .. require("util").shell_escape({ worker_cmd })
          )
        )
        worker_pids = BatteryCalibrate.readPidFile(worker_pid_path)
        assert.are.equal(2, #worker_pids)
        assert.is_not.equal(worker_pids[1], worker_pids[2])
        assert.is_true(BatteryCalibrate.defaultPidAlive(worker_pids[1]))
        assert.is_true(BatteryCalibrate.defaultPidAlive(worker_pids[2]))
        BatteryCalibrate.terminatePids(worker_pids)
        assert.is_false(BatteryCalibrate.defaultPidAlive(worker_pids[1]))
        assert.is_false(BatteryCalibrate.defaultPidAlive(worker_pids[2]))
        worker_pids = {}
      end
    )
  end)

  describe("Calibration session state machine", function()
    it(
      "manages frontlight, keepAlive, CPU workers, forked Wi-Fi scans, single gateway ping, charger pause/resume, and Close cleanup",
      function()
        local LibLipcs = require("liblipcs")
        local orig_reset_lipcs = LibLipcs.resetLipcs
        local now_s = 1000
        local mock_time = {
          monotonic = function()
            return now_s * 1000000
          end,
          to_s = function(t)
            return t / 1000000
          end,
        }

        local is_charging = false
        local capacity = 80
        local fl_was_on = true
        local fl_intensity = 42
        local fl_off_calls = 0
        local fl_set_calls = {}
        local is_kindle = false
        local has_dpad = false
        local keep_alive_calls = {}
        local reset_lipcs_calls = 0
        local get_network_mgr_calls = 0
        local get_network_mgr_at_fork = 0
        local get_network_list_calls = 0
        local scan_seq = 8100
        local scan_done_map = {}
        local ops_log = {}
        local wifi_on = false
        local async_wifi_bringup = false
        local wifi_connected = false
        local restore_calls = 0
        local stop_restore_calls = 0
        local toggle_off_calls = 0
        local exec_cmds = {}
        local ping_cmds = {}
        local killed = {}
        local removed_files = {}
        local ping_alive = false
        local pid_file_contents = {}
        local scheduled = {}
        local statuses = {}
        local worker_seq = 5000

        finally(function()
          LibLipcs.resetLipcs = orig_reset_lipcs
        end)

        LibLipcs.resetLipcs = function()
          reset_lipcs_calls = reset_lipcs_calls + 1
          table.insert(ops_log, "reset_lipcs")
        end

        local mock_device = {
          hasFrontlight = function()
            return true
          end,
          hasNetwork = function()
            return true
          end,
          isKindle = function()
            return is_kindle
          end,
          hasDPad = function()
            return has_dpad
          end,
          toggleKeepAlive = function(_, toggle)
            table.insert(keep_alive_calls, toggle)
          end,
          getDefaultRoute = function(_, iface)
            assert.are.equal("wlan0", iface)
            return "10.0.0.1"
          end,
        }

        local BasePowerD = require("device/generic/powerd")
        local mock_powerd = setmetatable({
          isFrontlightOnHW = function()
            return fl_was_on
          end,
          frontlightIntensity = function()
            return fl_intensity
          end,
          turnOffFrontlight = function()
            fl_off_calls = fl_off_calls + 1
          end,
          setIntensity = function(_, intensity)
            table.insert(fl_set_calls, intensity)
          end,
          isCharging = function()
            return is_charging
          end,
          getCapacityHW = function()
            return capacity
          end,
        }, { __index = BasePowerD })

        local mock_network_mgr = {
          isWifiOn = function()
            return wifi_on
          end,
          restoreWifiAsync = function()
            restore_calls = restore_calls + 1
            table.insert(ops_log, "restore_wifi")
            if not async_wifi_bringup then
              wifi_on = true
            end
          end,
          stopAsyncWifiRestore = function()
            stop_restore_calls = stop_restore_calls + 1
            table.insert(ops_log, "stop_async_restore")
          end,
          toggleWifiOff = function(_, interactive)
            assert.is_false(interactive)
            toggle_off_calls = toggle_off_calls + 1
            table.insert(ops_log, "toggle_wifi_off")
            wifi_on = false
          end,
          getNetworkList = function()
            get_network_list_calls = get_network_list_calls + 1
            table.insert(ops_log, "get_network_list")
            return {}
          end,
          isConnected = function()
            return wifi_connected
          end,
          getNetworkInterfaceName = function()
            return "wlan0"
          end,
        }

        local mock_ffi_util = {
          fsyncOpenedFile = ffiUtil.fsyncOpenedFile,
          runInSubProcess = function(fn)
            get_network_mgr_at_fork = get_network_mgr_calls
            scan_seq = scan_seq + 1
            local pid = scan_seq
            scan_done_map[pid] = false
            table.insert(ops_log, "fork:" .. pid)
            fn()
            return pid
          end,
          isSubProcessDone = function(pid, wait)
            table.insert(ops_log, "is_done:" .. pid .. ":" .. tostring(wait == true))
            if wait == true then
              scan_done_map[pid] = true
            end
            return scan_done_map[pid] == true
          end,
          terminateSubProcess = function(pid)
            table.insert(ops_log, "terminate_scan:" .. pid)
          end,
        }

        local mock_uimgr = {
          scheduleIn = function(_, delay, fn)
            table.insert(scheduled, { delay = delay, fn = fn })
          end,
          unschedule = function(_, fn)
            for i = #scheduled, 1, -1 do
              if scheduled[i].fn == fn then
                table.remove(scheduled, i)
              end
            end
          end,
        }

        local session = BatteryCalibrate.createSession({
          Device = mock_device,
          UIManager = mock_uimgr,
          powerd = mock_powerd,
          time = mock_time,
          ffiUtil = mock_ffi_util,
          defaults = {
            isTrue = function(_, key)
              return key == "BATTERY_STAT_DO_NOT_DUMP"
            end,
          },
          gettext = gettext,
          template = ffiUtil.template,
          pid_file = "/tmp/fake_cal.pids",
          vm_bin = "./luajit",
          countCoresFn = function()
            return 2
          end,
          getNetworkMgr = function()
            get_network_mgr_calls = get_network_mgr_calls + 1
            return mock_network_mgr
          end,
          execFn = function(cmd)
            table.insert(exec_cmds, cmd)
            worker_seq = worker_seq + 10
            pid_file_contents = { worker_seq, worker_seq + 1 }
            return 0
          end,
          readPidsFn = function()
            local copy = {}
            for _, p in ipairs(pid_file_contents) do
              table.insert(copy, p)
            end
            return copy
          end,
          terminatePidsFn = function(pids)
            for _, p in ipairs(pids) do
              table.insert(killed, p)
            end
            pid_file_contents = {}
          end,
          popenFn = function(cmd)
            table.insert(ping_cmds, cmd)
            ping_alive = true
            return {
              read = function()
                return "9100\n"
              end,
              close = function() end,
            }
          end,
          pidAliveFn = function(pid)
            return pid == 9100 and ping_alive
          end,
          removeFn = function(path)
            table.insert(removed_files, path)
            pid_file_contents = {}
          end,
          onStatusChange = function(txt)
            table.insert(statuses, txt)
          end,
        })

        local function popScheduled(delay)
          for i, entry in ipairs(scheduled) do
            if entry.delay == delay then
              table.remove(scheduled, i)
              return entry.fn
            end
          end
        end

        -- 1. Unplugged startup enables keep-alive, turns off frontlight, starts workers, restores Wi-Fi & forked scan
        session:start()
        assert.are.equal(1, fl_off_calls)
        assert.are.same({ true }, keep_alive_calls)
        assert.are.equal(1, #exec_cmds)
        assert.are.equal(1, restore_calls)
        assert.is_true(session.wifi_enabled_by_tool)
        assert.is_true(get_network_mgr_at_fork >= 1)
        assert.are.equal(0, reset_lipcs_calls) -- non-Kindle skips resetLipcs
        assert.are.equal(1, get_network_list_calls)
        assert.are.equal(8101, session.scan_pid)
        assert.are.equal(0, #ping_cmds)
        assert.is_true(statuses[#statuses]:find(gettext("Draining battery..."), 1, true) ~= nil)

        -- 2. Connected tick skips restoreWifiAsync() when Wi-Fi is ON and skips overlapping scan, yet still spawns single gateway ping
        now_s = now_s + 25
        wifi_connected = true
        popScheduled(25)()
        assert.are.equal(1, restore_calls)
        assert.are.equal(1, get_network_list_calls)
        assert.are.equal(8101, session.scan_pid)
        assert.are.equal(1, #ping_cmds)
        assert.are.equal(
          "ping -c 1 -w 1 '10.0.0.1' </dev/null >/dev/null 2>&1 & echo \"$!\"",
          ping_cmds[1]
        )

        -- Once scan 8101 finishes and Wi-Fi drops back to OFF, next tick restores Wi-Fi, reaps 8101, and forks 8102
        wifi_on = false
        scan_done_map[8101] = true
        now_s = now_s + 25
        popScheduled(25)()
        assert.are.equal(2, restore_calls)
        assert.is_true(wifi_on)
        assert.are.equal(2, get_network_list_calls)
        assert.are.equal(8102, session.scan_pid)
        assert.are.equal(1, #ping_cmds)

        ping_alive = false
        now_s = now_s + 10 -- total 60s draining elapsed
        popScheduled(60)()
        assert.truthy(
          statuses[#statuses]:find(ffiUtil.template(gettext("Elapsed time: %1"), "00:01"), 1, true)
        )

        -- 3. Plugging in charger stops & synchronously reaps scan_pid strictly before stopAsyncWifiRestore() and toggleWifiOff(false)
        is_charging = true
        ops_log = {}
        session:syncChargingState()
        assert.are.same({ 5010, 5011 }, killed)
        assert.is_nil(session.scan_pid)
        assert.are.same({
          "terminate_scan:8102",
          "is_done:8102:true",
          "stop_async_restore",
          "toggle_wifi_off",
        }, ops_log)
        assert.are.equal(1, stop_restore_calls)
        assert.are.equal(1, toggle_off_calls)
        assert.is_false(session.wifi_enabled_by_tool)
        assert.is_false(wifi_on)
        assert.truthy(
          statuses[#statuses]:find(
            gettext("Paused during charging - unplug to continue"),
            1,
            true
          )
        )

        -- Time passes while charging: elapsed drain time remains at 60s
        now_s = now_s + 300
        popScheduled(60)()
        assert.are.equal(60, session:getElapsedSeconds())

        -- 4. Unplugging resumes drain on Kindle: resets LIPC before getNetworkList() in scan child, uses Kindle ping
        is_charging = false
        capacity = 78
        is_kindle = true
        has_dpad = true
        async_wifi_bringup = true
        ops_log = {}
        session:syncChargingState()
        assert.are.equal(3, restore_calls)
        assert.is_true(session.wifi_enabled_by_tool)
        assert.are.equal(2, #exec_cmds)
        assert.is_false(wifi_on)
        assert.are.equal(1, reset_lipcs_calls)
        assert.are.same({
          "restore_wifi",
          "fork:8103",
          "reset_lipcs",
          "get_network_list",
        }, ops_log)
        assert.are.equal(8103, session.scan_pid)
        popScheduled(25)()
        assert.are.equal(4, restore_calls)
        assert.are.equal(2, #ping_cmds)
        assert.are.equal(
          "ping -c 1 '10.0.0.1' </dev/null >/dev/null 2>&1 & echo \"$!\"",
          ping_cmds[2]
        )

        -- Touch Kindle (is_kindle = true, has_dpad = false) still uses ping -w 1
        wifi_on = true
        has_dpad = false
        ping_alive = false
        popScheduled(25)()
        assert.are.equal(3, #ping_cmds)
        assert.are.equal(
          "ping -c 1 -w 1 '10.0.0.1' </dev/null >/dev/null 2>&1 & echo \"$!\"",
          ping_cmds[3]
        )
        now_s = now_s + 60 -- now 120s total drain time
        assert.are.equal(120, session:getElapsedSeconds())

        -- 5. Close stops & reaps active scan before stopAsyncWifiRestore/toggleWifiOff, restores keepAlive & frontlight synchronously
        ping_alive = true
        ops_log = {}
        session:close()
        session:close() -- idempotent
        assert.is_nil(session.scan_pid)
        assert.is_false(session.wifi_enabled_by_tool)
        assert.are.same({
          "terminate_scan:8103",
          "is_done:8103:true",
          "stop_async_restore",
          "toggle_wifi_off",
        }, ops_log)
        assert.are.same({ true, false }, keep_alive_calls)
        assert.are.same({ 42 }, fl_set_calls)
        assert.are.equal(2, stop_restore_calls)
        assert.are.equal(2, toggle_off_calls)
        assert.are.same({ 5010, 5011, 5020, 5021, 9100 }, killed)
        assert.are.equal(0, #scheduled)
      end
    )

    it(
      "starts paused when plugged in and preserves pre-existing Wi-Fi ON and frontlight OFF on Close",
      function()
        local is_charging = true
        local wifi_on = true
        local fl_set_calls = {}
        local restore_calls = 0
        local stop_restore_calls = 0
        local toggle_off_calls = 0
        local exec_calls = 0
        local scheduled = {}
        local mock_time = {
          monotonic = function()
            return 0
          end,
          to_s = function(t)
            return t
          end,
        }
        local session = BatteryCalibrate.createSession({
          Device = {
            hasFrontlight = function()
              return true
            end,
            hasNetwork = function()
              return true
            end,
            isKindle = function()
              return false
            end,
            hasDPad = function()
              return false
            end,
            getDefaultRoute = function()
              return nil
            end,
          },
          UIManager = {
            scheduleIn = function(_, delay, fn)
              table.insert(scheduled, { delay = delay, fn = fn })
            end,
            unschedule = function(_, fn)
              for i = #scheduled, 1, -1 do
                if scheduled[i].fn == fn then
                  table.remove(scheduled, i)
                end
              end
            end,
          },
          powerd = setmetatable({
            isFrontlightOnHW = function()
              return false
            end,
            frontlightIntensity = function()
              return 0
            end,
            turnOffFrontlight = function() end,
            setIntensity = function(_, intensity)
              table.insert(fl_set_calls, intensity)
            end,
            isCharging = function()
              return is_charging
            end,
            getCapacityHW = function()
              return 50
            end,
          }, { __index = require("device/generic/powerd") }),
          time = mock_time,
          defaults = {
            isTrue = function(_, key)
              return key == "BATTERY_STAT_DO_NOT_DUMP"
            end,
          },
          ffiUtil = {
            fsyncOpenedFile = ffiUtil.fsyncOpenedFile,
            runInSubProcess = function()
              return false
            end,
            isSubProcessDone = function()
              return true
            end,
            terminateSubProcess = function() end,
          },
          gettext = gettext,
          template = ffiUtil.template,
          countCoresFn = function()
            return 1
          end,
          getNetworkMgr = function()
            return {
              isWifiOn = function()
                return wifi_on
              end,
              restoreWifiAsync = function()
                restore_calls = restore_calls + 1
                wifi_on = true
              end,
              stopAsyncWifiRestore = function()
                stop_restore_calls = stop_restore_calls + 1
              end,
              toggleWifiOff = function()
                toggle_off_calls = toggle_off_calls + 1
              end,
              getNetworkList = function()
                return {}
              end,
              isConnected = function()
                return false
              end,
              getNetworkInterfaceName = function()
                return "wlan0"
              end,
            }
          end,
          execFn = function()
            exec_calls = exec_calls + 1
          end,
          readPidsFn = function()
            return {}
          end,
          terminatePidsFn = function() end,
          removeFn = function() end,
        })

        session:start()
        assert.is_true(session.paused_for_charger)
        assert.are.equal(0, exec_calls)

        is_charging = false
        session:syncChargingState()
        assert.is_true(session.draining)
        assert.are.equal(1, exec_calls)
        -- Pre-existing Wi-Fi ON skips restoreWifiAsync() and does not take ownership
        assert.are.equal(0, restore_calls)
        assert.is_false(session.wifi_enabled_by_tool)
        assert.is_nil(session.scan_pid)

        -- If Wi-Fi later drops to OFF, 25s tick calls restoreWifiAsync() without altering pre-existing ownership
        wifi_on = false
        for i, entry in ipairs(scheduled) do
          if entry.delay == 25 then
            table.remove(scheduled, i)
            entry.fn()
            break
          end
        end
        assert.are.equal(1, restore_calls)
        assert.is_false(session.wifi_enabled_by_tool)

        session:close()
        assert.are.equal(0, stop_restore_calls)
        assert.are.equal(0, toggle_off_calls)
        assert.are.same({}, fl_set_calls)
        assert.are.equal(0, #scheduled)
      end
    )

    it(
      "closes an unstarted session without toggling keepAlive or restoring frontlight",
      function()
        local ka_calls = {}
        local fl_set_calls = {}
        local stop_restore_calls = 0
        local toggle_off_calls = 0
        local unstarted = BatteryCalibrate.createSession({
          Device = {
            hasFrontlight = function()
              return true
            end,
            hasNetwork = function()
              return true
            end,
            toggleKeepAlive = function(_, toggle)
              table.insert(ka_calls, toggle)
            end,
          },
          UIManager = {
            scheduleIn = function() end,
            unschedule = function() end,
          },
          powerd = setmetatable({
            isFrontlightOnHW = function()
              return true
            end,
            frontlightIntensity = function()
              return 50
            end,
            setIntensity = function(_, intensity)
              table.insert(fl_set_calls, intensity)
            end,
            isCharging = function()
              return false
            end,
            getCapacityHW = function()
              return 50
            end,
          }, { __index = require("device/generic/powerd") }),
          defaults = {
            isTrue = function(_, key)
              return key == "BATTERY_STAT_DO_NOT_DUMP"
            end,
          },
          ffiUtil = {
            fsyncOpenedFile = ffiUtil.fsyncOpenedFile,
            runInSubProcess = function()
              return false
            end,
            isSubProcessDone = function()
              return true
            end,
            terminateSubProcess = function() end,
          },
          gettext = gettext,
          template = ffiUtil.template,
          countCoresFn = function()
            return 1
          end,
          getNetworkMgr = function()
            return {
              stopAsyncWifiRestore = function()
                stop_restore_calls = stop_restore_calls + 1
              end,
              toggleWifiOff = function()
                toggle_off_calls = toggle_off_calls + 1
              end,
            }
          end,
          execFn = function() end,
          readPidsFn = function()
            return {}
          end,
          terminatePidsFn = function() end,
          removeFn = function() end,
        })

        unstarted:close()
        assert.is_true(unstarted.closed)
        assert.are.same({}, ka_calls)
        assert.are.same({}, fl_set_calls)
        assert.are.equal(0, stop_restore_calls)
        assert.are.equal(0, toggle_off_calls)
      end
    )
  end)

  describe("StatusWidget, wrapper script, and launcher integration", function()
    it(
      "renders StatusWidget usable with D-pad/Dismiss keys and forwards Charging/NotCharging/ForkedProcess events",
      function()
        local Blitbuffer = require("ffi/blitbuffer")
        local Device = require("device")
        local LibLipcs = require("liblipcs")
        local Screen = Device.screen
        local UIManager = require("ui/uimanager")
        local closed = 0
        local sync_calls = 0
        local on_close_cb = 0
        local reset_calls = 0
        local is_kindle_flag = false
        local mock_session = {
          getStatusText = function()
            return gettext("Draining battery...")
          end,
          syncChargingState = function()
            sync_calls = sync_calls + 1
          end,
          close = function()
            closed = closed + 1
          end,
        }

        local saved_close = UIManager.close
        local saved_dirty = UIManager.setDirty
        local orig_is_kindle = Device.isKindle
        local orig_reset_lipcs = LibLipcs.resetLipcs
        local closed_widgets = {}
        local dirty_calls = 0
        finally(function()
          UIManager.close = saved_close
          UIManager.setDirty = saved_dirty
          Device.isKindle = orig_is_kindle
          LibLipcs.resetLipcs = orig_reset_lipcs
        end)
        Device.isKindle = function()
          return is_kindle_flag
        end
        LibLipcs.resetLipcs = function()
          reset_calls = reset_calls + 1
        end
        UIManager.close = function(_, w)
          table.insert(closed_widgets, w)
        end
        UIManager.setDirty = function(_, w)
          if w then
            dirty_calls = dirty_calls + 1
          end
        end

        local widget = BatteryCalibrate.createStatusWidget(
          mock_session,
          function()
            on_close_cb = on_close_cb + 1
          end
        )
        dirty_calls = 0

        assert.is_true(widget.covers_fullscreen)
        assert.are.equal(Blitbuffer.COLOR_WHITE, widget[1].background)
        assert.are.equal(Screen:getWidth(), widget[1].width)
        assert.are.equal(Screen:getHeight(), widget[1].height)
        assert.are.equal(0, widget[1].bordersize)
        assert.are.equal(0, widget[1].padding)

        local before_h = widget.vgroup:getSize().h
        widget:updateStatus(gettext("Draining battery..."))
        assert.are.equal(0, dirty_calls)
        assert.are.equal(before_h, widget.vgroup:getSize().h)

        widget:updateStatus("Line 1\nLine 2\nLine 3\nLine 4")
        assert.are.equal(1, dirty_calls)
        assert.is_true(widget.vgroup:getSize().h > before_h)

        -- FocusManager layout must contain Close button for D-pad Press navigation
        assert.is_table(widget.layout)
        assert.is_table(widget.layout[1])
        assert.is_table(widget.layout[1][1])
        assert.are.equal(gettext("Close"), widget.layout[1][1].text)
        assert.is_not_nil(widget.key_events.Exit)

        widget:onCharging()
        widget:onNotCharging()
        assert.are.equal(2, sync_calls)

        widget:onForkedProcess()
        assert.are.equal(0, reset_calls)
        is_kindle_flag = true
        widget:onForkedProcess()
        assert.are.equal(1, reset_calls)

        assert.is_function(widget.layout[1][1].callback)
        widget.layout[1][1].callback()
        assert.are.equal(1, closed)
        assert.are.equal(1, on_close_cb)
        assert.are.same({ widget }, closed_widgets)

        assert.is_true(widget:onExit())
        assert.are.equal(2, closed)
        assert.are.equal(2, on_close_cb)
        assert.are.same({ widget, widget }, closed_widgets)
      end
    )

    it(
      "shows ConfirmBox in main() unless --confirmed is passed and cleans up before Device:exit()",
      function()
        local ConfirmBox = require("ui/widget/confirmbox")
        local orig_bootstrap = BatteryCalibrate.bootstrapEnvironment
        local orig_create_session = BatteryCalibrate.createSession
        local orig_create_widget = BatteryCalibrate.createStatusWidget
        local orig_confirm_new = ConfirmBox.new
        finally(function()
          BatteryCalibrate.bootstrapEnvironment = orig_bootstrap
          BatteryCalibrate.createSession = orig_create_session
          BatteryCalibrate.createStatusWidget = orig_create_widget
          ConfirmBox.new = orig_confirm_new
        end)

        local shown = {}
        local events = {}
        local run_cb
        local quit_code
        local mock_uimgr = {
          show = function(_, w)
            table.insert(shown, w)
          end,
          run = function()
            if run_cb then
              run_cb()
            end
            return quit_code
          end,
          quit = function(_, code)
            quit_code = code
          end,
        }
        local mock_device = {
          exit = function()
            table.insert(events, "device_exit")
          end,
        }
        BatteryCalibrate.bootstrapEnvironment = function()
          return { Device = mock_device, UIManager = mock_uimgr }
        end
        BatteryCalibrate.createSession = function()
          return {
            start = function()
              table.insert(events, "session_start")
            end,
            close = function()
              table.insert(events, "session_close")
            end,
          }
        end
        local close_widget_cb
        BatteryCalibrate.createStatusWidget = function(_, on_close)
          close_widget_cb = on_close
          return { mock_status = true }
        end
        ConfirmBox.new = function(_, opts)
          return opts
        end

        -- 1. Cancelling ConfirmBox exits 0 without starting drain
        shown, events, quit_code = {}, {}, nil
        run_cb = function()
          shown[1].cancel_callback()
        end
        assert.are.equal(0, BatteryCalibrate.main({}))
        assert.are.equal(0, quit_code)
        assert.are.equal(
          gettext(
            "KOReader will close and run a dedicated tool to drain the battery as fast as possible (with the frontlight off) until the device powers itself off. During calibration, it will also estimate the battery capacity from the current drain, voltage, and battery percentage; this estimate may differ from the value reported by the hardware fuel gauge. Afterward, charge the device uninterrupted to 100% — it may take longer than usual, and this adds a full discharge cycle of battery wear. Continue?"
          ),
          shown[1].text
        )
        assert.are.same({ "session_close", "device_exit" }, events)

        -- 2. Confirming starts StatusWidget & session, then Close runs session:close before Device:exit
        shown, events, quit_code = {}, {}, nil
        run_cb = function()
          shown[1].ok_callback()
          close_widget_cb()
        end
        assert.are.equal(0, BatteryCalibrate.main({}))
        assert.are.equal(0, quit_code)
        assert.are.same(
          { "session_start", "session_close", "device_exit" },
          events
        )

        -- 3. --confirmed skips ConfirmBox and starts draining immediately
        shown, events, quit_code = {}, {}, nil
        run_cb = function()
          close_widget_cb()
        end
        assert.are.equal(0, BatteryCalibrate.main({ "--confirmed" }))
        assert.are.equal(0, quit_code)
        assert.is_true(shown[1].mock_status)
        assert.are.same(
          { "session_start", "session_close", "device_exit" },
          events
        )
      end
    )

    it(
      "bootstraps in a fresh VM with and without settings.reader.lua without multi-return seen crash",
      function()
        local tmp_root = "/tmp/test_batt_cal_boot_" .. ffiUtil.getpid()
        local xdg_with = tmp_root .. "/with_cfg"
        local xdg_without = tmp_root .. "/without_cfg"
        local probe_lua = tmp_root .. "/probe.lua"
        finally(function()
          os.execute(string.format("rm -rf %q", tmp_root))
        end)

        assert(lfs.mkdir(tmp_root))
        assert(lfs.mkdir(xdg_with))
        assert(lfs.mkdir(xdg_with .. "/koreader"))
        assert(lfs.mkdir(xdg_without))
        writeFile(
          xdg_with .. "/koreader/settings.reader.lua",
          "return {\n  ['test_batt_cal_key'] = 'ok',\n}\n"
        )
        writeFile(
          probe_lua,
          [[
package.path = "./?.lua;" .. package.path
local BatteryCalibrate = require("tools/battery_calibrate")
local env = BatteryCalibrate.bootstrapEnvironment()
local ConfirmBox = require("ui/widget/confirmbox")
local gettext = require("gettext")
assert(G_reader_settings:readStr("test_batt_cal_key") == arg[1])
local status_widget
local session = BatteryCalibrate.createSession({
  Device = env.Device,
  UIManager = env.UIManager,
  onStatusChange = function(text)
    if status_widget then
      status_widget:updateStatus(text)
    end
  end,
})
status_widget = BatteryCalibrate.createStatusWidget(session, function()
  env.UIManager:quit(0)
end)
assert(type(status_widget) == "table" and status_widget.covers_fullscreen == true)
local confirm_box = ConfirmBox:new({
  text = gettext("Confirm"),
  ok_text = gettext("Continue"),
  cancel_text = gettext("Cancel"),
})
assert(type(confirm_box) == "table")
env.UIManager:show(confirm_box)
env.UIManager:close(confirm_box)
env.UIManager:show(status_widget)
env.UIManager:close(status_widget)
session:close()
env.Device:exit()
]]
        )

        local arg_idx = 0
        while _G.arg and _G.arg[arg_idx - 1] do
          arg_idx = arg_idx - 1
        end
        local lua_bin = (_G.arg and _G.arg[arg_idx]) or "./luajit"

        assert.are.same(
          0,
          os.execute(
            string.format(
              "SDL_VIDEODRIVER=dummy KO_MULTIUSER=1 XDG_CONFIG_HOME=%q %q %q ok >/dev/null 2>&1",
              xdg_with,
              lua_bin,
              probe_lua
            )
          )
        )
        assert.are.same(
          0,
          os.execute(
            string.format(
              "SDL_VIDEODRIVER=dummy KO_MULTIUSER=1 XDG_CONFIG_HOME=%q %q %q >/dev/null 2>&1",
              xdg_without,
              lua_bin,
              probe_lua
            )
          )
        )

        -- Direct CLI execution exercises standalone entrypoint & exit codes
        local help_pipe = assert(
          io.popen(
            string.format(
              "timeout 20 %q tools/battery_calibrate.lua --help 2>&1; printf '\\n__RC:%%d' \"$?\"",
              lua_bin
            ),
            "r"
          )
        )
        local help_raw = help_pipe:read("*a")
        help_pipe:close()
        assert.are.equal(0, tonumber(help_raw:match("__RC:(%d+)")))
        assert.truthy(
          help_raw:find(
            "Usage: ./luajit tools/battery_calibrate.lua [--confirmed]",
            1,
            true
          )
        )

        local err_pipe = assert(
          io.popen(
            string.format(
              "timeout 20 %q tools/battery_calibrate.lua --bad-flag 2>&1; printf '\\n__RC:%%d' \"$?\"",
              lua_bin
            ),
            "r"
          )
        )
        local err_raw = err_pipe:read("*a")
        err_pipe:close()
        assert.are.equal(1, tonumber(err_raw:match("__RC:(%d+)")))
        assert.truthy(err_raw:find("Error: unknown argument: --bad-flag", 1, true))
        assert.truthy(
          err_raw:find(
            "Usage: ./luajit tools/battery_calibrate.lua [--confirmed]",
            1,
            true
          )
        )
      end
    )

    it(
      "runs run_battery_calibrate.sh in BusyBox-safe mode, kills leftover PIDs, and falls back to lua",
      function()
        local runner_src = workspace_dir
          .. "/koreader/tools/run_battery_calibrate.sh"
        assert.are.same(
          0,
          os.execute(
            string.format("sh -n %q && dash -n %q", runner_src, runner_src)
          )
        )
        assert.is_nil(readFile(runner_src):find("trap", 1, true))

        local sandbox = "/tmp/test_batt_cal_sh_" .. ffiUtil.getpid()
        local ko_dir = sandbox .. "/koreader"
        local plat_dir = sandbox .. "/-plat"
        local tmp_dir = sandbox .. "/tmp"
        local bad_bin = sandbox .. "/bad_bin"
        local calls_log = sandbox .. "/calls.log"
        local stray_pids = {}
        finally(function()
          for _, p in ipairs(stray_pids) do
            os.execute(string.format("kill -9 %d >/dev/null 2>&1", p))
          end
          os.execute(string.format("rm -rf %q", sandbox))
        end)

        for _, dir in ipairs({
          sandbox,
          ko_dir,
          ko_dir .. "/tools",
          plat_dir,
          tmp_dir,
          bad_bin,
        }) do
          assert(lfs.mkdir(dir))
        end
        writeFile(
          ko_dir .. "/tools/run_battery_calibrate.sh",
          readFile(runner_src)
        )
        assert.are.same(
          0,
          os.execute(
            string.format(
              "ln -s %q %q",
              ko_dir .. "/tools",
              plat_dir .. "/tools"
            )
          )
        )
        assert.are.same(
          0,
          os.execute(
            string.format(
              "chmod -x %q",
              ko_dir .. "/tools/run_battery_calibrate.sh"
            )
          )
        )

        local sentinel = "return {\n  ['language'] = 'zh_CN',\n}\n"
        local defaults_sentinel = "return {\n  ['FOO'] = true,\n}\n"
        writeFile(plat_dir .. "/settings.reader.lua", sentinel)
        writeFile(plat_dir .. "/defaults.custom.lua", defaults_sentinel)

        writeFile(
          bad_bin .. "/dirname",
          "#!/bin/sh\necho 'busybox: invalid option' >&2\nexit 1\n"
        )
        writeFile(
          bad_bin .. "/printf",
          "#!/bin/sh\necho 'printf: not found' >&2\nexit 1\n"
        )
        writeFile(
          bad_bin .. "/sync",
          string.format("#!/bin/sh\necho 'SYNC' >>%q\nexit 0\n", calls_log)
        )

        -- Stub VM captures env vars, spawns a lingering background sleep into KO_BATTERY_CAL_PIDFILE, and exits non-zero
        local stub_vm = string.format(
          '#!/bin/sh\nname=$(basename "$0")\n'
            .. 'seed=0; [ -f "$XDG_CONFIG_HOME/koreader/settings.reader.lua" ] && seed=1\n'
            .. 'dflt=0; [ -f "$XDG_CONFIG_HOME/koreader/defaults.custom.lua" ] && dflt=1\n'
            .. 'echo "PERSISTED" >>"$KO_BATTERY_CAL_LOG_FILE"\n'
            .. 'sleep 30 </dev/null >/dev/null 2>&1 & bg_pid="$!"\n'
            .. 'echo "$bg_pid" >"$KO_BATTERY_CAL_PIDFILE"\n'
            .. 'imm_info=""\n'
            .. 'if [ "${KO_TEST_TERM_IMMUNE:-0}" = "1" ]; then\n'
            .. '  imm_file="$KO_BATTERY_CAL_PIDFILE.imm"\n'
            .. '  sh -c \'trap "" TERM; echo "$$" >"$1.tmp" && mv "$1.tmp" "$1"; exec sleep 30\' _ "$imm_file" </dev/null >/dev/null 2>&1 &\n'
            .. '  while [ ! -s "$imm_file" ]; do :; done\n'
            .. '  imm_pid=$(cat "$imm_file")\n'
            .. '  rm -f "$imm_file"\n'
            .. '  echo "$imm_pid" >>"$KO_BATTERY_CAL_PIDFILE"\n'
            .. '  imm_info=" IMM_PID=$imm_pid"\n'
            .. "fi\n"
            .. 'echo "VM=$name MULTI=$KO_MULTIUSER XDG=$XDG_CONFIG_HOME CAL_VM=$KO_BATTERY_CAL_VM PIDFILE=$KO_BATTERY_CAL_PIDFILE LOG=$KO_BATTERY_CAL_LOG_FILE SEED=$seed DFLT=$dflt BG_PID=$bg_pid$imm_info ARGS=$*" >>%q\n'
            .. "exit 3\n",
          calls_log
        )
        writeFile(plat_dir .. "/luajit", stub_vm)
        writeFile(plat_dir .. "/lua", stub_vm)
        assert.are.same(
          0,
          os.execute(
            string.format(
              "chmod +x %q %q %q %q %q",
              bad_bin .. "/dirname",
              bad_bin .. "/printf",
              bad_bin .. "/sync",
              plat_dir .. "/luajit",
              plat_dir .. "/lua"
            )
          )
        )

        local run1_pipe = assert(
          io.popen(
            string.format(
              "cd %q && unset APPIMAGE FLATPAK KO_MULTIUSER XDG_CONFIG_HOME KO_BATTERY_CAL_LOG_FILE; PATH=%q:$PATH TMPDIR=%q sh -- %q --confirmed >/dev/null 2>&1; printf '%%d' \"$?\"",
              sandbox,
              bad_bin,
              tmp_dir,
              "-plat/tools/run_battery_calibrate.sh"
            ),
            "r"
          )
        )
        local rc1 = tonumber(run1_pipe:read("*a"))
        run1_pipe:close()
        local calls = readFile(calls_log)
        local bg_pid1 = tonumber(calls:match("BG_PID=(%d+)"))
        if bg_pid1 then
          table.insert(stray_pids, bg_pid1)
        end
        assert.are.equal(3, rc1)
        assert.truthy(calls:find("SYNC\n", 1, true))
        assert.truthy(
          calls:find("VM=luajit MULTI=1", 1, true)
        )
        assert.truthy(calls:find("CAL_VM=./luajit", 1, true))
        assert.truthy(calls:find("SEED=1 ", 1, true))
        assert.truthy(calls:find("DFLT=1 ", 1, true))
        assert.truthy(
          calls:find("LOG=" .. plat_dir .. "/batterystat.log ", 1, true)
        )
        assert.truthy(
          readFile(plat_dir .. "/batterystat.log"):find("PERSISTED", 1, true)
        )
        assert.truthy(
          calls:find("ARGS=tools/battery_calibrate.lua --confirmed", 1, true)
        )
        assert.is_number(bg_pid1)
        assert.is_not.same(
          0,
          os.execute(string.format("kill -0 %d >/dev/null 2>&1", bg_pid1))
        )
        -- Temp dir & PID file cleaned up on non-zero exit
        for entry in lfs.dir(tmp_dir) do
          assert.is_nil(entry:find("koreader-batt-cal", 1, true))
        end

        -- Lua fallback when ./luajit is non-executable, plus SIGTERM-ignoring child killed via kill -9
        writeFile(calls_log, "")
        assert.are.same(
          0,
          os.execute(string.format("chmod -x %q", plat_dir .. "/luajit"))
        )
        local run2_pipe = assert(
          io.popen(
            string.format(
              "cd %q && unset APPIMAGE FLATPAK KO_MULTIUSER XDG_CONFIG_HOME KO_BATTERY_CAL_LOG_FILE; KO_TEST_TERM_IMMUNE=1 PATH=%q:$PATH TMPDIR=%q sh -- %q >/dev/null 2>&1; printf '%%d' \"$?\"",
              sandbox,
              bad_bin,
              tmp_dir,
              "-plat/tools/run_battery_calibrate.sh"
            ),
            "r"
          )
        )
        local rc2 = tonumber(run2_pipe:read("*a"))
        run2_pipe:close()
        local lua_calls = readFile(calls_log)
        local bg_pid2 = tonumber(lua_calls:match("BG_PID=(%d+)"))
        if bg_pid2 then
          table.insert(stray_pids, bg_pid2)
        end
        local imm_pid = tonumber(lua_calls:match("IMM_PID=(%d+)"))
        if imm_pid then
          table.insert(stray_pids, imm_pid)
        end
        assert.are.equal(3, rc2)
        assert.truthy(lua_calls:find("VM=lua ", 1, true))
        assert.truthy(lua_calls:find("CAL_VM=./lua ", 1, true))
        assert.truthy(
          lua_calls:find("ARGS=tools/battery_calibrate.lua", 1, true)
        )
        assert.is_number(bg_pid2)
        assert.is_not.same(
          0,
          os.execute(string.format("kill -0 %d >/dev/null 2>&1", bg_pid2))
        )
        assert.is_number(imm_pid)
        assert.is_not.same(
          0,
          os.execute(string.format("kill -0 %d >/dev/null 2>&1", imm_pid))
        )

        -- Multiuser mode copies configs from XDG_CONFIG_HOME/koreader and persists the log there.
        local xdg_root = sandbox .. "/xdg"
        local xdg_ko = xdg_root .. "/koreader"
        assert(lfs.mkdir(xdg_root))
        assert(lfs.mkdir(xdg_ko))
        writeFile(xdg_ko .. "/settings.reader.lua", sentinel)
        writeFile(xdg_ko .. "/defaults.custom.lua", defaults_sentinel)
        writeFile(calls_log, "")
        local run3_pipe = assert(
          io.popen(
            string.format(
              "cd %q && unset APPIMAGE FLATPAK KO_BATTERY_CAL_LOG_FILE; KO_MULTIUSER=1 XDG_CONFIG_HOME=%q PATH=%q:$PATH TMPDIR=%q sh -- %q >/dev/null 2>&1; printf '%%d' \"$?\"",
              sandbox,
              xdg_root .. "/",
              bad_bin,
              tmp_dir,
              "-plat/tools/run_battery_calibrate.sh"
            ),
            "r"
          )
        )
        local rc3 = tonumber(run3_pipe:read("*a"))
        run3_pipe:close()
        local mu_calls = readFile(calls_log)
        local bg_pid3 = tonumber(mu_calls:match("BG_PID=(%d+)"))
        if bg_pid3 then
          table.insert(stray_pids, bg_pid3)
        end
        assert.are.equal(3, rc3)
        assert.truthy(mu_calls:find("SEED=1 ", 1, true))
        assert.truthy(mu_calls:find("DFLT=1 ", 1, true))
        assert.truthy(
          mu_calls:find("LOG=" .. xdg_ko .. "/batterystat.log ", 1, true)
        )
        assert.truthy(
          readFile(xdg_ko .. "/batterystat.log"):find("PERSISTED", 1, true)
        )
      end
    )

    it(
      "uses KO_BATTERY_CAL_LOG_FILE when deps.log_file is nil and fsyncs log appends",
      function()
        local ffi = require("ffi")
        require("ffi/posix_h")
        local env_log_dir = "/tmp/test_batt_cal_envlog_" .. ffiUtil.getpid()
        local env_log = env_log_dir .. "/batterystat.log"
        local prev_env = os.getenv("KO_BATTERY_CAL_LOG_FILE")
        local fsync_sync_meta = {}
        finally(function()
          if prev_env ~= nil then
            ffi.C.setenv("KO_BATTERY_CAL_LOG_FILE", prev_env, 1)
          else
            ffi.C.unsetenv("KO_BATTERY_CAL_LOG_FILE")
          end
          os.remove(env_log)
          os.remove(env_log_dir)
        end)

        assert(lfs.mkdir(env_log_dir))
        assert.are.equal(0, ffi.C.setenv("KO_BATTERY_CAL_LOG_FILE", env_log, 1))
        local session = BatteryCalibrate.createSession({
          Device = {
            hasFrontlight = function()
              return false
            end,
            hasNetwork = function()
              return false
            end,
          },
          UIManager = {
            scheduleIn = function() end,
            unschedule = function() end,
          },
          powerd = setmetatable({
            isFrontlightOnHW = function()
              return false
            end,
            isCharging = function()
              return false
            end,
            getCapacityHW = function()
              return 80
            end,
            readBatteryCurrentAvgMaOrNil = function()
              return -300
            end,
            readBatteryVoltageAvgVOrNil = function()
              return 3.95
            end,
            readBatteryVoltageMaxVOrNil = function()
              return nil
            end,
            readBatteryChargeFullMahOrNil = function()
              return nil
            end,
          }, { __index = require("device/generic/powerd") }),
          ffiUtil = {
            fsyncOpenedFile = function(f, sync_metadata)
              table.insert(fsync_sync_meta, sync_metadata == true)
              return ffiUtil.fsyncOpenedFile(f, sync_metadata)
            end,
            runInSubProcess = function()
              return false
            end,
            isSubProcessDone = function()
              return true
            end,
            terminateSubProcess = function() end,
          },
          defaults = {
            isTrue = function()
              return false
            end,
          },
          gettext = gettext,
          template = ffiUtil.template,
          execFn = function() end,
          readPidsFn = function()
            return {}
          end,
          terminatePidsFn = function() end,
          removeFn = function() end,
        })
        session:start()
        session:close()
        local content = readFile(env_log)
        assert.truthy(content:find("started", 1, true))
        assert.truthy(content:find("closed", 1, true))
        assert.is_true(#fsync_sync_meta >= 2)
        for _, synced in ipairs(fsync_sync_meta) do
          assert.is_true(synced)
        end
      end
    )

    it(
      "integrates --calibrate-battery, exit 91, KUAL menu.json, and Kobo KO_RC_BATTERY_CALIBRATE=91",
      function()
        local raw_menu = readFile(
          workspace_dir .. "/kindle/extensions/koreader/menu.json"
        )
        local menu = rapidjson.decode(raw_menu)
        local items = menu.items[1].items
        local cal_item
        for _, it_entry in ipairs(items) do
          if it_entry.name == "Recalibrate battery" then
            cal_item = it_entry
          end
        end
        assert.is_table(cal_item)
        assert.are.equal(5, cal_item.priority)
        assert.are.equal("/mnt/us/koreader/koreader.sh", cal_item.action)
        assert.are.equal("--kual --calibrate-battery", cal_item.params)

        local raw_kindle = readFile(workspace_dir .. "/kindle/koreader.sh")
        local raw_kobo = readFile(workspace_dir .. "/kobo/koreader.sh")
        assert.truthy(raw_kobo:find("KO_RC_BATTERY_CALIBRATE=91", 1, true))

        local sandbox = "/tmp/test_batt_cal_launch_" .. ffiUtil.getpid()
        local ko_dir = sandbox .. "/koreader"
        local vartmp_dir = sandbox .. "/vartmp"
        local stub_bin = sandbox .. "/bin"
        local calls_log = sandbox .. "/calls.log"
        finally(function()
          os.execute(string.format("rm -rf %q", sandbox))
        end)

        for _, dir in ipairs({
          sandbox,
          ko_dir,
          ko_dir .. "/tools",
          vartmp_dir,
          stub_bin,
        }) do
          assert(lfs.mkdir(dir))
        end
        local test_sh = raw_kindle
          :gsub("/mnt/us/koreader([^%.])", ko_dir .. "%1")
          :gsub("/mnt/us/", sandbox .. "/")
          :gsub("/var/tmp", vartmp_dir)
          :gsub("/etc/prettyversion%.txt", sandbox .. "/no_prettyversion")
          :gsub(
            "/var/local/system/userpasswdenabled",
            sandbox .. "/no_passcode"
          )
          :gsub("/etc/init%.d/volumd", sandbox .. "/no_volumd")
          :gsub("/etc/upstart/volumd%.conf", sandbox .. "/no_volumd_upstart")
        writeFile(sandbox .. "/koreader.sh", test_sh)
        writeFile(
          ko_dir .. "/tools/run_battery_calibrate.sh",
          string.format(
            "#!/bin/sh\necho \"CAL ARGS=$*\" >>%q\nexit 0\n",
            calls_log
          )
        )
        writeFile(ko_dir .. "/fbink", "#!/bin/sh\nexit 0\n")
        writeFile(
          ko_dir .. "/libkohelper.sh",
          string.format(
            "INIT_TYPE='none'\neips_print_bottom_centered() { echo \"EIPS: $1\" >>%q; }\n",
            calls_log
          )
        )
        for name, body in pairs({
          eips = "#!/bin/sh\nexit 0\n",
          pidof = '#!/bin/sh\n[ "$1" = "lua" ] && exit 0\nexit 1\n',
          killall = string.format(
            "#!/bin/sh\necho \"KILLALL: $*\" >>%q\nexit 0\n",
            calls_log
          ),
          usleep = "#!/bin/sh\nexit 0\n",
          nice = "#!/bin/sh\necho 0\n",
        }) do
          writeFile(stub_bin .. "/" .. name, body)
          assert.are.same(
            0,
            os.execute(string.format("chmod +x %q", stub_bin .. "/" .. name))
          )
        end
        writeFile(stub_bin .. "/lipc-set-prop", "#!/bin/sh\nexit 0\n")
        writeFile(stub_bin .. "/lipc-get-prop", "#!/bin/sh\nexit 0\n")
        writeFile(
          ko_dir .. "/luajit",
          string.format(
            '#!/bin/sh\nif [ "$1" = "reader.lua" ]; then '
              .. 'if [ ! -f %q ]; then : >%q; echo "READER_FIRST" >>%q; exit 91; fi; '
              .. 'echo "READER_SECOND" >>%q; exit 0; fi\nexit 1\n',
            sandbox .. "/ran",
            sandbox .. "/ran",
            calls_log,
            calls_log
          )
        )
        assert.are.same(
          0,
          os.execute(
            string.format(
              "chmod +x %q %q %q %q %q",
              ko_dir .. "/fbink",
              ko_dir .. "/libkohelper.sh",
              stub_bin .. "/lipc-set-prop",
              stub_bin .. "/lipc-get-prop",
              ko_dir .. "/luajit"
            )
          )
        )

        -- 1. Kindle --kual --calibrate-battery exits cleanly to KUAL without starting reader.lua
        assert.are.same(
          0,
          os.execute(
            string.format(
              "PATH=%q:$PATH sh %q --kual --calibrate-battery >/dev/null 2>&1",
              stub_bin,
              sandbox .. "/koreader.sh"
            )
          )
        )
        assert.are.equal(
          "EIPS: Starting battery calibration . . .\nCAL ARGS=\nKILLALL: -TERM lua\n",
          readFile(calls_log)
        )

        -- 2. Kindle reader exit 91 runs --confirmed then restarts KOReader
        writeFile(calls_log, "")
        assert.are.same(
          0,
          os.execute(
            string.format(
              "PATH=%q:$PATH sh %q --kual >/dev/null 2>&1",
              stub_bin,
              sandbox .. "/koreader.sh"
            )
          )
        )
        assert.are.equal(
          "EIPS: Starting KOReader . . .\n"
            .. "READER_FIRST\n"
            .. "EIPS: Running battery calibration . . .\n"
            .. "CAL ARGS=--confirmed\n"
            .. "READER_SECOND\n"
            .. "KILLALL: -TERM lua\n",
          readFile(calls_log)
        )

        -- 3. Kobo KO_RC_BATTERY_CALIBRATE=91 runs --confirmed and restarts reader
        local loop_start = assert(
          raw_kobo:find("# List of supported special return codes", 1, true)
        )
        local loop_end = assert(
          raw_kobo:find("\n# If we requested a reboot/shutdown", loop_start, true)
        )
        local kobo_loop = raw_kobo:sub(loop_start, loop_end - 1)
        local kobo_plat = sandbox .. "/kobo"
        assert(lfs.mkdir(kobo_plat))
        assert(lfs.mkdir(kobo_plat .. "/tools"))
        local kobo_log = kobo_plat .. "/calls.log"
        writeFile(
          kobo_plat .. "/luajit",
          string.format(
            '#!/bin/sh\nif [ "$1" = "reader.lua" ]; then '
              .. 'if [ ! -f %q ]; then : >%q; echo "KOBO_READER_1" >>%q; exit 91; fi; '
              .. 'echo "KOBO_READER_2" >>%q; exit 0; fi\nexit 1\n',
            kobo_plat .. "/ran",
            kobo_plat .. "/ran",
            kobo_log,
            kobo_log
          )
        )
        writeFile(
          kobo_plat .. "/fbink",
          string.format(
            "#!/bin/sh\necho \"FBINK: $*\" >>%q\nexit 0\n",
            kobo_log
          )
        )
        writeFile(
          kobo_plat .. "/tools/run_battery_calibrate.sh",
          string.format(
            "#!/bin/sh\necho \"KOBO_CAL ARGS=$*\" >>%q\nexit 0\n",
            kobo_log
          )
        )
        writeFile(
          kobo_plat .. "/test_loop.sh",
          string.format(
            "#!/bin/sh\ncd %q || exit 1\nLUA_BIN=luajit\nALWAYS_ABORT=false\nCRASH_COUNT=0\nCRASH_TS=0\nCRASH_PREV_TS=0\n"
              .. "ko_update_check() { :; }\nko_do_fbdepth() { :; }\nko_do_dns() { :; }\n%s\n",
            kobo_plat,
            kobo_loop
          )
        )
        assert.are.same(
          0,
          os.execute(
            string.format(
              "chmod +x %q %q %q",
              kobo_plat .. "/luajit",
              kobo_plat .. "/fbink",
              kobo_plat .. "/test_loop.sh"
            )
          )
        )
        assert.are.same(
          0,
          os.execute(
            string.format("sh %q >/dev/null 2>&1", kobo_plat .. "/test_loop.sh")
          )
        )
        assert.are.equal(
          "KOBO_READER_1\n"
            .. "FBINK: -q -y -5 -pm Running battery calibration . . .\n"
            .. "KOBO_CAL ARGS=--confirmed\n"
            .. "KOBO_READER_2\n",
          readFile(kobo_log)
        )
      end
    )

    it(
      "converts OCV voltage to SoC with HV-only scaling and bounds validation",
      function()
        assert.are.equal(0, BatteryCalibrate.voltageToSoc(3.10))
        assert.are.equal(0, BatteryCalibrate.voltageToSoc(3.30))
        assert.are.equal(25, BatteryCalibrate.voltageToSoc(3.70))
        assert.are.equal(50, BatteryCalibrate.voltageToSoc(3.80))
        assert.are.equal(100, BatteryCalibrate.voltageToSoc(4.20))
        assert.are.equal(100, BatteryCalibrate.voltageToSoc(4.40))
        assert.near(55, BatteryCalibrate.voltageToSoc(3.825), 1e-6)

        -- HV 4.35 V cell maps [3.30, 4.35] onto [3.30, 4.20].
        assert.are.equal(0, BatteryCalibrate.voltageToSoc(3.30, 4.35))
        assert.are.equal(100, BatteryCalibrate.voltageToSoc(4.35, 4.35))
        assert.near(
          50,
          BatteryCalibrate.voltageToSoc(3.30 + 0.5 * 1.05 / 0.9, 4.35),
          1e-6
        )

        -- Standard 4.20 V and out-of-range v_max values use [3.30, 4.20] directly.
        assert.are.equal(50, BatteryCalibrate.voltageToSoc(3.80, 4.20))
        assert.are.equal(50, BatteryCalibrate.voltageToSoc(3.80, 4.25))
        assert.are.equal(50, BatteryCalibrate.voltageToSoc(3.80, 4.80))
        assert.are.equal(50, BatteryCalibrate.voltageToSoc(3.80, 3.90))
        assert.are.equal(50, BatteryCalibrate.voltageToSoc(3.80, nil))
      end
    )

    it(
      "integrates mAh with 60s warmup anchors, 5% threshold, charging guard, and pause/close freezing",
      function()
        local BasePowerD = require("device/generic/powerd")
        local lfs = require("libs/libkoreader-lfs")
        local T = ffiUtil.template
        local tmp_dir = os.tmpname()
        os.remove(tmp_dir)
        assert(lfs.mkdir(tmp_dir))
        local log_file = tmp_dir .. "/batterystat.log"
        finally(function()
          os.remove(log_file)
          os.remove(tmp_dir)
        end)

        local function makeRunner(opts)
          local now_s = 0
          local is_charging = false
          local capacity = opts.capacity or 80
          local cur_ma = opts.cur_ma or -360
          local cur_v = opts.cur_v or 4.20
          local v_max = opts.v_max
          local hw_full = opts.hw_full
          local avg_nil = opts.avg_nil == true
          local scheduled = {}
          local events = {}
          local cur_reads = 0
          local do_not_dump = opts.do_not_dump == true

          local powerd = setmetatable({
            isFrontlightOnHW = function()
              return false
            end,
            isCharging = function()
              return is_charging
            end,
            getCapacityHW = function()
              return capacity
            end,
            readBatteryCurrentAvgMaOrNil = function()
              if avg_nil then
                return nil
              end
              cur_reads = cur_reads + 1
              table.insert(events, "read_cur")
              return cur_ma
            end,
            readBatteryCurrentMaOrNil = function()
              cur_reads = cur_reads + 1
              table.insert(events, "read_cur")
              return cur_ma
            end,
            readBatteryVoltageAvgVOrNil = function()
              if avg_nil then
                return nil
              end
              return cur_v
            end,
            readBatteryVoltageVOrNil = function()
              return cur_v
            end,
            readBatteryVoltageMaxVOrNil = function()
              return v_max
            end,
            readBatteryChargeFullMahOrNil = function()
              return hw_full
            end,
          }, { __index = BasePowerD })

          local log_opt = opts.log_file
          if log_opt == nil then
            log_opt = log_file
          end
          local session = BatteryCalibrate.createSession({
            Device = {
              hasFrontlight = function()
                return false
              end,
              hasNetwork = function()
                return false
              end,
            },
            UIManager = {
              scheduleIn = function(_, delay, fn)
                table.insert(scheduled, { delay = delay, fn = fn })
              end,
              unschedule = function(_, fn)
                for i = #scheduled, 1, -1 do
                  if scheduled[i].fn == fn then
                    table.remove(scheduled, i)
                  end
                end
              end,
            },
            powerd = powerd,
            time = {
              monotonic = function()
                return now_s
              end,
              to_s = function(t)
                return t
              end,
            },
            defaults = {
              isTrue = function(_, key)
                return do_not_dump and key == "BATTERY_STAT_DO_NOT_DUMP"
              end,
            },
            log_file = log_opt,
            gettext = gettext,
            template = T,
            execFn = function()
              table.insert(events, "start_workers")
            end,
            readPidsFn = function()
              return {}
            end,
            terminatePidsFn = function()
              table.insert(events, "stop_workers")
            end,
            removeFn = function() end,
          })

          local function fire(delay)
            for i, entry in ipairs(scheduled) do
              if entry.delay == delay then
                table.remove(scheduled, i)
                entry.fn()
                return true
              end
            end
            return false
          end

          return {
            session = session,
            fire = fire,
            clearEvents = function()
              events = {}
            end,
            getEvents = function()
              return events
            end,
            scheduledCount = function()
              return #scheduled
            end,
            curReads = function()
              return cur_reads
            end,
            set = function(k, v)
              if k == "now" then
                now_s = v
              elseif k == "charging" then
                is_charging = v
              elseif k == "cap" then
                capacity = v
              elseif k == "ma" then
                cur_ma = v
              elseif k == "v" then
                cur_v = v
              end
            end,
          }
        end

        -- 1. Trapezoidal integration, 60s warmup anchors, 5% threshold, and logging.
        local r = makeRunner({
          capacity = 80,
          cur_ma = -360,
          cur_v = 4.20,
          hw_full = 1400,
        })
        r.session:start()
        -- t=0: startDrain() takes an initial sample with dt=0 so UI/log show live V/I immediately,
        -- while both estimate anchors wait for the 60s warmup.
        local st_t0 = r.session:getStatusText()
        assert.truthy(
          st_t0:find(
            T(gettext("Voltage: %1 V  Current: %2 mA"), "4.20", "360.0"),
            1,
            true
          )
        )
        assert.truthy(st_t0:find(T(gettext("Drained: %1 mAh"), "0"), 1, true))
        assert.truthy(
          st_t0:find(
            gettext("Est. capacity (percentage): waiting for 5% drop..."),
            1,
            true
          )
        )
        assert.truthy(
          st_t0:find(
            gettext("Est. capacity (voltage): waiting for 5% drop..."),
            1,
            true
          )
        )
        -- t=15: 0.5 * (360 + 360) * 15 / 3600 = 1.5 mAh.
        -- Early IR sag (4.20 V -> 3.90 V) and 5% pct drop (80 -> 75) occur before 60s warmup
        -- and must count in Drained: without anchoring or feeding either estimate.
        r.set("now", 15)
        r.set("v", 3.90)
        r.set("cap", 75)
        assert.is_true(r.fire(15))
        -- t=30: trapezoidal 0.5 * (360 + 720) * 15 / 3600 = 2.25 mAh (total 3.75 mAh).
        r.set("now", 30)
        r.set("ma", -720)
        assert.is_true(r.fire(15))
        local st_early = r.session:getStatusText()
        assert.truthy(st_early:find(T(gettext("Drained: %1 mAh"), "4"), 1, true))
        assert.truthy(
          st_early:find(
            gettext("Est. capacity (percentage): waiting for 5% drop..."),
            1,
            true
          )
        )
        assert.truthy(
          st_early:find(
            gettext("Est. capacity (voltage): waiting for 5% drop..."),
            1,
            true
          )
        )
        assert.truthy(
          st_early:find(
            T(gettext("Hardware gauge full capacity: %1 mAh"), "1400"),
            1,
            true
          )
        )

        -- t=45: interval 30..45 adds 3.0 mAh (total 6.75 mAh); still before the 60s warmup anchor.
        r.set("now", 45)
        assert.is_true(r.fire(15))

        -- t=60: interval 45..60 adds 3.0 mAh (total 9.75 mAh) and anchors pct=75, V-SoC=70% (3.90 V).
        r.set("now", 60)
        assert.is_true(r.fire(15))
        assert.is_true(r.fire(60))
        local st_anchor = r.session:getStatusText()
        assert.truthy(
          st_anchor:find(T(gettext("Drained: %1 mAh"), "10"), 1, true)
        )
        assert.truthy(
          st_anchor:find(
            gettext("Est. capacity (percentage): waiting for 5% drop..."),
            1,
            true
          )
        )
        assert.truthy(
          st_anchor:find(
            gettext("Est. capacity (voltage): waiting for 5% drop..."),
            1,
            true
          )
        )

        -- t=75: drop to 70% (5% drop from 75% anchor) and 3.80 V (50% SoC, 20% drop from 70% anchor).
        -- Interval 60..75: 0.5 * (720 + 720) * 15 / 3600 = 3.0 mAh.
        -- pct_mah = 3.0 -> 3.0 * 100 / 5 = 60 mAh; v_mah = 3.0 -> 3.0 * 100 / 20 = 15 mAh.
        r.set("now", 75)
        r.set("cap", 70)
        r.set("v", 3.80)
        assert.is_true(r.fire(15))
        local st_est = r.session:getStatusText()
        assert.truthy(
          st_est:find(
            T(gettext("Est. capacity (percentage): %1 mAh"), "60"),
            1,
            true
          )
        )
        assert.truthy(
          st_est:find(
            T(gettext("Est. capacity (voltage): %1 mAh"), "15"),
            1,
            true
          )
        )

        -- 2. pauseDrain samples & freezes BEFORE stopCpuWorkers and unschedules 15s tick.
        -- Interval 75..90 adds 3.0 mAh -> frozen 5% / 6.0 mAh (120 mAh) and 20% / 6.0 mAh (30 mAh).
        r.clearEvents()
        r.set("now", 90)
        r.set("cap", 70)
        r.set("v", 3.80)
        r.session:pauseDrain()
        local evs = r.getEvents()
        local read_idx, stop_idx
        for idx, ev in ipairs(evs) do
          if ev == "read_cur" and not read_idx then
            read_idx = idx
          elseif ev == "stop_workers" and not stop_idx then
            stop_idx = idx
          end
        end
        assert.is_number(read_idx)
        assert.is_number(stop_idx)
        assert.is_true(read_idx < stop_idx)
        assert.is_false(r.fire(15))

        -- Pausing before a fresh 60s warmup completes freezes no estimate segment.
        r.set("now", 100)
        r.session:startDrain()
        r.set("now", 115)
        r.set("cap", 65)
        r.set("v", 3.70)
        assert.is_true(r.fire(15))
        r.set("now", 130)
        r.session:pauseDrain()
        local st_pre_warmup_pause = r.session:getStatusText()
        assert.truthy(
          st_pre_warmup_pause:find(
            T(gettext("Est. capacity (percentage): %1 mAh"), "120"),
            1,
            true
          )
        )
        assert.truthy(
          st_pre_warmup_pause:find(
            T(gettext("Est. capacity (voltage): %1 mAh"), "30"),
            1,
            true
          )
        )

        -- Resume and run a fresh 60s warmup to anchor, then integrate additional mAh with zero
        -- new pct/voltage drop: neither live nor frozen ratios may inflate.
        r.set("now", 140)
        r.session:startDrain()
        r.set("now", 200)
        r.set("cap", 65)
        r.set("v", 3.70)
        assert.is_true(r.fire(15))
        r.set("now", 215)
        assert.is_true(r.fire(15))
        local st_live_zero = r.session:getStatusText()
        assert.truthy(
          st_live_zero:find(
            T(gettext("Est. capacity (percentage): %1 mAh"), "120"),
            1,
            true
          )
        )
        assert.truthy(
          st_live_zero:find(
            T(gettext("Est. capacity (voltage): %1 mAh"), "30"),
            1,
            true
          )
        )
        r.session:pauseDrain()
        local st_after_zero = r.session:getStatusText()
        assert.truthy(
          st_after_zero:find(
            T(gettext("Est. capacity (percentage): %1 mAh"), "120"),
            1,
            true
          )
        )
        assert.truthy(
          st_after_zero:find(
            T(gettext("Est. capacity (voltage): %1 mAh"), "30"),
            1,
            true
          )
        )

        -- 3. 15s tick checks isCharging() BEFORE reading/integrating current.
        r.set("now", 225)
        r.session:startDrain()
        r.set("now", 240)
        r.set("charging", true)
        local reads_before_chg = r.curReads()
        assert.is_true(r.fire(15))
        assert.are.equal(reads_before_chg, r.curReads())
        assert.is_true(r.session.paused_for_charger)

        r.session:close()
        assert.are.equal(0, r.scheduledCount())
        local log_content = readFile(log_file)
        assert.truthy(log_content:find("Battery calibration started", 1, true))
        assert.truthy(log_content:find("state=draining", 1, true))
        assert.truthy(log_content:find("paused", 1, true))
        assert.truthy(log_content:find("resumed", 1, true))
        assert.truthy(log_content:find("-=-=-=-=-=-", 1, true))

        -- 4. BATTERY_STAT_DO_NOT_DUMP and explicit log_file = false skip all log writes.
        os.remove(log_file)
        local r_nodump = makeRunner({ do_not_dump = true })
        r_nodump.session:start()
        r_nodump.set("now", 60)
        r_nodump.fire(60)
        r_nodump.session:close()
        assert.is_nil(lfs.attributes(log_file))

        local r_nolog = makeRunner({ log_file = false })
        r_nolog.session:start()
        r_nolog.set("now", 60)
        r_nolog.fire(60)
        r_nolog.session:close()
        assert.is_nil(lfs.attributes(log_file))

        -- 5. Starting plugged in logs real cap/v (no cap=?%), refreshes cap/v while paused without
        -- reading current, and avoids duplicate log lines on 60s transition ticks.
        local r_chg = makeRunner({ capacity = 42, cur_v = 3.85, cur_ma = 250 })
        r_chg.set("charging", true)
        r_chg.session:start()
        local chg_log = readFile(log_file)
        assert.truthy(chg_log:find("cap=42%", 1, true))
        assert.truthy(chg_log:find("v=3.85V", 1, true))
        assert.is_nil(chg_log:find("cap=?%", 1, true))

        local reads_while_paused = r_chg.curReads()
        r_chg.set("now", 60)
        r_chg.set("cap", 45)
        r_chg.set("v", 3.92)
        assert.is_true(r_chg.fire(60))
        assert.are.equal(reads_while_paused, r_chg.curReads())
        local st_paused = r_chg.session:getStatusText()
        assert.truthy(st_paused:find(T(gettext("Battery: %1%"), "45"), 1, true))
        assert.truthy(
          st_paused:find(T(gettext("Voltage: %1 V"), "3.92"), 1, true)
        )

        -- Flipping to discharging on the 60s tick logs exactly one "resumed" line (no duplicate state=draining).
        os.remove(log_file)
        r_chg.set("now", 120)
        r_chg.set("charging", false)
        assert.is_true(r_chg.fire(60))
        local flip_log = readFile(log_file)
        local line_count = 0
        for _ in flip_log:gmatch("[^\n]+") do
          line_count = line_count + 1
        end
        assert.are.equal(1, line_count)
        assert.truthy(flip_log:find("resumed", 1, true))
        r_chg.session:close()

        -- 6. Exact 5% voltage SoC drop boundary (3.65 V -> 3.60 V, 15% -> 10%) produces an estimate.
        local r_v5 = makeRunner({
          capacity = 90,
          cur_ma = -360,
          cur_v = 3.65,
          log_file = false,
        })
        r_v5.session:start()
        r_v5.set("now", 60)
        assert.is_true(r_v5.fire(15))
        r_v5.set("now", 75)
        r_v5.set("v", 3.60)
        assert.is_true(r_v5.fire(15))
        -- 1.5 mAh across 5% V-SoC drop -> 30 mAh.
        assert.truthy(
          r_v5.session
            :getStatusText()
            :find(T(gettext("Est. capacity (voltage): %1 mAh"), "30"), 1, true)
        )
        r_v5.session:close()

        -- 7. HV v_max = 4.35 V cell wiring and *Avg* -> *Now* fallbacks while draining and paused.
        local r_hv = makeRunner({
          capacity = 90,
          cur_ma = -3600,
          cur_v = 4.20,
          v_max = 4.35,
          avg_nil = true,
          log_file = false,
        })
        r_hv.session:start()
        assert.truthy(
          r_hv.session:getStatusText():find(
            T(gettext("Voltage: %1 V  Current: %2 mA"), "4.20", "3600.0"),
            1,
            true
          )
        )
        r_hv.set("now", 60)
        assert.is_true(r_hv.fire(15))
        r_hv.set("now", 75)
        r_hv.set("v", 3.80)
        assert.is_true(r_hv.fire(15))
        -- HV drop 4.20 -> 3.80 V is ~56.71% (vs 50% standard): 15 mAh * 100 / 56.71 = 26 mAh (vs 30).
        local st_hv = r_hv.session:getStatusText()
        assert.truthy(
          st_hv:find(
            T(gettext("Voltage: %1 V  Current: %2 mA"), "3.80", "3600.0"),
            1,
            true
          )
        )
        assert.truthy(
          st_hv:find(
            T(gettext("Est. capacity (voltage): %1 mAh"), "26"),
            1,
            true
          )
        )
        r_hv.session:pauseDrain()
        r_hv.set("now", 120)
        r_hv.set("v", 3.96)
        r_hv.set("charging", true)
        assert.is_true(r_hv.fire(60))
        assert.truthy(
          r_hv.session
            :getStatusText()
            :find(T(gettext("Voltage: %1 V"), "3.96"), 1, true)
        )
        r_hv.session:close()

        -- 8. close() while draining samples when discharging, and skips sampling when charging.
        os.remove(log_file)
        local r_close_dis = makeRunner({ capacity = 80, cur_ma = -360 })
        r_close_dis.session:start()
        r_close_dis.set("now", 15)
        assert.is_true(r_close_dis.fire(15))
        r_close_dis.set("now", 30)
        r_close_dis.session:close()
        local close_dis_line = readFile(log_file):match("([^\n]*closed[^\n]*)")
        assert.truthy(
          close_dis_line and close_dis_line:find("drained=3mAh", 1, true)
        )

        os.remove(log_file)
        local r_close_chg = makeRunner({ capacity = 80, cur_ma = -360 })
        r_close_chg.session:start()
        r_close_chg.set("now", 15)
        assert.is_true(r_close_chg.fire(15))
        r_close_chg.set("now", 30)
        r_close_chg.set("charging", true)
        local reads_before_close = r_close_chg.curReads()
        r_close_chg.session:close()
        assert.are.equal(reads_before_close, r_close_chg.curReads())
        local close_chg_line = readFile(log_file):match("([^\n]*closed[^\n]*)")
        assert.truthy(
          close_chg_line and close_chg_line:find("drained=2mAh", 1, true)
        )
      end
    )
  end)
end)
