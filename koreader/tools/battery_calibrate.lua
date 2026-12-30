--[[--
Standalone battery recalibration helper.

Drains the device battery rapidly (with CPU workers and periodic Wi-Fi scans,
keeping the screen awake and frontlight off) until power-off, pausing drain
whenever external power is connected.

Strictly keeps to the common Lua 5.1 / Lua 5.5 subset and avoids loading plugins
so autosuspend and database/history writes never run.
]]

local BatteryCalibrate = {}

function BatteryCalibrate.parseArgs(cli_args)
  local opts = {
    confirmed = false,
    help = false,
  }
  for _, arg_val in ipairs(cli_args or {}) do
    if arg_val == "--confirmed" then
      opts.confirmed = true
    elseif arg_val == "-h" or arg_val == "--help" then
      opts.help = true
    else
      return nil, "unknown argument: " .. tostring(arg_val)
    end
  end
  return opts
end

function BatteryCalibrate.usageText()
  return "Usage: ./luajit tools/battery_calibrate.lua [--confirmed]"
end

function BatteryCalibrate.parseCpuList(spec)
  if type(spec) ~= "string" then
    return nil
  end
  local trimmed = spec:match("^%s*(.-)%s*$")
  if trimmed == "" then
    return nil
  end
  local count = 0
  for token in trimmed:gmatch("[^,]+") do
    local first_str, last_str = token:match("^(%d+)%-(%d+)$")
    if first_str then
      local first_num = tonumber(first_str)
      local last_num = tonumber(last_str)
      if last_num < first_num then
        return nil
      end
      count = count + (last_num - first_num + 1)
    else
      if not token:match("^%d+$") then
        return nil
      end
      count = count + 1
    end
  end
  return count > 0 and count or nil
end

function BatteryCalibrate.countOnlineCores(read_file_fn, list_dir_fn)
  read_file_fn = read_file_fn or require("util").readFromFile
  if not list_dir_fn then
    local lfs = require("libs/libkoreader-lfs")
    list_dir_fn = function(path)
      local ok, iter, state, var = pcall(lfs.dir, path)
      if not ok then
        return nil
      end
      local entries = {}
      for entry in iter, state, var do
        table.insert(entries, entry)
      end
      return entries
    end
  end

  for _, sysfs_path in ipairs({
    "/sys/devices/system/cpu/online",
    "/sys/devices/system/cpu/possible",
  }) do
    local count = BatteryCalibrate.parseCpuList(read_file_fn(sysfs_path))
    if count then
      return count
    end
  end

  local entries = list_dir_fn("/sys/devices/system/cpu")
  if type(entries) == "table" then
    local count = 0
    for _, entry in ipairs(entries) do
      if entry:match("^cpu%d+$") then
        count = count + 1
      end
    end
    if count > 0 then
      return count
    end
  end

  return 1
end

local OCV_CURVE = {
  { 3.30, 0 },
  { 3.40, 2 },
  { 3.50, 5 },
  { 3.60, 10 },
  { 3.65, 15 },
  { 3.70, 25 },
  { 3.75, 38 },
  { 3.80, 50 },
  { 3.85, 60 },
  { 3.90, 70 },
  { 4.00, 82 },
  { 4.10, 92 },
  { 4.20, 100 },
}

local function roundInt(n)
  return math.floor(n + 0.5)
end

function BatteryCalibrate.voltageToSoc(v, v_max)
  if type(v) ~= "number" then
    return nil
  end
  if type(v_max) == "number" and v_max > 4.25 and v_max <= 4.50 then
    v = 3.30 + (v - 3.30) * (4.20 - 3.30) / (v_max - 3.30)
  end
  if v <= OCV_CURVE[1][1] then
    return 0
  end
  if v >= OCV_CURVE[#OCV_CURVE][1] then
    return 100
  end
  for i = 1, #OCV_CURVE - 1 do
    local p0 = OCV_CURVE[i]
    local p1 = OCV_CURVE[i + 1]
    if v <= p1[1] then
      return p0[2] + (v - p0[1]) * (p1[2] - p0[2]) / (p1[1] - p0[1])
    end
  end
  return 100
end

function BatteryCalibrate.formatElapsed(seconds)
  local secs = math.max(0, math.floor(tonumber(seconds) or 0))
  local total_mins = math.floor(secs / 60)
  return string.format("%02d:%02d", math.floor(total_mins / 60), total_mins % 60)
end

function BatteryCalibrate.formatStatusText(state, gettext_fn, template_fn)
  gettext_fn = gettext_fn or require("gettext")
  template_fn = template_fn or require("ffi/util").template
  local cap_str = type(state.capacity) == "number"
      and tostring(math.floor(state.capacity))
    or "?"
  local header = state.charging
      and gettext_fn("Paused during charging - unplug to continue")
    or gettext_fn("Draining battery...")
  local lines = {
    header,
    "",
    template_fn(gettext_fn("Battery: %1%"), cap_str),
  }
  if state.voltage_v ~= nil and state.current_ma ~= nil then
    table.insert(
      lines,
      template_fn(
        gettext_fn("Voltage: %1 V  Current: %2 mA"),
        string.format("%.2f", state.voltage_v),
        string.format("%.1f", state.current_ma)
      )
    )
  elseif state.voltage_v ~= nil then
    table.insert(
      lines,
      template_fn(
        gettext_fn("Voltage: %1 V"),
        string.format("%.2f", state.voltage_v)
      )
    )
  elseif state.current_ma ~= nil then
    table.insert(
      lines,
      template_fn(
        gettext_fn("Current: %1 mA"),
        string.format("%.1f", state.current_ma)
      )
    )
  end
  if state.has_current then
    table.insert(
      lines,
      template_fn(
        gettext_fn("Drained: %1 mAh"),
        tostring(roundInt(state.drained_mah or 0))
      )
    )
    table.insert(lines, gettext_fn("Estimated capacity based on:"))
    if state.est_capacity_pct_mah then
      table.insert(
        lines,
        "  "
          .. template_fn(
            gettext_fn("Percentage: %1 mAh"),
            tostring(roundInt(state.est_capacity_pct_mah))
          )
      )
    else
      table.insert(
        lines,
        "  " .. gettext_fn("Percentage: waiting for 5% drop...")
      )
    end
    if state.has_voltage then
      if state.est_capacity_voltage_mah then
        table.insert(
          lines,
          "  "
            .. template_fn(
              gettext_fn("Voltage: %1 mAh"),
              tostring(roundInt(state.est_capacity_voltage_mah))
            )
        )
      else
        table.insert(
          lines,
          "  " .. gettext_fn("Voltage: waiting for 5% drop...")
        )
      end
    end
  end
  if state.hw_full_mah ~= nil then
    table.insert(
      lines,
      template_fn(
        gettext_fn("Hardware gauge full capacity: %1 mAh"),
        tostring(roundInt(state.hw_full_mah))
      )
    )
  end
  table.insert(
    lines,
    template_fn(
      gettext_fn("Elapsed time: %1"),
      BatteryCalibrate.formatElapsed(state.elapsed_s or 0)
    )
  )
  return table.concat(lines, "\n")
end

function BatteryCalibrate.buildWorkerCommand(vm_bin, count, pid_file)
  local util = require("util")
  local safe_vm = util.shell_escape({
    vm_bin,
    "-e",
    "local x=1.0001 while true do x=math.sin(x)+math.cos(x)+1.0001 end",
  })
  local safe_pid = util.shell_escape({ pid_file })
  local parts = { ": > " .. safe_pid }
  for _ = 1, count do
    table.insert(
      parts,
      "nice -n 10 "
        .. safe_vm
        .. ' </dev/null >/dev/null 2>&1 & echo "$!" >> '
        .. safe_pid
    )
  end
  return table.concat(parts, "; ")
end

function BatteryCalibrate.buildPingCommand(gateway, legacy_kindle)
  if
    type(gateway) ~= "string"
    or not gateway:match("^%d+%.%d+%.%d+%.%d+$")
  then
    return nil
  end
  -- NOTE: Old BusyBox on legacy D-pad Kindles (K2..K4) lacks ping timeout flags.
  local prefix = legacy_kindle and "ping -c 1 " or "ping -c 1 -w 1 "
  return prefix
    .. require("util").shell_escape({ gateway })
    .. ' </dev/null >/dev/null 2>&1 & echo "$!"'
end

function BatteryCalibrate.readPidFile(pid_file, open_fn)
  open_fn = open_fn or io.open
  local f = open_fn(pid_file, "r")
  if not f then
    return {}
  end
  local pids = {}
  for line in f:lines() do
    local pid = tonumber(line:match("^%s*(%d+)%s*$"))
    if pid and pid > 1 then
      table.insert(pids, pid)
    end
  end
  f:close()
  return pids
end

function BatteryCalibrate.defaultPidAlive(pid)
  if type(pid) ~= "number" or pid <= 1 then
    return false
  end
  local ffi = require("ffi")
  require("ffi/posix_h")
  return ffi.C.kill(pid, 0) == 0
end

function BatteryCalibrate.terminatePids(pids, kill_fn, alive_fn, sleep_fn)
  if not pids or #pids == 0 then
    return
  end
  if not kill_fn then
    local ffi = require("ffi")
    require("ffi/posix_h")
    local C = ffi.C
    kill_fn = function(pid, sig)
      return C.kill(pid, sig) == 0
    end
  end
  alive_fn = alive_fn or BatteryCalibrate.defaultPidAlive
  sleep_fn = sleep_fn
    or function(us)
      require("ffi/util").usleep(us)
    end

  local valid = {}
  for _, pid in ipairs(pids) do
    if type(pid) == "number" and pid > 1 then
      kill_fn(pid, 15)
      table.insert(valid, pid)
    end
  end
  if #valid == 0 then
    return
  end

  for _ = 1, 20 do
    local any_alive = false
    for _, pid in ipairs(valid) do
      if alive_fn(pid) then
        any_alive = true
        break
      end
    end
    if not any_alive then
      return
    end
    sleep_fn(25000)
  end

  for _, pid in ipairs(valid) do
    if alive_fn(pid) then
      kill_fn(pid, 9)
    end
  end
end

function BatteryCalibrate.bootstrapEnvironment()
  require("setupkoenv")
  local DataStorage = require("datastorage")
  local LuaDefaults = require("luadefaults")
  local LuaSettings = require("luasettings")
  local util = require("util")

  if G_defaults == nil then
    G_defaults = LuaDefaults:open()
  end

  G_reader_settings = LuaSettings:extend({
    -- Wrap in parens: LuaSettings:load returns (data, ok), while tableDeepCopy takes (o, seen).
    data = util.tableDeepCopy(
      (LuaSettings:load(DataStorage:getDataDir() .. "/settings.reader.lua"))
    ),
    flush = function() end,
    close = function() end,
  })
  G_named_settings = require("named_settings")

  local dbg = require("dbg")
  if G_reader_settings:isTrue("debug") then
    dbg:turnOn()
    if G_reader_settings:isTrue("debug_verbose") then
      dbg:setVerbose(true)
    end
  elseif not G_defaults:isTrue("DEV_MODE") then
    local logger = require("logger")
    logger:setLevel(logger.levels.err)
  end

  local is_cbb_enabled = G_reader_settings:nilOrFalse("dev_no_c_blitter")
  if not is_cbb_enabled and jit and jit.opt then
    jit.opt.start("loopunroll=45")
  end

  local lang_locale = os.getenv("KO_RTL") and "ar"
    or G_reader_settings:readStr("language")
  if lang_locale then
    require("gettext").changeLang(lang_locale)
  end

  local Blitbuffer = require("ffi/blitbuffer")
  Blitbuffer:setUseCBB(is_cbb_enabled)
  is_cbb_enabled =
    Blitbuffer:enableCBB(G_reader_settings:nilOrFalse("dev_no_c_blitter"))
  G_reader_settings:save("dev_no_c_blitter", not is_cbb_enabled)

  local Device = require("device")
  require("document/canvascontext"):init(Device)
  require("ui/bidi").setup(lang_locale)

  local fontmap = G_reader_settings:readTable("fontmap")
  if fontmap ~= nil then
    local Font = require("ui/font")
    for k, v in pairs(fontmap) do
      Font.fontmap[k] = v
    end
  end

  -- Requiring ui/uimanager initializes UIManager on load.
  local UIManager = require("ui/uimanager")

  return {
    Device = Device,
    UIManager = UIManager,
    DataStorage = DataStorage,
  }
end

function BatteryCalibrate.createSession(deps)
  local Device = deps.Device
  local UIManager = deps.UIManager
  local time = deps.time or require("ui/time")
  local ffi_util = deps.ffiUtil or require("ffi/util")
  local powerd = deps.powerd or Device:getPowerDevice()
  local get_network_mgr = deps.getNetworkMgr
    or function()
      return require("ui/network/manager")
    end
  local exec_fn = deps.execFn or os.execute
  local popen_fn = deps.popenFn or io.popen
  local remove_fn = deps.removeFn or os.remove
  local pid_alive_fn = deps.pidAliveFn or BatteryCalibrate.defaultPidAlive
  local read_pids_fn = deps.readPidsFn or BatteryCalibrate.readPidFile
  local terminate_pids_fn = deps.terminatePidsFn
    or BatteryCalibrate.terminatePids
  local count_cores_fn = deps.countCoresFn or BatteryCalibrate.countOnlineCores

  local pid_file = deps.pid_file
    or os.getenv("KO_BATTERY_CAL_PIDFILE")
    or (require("datastorage"):getTmpDir() or "/tmp")
      .. "/koreader-batt-cal-workers.pid"
  local vm_bin = deps.vm_bin
    or os.getenv("KO_BATTERY_CAL_VM")
    or "./luajit"

  local log_file = deps.log_file
  if log_file == nil then
    local env_log_file = os.getenv("KO_BATTERY_CAL_LOG_FILE")
    if env_log_file and env_log_file ~= "" then
      log_file = env_log_file
    else
      log_file = require("datastorage"):getFullDataDir() .. "/batterystat.log"
    end
  end
  local defaults = deps.defaults or G_defaults

  local session = {
    started = false,
    has_logged_start = false,
    closed = false,
    draining = false,
    paused_for_charger = false,
    saved_fl_intensity = nil,
    wifi_enabled_by_tool = false,
    elapsed_drain_s = 0,
    drain_started_mono = nil,
    last_sample_mono = nil,
    last_capacity = nil,
    last_current_ma = nil,
    last_voltage_v = nil,
    has_current_reading = false,
    has_voltage_reading = false,
    voltage_bounds_loaded = false,
    voltage_max_v = nil,
    total_drained_mah = 0,
    seg_start_mono = nil,
    seg_start_pct = nil,
    seg_pct_drained_mah = 0,
    accumulated_pct_drop = 0,
    accumulated_pct_drained_mah = 0,
    seg_start_voltage_soc = nil,
    seg_voltage_drained_mah = 0,
    accumulated_voltage_soc_drop = 0,
    accumulated_voltage_drained_mah = 0,
    worker_pids = {},
    scan_pid = nil,
    ping_pid = nil,
    on_status_change = deps.onStatusChange,
  }

  function session:_appendLog(content)
    if not log_file or defaults:isTrue("BATTERY_STAT_DO_NOT_DUMP") then
      return
    end
    local f = io.open(log_file, "a")
    if f then
      f:write(content .. "\n")
      ffi_util.fsyncOpenedFile(f, true)
      f:close()
    end
  end

  function session:_ensureVoltageBounds()
    if not self.voltage_bounds_loaded then
      self.voltage_bounds_loaded = true
      self.voltage_max_v = powerd:readBatteryVoltageMaxVOrNil()
    end
  end

  function session:_refreshPausedReadings()
    self.last_capacity = powerd:getCapacityHW()
    local cur_v = powerd:readBatteryVoltageVOrNil()
      or powerd:readBatteryVoltageAvgVOrNil()
    self.last_voltage_v = cur_v
    if cur_v ~= nil then
      self.has_voltage_reading = true
    end
  end

  function session:_getEstimateState()
    local cur_seg_pct_drop = (
      self.draining
      and self.seg_start_pct ~= nil
      and self.last_capacity ~= nil
    )
        and math.max(0, self.seg_start_pct - self.last_capacity)
      or 0
    local pct_drop = self.accumulated_pct_drop + cur_seg_pct_drop
    local pct_mah = self.accumulated_pct_drained_mah
      + (cur_seg_pct_drop > 0 and self.seg_pct_drained_mah or 0)

    local cur_v_soc = (self.last_voltage_v ~= nil)
        and BatteryCalibrate.voltageToSoc(
          self.last_voltage_v,
          self.voltage_max_v
        )
      or nil
    local cur_seg_v_drop = (
      self.draining
      and self.seg_start_voltage_soc ~= nil
      and cur_v_soc ~= nil
    )
        and math.max(0, self.seg_start_voltage_soc - cur_v_soc)
      or 0
    local v_drop = self.accumulated_voltage_soc_drop + cur_seg_v_drop
    local v_mah = self.accumulated_voltage_drained_mah
      + (cur_seg_v_drop > 0 and self.seg_voltage_drained_mah or 0)

    return {
      est_pct = (pct_drop >= 5 and pct_mah > 0) and (pct_mah * 100 / pct_drop)
        or nil,
      est_v = (v_drop >= 5 and v_mah > 0) and (v_mah * 100 / v_drop) or nil,
      pct_drop = pct_drop,
      v_drop = v_drop,
    }
  end

  function session:_formatTelemetryLine(label)
    local est = self:_getEstimateState()
    local parts = {
      "[" .. BatteryCalibrate.formatElapsed(self:getElapsedSeconds()) .. "]",
      label,
      "cap=" .. tostring(self.last_capacity or "?") .. "%",
    }
    if self.last_voltage_v ~= nil then
      table.insert(parts, string.format("v=%.2fV", self.last_voltage_v))
    end
    if self.last_current_ma ~= nil then
      table.insert(parts, string.format("i=%.1fmA", self.last_current_ma))
    end
    if self.has_current_reading then
      table.insert(
        parts,
        string.format("drained=%dmAh", roundInt(self.total_drained_mah))
      )
    end
    if est.est_pct then
      table.insert(parts, string.format("est_pct=%dmAh", roundInt(est.est_pct)))
    end
    if est.est_v then
      table.insert(parts, string.format("est_v=%dmAh", roundInt(est.est_v)))
    end
    return table.concat(parts, " ")
  end

  function session:_sample(now)
    now = now or time.monotonic()
    self:_ensureVoltageBounds()
    local raw_ma = powerd:readBatteryCurrentMaOrNil()
      or powerd:readBatteryCurrentAvgMaOrNil()
    local cur_ma = raw_ma and math.abs(raw_ma) or nil
    local cur_v = powerd:readBatteryVoltageVOrNil()
      or powerd:readBatteryVoltageAvgVOrNil()
    local cur_pct = powerd:getCapacityHW()

    self.last_capacity = cur_pct
    if cur_ma ~= nil then
      self.has_current_reading = true
    end
    if cur_v ~= nil then
      self.has_voltage_reading = true
    end

    if self.draining and self.last_sample_mono ~= nil and cur_ma ~= nil then
      local dt = math.max(0, time.to_s(now - self.last_sample_mono))
      local delta_mah
      if self.last_current_ma ~= nil then
        delta_mah = 0.5 * (self.last_current_ma + cur_ma) * dt / 3600
      else
        delta_mah = cur_ma * dt / 3600
      end
      if delta_mah > 0 then
        self.total_drained_mah = self.total_drained_mah + delta_mah
        if self.seg_start_pct ~= nil then
          self.seg_pct_drained_mah = self.seg_pct_drained_mah + delta_mah
        end
        if self.seg_start_voltage_soc ~= nil then
          self.seg_voltage_drained_mah = self.seg_voltage_drained_mah
            + delta_mah
        end
      end
    end

    if
      self.draining
      and self.seg_start_mono ~= nil
      and time.to_s(now - self.seg_start_mono) >= 60
    then
      if self.seg_start_pct == nil and cur_pct ~= nil then
        self.seg_start_pct = cur_pct
      end
      if self.seg_start_voltage_soc == nil and cur_v ~= nil then
        self.seg_start_voltage_soc =
          BatteryCalibrate.voltageToSoc(cur_v, self.voltage_max_v)
      end
    end

    self.last_current_ma = cur_ma
    self.last_voltage_v = cur_v
    self.last_sample_mono = now
  end

  function session:_freezeDrainSegment()
    if self.seg_start_pct ~= nil and self.last_capacity ~= nil then
      local seg_pct_drop = math.max(0, self.seg_start_pct - self.last_capacity)
      if seg_pct_drop > 0 then
        self.accumulated_pct_drop = self.accumulated_pct_drop + seg_pct_drop
        self.accumulated_pct_drained_mah = self.accumulated_pct_drained_mah
          + self.seg_pct_drained_mah
      end
    end
    if self.seg_start_voltage_soc ~= nil and self.last_voltage_v ~= nil then
      local cur_v_soc = BatteryCalibrate.voltageToSoc(
        self.last_voltage_v,
        self.voltage_max_v
      )
      local seg_v_drop = math.max(0, self.seg_start_voltage_soc - cur_v_soc)
      if seg_v_drop > 0 then
        self.accumulated_voltage_soc_drop = self.accumulated_voltage_soc_drop
          + seg_v_drop
        self.accumulated_voltage_drained_mah = self.accumulated_voltage_drained_mah
          + self.seg_voltage_drained_mah
      end
    end
    self.seg_start_mono = nil
    self.seg_start_pct = nil
    self.seg_pct_drained_mah = 0
    self.seg_start_voltage_soc = nil
    self.seg_voltage_drained_mah = 0
    self.last_sample_mono = nil
    self.last_current_ma = nil
  end

  function session:getElapsedSeconds()
    local elapsed = self.elapsed_drain_s
    if self.draining and self.drain_started_mono then
      elapsed = elapsed
        + math.max(0, time.to_s(time.monotonic() - self.drain_started_mono))
    end
    return elapsed
  end

  function session:_freezeElapsedSeconds()
    self.elapsed_drain_s = self:getElapsedSeconds()
    self.drain_started_mono = nil
  end

  function session:getStatusText()
    local est = self:_getEstimateState()
    return BatteryCalibrate.formatStatusText({
      charging = self.paused_for_charger,
      capacity = powerd:getCapacityHW(),
      voltage_v = self.last_voltage_v,
      current_ma = self.last_current_ma,
      has_current = self.has_current_reading,
      has_voltage = self.has_voltage_reading,
      drained_mah = self.total_drained_mah,
      est_capacity_pct_mah = est.est_pct,
      est_capacity_voltage_mah = est.est_v,
      hw_full_mah = powerd:readBatteryChargeFullMahOrNil(),
      elapsed_s = self:getElapsedSeconds(),
    }, deps.gettext, deps.template)
  end

  function session:_notifyStatusChange()
    if self.on_status_change then
      self.on_status_change(self:getStatusText())
    end
  end

  function session:startCpuWorkers()
    if #self.worker_pids > 0 then
      return
    end
    exec_fn(
      BatteryCalibrate.buildWorkerCommand(vm_bin, count_cores_fn(), pid_file)
    )
    self.worker_pids = read_pids_fn(pid_file)
  end

  function session:stopCpuWorkers()
    local pids = {}
    local seen = {}
    for _, list in ipairs({ self.worker_pids, read_pids_fn(pid_file) }) do
      for _, pid in ipairs(list) do
        if not seen[pid] then
          seen[pid] = true
          table.insert(pids, pid)
        end
      end
    end
    terminate_pids_fn(pids)
    self.worker_pids = {}
    remove_fn(pid_file)
  end

  function session:stopScanWorker()
    if self.scan_pid then
      ffi_util.terminateSubProcess(self.scan_pid)
      ffi_util.isSubProcessDone(self.scan_pid, true)
      self.scan_pid = nil
    end
  end

  function session:_startWifiScan(NetworkMgr)
    if self.scan_pid then
      if not ffi_util.isSubProcessDone(self.scan_pid) then
        return
      end
      self.scan_pid = nil
    end
    local pid = ffi_util.runInSubProcess(function()
      if Device:isKindle() then
        require("liblipcs"):resetLipcs()
      end
      NetworkMgr:getNetworkList()
    end)
    if pid then
      self.scan_pid = pid
    end
  end

  function session:stopPingWorker()
    if self.ping_pid then
      if pid_alive_fn(self.ping_pid) then
        terminate_pids_fn({ self.ping_pid })
      end
      self.ping_pid = nil
    end
  end

  function session:triggerNetworkDrainTick()
    if not self.draining or not Device:hasNetwork() then
      return
    end
    local NetworkMgr = get_network_mgr()
    if not NetworkMgr:isWifiOn() then
      NetworkMgr:restoreWifiAsync()
    end
    self:_startWifiScan(NetworkMgr)
    if not NetworkMgr:isConnected() then
      return
    end
    if self.ping_pid then
      if pid_alive_fn(self.ping_pid) then
        return
      end
      self.ping_pid = nil
    end
    local gw = Device:getDefaultRoute(NetworkMgr:getNetworkInterfaceName())
    local cmd = BatteryCalibrate.buildPingCommand(
      gw,
      Device:isKindle() and Device:hasDPad()
    )
    if not cmd then
      return
    end
    local fd = popen_fn(cmd, "r")
    if fd then
      local out = fd:read("*a")
      fd:close()
      local pid = out and tonumber(out:match("%d+"))
      if pid and pid > 1 then
        self.ping_pid = pid
      end
    end
  end

  function session:_scheduleWifiTick()
    if self._wifi_tick_fn then
      return
    end
    self._wifi_tick_fn = function()
      self._wifi_tick_fn = nil
      if not self.draining or self.closed then
        return
      end
      self:triggerNetworkDrainTick()
      if self.draining and not self.closed then
        self:_scheduleWifiTick()
      end
    end
    UIManager:scheduleIn(25, self._wifi_tick_fn)
  end

  function session:_unscheduleWifiTick()
    if self._wifi_tick_fn then
      UIManager:unschedule(self._wifi_tick_fn)
      self._wifi_tick_fn = nil
    end
  end

  function session:startWifiDrain()
    if not Device:hasNetwork() then
      return
    end
    local NetworkMgr = get_network_mgr()
    if not NetworkMgr:isWifiOn() then
      self.wifi_enabled_by_tool = true
    end
    self:triggerNetworkDrainTick()
    self:_scheduleWifiTick()
  end

  function session:stopWifiDrain()
    self:_unscheduleWifiTick()
    self:stopScanWorker()
    self:stopPingWorker()
    if Device:hasNetwork() and self.wifi_enabled_by_tool then
      local NetworkMgr = get_network_mgr()
      NetworkMgr:stopAsyncWifiRestore()
      NetworkMgr:toggleWifiOff(false)
      self.wifi_enabled_by_tool = false
    end
  end

  function session:_scheduleSampleTick()
    if self._sample_tick_fn then
      return
    end
    self._sample_tick_fn = function()
      self._sample_tick_fn = nil
      if not self.draining or self.closed then
        return
      end
      if powerd:isCharging() then
        self:syncChargingState()
        return
      end
      self:_sample()
      if self.draining and not self.closed then
        self:_scheduleSampleTick()
      end
    end
    UIManager:scheduleIn(15, self._sample_tick_fn)
  end

  function session:_unscheduleSampleTick()
    if self._sample_tick_fn then
      UIManager:unschedule(self._sample_tick_fn)
      self._sample_tick_fn = nil
    end
  end

  function session:startDrain()
    if self.draining or self.closed then
      return
    end
    local now = time.monotonic()
    self.draining = true
    self.paused_for_charger = false
    self.drain_started_mono = now
    self.last_sample_mono = now
    self.last_current_ma = nil
    self.seg_start_mono = now
    self.seg_start_pct = nil
    self.seg_pct_drained_mah = 0
    self.seg_start_voltage_soc = nil
    self.seg_voltage_drained_mah = 0
    self:startCpuWorkers()
    self:startWifiDrain()
    self:_sample(now)
    self:_scheduleSampleTick()
    if self.has_logged_start then
      self:_appendLog(self:_formatTelemetryLine("resumed"))
    end
  end

  function session:pauseDrain(skip_sample)
    if self.draining then
      if not skip_sample then
        self:_sample()
      end
      self:_freezeDrainSegment()
    end
    self:_unscheduleSampleTick()
    self:_freezeElapsedSeconds()
    self.draining = false
    self.paused_for_charger = true
    self:stopCpuWorkers()
    self:stopWifiDrain()
    self:_refreshPausedReadings()
    if self.has_logged_start then
      self:_appendLog(self:_formatTelemetryLine("paused"))
    end
  end

  function session:syncChargingState()
    if self.closed then
      return false
    end
    local transitioned = false
    if powerd:isCharging() then
      if self.draining or not self.paused_for_charger then
        self:pauseDrain(true)
        transitioned = true
      else
        self:_refreshPausedReadings()
      end
    else
      if not self.draining then
        self:startDrain()
        transitioned = true
      end
    end
    self:_notifyStatusChange()
    return transitioned
  end

  function session:_scheduleRefreshTick()
    if self._refresh_tick_fn then
      return
    end
    self._refresh_tick_fn = function()
      self._refresh_tick_fn = nil
      if self.closed then
        return
      end
      local transitioned = self:syncChargingState()
      if not transitioned then
        self:_appendLog(
          self:_formatTelemetryLine(
            self.paused_for_charger and "state=paused" or "state=draining"
          )
        )
      end
      if not self.closed then
        self:_scheduleRefreshTick()
      end
    end
    UIManager:scheduleIn(60, self._refresh_tick_fn)
  end

  function session:_unscheduleRefreshTick()
    if self._refresh_tick_fn then
      UIManager:unschedule(self._refresh_tick_fn)
      self._refresh_tick_fn = nil
    end
  end

  function session:start()
    if self.started or self.closed then
      return
    end
    self.started = true
    if Device:hasFrontlight() and powerd:isFrontlightOnHW() then
      self.saved_fl_intensity = powerd:frontlightIntensity()
      powerd:turnOffFrontlight()
    end
    if Device.toggleKeepAlive then
      Device:toggleKeepAlive(true)
    end
    self:syncChargingState()
    local hw_full = powerd:readBatteryChargeFullMahOrNil()
    local header = "Battery calibration started at "
      .. os.date("%c")
      .. " ("
      .. self:_formatTelemetryLine(
        self.paused_for_charger and "state=paused" or "state=draining"
      )
    if hw_full ~= nil then
      header = header .. string.format(" hw_full=%dmAh", roundInt(hw_full))
    end
    header = header .. ")"
    self:_appendLog(header)
    self.has_logged_start = true
    self:_scheduleRefreshTick()
  end

  function session:close()
    if self.closed then
      return
    end
    self.closed = true
    self:_unscheduleRefreshTick()
    if self.draining then
      if not powerd:isCharging() then
        self:_sample()
      end
      self:_freezeDrainSegment()
    end
    self:_unscheduleSampleTick()
    self:_freezeElapsedSeconds()
    self.draining = false
    self:stopCpuWorkers()
    self:stopWifiDrain()
    if self.started then
      self:_appendLog(self:_formatTelemetryLine("closed") .. "\n-=-=-=-=-=-\n")
      if Device.toggleKeepAlive then
        Device:toggleKeepAlive(false)
      end
      if self.saved_fl_intensity and Device:hasFrontlight() then
        powerd:setIntensity(self.saved_fl_intensity)
        self.saved_fl_intensity = nil
      end
    end
  end

  return session
end

function BatteryCalibrate.createStatusWidget(session, on_close)
  local Blitbuffer = require("ffi/blitbuffer")
  local ButtonTable = require("ui/widget/buttontable")
  local CenterContainer = require("ui/widget/container/centercontainer")
  local Device = require("device")
  local FocusManager = require("ui/widget/focusmanager")
  local Font = require("ui/font")
  local FrameContainer = require("ui/widget/container/framecontainer")
  local Size = require("ui/size")
  local TextBoxWidget = require("ui/widget/textboxwidget")
  local TitleBar = require("ui/widget/titlebar")
  local UIManager = require("ui/uimanager")
  local VerticalGroup = require("ui/widget/verticalgroup")
  local gettext = require("gettext")
  local Screen = Device.screen

  local StatusWidget = FocusManager:extend({
    covers_fullscreen = true,
  })

  function StatusWidget:init()
    local dialog_w = math.floor(
      math.min(Screen:getWidth(), Screen:getHeight()) * 0.85
    )
    local inner_w = dialog_w - 2 * Size.border.window
    local text_pad = Size.padding.large
    local function handleClose()
      session:close()
      UIManager:close(self)
      if on_close then
        on_close()
      end
    end

    self.key_events.Exit = { { Device.input.group.Dismiss } }
    self.onExit = function()
      handleClose()
      return true
    end

    self.status_text = TextBoxWidget:new({
      text = session:getStatusText(),
      face = Font:getFace("infofont"),
      width = inner_w - 2 * text_pad,
    })
    local button_table = ButtonTable:new({
      width = inner_w - 2 * Size.padding.button,
      buttons = {
        {
          {
            text = gettext("Close"),
            callback = handleClose,
          },
        },
      },
      zero_sep = true,
      enable_shortcut = true,
    })
    self.layout = button_table.layout
    button_table.layout = nil

    self.vgroup = VerticalGroup:new({
      align = "center",
      TitleBar:new({
        width = inner_w,
        title = gettext("Battery calibration"),
        with_bottom_line = true,
        align = "center",
      }),
      FrameContainer:new({
        bordersize = 0,
        padding = text_pad,
        self.status_text,
      }),
      button_table,
    })
    self[1] = FrameContainer:new({
      width = Screen:getWidth(),
      height = Screen:getHeight(),
      bordersize = 0,
      padding = 0,
      background = Blitbuffer.COLOR_WHITE,
      CenterContainer:new({
        dimen = Screen:getSize(),
        FrameContainer:new({
          background = Blitbuffer.COLOR_WHITE,
          bordersize = Size.border.window,
          radius = Size.radius.window,
          padding = 0,
          self.vgroup,
        }),
      }),
    })
  end

  function StatusWidget:updateStatus(text)
    if text == self.status_text.text then
      return
    end
    self.status_text:setText(text)
    self.vgroup:resetLayout()
    UIManager:setDirty(self, "ui")
  end

  function StatusWidget:onCharging()
    session:syncChargingState()
    return true
  end

  function StatusWidget:onNotCharging()
    session:syncChargingState()
    return true
  end

  function StatusWidget:onForkedProcess()
    if Device:isKindle() then
      require("liblipcs"):resetLipcs()
    end
  end

  return StatusWidget:new()
end

function BatteryCalibrate.main(cli_args)
  local opts, parse_err = BatteryCalibrate.parseArgs(cli_args)
  if not opts then
    io.stderr:write(
      "Error: ",
      parse_err,
      "\n",
      BatteryCalibrate.usageText(),
      "\n"
    )
    return 1
  end
  if opts.help then
    io.write(BatteryCalibrate.usageText(), "\n")
    return 0
  end

  local env = BatteryCalibrate.bootstrapEnvironment()
  local UIManager = env.UIManager
  local Device = env.Device

  local status_widget
  local session = BatteryCalibrate.createSession({
    Device = Device,
    UIManager = UIManager,
    onStatusChange = function(text)
      if status_widget then
        status_widget:updateStatus(text)
      end
    end,
  })

  local function startCalibrationUI()
    status_widget = BatteryCalibrate.createStatusWidget(session, function()
      UIManager:quit(0)
    end)
    UIManager:show(status_widget)
    session:start()
  end

  if opts.confirmed then
    startCalibrationUI()
  else
    local ConfirmBox = require("ui/widget/confirmbox")
    local gettext = require("gettext")
    UIManager:show(ConfirmBox:new({
      text = gettext(
        "KOReader will close and run a dedicated tool to drain the battery as fast as possible (with the frontlight off) until the device powers itself off. During calibration, it will also estimate the battery capacity from the current drain, voltage, and battery percentage; this estimate may differ from the value reported by the hardware fuel gauge. Afterward, charge the device uninterrupted to 100% — it may take longer than usual, and this adds a full discharge cycle of battery wear. Continue?"
      ),
      ok_text = gettext("Continue"),
      cancel_text = gettext("Cancel"),
      ok_callback = startCalibrationUI,
      cancel_callback = function()
        UIManager:quit(0)
      end,
    }))
  end

  local exit_code = UIManager:run()
  session:close()
  Device:exit()
  return type(exit_code) == "number" and exit_code or 0
end

if debug.getinfo(3) == nil then
  os.exit(BatteryCalibrate.main(arg or { ... }), true)
end

return BatteryCalibrate
