local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LuaSettings = require("luasettings")
local PowerD = Device:getPowerDevice()
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local datetime = require("datetime")
local dbg = require("dbg")
local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local T = require("ffi/util").template

local State = {}

function State:new(o)
  o = o or {}
  setmetatable(o, self)
  self.__index = self
  if o.percentage == nil or o.timestamp == nil then
    o.percentage = PowerD:getCapacityHW()
    o.timestamp = time.boottime_or_realtime_coarse()
  end
  return o
end

local Usage = {}
local INDENTATION = "   " -- Three spaces.

function Usage:new(o)
  o = LuaSettings.checkSchema(o, { percentage = 0, time = 0 })
  setmetatable(o, self)
  self.__index = self
  return o
end

function Usage:isEmpty()
  return self.time < time.s(30) and self.percentage == 0
end

function Usage:append(state)
  local curr = State:new()
  self.percentage = self.percentage
    + math.abs(state.percentage - curr.percentage)
  self.time = self.time + curr.timestamp - state.timestamp
end

function Usage:percentageRate()
  if self.time == 0 then
    return 0
  else
    return self.percentage / time.to_s(self.time)
  end
end

function Usage:percentageRatePerHour()
  return self:percentageRate() * 3600
end

function Usage:remainingTime()
  if self:percentageRate() == 0 then
    return "N/A"
  end
  local curr = State:new()
  return curr.percentage / self:percentageRate()
end

function Usage:chargingTime()
  if self:percentageRate() == 0 then
    return "N/A"
  end
  local curr = State:new()
  return math.abs(curr.percentage - 100) / self:percentageRate()
end

local function shorten(number)
  if number == "N/A" then
    return gettext("N/A")
  end
  return string.format("%.2f%%", number)
end

local function duration(number)
  local duration_fmt = G_named_settings.duration_format()
  return type(number) ~= "number" and number
    or datetime.secondsToClockDuration(duration_fmt, number, true, true)
end

function Usage:dump(kv_pairs, id)
  local name = id or gettext("Consumed:")
  table.insert(
    kv_pairs,
    { INDENTATION .. gettext("Total time:"), duration(time.to_s(self.time)) }
  )
  table.insert(kv_pairs, { INDENTATION .. name, shorten(self.percentage), "%" })
  table.insert(kv_pairs, {
    INDENTATION .. gettext("Change per hour:"),
    shorten(self:percentageRatePerHour()),
  })
end

function Usage:dumpRemaining(kv_pairs)
  table.insert(kv_pairs, {
    INDENTATION .. gettext("Estimated remaining time:"),
    duration(self:remainingTime()),
  })
end

function Usage:dumpCharging(kv_pairs)
  table.insert(kv_pairs, {
    INDENTATION .. gettext("Estimated time for charging:"),
    duration(self:chargingTime()),
  })
end

local BatteryStat = {
  settings = LuaSettings:open(
    DataStorage:getSettingsDir() .. "/battery_stats.lua"
  ),
  dump_file = DataStorage:getFullDataDir() .. "/batterystat.log",
  kv_page = nil,
}

function BatteryStat:init()
  self.awake = Usage:new(self.settings:readTableRef("awake"))
  self.sleeping = Usage:new(self.settings:readTableRef("sleeping"))
  self.charging = Usage:new(self.settings:readTableRef("charging"))
  self.discharging = Usage:new(self.settings:readTableRef("discharging"))

  -- Note: these fields are not the "real" timestamp and battery usage, but
  -- the unaccumulated values.
  self.awake_state = State:new()
  self.charging_state = State:new()

  -- Whether the device was suspending before current timestamp.
  self.was_suspending = false
  -- Whether the device was charging before current timestamp.
  self.was_charging = PowerD:isCharging()
  if self.was_charging then
    self:reset(true, false, "init: charging")
  end
  -- Check if the battery was charging when KO was turned off.
  local battery_before_off = self.settings:readTableRef("awake_state")
  if
    battery_before_off
    and type(battery_before_off.percentage) == "number"
    and self.awake_state.percentage > battery_before_off.percentage
  then
    self:reset(false, true, "init: charged while off")
  end
end

function BatteryStat:onFlushSettings()
  self.settings:reset({
    charging = self.charging,
    discharging = self.discharging,
    awake = self.awake,
    sleeping = self.sleeping,
    charging_state = self.charging_state,
    awake_state = self.awake_state,
  })
  self.settings:flush()
end

function BatteryStat:accumulate()
  if self.was_suspending and not self.was_charging then
    -- Suspending to awake.
    self.sleeping:append(self.awake_state)
  elseif not self.was_suspending and not self.was_charging then
    -- Awake to suspending, time between self.awake_state and now should belong to awake.
    self.awake:append(self.awake_state)
  end
  if self.was_charging then
    -- Decharging to charging.
    self.charging:append(self.charging_state)
  else
    self.discharging:append(self.charging_state)
  end
  self.awake_state = State:new()
  self.charging_state = State:new()
end

function BatteryStat:dumpOrLog(content)
  local file = io.open(self.dump_file, "a")
  if file then
    file:write(content .. "\n")
    file:close()
  else
    logger.warn("Failed to dump output ", content, " into ", self.dump_file)
  end
end

function BatteryStat:onSuspend()
  if not self.was_suspending then
    self:accumulate()
  end
  self.was_suspending = true
end

function BatteryStat:onResume()
  if self.was_suspending then
    self:accumulate()
  end
  self.was_suspending = false
end

function BatteryStat:onCharging()
  if not self.was_charging then
    self:accumulate()
    self:reset(true, false, "onCharging")
  end
  self.was_charging = true
end

function BatteryStat:onNotCharging()
  if self.was_charging then
    self:accumulate()
    self:reset(false, true, "onNotCharging")
  end
  self.was_charging = false
end

function BatteryStat:showStatistics()
  local function askResetData()
    UIManager:show(ConfirmBox:new({
      text = gettext("Are you sure that you want to clear battery statistics?"),
      ok_text = gettext("Clear"),
      ok_callback = function()
        self:reset(true, true, "manual reset", true)
        self.charging_state = State:new()
        self.awake_state = State:new()
        dbg.dassert(self.kv_page ~= nil)
        UIManager:close(self.kv_page)
        self:showStatistics()
      end,
    }))
  end

  self:accumulate()
  local kv_pairs = self:dump()
  kv_pairs[#kv_pairs].separator = true
  table.insert(kv_pairs, {
    gettext("Tap to reset the data."),
    "",
    callback = function()
      UIManager:setDirty(self.kv_page, "fast")
      UIManager:scheduleIn(0.1, askResetData)
    end,
  })
  if lfs.attributes(self.dump_file, "mode") == "file" then
    table.insert(kv_pairs, {
      gettext("Tap to open batterystat.log."),
      "",
      callback = function()
        UIManager:close(self.kv_page)
        require("apps/reader/readerui"):showReader(self.dump_file)
      end,
    })
  end
  if Device:canRestart() and (Device:isKindle() or Device:isKobo()) then
    assert(
      lfs.attributes("./tools/run_battery_calibrate.sh", "mode") == "file"
    )
    table.insert(kv_pairs, {
      gettext("Tap to recalibrate battery."),
      "",
      callback = function()
        UIManager:show(ConfirmBox:new({
          text = gettext(
            "KOReader will close and run a dedicated tool to drain the battery as fast as possible (with the frontlight off) until the device powers itself off. During calibration, it will also estimate the battery capacity from the current drain, voltage, and battery percentage; this estimate may differ from the value reported by the hardware fuel gauge. Afterward, charge the device uninterrupted to 100% — it may take longer than usual, and this adds a full discharge cycle of battery wear. Continue?"
          ),
          ok_text = gettext("Continue"),
          ok_callback = function()
            UIManager:broadcastEvent(Event:new("Restart", 91))
          end,
        }))
      end,
    })
  end
  self.kv_page = KeyValuePage:new({
    title = T(
      gettext("Battery statistics (now %1%)"),
      self.awake_state.percentage
    ),
    kv_pairs = kv_pairs,
  })
  UIManager:show(self.kv_page)
end

function BatteryStat:reset(withCharging, withDischarging, reason, forceReset)
  self:dumpToText(reason)
  if G_defaults:isTrue("BATTERY_STAT_DO_NOT_RESET") and not forceReset then
    return
  end
  self.awake = Usage:new()
  self.sleeping = Usage:new()

  if withCharging then
    self.charging = Usage:new()
  end
  if withDischarging then
    self.discharging = Usage:new()
  end
  self.awake_state = State:new()
end

function BatteryStat:dumpToText(reason)
  assert(type(reason) == "string" and reason ~= "")
  if G_defaults:isTrue("BATTERY_STAT_DO_NOT_DUMP") then
    return
  end
  if
    self.awake:isEmpty()
    and self.sleeping:isEmpty()
    and self.charging:isEmpty()
    and self.discharging:isEmpty()
  then
    return
  end
  local kv_pairs = self:dump()
  local content = T(gettext("Dump at %1"), os.date("%c")) .. " (" .. reason .. ")"
  for _, pair in ipairs(kv_pairs) do
    content = content .. "\n" .. pair[1]
    if pair[2] ~= nil and pair[2] ~= "" then
      content = content .. "\t" .. pair[2]
    end
  end
  self:dumpOrLog(content .. "\n-=-=-=-=-=-\n")
end

function BatteryStat:dump()
  local kv_pairs = {}
  table.insert(kv_pairs, { gettext("Awake since last charge"), "" })
  self.awake:dump(kv_pairs)
  self.awake:dumpRemaining(kv_pairs)
  table.insert(kv_pairs, { gettext("Sleeping since last charge"), "" })
  self.sleeping:dump(kv_pairs)
  self.sleeping:dumpRemaining(kv_pairs)
  table.insert(kv_pairs, { gettext("During last charge"), "" })
  self.charging:dump(kv_pairs, gettext("Charged:"))
  self.charging:dumpCharging(kv_pairs)
  table.insert(kv_pairs, { gettext("Since last charge"), "" })
  self.discharging:dump(kv_pairs)
  self.discharging:dumpRemaining(kv_pairs)
  return kv_pairs
end

BatteryStat:init()

local BatteryStatWidget = WidgetContainer:extend({
  name = "batterystat",
})

function BatteryStatWidget:onDispatcherRegisterActions()
  Dispatcher:registerAction("battery_statistics", {
    category = "none",
    event = "ShowBatteryStatistics",
    title = gettext("Battery statistics"),
    device = true,
    separator = true,
  })
end

function BatteryStatWidget:init()
  self:onDispatcherRegisterActions()
  self.ui.menu:registerToMainMenu(self)
end

function BatteryStatWidget:addToMainMenu(menu_items)
  menu_items.battery_statistics = {
    text = gettext("Battery statistics"),
    keep_menu_open = true,
    callback = function()
      BatteryStat:showStatistics()
    end,
  }
end

function BatteryStatWidget:onShowBatteryStatistics()
  BatteryStat:showStatistics()
end

function BatteryStatWidget:onFlushSettings()
  BatteryStat:onFlushSettings()
end

function BatteryStatWidget:onSuspend()
  BatteryStat:onSuspend()
end

function BatteryStatWidget:onResume()
  BatteryStat:onResume()
end

function BatteryStatWidget:onCharging()
  BatteryStat:onCharging()
end

function BatteryStatWidget:onNotCharging()
  BatteryStat:onNotCharging()
end

-- Test only
function BatteryStatWidget:stat()
  return BatteryStat
end

return BatteryStatWidget
