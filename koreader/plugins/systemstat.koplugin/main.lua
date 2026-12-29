local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local KeyValuePage = require("ui/widget/keyvaluepage")
local Math = require("optmath")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local Version = require("version")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local datetime = require("datetime")
local ffiUtil = require("ffi/util")
local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local time = require("ui/time")
local util = require("util")
local T = ffiUtil.template

local function systemInfo()
  local result = {}
  do
    result.cpu = {
      user = 0,
      nice = 0,
      system = 0,
      idle = 0,
      io_wait = 0,
      hardirq = 0,
      softirq = 0,
      count = 0,
    }
    local stat = io.open("/proc/stat", "r")
    assert(stat ~= nil)
    for line in stat:lines() do
      local t = util.splitToArray(line, " ")
      if #t > 0 and string.lower(t[1]) == "cpu" then
        if #t > 1 then
          result.cpu.user = tonumber(t[2])
        end
        if #t > 2 then
          result.cpu.nice = tonumber(t[3])
        end
        if #t > 3 then
          result.cpu.system = tonumber(t[4])
        end
        if #t > 4 then
          result.cpu.idle = tonumber(t[5])
        end
        if #t > 5 then
          result.cpu.io_wait = tonumber(t[6])
        end
        if #t > 6 then
          result.cpu.hardirq = tonumber(t[7])
        end
        if #t > 7 then
          result.cpu.softirq = tonumber(t[8])
        end
      elseif #t > 0 and string.lower(t[1]):match("^cpu%d+$") then
        result.cpu.count = result.cpu.count + 1
      else
        break
      end
    end
    result.cpu.total = result.cpu.user
      + result.cpu.nice
      + result.cpu.system
      + result.cpu.idle
      + result.cpu.io_wait
      + result.cpu.hardirq
      + result.cpu.softirq
    stat:close()
  end

  do
    local meminfo = io.open("/proc/meminfo", "r")
    assert(meminfo ~= nil)
    result.memory = {
      total = 0,
      free = 0,
      available = 0,
    }
    for line in meminfo:lines() do
      local t = util.splitToArray(line, " ")
      if #t >= 2 then
        if string.lower(t[1]) == "memtotal:" then
          local n = tonumber(t[2])
          if n ~= nil then
            result.memory.total = n
          end
        elseif string.lower(t[1]) == "memfree:" then
          local n = tonumber(t[2])
          if n ~= nil then
            result.memory.free = n
          end
        elseif string.lower(t[1]) == "memavailable:" then
          local n = tonumber(t[2])
          if n ~= nil then
            result.memory.available = n
          end
        end
      end
    end
    meminfo:close()
  end

  do
    local iter, dir_obj = lfs.dir("/proc")
    assert(iter ~= nil)
    local count = 0
    for entry in iter, dir_obj do
      if tonumber(entry) ~= nil then
        count = count + 1
      end
    end
    result.processes = {
      count = count,
    }
  end

  do
    result.cpu.average = {}
    local loadavg = io.open("/proc/loadavg", "r")
    assert(loadavg ~= nil)
    local t = util.splitToArray(loadavg:read("*line"), " ")
    for i = 1, math.min(3, #t) do
      table.insert(result.cpu.average, tonumber(t[i]))
    end
    loadavg:close()
  end

  do
    result.uptime = {
      sec = 0,
      monotonic = time.monotonic(),
    }
    local file = io.open("/proc/uptime", "r")
    assert(file ~= nil)
    local t = util.splitToArray(file:read("*line"), " ")
    if #t > 0 then
      result.uptime.sec = tonumber(t[1])
    end
    file:close()
  end

  return result
end

local function readNetworkStats()
  local netdev = io.open("/proc/net/dev", "r")
  assert(netdev ~= nil)
  local interfaces = {}
  local total_rx, total_tx = 0, 0
  for line in netdev:lines() do
    local iface, rest = line:match("^%s*([^:%s]+)%s*:(.*)$")
    if iface and iface ~= "lo" then
      local rx_bytes, tx_bytes
      local idx = 0
      for token in rest:gmatch("%S+") do
        idx = idx + 1
        if idx == 1 then
          rx_bytes = tonumber(token)
        elseif idx == 9 then
          tx_bytes = tonumber(token)
          break
        end
      end
      if rx_bytes and tx_bytes then
        table.insert(interfaces, {
          name = iface,
          rx_bytes = rx_bytes,
          tx_bytes = tx_bytes,
        })
        total_rx = total_rx + rx_bytes
        total_tx = total_tx + tx_bytes
      end
    end
  end
  netdev:close()
  return {
    rx_bytes = total_rx,
    tx_bytes = total_tx,
    interfaces = interfaces,
  }
end

local SystemStat = {
  start_time = time.realtime(),
  start_monotonic_time = time.boottime_or_realtime_coarse(),
  wakeup_count = 0,
  discharge_time = nil,
  discharge_count = 0,
}

function SystemStat:sampleNetwork()
  local net_stat = readNetworkStats()
  local curr = {}
  for _, iface in ipairs(net_stat.interfaces) do
    curr[iface.name] = {
      rx_bytes = iface.rx_bytes,
      tx_bytes = iface.tx_bytes,
    }
  end
  if not self.net_last then
    self.net_last = curr
    return net_stat
  end
  for name, counters in pairs(curr) do
    local prev = self.net_last[name]
    self.net_session.rx_bytes = self.net_session.rx_bytes
      + (
        prev
          and counters.rx_bytes >= prev.rx_bytes
          and counters.rx_bytes - prev.rx_bytes
        or counters.rx_bytes
      )
    self.net_session.tx_bytes = self.net_session.tx_bytes
      + (
        prev
          and counters.tx_bytes >= prev.tx_bytes
          and counters.tx_bytes - prev.tx_bytes
        or counters.tx_bytes
      )
  end
  self.net_last = curr
  return net_stat
end

function SystemStat:init()
  self.net_last = nil
  self.net_session = {
    rx_bytes = 0,
    tx_bytes = 0,
  }
  self:sampleNetwork()

  if Device:isCervantes() or Device:isPocketBook() then
    self.storage_filter = "mmcblk"
  elseif Device:isKobo() then
    self.storage_filter = " /mnt/"
  elseif Device:isKindle() then
    self.storage_filter = "' /mnt/us$'"
  elseif Device:isSDL() then
    self.storage_filter = "/dev/sd"
  end

  -- Account for a start-up mid-charge
  local powerd = Device:getPowerDevice()
  if Device:hasAuxBattery() and powerd:isAuxBatteryConnected() then
    if not powerd:isAuxCharging() or powerd:isAuxCharged() then
      self.discharge_count = self.discharge_count + 1
    end
  else
    if not powerd:isCharging() or powerd:isCharged() then
      self.discharge_count = self.discharge_count + 1
    end
  end
end

function SystemStat:put(p)
  table.insert(self.kv_pairs, p)
end

function SystemStat:putSeparator()
  self.kv_pairs[#self.kv_pairs].separator = true
end

function SystemStat:_koreaderUptime()
  local uptime = time.boottime_or_realtime_coarse() - self.start_monotonic_time
  local suspend = 0
  if Device:canSuspend() then
    suspend = Device.total_suspend_time
  end
  return uptime, suspend
end

function SystemStat:appendCounters()
  self:put({
    gettext("KOReader started at"),
    datetime.secondsToDateTime(time.to_s(self.start_time), nil, true),
  })
  if Device.last_suspend_at then
    self:put({
      "  " .. gettext("Last suspend time"),
      datetime.secondsToDateTime(time.to_s(Device.last_suspend_at), nil, true),
    })
  end
  if Device.last_resume_at then
    self:put({
      "  " .. gettext("Last resume time"),
      datetime.secondsToDateTime(time.to_s(Device.last_resume_at), nil, true),
    })
  end
  local uptime, suspend = self:_koreaderUptime()
  self:put({
    "  " .. gettext("Up time"),
    datetime.secondsToClockDuration("", time.to_s(uptime), false, true),
  })
  if Device:canSuspend() then
    local awake = uptime - suspend
    self:put({
      "  " .. gettext("Time spent awake"),
      datetime.secondsToClockDuration("", time.to_s(awake), false, true)
        .. " ("
        .. Math.round((awake / uptime) * 100)
        .. "%)",
    })
    self:put({
      "  " .. gettext("Time in suspend"),
      datetime.secondsToClockDuration("", time.to_s(suspend), false, true)
        .. " ("
        .. Math.round((suspend / uptime) * 100)
        .. "%)",
    })
  end
  if self.discharge_time then
    self:put({
      "  " .. gettext("Start discharging at"),
      datetime.secondsToDateTime(time.to_s(self.discharge_time), nil, true),
    })
  end
  self:put({
    "  " .. gettext("Runtime"),
    Version:getRuntime(),
  })
  self:put({
    "  " .. gettext("Device model"),
    Device.model,
  })
  self:putSeparator()
  self:put({ gettext("Counters"), "" })
  -- @translators The number of "sleeps", that is the number of times the device has entered standby. This could also be translated as a rendition of a phrase like "entered sleep".
  self:put({
    gettext("  Wake-ups") .. " / " .. gettext("  sleeps"):gsub("^%s+", ""),
    self.wakeup_count,
  })
  self:put({ gettext("  Discharge cycles"), self.discharge_count })
  self:put({
    "  " .. gettext("Scheduled tasks"),
    #require("pluginshare").backgroundJobs,
  })
  self:put({
    "  " .. gettext("Pending network tasks"),
    require("ui/network/networklistener"):countsOfPendingJobs(),
    callback = function()
      local msg = ""
      local c, o = require("ui/network/networklistener"):pendingJobKeys()
      if #c > 0 then
        msg = msg .. gettext("Waiting for network connection")
        for _, k in ipairs(c) do
          msg = msg .. "\n" .. k
        end
      end
      if #o > 0 then
        if msg ~= "" then
          msg = msg .. "\n"
        end
        msg = msg .. gettext("Waiting for internet access")
        for _, k in ipairs(o) do
          msg = msg .. "\n" .. k
        end
      end
      if msg ~= "" then
        UIManager:show(InfoMessage:new({
          text = msg,
        }))
      end
    end,
  })
  local bg_processes = {}
  for _, entry in pairs(ffiUtil.subprocesses) do
    table.insert(bg_processes, entry)
  end
  table.sort(bg_processes, function(a, b)
    return a.pid < b.pid
  end)
  local bg_count = #bg_processes
  local bg_row = {
    "  " .. gettext("Worker processes"),
    bg_count > 0 and T(gettext("%1 (tap to view)"), bg_count) or 0,
  }
  if bg_count > 0 then
    bg_row.callback = function()
      local kv_pairs = {}
      for _, entry in ipairs(bg_processes) do
        local pid = entry.pid
        local cmd = entry.cmd
        table.insert(kv_pairs, {
          string.format("[%d] %s", pid, cmd),
          datetime.secondsToClockDuration(
            "",
            math.max(0, os.time() - entry.start_time),
            false,
            true
          ),
          callback = function()
            local output = entry.output
            local has_output = output ~= ""
            UIManager:show(TextViewer:new({
              title = string.format("[%d] %s", pid, cmd),
              text = has_output and output or gettext("No output."),
              fgcolor = not has_output and Blitbuffer.COLOR_DARK_GRAY or nil,
              text_type = "code",
            }))
          end,
        })
      end
      UIManager:show(KeyValuePage:new({
        title = gettext("Worker processes"),
        kv_pairs = kv_pairs,
      }))
    end
  end
  self:put(bg_row)
  local BookInfoManager =
    package.loaded["plugins/coverbrowser.koplugin/bookinfomanager"]
  if BookInfoManager then
    self:put({
      "  " .. gettext("Indexed files"),
      BookInfoManager:getBookCount(),
    })
  end
end

function SystemStat:awakeSec()
  assert(self.sys_stat ~= nil)
  -- Assume getconf CLK_TCK is 100.
  return self.sys_stat.cpu.total / 100 / self.sys_stat.cpu.count
end

function SystemStat:appendSystemInfo()
  self:put({ gettext("System information"), "" })
  self:put({
    gettext("  Number of processes"),
    self.sys_stat.processes.count,
  })
  self:put({
    "  " .. gettext("Up time"),
    datetime.secondsToClockDuration("", self.sys_stat.uptime.sec, false, true),
  })
  local uptime = self.sys_stat.uptime.sec
  if Device:canSuspend() then
    local awake = self:awakeSec()
    self:put({
      "  " .. gettext("Time spent awake"),
      datetime.secondsToClockDuration("", awake, false, true)
        .. " ("
        .. Math.round((awake / uptime) * 100)
        .. "%)",
    })
  end
  if Device:canSuspend() then
    local suspend = self.sys_stat.uptime.sec - self:awakeSec()
    self:put({
      "  " .. gettext("Time in suspend"),
      datetime.secondsToClockDuration("", suspend, false, true)
        .. " ("
        .. Math.round((suspend / uptime) * 100)
        .. "%)",
    })
  end
  self:put({ "  " .. gettext("CPU"), "" })
  self:put({
    "    " .. gettext("Number of processors"),
    self.sys_stat.cpu.count,
  })
  -- @translators Ticks is a highly technical term. See https://superuser.com/a/101202 The correct translation is likely to simply be "ticks".
  self:put({
    "    " .. gettext("Total ticks (million)"),
    string.format("%.2f", self.sys_stat.cpu.total * (1 / 1000000)),
  })
  -- @translators Ticks is a highly technical term. See https://superuser.com/a/101202 The correct translation is likely to simply be "ticks".
  self:put({
    "    " .. gettext("Idle ticks (million)"),
    string.format("%.2f", self.sys_stat.cpu.idle * (1 / 1000000)),
  })
  if #self.sys_stat.cpu.average > 0 then
    self:put({
      "    " .. gettext("1-min system workload"),
      string.format("%.2f%%", self.sys_stat.cpu.average[1] * 100),
    })
  end
  if #self.sys_stat.cpu.average > 1 then
    self:put({
      "    " .. gettext("5-min system workload"),
      string.format("%.2f%%", self.sys_stat.cpu.average[2] * 100),
    })
  end
  if #self.sys_stat.cpu.average > 2 then
    self:put({
      "    " .. gettext("15-min system workload"),
      string.format("%.2f%%", self.sys_stat.cpu.average[3] * 100),
    })
  end
  self:put({
    "    " .. gettext("Usage % during awake"),
    string.format(
      "%.2f",
      (1 - self.sys_stat.cpu.idle / self.sys_stat.cpu.total) * 100
    ),
  })
  self:put({
    "    " .. gettext("Usage % since boot"),
    string.format(
      "%.2f",
      (1 - self.sys_stat.cpu.idle / self.sys_stat.cpu.total)
        * 100
        * self:awakeSec()
        / self.sys_stat.uptime.sec
    ),
  })
  self:put({ "  " .. gettext("Memory (MB)"), "" })
  self:put({
    "    " .. gettext("Total"),
    string.format("%.2f", self.sys_stat.memory.total / 1024),
  })
  self:put({
    "    " .. gettext("Free"),
    string.format("%.2f", self.sys_stat.memory.free / 1024),
  })
  self:put({
    "    " .. gettext("Available"),
    string.format("%.2f", self.sys_stat.memory.available / 1024),
  })
  local active_ifaces = {}
  for _, iface in ipairs(self.sys_stat.network.interfaces) do
    if iface.rx_bytes > 0 or iface.tx_bytes > 0 then
      table.insert(active_ifaces, iface)
    end
  end
  local show_interfaces
  if #active_ifaces > 1 then
    table.sort(active_ifaces, function(a, b)
      return a.name < b.name
    end)
    show_interfaces = function()
      local kv_pairs = {}
      for _, iface in ipairs(active_ifaces) do
        table.insert(kv_pairs, {
          T(gettext("%1 Rx"), iface.name),
          util.getFriendlySize(iface.rx_bytes),
        })
        table.insert(kv_pairs, {
          T(gettext("%1 Tx"), iface.name),
          util.getFriendlySize(iface.tx_bytes),
        })
      end
      UIManager:show(KeyValuePage:new({
        title = gettext("Network interfaces"),
        kv_pairs = kv_pairs,
      }))
    end
  end
  self:put({
    "  " .. gettext("Network"),
    show_interfaces and T(gettext("%1 (tap to view)"), #active_ifaces)
      or (#active_ifaces == 1 and active_ifaces[1].name or ""),
    callback = show_interfaces,
  })
  self:put({
    "    " .. gettext("Rx since boot"),
    util.getFriendlySize(self.sys_stat.network.rx_bytes),
  })
  self:put({
    "    " .. gettext("Tx since boot"),
    util.getFriendlySize(self.sys_stat.network.tx_bytes),
  })
  self:put({
    "    " .. gettext("Rx since start"),
    util.getFriendlySize(self.net_session.rx_bytes),
  })
  self:put({
    "    " .. gettext("Tx since start"),
    util.getFriendlySize(self.net_session.tx_bytes),
  })
  self:appendBatteryInfo()
end

function SystemStat:appendBatteryInfo()
  if not Device:hasBattery() then
    return
  end

  local powerd = Device:getPowerDevice()
  local rows = {}
  local function addRow(label, value)
    if value ~= nil then
      table.insert(rows, { "    " .. label, value })
    end
  end

  local function formatMah(mah)
    return mah and string.format("%d mAh", Math.round(mah)) or nil
  end
  local function formatCurrentMa(ma)
    return ma and string.format("%.1f mA", math.abs(ma) < 0.05 and 0 or ma)
      or nil
  end
  local function formatVoltageV(v)
    return v and string.format("%.2f V", v) or nil
  end
  local function formatDuration(secs)
    return secs and datetime.secondsToClockDuration("", secs, false, true)
      or nil
  end

  local cap = powerd:readBatteryCapacityOrNil()
  local design_mah = powerd:readBatteryChargeFullDesignMahOrNil()
  local full_mah = powerd:readBatteryChargeFullMahOrNil()
  local full_str = formatMah(full_mah)
  if full_str and design_mah and design_mah > 0 then
    full_str = full_str
      .. " ("
      .. Math.round((full_mah / design_mah) * 100)
      .. "%)"
  end
  local temp_c = powerd:readBatteryTempCOrNil()
  local cycles = powerd:readBatteryCycleCountOrNil()

  addRow(gettext("Status"), powerd:readBatteryStatusOrNil())
  addRow(gettext("Charge type"), powerd:readBatteryChargeTypeOrNil())
  addRow(gettext("Level"), cap and string.format("%d%%", cap) or nil)
  addRow(gettext("Designed full capacity"), formatMah(design_mah))
  addRow(gettext("Current full capacity"), full_str)
  addRow(
    gettext("Current capacity"),
    formatMah(powerd:readBatteryChargeNowMahOrNil())
  )
  -- @translators Electric current (in milliamperes)
  addRow(
    gettext("Current"),
    formatCurrentMa(powerd:readBatteryCurrentMaOrNil())
  )
  addRow(
    gettext("Average current"),
    formatCurrentMa(powerd:readBatteryCurrentAvgMaOrNil())
  )
  addRow(
    gettext("Max current"),
    formatCurrentMa(powerd:readBatteryCurrentMaxMaOrNil())
  )
  addRow(gettext("Voltage"), formatVoltageV(powerd:readBatteryVoltageVOrNil()))
  addRow(
    gettext("Average voltage"),
    formatVoltageV(powerd:readBatteryVoltageAvgVOrNil())
  )
  addRow(
    gettext("Max voltage"),
    formatVoltageV(powerd:readBatteryVoltageMaxVOrNil())
  )
  addRow(
    gettext("Min voltage"),
    formatVoltageV(powerd:readBatteryVoltageMinVOrNil())
  )
  addRow(
    gettext("Temperature"),
    temp_c and string.format("%.1f °C", temp_c) or nil
  )
  addRow(
    gettext("Time to empty"),
    formatDuration(powerd:readBatteryTimeToEmptySecOrNil())
  )
  addRow(
    gettext("Time to full"),
    formatDuration(powerd:readBatteryTimeToFullSecOrNil())
  )
  addRow(gettext("Health"), powerd:readBatteryHealthOrNil())
  addRow(gettext("Cycle count"), cycles and tostring(cycles) or nil)
  addRow(gettext("Technology"), powerd:readBatteryTechnologyOrNil())

  if #rows == 0 then
    return
  end

  self:put({ "  " .. gettext("Battery (kernel; may differ from UI)"), "" })
  for _, row in ipairs(rows) do
    self:put(row)
  end
end

function SystemStat:appendProcessInfo()
  local stat = io.open("/proc/self/stat", "r")
  assert(stat ~= nil)

  local t = util.splitToArray(stat:read("*line"), " ")
  stat:close()

  local n1, n2

  if #t == 0 then
    return
  end
  self:put({ gettext("Process"), "" })

  self:put({ gettext("  ID"), t[1] })

  if #t < 14 then
    return
  end
  n1 = tonumber(t[14])
  if n1 ~= nil then
    for i = 15, 17 do
      n2 = tonumber(t[i])
      if n2 ~= nil then
        n1 = n1 + n2
      end
    end
    -- Fairly hard for reader.lua to use so much processor resources, do not
    -- change the unit to millions.
    self:put({ "  " .. gettext("Total ticks"), n1 })
    if self.sys_stat.cpu ~= nil and self.sys_stat.cpu.total ~= nil then
      assert(self.sys_stat.cpu.total > 0) -- Impossible to be 0.
      local uptime, suspend = self:_koreaderUptime()
      local koreader_awake = uptime - suspend
      assert(koreader_awake > 0 and self.sys_stat.uptime.monotonic > 0)
      self:put({
        gettext("  Processor usage %"),
        string.format(
          "%.2f",
          n1
            / (self.sys_stat.cpu.total * (koreader_awake / self.sys_stat.uptime.monotonic))
            * 100
        ),
      })
    end
  end

  if #t < 19 then
    return
  end
  self:put({ "  " .. gettext("Priority / nice"), t[18] .. " / " .. t[19] })

  if #t < 20 then
    return
  end
  n1 = tonumber(t[20])
  if n1 ~= nil then
    self:put({ gettext("  Threads"), tostring(n1) })
  end

  if #t < 23 then
    return
  end
  n1 = tonumber(t[23])
  if n1 ~= nil then
    self:put({
      gettext("  Virtual memory (MB)"),
      string.format("%.2f", n1 / 1024 / 1024),
    })
  end

  if #t < 24 then
    return
  end
  n1 = tonumber(t[24])
  if n1 ~= nil then
    self:put({ gettext("  RAM usage (MB)"), string.format("%.2f", n1 / 256) })
  end
end

function SystemStat:appendStorageInfo()
  if self.storage_filter == nil then
    return
  end

  local std_out = io.popen(
    "df -h | sed -r 's/ +/ /g' | grep "
      .. self.storage_filter
      .. " | cut -d' ' -f 2,4,5,6"
  )
  assert(std_out ~= nil)

  self:put({ gettext("Storage information"), "" })
  for line in std_out:lines() do
    local t = util.splitToArray(line, " ")
    if #t ~= 4 then
      self:put({ gettext("  Unexpected"), line })
    else
      self:put({ gettext("  Mount point"), t[4] })
      self:put({ gettext("  Available"), t[2] })
      self:put({ gettext("  Total"), t[1] })
      self:put({ gettext("  Used percentage"), t[3] })
    end
  end
  std_out:close()
end

function SystemStat:onResume()
  self.wakeup_count = self.wakeup_count + 1
  self:sampleNetwork()
end

function SystemStat:onNotCharging()
  self.discharge_time = time.realtime()
  self.discharge_count = self.discharge_count + 1
end

function SystemStat:_collectStatistics()
  self.kv_pairs = {}
  self.sys_stat = systemInfo()
  self.sys_stat.network = self:sampleNetwork()
  self:appendCounters()
  self:putSeparator()
  self:appendProcessInfo()
  self:putSeparator()
  self:appendStorageInfo()
  self:putSeparator()
  self:appendSystemInfo()
  self:putSeparator()
  self:put({
    gettext("Tap to refresh."),
    "",
    callback = function(kv_page)
      assert(kv_page ~= nil)
      kv_page:setKvPairs(self:_collectStatistics())
    end,
  })
  return self.kv_pairs
end

function SystemStat:showStatistics()
  UIManager:show(KeyValuePage:new({
    title = gettext("System statistics"),
    kv_pairs = self:_collectStatistics(),
  }))
end

SystemStat:init()

local SystemStatWidget = WidgetContainer:extend({
  name = "systemstat",
})

function SystemStatWidget:onDispatcherRegisterActions()
  Dispatcher:registerAction("system_statistics", {
    category = "none",
    event = "ShowSysStatistics",
    title = gettext("System statistics"),
    device = true,
    separator = true,
  })
end

function SystemStatWidget:init()
  self:onDispatcherRegisterActions()
  self.ui.menu:registerToMainMenu(self)
end

function SystemStatWidget:addToMainMenu(menu_items)
  menu_items.system_statistics = {
    text = gettext("System statistics"),
    callback = function()
      SystemStat:showStatistics()
    end,
  }
end

function SystemStatWidget:onShowSysStatistics()
  SystemStat:showStatistics()
end

function SystemStatWidget:onSuspend()
  SystemStat:sampleNetwork()
end

function SystemStatWidget:onResume()
  SystemStat:onResume()
end

function SystemStatWidget:onNotCharging()
  SystemStat:onNotCharging()
end

function SystemStatWidget:onNetworkDisconnecting()
  SystemStat:sampleNetwork()
end

function SystemStatWidget:onNetworkDisconnected()
  SystemStat:sampleNetwork()
end

return SystemStatWidget
