-- luacheck: ignore 122
local SonyPRSTUX_PowerD
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")

local function writeFile(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

describe("device/sony-prstux/powerd module", function()
  setup(function()
    require("commonrequire")
    SonyPRSTUX_PowerD = require("device/sony-prstux/powerd")
  end)

  it("reads capacity and charging status from hardware sysfs files", function()
    local bat_dir = "/tmp/test_sony_powerd_bat_" .. ffiUtil.getpid()
    assert(lfs.mkdir(bat_dir))
    finally(function()
      os.remove(bat_dir .. "/capacity")
      os.remove(bat_dir .. "/status")
      lfs.rmdir(bat_dir)
    end)
    writeFile(bat_dir .. "/capacity", "85\n")
    writeFile(bat_dir .. "/status", "Charging\n")

    local inst = SonyPRSTUX_PowerD:new({
      battery_sysfs = bat_dir,
    })

    assert.are.equal(85, inst:getCapacityHW())
    assert.is_true(inst:isChargingHW())
    writeFile(bat_dir .. "/status", "Discharging\n")
    assert.is_false(inst:isChargingHW())
  end)

  it(
    "returns 0 from frontlightIntensityHW when device has no frontlight",
    function()
      local inst = SonyPRSTUX_PowerD:new({
        device = {
          hasFrontlight = function()
            return false
          end,
          hasNaturalLight = function()
            return false
          end,
        },
      })
      assert.are.equal(0, inst:frontlightIntensityHW())
    end
  )

  it("exposes normalized battery_sysfs path", function()
    assert.are.equal(
      "/sys/devices/platform/imx-i2c.1/i2c-1/1-0049/twl6030_bci/power_supply/twl6030_battery",
      SonyPRSTUX_PowerD.battery_sysfs
    )
    assert.is_nil(SonyPRSTUX_PowerD.capacity_file)
    assert.is_nil(SonyPRSTUX_PowerD.status_file)
  end)
end)
