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
      and gettext_fn("Charger connected - unplug to continue")
    or gettext_fn("Draining battery...")
  return table.concat({
    header,
    "",
    template_fn(gettext_fn("Battery: %1%"), cap_str),
    template_fn(
      gettext_fn("Elapsed time: %1"),
      BatteryCalibrate.formatElapsed(state.elapsed_s or 0)
    ),
  }, "\n")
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

  local any_alive = false
  for _ = 1, 20 do
    any_alive = false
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

  local session = {
    started = false,
    closed = false,
    draining = false,
    paused_for_charger = false,
    saved_fl_intensity = nil,
    wifi_enabled_by_tool = false,
    elapsed_drain_s = 0,
    drain_started_mono = nil,
    worker_pids = {},
    scan_pid = nil,
    ping_pid = nil,
    on_status_change = deps.onStatusChange,
  }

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
    return BatteryCalibrate.formatStatusText({
      charging = self.paused_for_charger,
      capacity = powerd:getCapacityHW(),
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

  function session:startDrain()
    if self.draining or self.closed then
      return
    end
    self.draining = true
    self.paused_for_charger = false
    self.drain_started_mono = time.monotonic()
    self:startCpuWorkers()
    self:startWifiDrain()
  end

  function session:pauseDrain()
    self:_freezeElapsedSeconds()
    self.draining = false
    self.paused_for_charger = true
    self:stopCpuWorkers()
    self:stopWifiDrain()
  end

  function session:syncChargingState()
    if self.closed then
      return
    end
    if powerd:isCharging() then
      if self.draining or not self.paused_for_charger then
        self:pauseDrain()
      end
    else
      if not self.draining then
        self:startDrain()
      end
    end
    self:_notifyStatusChange()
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
      self:syncChargingState()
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
    self:_scheduleRefreshTick()
  end

  function session:close()
    if self.closed then
      return
    end
    self.closed = true
    self:_unscheduleRefreshTick()
    self:_freezeElapsedSeconds()
    self.draining = false
    self:stopCpuWorkers()
    self:stopWifiDrain()
    if self.started then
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
        "KOReader will close and run a dedicated tool to drain the battery as fast as possible (with the frontlight off) until the device powers itself off. Afterward, charge it uninterrupted to 100% — it may take longer than usual, and this adds a full discharge cycle of battery wear. Continue?"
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
