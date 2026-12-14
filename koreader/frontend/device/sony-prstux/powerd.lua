local BasePowerD = require("device/generic/powerd")

local SonyPRSTUX_PowerD = BasePowerD:new({
  is_charging = nil,
  fl_min = 0,
  fl_max = 100,
  battery_sysfs = "/sys/devices/platform/imx-i2c.1/i2c-1/1-0049/twl6030_bci/power_supply/twl6030_battery",
})

function SonyPRSTUX_PowerD:init() end

function SonyPRSTUX_PowerD:frontlightIntensityHW()
  if not self.device:hasFrontlight() then
    return 0
  end
end

function SonyPRSTUX_PowerD:setIntensityHW(_intensity) end

function SonyPRSTUX_PowerD:getCapacityHW()
  return self:read_int_file(self:batteryCapacityFile())
end

function SonyPRSTUX_PowerD:isChargingHW()
  return self:read_str_file(self:batteryStatusFile()) == "Charging"
end

return SonyPRSTUX_PowerD
