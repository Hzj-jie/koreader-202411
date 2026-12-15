-- luacheck: ignore 122
require("commonrequire")
local Remarkable_PowerD = require("device/remarkable/powerd")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")

describe("Remarkable_PowerD", function()
  local mock_device
  local powerd
  local tmp_bat_dir
  local events_broadcast = {}

  local function writeFile(path, content)
    local f = assert(io.open(path, "w"))
    f:write(content)
    f:close()
  end

  before_each(function()
    tmp_bat_dir = "/tmp/test_remarkable_powerd_bat_" .. ffiUtil.getpid()
    assert(lfs.mkdir(tmp_bat_dir))
    writeFile(tmp_bat_dir .. "/capacity", "80\n")
    writeFile(tmp_bat_dir .. "/status", "Discharging\n")
    events_broadcast = {}

    mock_device = {
      hasFrontlight = function()
        return false
      end,
      hasNaturalLight = function()
        return false
      end,
      disableKeyRepeat = function() end,
      restoreKeyRepeat = function() end,
      last_suspend_at = 0,
      last_resume_at = 0,
      total_suspend_time = 0,
    }

    powerd = Remarkable_PowerD:new({
      device = mock_device,
      battery_sysfs = tmp_bat_dir,
    })
    powerd:UIManagerReady({
      flushSettings = function() end,
      broadcastEvent = function(_self, ev)
        table.insert(events_broadcast, ev)
      end,
      updateLastUserActionTime = function() end,
    })
  end)

  after_each(function()
    if tmp_bat_dir then
      os.remove(tmp_bat_dir .. "/capacity")
      os.remove(tmp_bat_dir .. "/status")
      lfs.rmdir(tmp_bat_dir)
      tmp_bat_dir = nil
    end
  end)

  describe("capacity and frontlight", function()
    it("reads battery capacity from sysfs capacity file", function()
      writeFile(tmp_bat_dir .. "/capacity", "95\n")
      assert.are.equal(95, powerd:getCapacityHW())
    end)

    it("frontlightIntensityHW unconditionally returns 0", function()
      assert.are.equal(0, powerd:frontlightIntensityHW())
    end)

    it("broadcasts Suspend and Resume events on suspend/resume", function()
      powerd:beforeSuspend()
      assert.are.same({ "Suspend" }, events_broadcast)

      powerd:afterResume()
      assert.are.same({ "Suspend", "Resume" }, events_broadcast)
    end)
  end)

  describe("charging status", function()
    it("reports true when sysfs status is Charging", function()
      writeFile(tmp_bat_dir .. "/status", "Charging\n")
      assert.is_true(powerd:isChargingHW())
    end)

    it("reports false when sysfs status is Discharging", function()
      writeFile(tmp_bat_dir .. "/status", "Discharging\n")
      assert.is_false(powerd:isChargingHW())
    end)

    it("honors separate charger_sysfs for status", function()
      local tmp_chg_dir = "/tmp/test_remarkable_powerd_chg_" .. ffiUtil.getpid()
      assert(lfs.mkdir(tmp_chg_dir))
      finally(function()
        os.remove(tmp_chg_dir .. "/status")
        lfs.rmdir(tmp_chg_dir)
      end)
      writeFile(tmp_chg_dir .. "/status", "Charging\n")

      local split_powerd = Remarkable_PowerD:new({
        device = mock_device,
        battery_sysfs = tmp_bat_dir,
        charger_sysfs = tmp_chg_dir,
      })
      assert.are.equal(80, split_powerd:getCapacityHW())
      assert.is_true(split_powerd:isChargingHW())
    end)
  end)
end)
