local BasePowerD = require("device/generic/powerd")

local Remarkable_PowerD = BasePowerD:new({
  is_charging = nil,
})

function Remarkable_PowerD:init() end

function Remarkable_PowerD:frontlightIntensityHW()
  return 0
end

function Remarkable_PowerD:setIntensityHW(_intensity) end

function Remarkable_PowerD:isChargingHW()
  return self:readBatteryStatus() == "Charging"
end

return Remarkable_PowerD
