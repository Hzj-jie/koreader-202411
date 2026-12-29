local Event = require("ui/event")
local Math = require("optmath")
local datetime = require("datetime")
local gettext = require("gettext")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")

local UIManager
local notification

local BasePowerD = {
  fl_min = 0, -- min frontlight intensity
  fl_max = 10, -- max frontlight intensity
  fl_intensity = nil, -- frontlight intensity
  fl_warmth_min = 0, -- min warmth level
  fl_warmth_max = 100, -- max warmth level
  fl_warmth = nil, -- warmth level
  batt_capacity = 0, -- battery capacity
  aux_batt_capacity = 0, -- auxiliary battery capacity
  battery_sysfs = nil, -- path to Linux power_supply battery sysfs directory
  charger_sysfs = nil, -- optional override path for charger power_supply sysfs status
  battery_sysfs_units = {
    charge_scale = 1000, -- raw sysfs units per 1 mAh for charge_full / charge_now
    design_charge_scale = 1000, -- raw sysfs units per 1 mAh for charge_full_design (false suppresses invalid kernel values)
    current_scale = 1000, -- raw sysfs units per 1 mA for current_now / current_avg / current_max
    voltage_scale = 1000000, -- raw sysfs units per 1 V for voltage_*
    temp_unit = "deci_c", -- "deci_c" for standard 0.1 °C, "c" for integer °C, "f" for integer °F
    time_unit = "s", -- "s" for standard seconds, "m" for minutes
  },
  device = nil, -- device object

  last_capacity_pull_time = time.s(-61), -- timestamp of last pull
  last_aux_capacity_pull_time = time.s(-61), -- timestamp of last pull

  is_fl_on = false, -- whether the frontlight is on
  fl_was_on = nil, -- whether the frontlight *was* on before suspend
  last_suspend_boottime = nil, -- boottime timestamp when suspend started
}

function BasePowerD:new(o)
  o = o or {}
  setmetatable(o, self)
  self.__index = self
  assert(o.fl_min < o.fl_max)
  if o.init then
    o:init()
  end
  if o.device and o.device:hasFrontlight() then
    o.fl_intensity = o:frontlightIntensityHW()
    o:_decideFrontlightState()
    o:updateResumeFrontlightState()
  end
  --- @note: Post-init, as the min/max values may be computed at runtime on some platforms
  assert(o.fl_warmth_min < o.fl_warmth_max)
  -- For historical reasons, the *public* PowerD warmth API always expects warmth to be in the [0...100] range...
  self.warmth_scale = 100 / o.fl_warmth_max
  --- @note: Some platforms cannot actually read fl/warmth level from the HW,
  --         in which case the implementation should just return self.fl_warmth (c.f., kobo).
  if o.device and o.device:hasNaturalLight() then
    o.fl_warmth = o:frontlightWarmthHW()
  end
  return o
end

function BasePowerD:init() end
--- @note: This should *always* call self:_decideFrontlightState() in its coda (unless you have a custom isFrontlightOn implementation)!
function BasePowerD:setIntensityHW(_intensity)
  self:_decideFrontlightState()
end
--- @note: Unlike the "public" setWarmth, this one takes a value in the *native* scale!
function BasePowerD:setWarmthHW(_warmth) end
function BasePowerD:getCapacityHW()
  return self.battery_sysfs and self:readBatteryCapacity() or 0
end
function BasePowerD:getAuxCapacityHW()
  return 0
end
function BasePowerD:isAuxBatteryConnectedHW()
  return false
end
--- @note: Should ideally return true as long as the device is plugged in, even once the battery is full...
function BasePowerD:isChargingHW()
  return false
end
--- @note: ...at which point this should start returning true (i.e., plugged in & fully charged).
function BasePowerD:isChargedHW()
  return false
end
function BasePowerD:isAuxChargingHW()
  return false
end
function BasePowerD:isAuxChargedHW()
  return false
end
function BasePowerD:frontlightIntensityHW()
  return 0
end
function BasePowerD:isFrontlightOnHW()
  return self.fl_intensity > self.fl_min
end
--- @note: done_callback is used to display Notifications,
---        some implementations *may* need to handle it themselves because of timing constraints,
---        in which case they should return *true* here, so that the public API knows not to consume the callback early.
function BasePowerD:turnOffFrontlightHW(_done_callback)
  self:setIntensityHW(self.fl_min)

  -- Nothing fancy required, so we leave done_callback handling to the public API
  return false
end
function BasePowerD:turnOnFrontlightHW(_done_callback)
  --- @fixme: what if fl_intensity == fl_min (c.f., kindle)?
  self:setIntensityHW(self.fl_intensity)

  return false
end
function BasePowerD:frontlightWarmthHW()
  return 0
end
-- Anything that needs to be done before doing a real hardware suspend.
-- (Such as turning the front light off).
function BasePowerD:beforeSuspendHW() end
-- Anything that needs to be done after doing a real hardware resume.
-- (Such as restoring front light state).
function BasePowerD:afterResumeHW() end

local function closeNotification()
  if notification then
    UIManager:closeIfShown(notification)
    notification = nil
  end
end

local function showNotification(text)
  closeNotification()
  notification = require("ui/widget/notification"):new({
    text = text,
  })
  UIManager:show(notification)
  UIManager:forceRepaint()
end

function BasePowerD:initSuspend()
  showNotification(gettext("Sleeping"))
end

function BasePowerD:initWakeup()
  showNotification(gettext("Waking up"))
end

-- The common operations that should be performed before suspending the device.
function BasePowerD:beforeSuspend()
  closeNotification()
  UIManager:flushSettings()
  UIManager:broadcastEvent("Suspend")
  self.device.last_suspend_at = time.realtime()
  self.last_suspend_boottime = time.boottime_or_realtime()
  -- Disable key repeat to avoid useless chatter (especially where Sleep Covers are concerned...)
  self.device:disableKeyRepeat()
  self:beforeSuspendHW()
end

-- The common operations that should be performed after resuming the device.
function BasePowerD:afterResume()
  closeNotification()
  -- MONOTONIC doesn't tick during suspend,
  -- invalidate the last battery capacity pull time so that we get up to date data immediately.
  self:invalidateCapacityCache()
  self:afterResumeHW()

  -- Restore key repeat if it's not disabled
  if G_reader_settings:nilOrFalse("input_no_key_repeat") then
    self.device:restoreKeyRepeat()
  end

  self.device.last_resume_at = time.realtime()
  if self.last_suspend_boottime then
    self.device.total_suspend_time = self.device.total_suspend_time
      + math.max(0, time.boottime_or_realtime() - self.last_suspend_boottime)
    self.last_suspend_boottime = nil
  end
  -- This is a hacky way to ensure the resume can be treated as an input.
  -- Ideally UIManager should understand the Resume event, but it needs to check every single
  -- event being processed.
  UIManager:updateLastUserActionTime()
  UIManager:broadcastEvent("Resume")
end

-- Update our UIManager reference once it's ready
function BasePowerD:UIManagerReady(uimgr)
  -- Our own ref
  UIManager = uimgr
  -- Let implementations do the same thing, too
  self:UIManagerReadyHW(uimgr)
end
-- Ditto, but for implementations
function BasePowerD:UIManagerReadyHW(_uimgr) end

function BasePowerD:isFrontlightOn()
  return self.is_fl_on
end

function BasePowerD:_decideFrontlightState()
  assert(self.device:hasFrontlight())
  self.is_fl_on = self:isFrontlightOnHW()
end

-- Separate from _decideFrontlightState, as this is only called by *interactive* codepaths
function BasePowerD:updateResumeFrontlightState()
  self.fl_was_on = self:isFrontlightOn()
end

function BasePowerD:isFrontlightOff()
  return not self:isFrontlightOn()
end

function BasePowerD:frontlightIntensity()
  if not self.device:hasFrontlight() then
    return 0
  end
  if self:isFrontlightOff() then
    return 0
  end
  --- @note: We assume that nothing other than us will set the frontlight level,
  ---        so we only actually query the HW during initialization.
  ---        (Also, some platforms do not actually have any way of querying the HW).
  return self.fl_intensity
end

function BasePowerD:toggleFrontlight(done_callback)
  if not self.device:hasFrontlight() then
    return false
  end
  if self:isFrontlightOn() then
    return self:turnOffFrontlight(done_callback)
  else
    return self:turnOnFrontlight(done_callback)
  end
end

function BasePowerD:turnOffFrontlight(done_callback)
  if not self.device:hasFrontlight() then
    return
  end
  if self:isFrontlightOff() then
    return false
  end
  local cb_handled = self:turnOffFrontlightHW(done_callback)
  self.is_fl_on = false
  self:stateChanged()
  if not cb_handled and done_callback then
    done_callback()
  end
  return true
end

function BasePowerD:turnOnFrontlight(done_callback)
  if not self.device:hasFrontlight() then
    return
  end
  if self:isFrontlightOn() then
    return false
  end
  -- It seems very wrong, but if it's expected to turn "on" the frontlight, at
  -- least set the intensity to fl_min + 1 to make it "on".
  if self.fl_intensity == self.fl_min then
    self.fl_intensity = self.fl_min + 1
  end
  local cb_handled = self:turnOnFrontlightHW(done_callback)
  self.is_fl_on = true
  self:stateChanged()
  if not cb_handled and done_callback then
    done_callback()
  end
  return true
end

function BasePowerD:frontlightWarmth()
  if not self.device:hasNaturalLight() then
    return 0
  end
  --- @note: No live query, much like frontlightIntensity
  return self.fl_warmth
end

function BasePowerD:unchecked_read_int_file(file)
  local fd = io.open(file, "r")
  if fd then
    local int = fd:read("*number")
    fd:close()
    return int
  else
    return nil
  end
end

function BasePowerD:read_int_file(file)
  return self:unchecked_read_int_file(file) or 0
end

function BasePowerD:unchecked_read_str_file(file)
  local fd = io.open(file, "r")
  if fd then
    local str = fd:read("*line")
    fd:close()
    if str then
      str = util.trim(str)
      if str ~= "" then
        return str
      end
    end
  end
  return nil
end

function BasePowerD:read_str_file(file)
  return self:unchecked_read_str_file(file) or ""
end

function BasePowerD:_battSysfsDirOrNil(attr)
  local dir = (attr == "status" and self.charger_sysfs) or self.battery_sysfs
  if not dir then
    return nil
  end
  assert(
    util.directoryExists(dir),
    "battery sysfs directory does not exist: " .. dir
  )
  return dir
end

function BasePowerD:_resolveSysfsAttrFile(attr)
  local dir = self:_battSysfsDirOrNil(attr)
  assert(dir, "battery sysfs directory is not configured")
  local path = dir .. "/" .. attr
  assert(util.fileExists(path), "battery sysfs file does not exist: " .. path)
  return path
end

--- Read the battery sysfs `capacity` integer attribute.
function BasePowerD:readBatteryCapacity()
  return self:read_int_file(self:_resolveSysfsAttrFile("capacity"))
end

--- Read the trimmed battery or charger sysfs `status` string attribute.
function BasePowerD:readBatteryStatus()
  return self:read_str_file(self:_resolveSysfsAttrFile("status"))
end

function BasePowerD:_readBattSysfsIntOrNil(attr)
  local dir = self:_battSysfsDirOrNil(attr)
  return dir and self:unchecked_read_int_file(dir .. "/" .. attr) or nil
end

function BasePowerD:_readBattSysfsStrOrNil(attr)
  local dir = self:_battSysfsDirOrNil(attr)
  return dir and self:unchecked_read_str_file(dir .. "/" .. attr) or nil
end

function BasePowerD:_battSysfsUnit(key)
  assert(
    BasePowerD.battery_sysfs_units[key] ~= nil,
    "unknown battery_sysfs_units key: " .. tostring(key)
  )
  if self.battery_sysfs_units and self.battery_sysfs_units[key] ~= nil then
    return self.battery_sysfs_units[key]
  end
  return BasePowerD.battery_sysfs_units[key]
end

function BasePowerD:_formatMah(mah)
  return string.format("%d mAh", Math.round(mah))
end

function BasePowerD:_formatCurrentMa(ma)
  return string.format("%.1f mA", math.abs(ma) < 0.05 and 0 or ma)
end

function BasePowerD:_formatVoltageV(v)
  return string.format("%.2f V", v)
end

function BasePowerD:_readBattSysfsScaledOrNil(attr, scale_key)
  local scale = self:_battSysfsUnit(scale_key)
  if not scale then
    return nil
  end
  local v = self:_readBattSysfsIntOrNil(attr)
  return v and (v / scale) or nil
end

function BasePowerD:_readBattSysfsDurationStrOrNil(attr)
  local v = self:_readBattSysfsIntOrNil(attr)
  if not v or v <= 0 then
    return nil
  end
  local unit = self:_battSysfsUnit("time_unit")
  local seconds
  if unit == "m" then
    seconds = v * 60
  else
    assert(unit == "s", "unsupported time_unit: " .. tostring(unit))
    seconds = v
  end
  -- Reject 16-bit N/A sentinels: 0xffff minutes on Oasis (0xffff * 60 s) and
  -- 3932100 s reported by Kobo ricoh619 drivers.
  if seconds >= 0xffff * 60 then
    return nil
  end
  return datetime.secondsToClockDuration("", seconds, false, true)
end

--- Read numeric battery `charge_full_design` in mAh, or nil if unset/absent/suppressed.
function BasePowerD:readBatteryChargeFullDesignMahOrNil()
  return self:_readBattSysfsScaledOrNil(
    "charge_full_design",
    "design_charge_scale"
  )
end

--- Read numeric battery `charge_full` in mAh, or nil if unset/absent.
function BasePowerD:readBatteryChargeFullMahOrNil()
  return self:_readBattSysfsScaledOrNil("charge_full", "charge_scale")
end

--- Read numeric battery `current_now` in mA, or nil if unset/absent.
function BasePowerD:readBatteryCurrentMaOrNil()
  return self:_readBattSysfsScaledOrNil("current_now", "current_scale")
end

--- Read numeric battery `current_avg` in mA, or nil if unset/absent.
function BasePowerD:readBatteryCurrentAvgMaOrNil()
  return self:_readBattSysfsScaledOrNil("current_avg", "current_scale")
end

--- Read numeric battery `voltage_now` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageVOrNil()
  return self:_readBattSysfsScaledOrNil("voltage_now", "voltage_scale")
end

--- Read numeric battery `voltage_avg` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageAvgVOrNil()
  return self:_readBattSysfsScaledOrNil("voltage_avg", "voltage_scale")
end

--- Read numeric battery `voltage_max` or `voltage_max_design` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageMaxVOrNil()
  local v = self:_readBattSysfsIntOrNil("voltage_max")
    or self:_readBattSysfsIntOrNil("voltage_max_design")
  return v and (v / self:_battSysfsUnit("voltage_scale")) or nil
end

--- Read numeric battery `voltage_min` or `voltage_min_design` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageMinVOrNil()
  local v = self:_readBattSysfsIntOrNil("voltage_min")
    or self:_readBattSysfsIntOrNil("voltage_min_design")
  return v and (v / self:_battSysfsUnit("voltage_scale")) or nil
end

--- Read formatted battery or charger sysfs `status`, or nil if unset/absent.
function BasePowerD:readBatteryStatusStrOrNil()
  return self:_readBattSysfsStrOrNil("status")
end

--- Read trimmed battery `charge_type` string, or nil if unset/absent.
function BasePowerD:readBatteryChargeTypeStrOrNil()
  return self:_readBattSysfsStrOrNil("charge_type")
end

--- Read formatted battery `capacity` percentage string, or nil if unset/absent.
function BasePowerD:readBatteryCapacityStrOrNil()
  local v = self:_readBattSysfsIntOrNil("capacity")
  return v and string.format("%d%%", v) or nil
end

--- Read formatted battery `charge_full_design` in mAh, or nil if unset/absent/suppressed.
function BasePowerD:readBatteryChargeFullDesignStrOrNil()
  local mah = self:readBatteryChargeFullDesignMahOrNil()
  return mah and self:_formatMah(mah) or nil
end

--- Read formatted battery `charge_full` in mAh with health percentage, or nil if unset/absent.
function BasePowerD:readBatteryChargeFullStrOrNil()
  local full_mah = self:readBatteryChargeFullMahOrNil()
  if not full_mah then
    return nil
  end
  local str = self:_formatMah(full_mah)
  local design_mah = self:readBatteryChargeFullDesignMahOrNil()
  if design_mah and design_mah > 0 then
    return str .. " (" .. Math.round((full_mah / design_mah) * 100) .. "%)"
  end
  return str
end

--- Read formatted battery `charge_now` in mAh, or nil if unset/absent.
function BasePowerD:readBatteryChargeNowStrOrNil()
  local mah = self:_readBattSysfsScaledOrNil("charge_now", "charge_scale")
  return mah and self:_formatMah(mah) or nil
end

--- Read formatted battery `current_now` in mA, guarding tiny sub-threshold negatives from `-0.0 mA`.
function BasePowerD:readBatteryCurrentStrOrNil()
  local ma = self:readBatteryCurrentMaOrNil()
  return ma and self:_formatCurrentMa(ma) or nil
end

--- Read formatted battery `current_avg` in mA, or nil if unset/absent.
function BasePowerD:readBatteryCurrentAvgStrOrNil()
  local ma = self:readBatteryCurrentAvgMaOrNil()
  return ma and self:_formatCurrentMa(ma) or nil
end

--- Read formatted battery `current_max` in mA, or nil if unset/absent.
function BasePowerD:readBatteryCurrentMaxStrOrNil()
  local ma = self:_readBattSysfsScaledOrNil("current_max", "current_scale")
  return ma and self:_formatCurrentMa(ma) or nil
end

--- Read formatted battery `voltage_now` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageStrOrNil()
  local v = self:readBatteryVoltageVOrNil()
  return v and self:_formatVoltageV(v) or nil
end

--- Read formatted battery `voltage_avg` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageAvgStrOrNil()
  local v = self:readBatteryVoltageAvgVOrNil()
  return v and self:_formatVoltageV(v) or nil
end

--- Read formatted battery `voltage_max` or `voltage_max_design` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageMaxStrOrNil()
  local v = self:readBatteryVoltageMaxVOrNil()
  return v and self:_formatVoltageV(v) or nil
end

--- Read formatted battery `voltage_min` or `voltage_min_design` in V, or nil if unset/absent.
function BasePowerD:readBatteryVoltageMinStrOrNil()
  local v = self:readBatteryVoltageMinVOrNil()
  return v and self:_formatVoltageV(v) or nil
end

--- Read formatted battery `temp` in degrees Celsius, or nil if unset/absent.
function BasePowerD:readBatteryTempStrOrNil()
  local v = self:_readBattSysfsIntOrNil("temp")
  if not v then
    return nil
  end
  local unit = self:_battSysfsUnit("temp_unit")
  local celsius
  if unit == "f" then
    celsius = (v - 32) * 5 / 9
  elseif unit == "c" then
    celsius = v
  else
    assert(
      unit == "deci_c",
      "unsupported temp_unit: " .. tostring(unit)
    )
    celsius = v / 10
  end
  return string.format("%.1f °C", celsius)
end

--- Read formatted battery `time_to_empty_now` duration, or nil if unset/absent/sentinel.
function BasePowerD:readBatteryTimeToEmptyStrOrNil()
  return self:_readBattSysfsDurationStrOrNil("time_to_empty_now")
end

--- Read formatted battery `time_to_full_now` duration, or nil if unset/absent/sentinel.
function BasePowerD:readBatteryTimeToFullStrOrNil()
  return self:_readBattSysfsDurationStrOrNil("time_to_full_now")
end

--- Read trimmed battery `health` string, or nil if unset/absent.
function BasePowerD:readBatteryHealthStrOrNil()
  return self:_readBattSysfsStrOrNil("health")
end

--- Read battery `cycle_count` string, or nil if unset/absent.
function BasePowerD:readBatteryCycleCountStrOrNil()
  local v = self:_readBattSysfsIntOrNil("cycle_count")
  return v and tostring(v) or nil
end

--- Read trimmed battery `technology` string, or nil if unset/absent.
function BasePowerD:readBatteryTechnologyStrOrNil()
  return self:_readBattSysfsStrOrNil("technology")
end

function BasePowerD:normalizeIntensity(intensity)
  intensity = intensity < self.fl_min and self.fl_min or intensity
  return intensity > self.fl_max and self.fl_max or intensity
end

--- @note: Takes an intensity in the native scale (i.e., [self.fl_min, self.fl_max])
function BasePowerD:setIntensity(intensity)
  if not self.device:hasFrontlight() then
    return false
  end
  if intensity == self:frontlightIntensity() then
    return false
  end
  self.fl_intensity = self:normalizeIntensity(intensity)
  logger.dbg("set light intensity", self.fl_intensity)
  self:setIntensityHW(self.fl_intensity)
  self:stateChanged()
  return true
end

function BasePowerD:normalizeWarmth(warmth)
  warmth = warmth < 0 and 0 or warmth
  return warmth > 100 and 100 or warmth
end

function BasePowerD:toNativeWarmth(ko_warmth)
  return Math.round(ko_warmth / self.warmth_scale)
end

function BasePowerD:fromNativeWarmth(nat_warmth)
  return Math.round(nat_warmth * self.warmth_scale)
end

--- @note: Takes a warmth in the *KOReader* scale (i.e., [0, 100], *sic*)
function BasePowerD:setWarmth(warmth, force_setting)
  if not self.device:hasNaturalLight() then
    return false
  end
  if not force_setting and warmth == self:frontlightWarmth() then
    return false
  end
  -- Which means that fl_warmth is *also* in the KOReader scale (unlike fl_intensity)
  self.fl_warmth = self:normalizeWarmth(warmth)
  local nat_warmth = self:toNativeWarmth(self.fl_warmth)
  logger.dbg("set light warmth", self.fl_warmth, "->", nat_warmth)
  self:setWarmthHW(nat_warmth)
  self:stateChanged()
  return true
end

function BasePowerD:getCapacity()
  -- BasePowerD is loaded before UIManager.
  -- Nothing *currently* calls this before UIManager is actually loaded, but future-proof this anyway.
  local now
  if UIManager then
    now = UIManager:getElapsedTimeSinceBoot()
  else
    -- Add time the device was in suspend
    now = time.monotonic() + self.device.total_suspend_time
  end

  if now - self.last_capacity_pull_time >= time.s(60) then
    self.batt_capacity = self:getCapacityHW()
    self.last_capacity_pull_time = now
  end
  return self.batt_capacity
end

function BasePowerD:isCharging()
  return self:isChargingHW()
end

function BasePowerD:isCharged()
  return self:isChargedHW()
end

function BasePowerD:getAuxCapacity()
  local now

  if UIManager then
    now = UIManager:getElapsedTimeSinceBoot()
  else
    -- Add time the device was in suspend
    now = time.monotonic() + self.device.total_suspend_time
  end

  if now - self.last_aux_capacity_pull_time >= time.s(60) then
    local aux_batt_capa = self:getAuxCapacityHW()
    -- If the read failed, don't update our cache, and retry next time.
    if aux_batt_capa then
      self.aux_batt_capacity = aux_batt_capa
      self.last_aux_capacity_pull_time = now
    end
  end
  return self.aux_batt_capacity
end

function BasePowerD:invalidateCapacityCache()
  self.last_capacity_pull_time = time.s(-61)
  self.last_aux_capacity_pull_time = self.last_capacity_pull_time
end

function BasePowerD:isAuxCharging()
  return self:isAuxChargingHW()
end

function BasePowerD:isAuxCharged()
  return self:isAuxChargedHW()
end

function BasePowerD:isAuxBatteryConnected()
  return self:isAuxBatteryConnectedHW()
end

function BasePowerD:stateChanged()
  -- BasePowerD is loaded before UIManager. So we cannot broadcast events before UIManager has been loaded.
  if UIManager then
    UIManager:broadcastEvent(Event:new("FrontlightStateChanged"))
  end
end

-- Silly helper to avoid code duplication ;).
function BasePowerD:getBatterySymbol(is_charged, is_charging, capacity)
  if is_charged then
    return ""
  elseif is_charging then
    return ""
  else
    if capacity >= 100 then
      return ""
    elseif capacity >= 90 then
      return ""
    elseif capacity >= 80 then
      return ""
    elseif capacity >= 70 then
      return ""
    elseif capacity >= 60 then
      return ""
    elseif capacity >= 50 then
      return ""
    elseif capacity >= 40 then
      return ""
    elseif capacity >= 30 then
      return ""
    elseif capacity >= 20 then
      return ""
    elseif capacity >= 10 then
      return ""
    else
      return ""
    end
  end
end

return BasePowerD
