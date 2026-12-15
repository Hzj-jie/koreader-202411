local BasePowerD = require("device/generic/powerd")
local NickelConf = require("device/kobo/nickel_conf")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")

describe("KoboPowerD", function()
  local KoboPowerD
  local mock_device, mock_powerd
  local tmp_conf, tmp_bat_dir

  local function writeFile(path, content)
    local f = assert(io.open(path, "w"))
    f:write(content)
    f:close()
  end

  setup(function()
    require("commonrequire")
    KoboPowerD = require("device/kobo/powerd")

    tmp_conf = "/tmp/test_kobo_conf_" .. ffiUtil.getpid() .. ".conf"
    writeFile(
      tmp_conf,
      "[PowerOptions]\nFrontLightLevel=50\nFrontLightState=true\nColorSetting=3000\n"
    )
    if NickelConf._set_kobo_conf_path then
      NickelConf._set_kobo_conf_path(tmp_conf)
    end

    tmp_bat_dir = "/tmp/test_kobo_bat_" .. ffiUtil.getpid()
    assert(lfs.mkdir(tmp_bat_dir))
  end)

  teardown(function()
    if tmp_conf then
      os.remove(tmp_conf)
    end
    if tmp_bat_dir then
      os.remove(tmp_bat_dir .. "/capacity")
      os.remove(tmp_bat_dir .. "/status")
      lfs.rmdir(tmp_bat_dir)
    end
  end)

  before_each(function()
    writeFile(tmp_bat_dir .. "/capacity", "80\n")
    writeFile(tmp_bat_dir .. "/status", "Discharging\n")

    mock_device = {
      hasFrontlight = function()
        return false
      end,
      hasNaturalLight = function()
        return false
      end,
      hasNaturalLightMixer = function()
        return false
      end,
      hasAuxBattery = function()
        return true
      end,
      total_suspend_time = 0,
      frontlight_settings = {},
    }

    mock_powerd = KoboPowerD:new({
      device = mock_device,
      battery_sysfs = tmp_bat_dir,
      aux_battery_sysfs = "/sys/class/power_supply/bd71827_bat",
    })
  end)

  describe("Light synchronization on startup", function()
    it(
      "should set fixed intensity when KOBO_LIGHT_ON_START is positive",
      function()
        G_defaults:save("KOBO_LIGHT_ON_START", 45)
        finally(function()
          G_defaults:delete("KOBO_LIGHT_ON_START")
        end)

        mock_powerd:_syncKoboLightOnStart()
        assert.are.equal(45, mock_powerd.hw_intensity)
        assert.is_true(mock_powerd.initial_is_fl_on)
      end
    )

    it("should turn off light when KOBO_LIGHT_ON_START is zero", function()
      G_defaults:save("KOBO_LIGHT_ON_START", 0)
      finally(function()
        G_defaults:delete("KOBO_LIGHT_ON_START")
      end)

      mock_powerd:_syncKoboLightOnStart()
      assert.are.equal(1, mock_powerd.hw_intensity)
      assert.is_false(mock_powerd.initial_is_fl_on)
    end)

    it(
      "should restore settings from G_reader_settings when KOBO_LIGHT_ON_START is -1",
      function()
        local orig_intensity = G_reader_settings.data.frontlight_intensity
        local orig_fl_on = G_reader_settings.data.is_frontlight_on
        local orig_warmth = G_reader_settings.data.frontlight_warmth
        G_defaults:save("KOBO_LIGHT_ON_START", -1)
        G_reader_settings:save("frontlight_intensity", 33)
        G_reader_settings:save("is_frontlight_on", true)
        G_reader_settings:save("frontlight_warmth", 50)
        finally(function()
          G_defaults:delete("KOBO_LIGHT_ON_START")
          G_reader_settings:save("frontlight_intensity", orig_intensity)
          G_reader_settings:save("is_frontlight_on", orig_fl_on)
          G_reader_settings:save("frontlight_warmth", orig_warmth)
        end)

        mock_powerd.fl_warmth = 0
        mock_powerd:_syncKoboLightOnStart()
        assert.are.equal(33, mock_powerd.hw_intensity)
        assert.is_true(mock_powerd.initial_is_fl_on)
        assert.are.equal(50, mock_powerd.fl_warmth)
      end
    )

    it(
      "should safely ignore corrupted natural_light_config on init",
      function()
        local logger = require("logger")
        local warn_stub = stub(logger, "warn")
        local orig_has_fl = mock_powerd.device.hasFrontlight
        local orig_has_nl = mock_powerd.device.hasNaturalLight
        local orig_nl_cfg = G_reader_settings.data.natural_light_config
        mock_powerd.device.hasFrontlight = function()
          return true
        end
        mock_powerd.device.hasNaturalLight = function()
          return true
        end
        G_reader_settings:save("natural_light_config", "not-a-table")
        finally(function()
          warn_stub:revert()
          mock_powerd.device.hasFrontlight = orig_has_fl
          mock_powerd.device.hasNaturalLight = orig_has_nl
          G_reader_settings:save("natural_light_config", orig_nl_cfg)
        end)

        assert.has_no.errors(function()
          KoboPowerD:new({
            device = mock_powerd.device,
            battery_sysfs = tmp_bat_dir,
            aux_battery_sysfs = "/sys/class/power_supply/bd71827_bat",
          })
        end)
        assert.stub(warn_stub).was_called(1)
      end
    )

    it(
      "should read intensity and warmth from NickelConf when KOBO_LIGHT_ON_START is -2",
      function()
        local orig_get_level = NickelConf.frontLightLevel.get
        local orig_get_state = NickelConf.frontLightState.get
        local orig_get_color = NickelConf.colorSetting.get

        G_defaults:save("KOBO_LIGHT_ON_START", -2)
        NickelConf.frontLightLevel.get = function()
          return 60
        end
        NickelConf.frontLightState.get = function()
          return true
        end
        NickelConf.colorSetting.get = function()
          return 3950 -- ~50% warmth
        end

        finally(function()
          G_defaults:delete("KOBO_LIGHT_ON_START")
          NickelConf.frontLightLevel.get = orig_get_level
          NickelConf.frontLightState.get = orig_get_state
          NickelConf.colorSetting.get = orig_get_color
        end)

        mock_powerd.fl_warmth = 0
        mock_powerd:_syncKoboLightOnStart()
        assert.are.equal(60, mock_powerd.hw_intensity)
        assert.is_true(mock_powerd.initial_is_fl_on)
        assert.are.equal(50, mock_powerd.fl_warmth)
      end
    )
  end)

  describe("Auxiliary battery methods", function()
    it(
      "should query auxiliary battery capacity, connection, and charging status",
      function()
        mock_powerd:init()

        mock_powerd.unchecked_read_int_file = function(self_p, path)
          if
            path == "/sys/class/power_supply/bd71827_bat/cilix_bat_capacity"
          then
            return 85
          end
        end
        mock_powerd.read_int_file = function(self_p, path)
          if path == "/sys/class/power_supply/bd71827_bat/cilix_conn" then
            return 1
          elseif
            path == "/sys/class/power_supply/bd71827_bat/charge_status"
          then
            return 3
          end
          return 0
        end

        assert.are.equal(85, mock_powerd:getAuxCapacityHW())
        assert.is_true(mock_powerd:isAuxBatteryConnectedHW())
        assert.is_true(mock_powerd:isAuxChargingHW())
        assert.is_true(mock_powerd:isAuxChargedHW())
      end
    )
  end)

  describe("Battery capacity and charging status", function()
    it("reads capacity and status via battery_sysfs without storing legacy file paths", function()
      assert.is_nil(mock_powerd.batt_capacity_file)
      assert.is_nil(mock_powerd.is_charging_file)

      writeFile(tmp_bat_dir .. "/capacity", "92\n")
      assert.are.equal(92, mock_powerd:getCapacityHW())

      writeFile(tmp_bat_dir .. "/status", "Discharging\n")
      assert.is_false(mock_powerd:isChargingHW())
      assert.is_false(mock_powerd:isChargedHW())

      writeFile(tmp_bat_dir .. "/status", "Charging\n")
      assert.is_true(mock_powerd:isChargingHW())
      assert.is_false(mock_powerd:isChargedHW())

      writeFile(tmp_bat_dir .. "/status", "Full\n")
      assert.is_true(mock_powerd:isChargingHW())
      assert.is_true(mock_powerd:isChargedHW())

      writeFile(tmp_bat_dir .. "/capacity", "100\n")
      writeFile(tmp_bat_dir .. "/status", "Not charging\n")
      mock_powerd:invalidateCapacityCache()
      assert.is_true(mock_powerd:isChargedHW())
    end)
  end)

  describe("Frontlight and warmth control", function()
    it("should return and update frontlight intensity and warmth", function()
      mock_powerd.device.hasFrontlight = function()
        return true
      end
      mock_powerd.device.hasNaturalLightMixer = function()
        return true
      end

      mock_powerd.hw_intensity = 40
      mock_powerd.fl_warmth = 25

      assert.are.equal(40, mock_powerd:frontlightIntensityHW())
      assert.are.equal(25, mock_powerd:frontlightWarmthHW())

      local mock_fl = {
        setBrightness = function(self_fl, val)
          mock_powerd.brightness_set = val
        end,
        setWarmth = function(self_fl, val)
          mock_powerd.fl_warmth = val
          mock_powerd.warmth_set = val
        end,
        setNaturalBrightness = function(self_fl, val)
          mock_powerd.warmth_set = val
        end,
      }
      mock_powerd.fl = mock_fl

      mock_powerd:setIntensityHW(70)
      assert.are.equal(70, mock_powerd.hw_intensity)
      assert.are.equal(70, mock_powerd.brightness_set)

      mock_powerd:setWarmthHW(80)
      assert.are.equal(80, mock_powerd.warmth_set)
    end)
  end)

  describe("saveSettings", function()
    it(
      "should persist intensity and sync with NickelConf when enabled",
      function()
        local saved_settings = {}
        local nickel_saved = {}

        G_defaults:save("KOBO_SYNC_BRIGHTNESS_WITH_NICKEL", true)

        local orig_save = G_reader_settings.save
        G_reader_settings.save = function(self_s, key, val)
          saved_settings[key] = val
        end

        local orig_state_get = NickelConf.frontLightState.get
        local orig_state_set = NickelConf.frontLightState.set
        local orig_level_get = NickelConf.frontLightLevel.get
        local orig_level_set = NickelConf.frontLightLevel.set

        NickelConf.frontLightState.get = function()
          return false
        end
        NickelConf.frontLightState.set = function(val)
          nickel_saved.state = val
        end
        NickelConf.frontLightLevel.get = function()
          return 0
        end
        NickelConf.frontLightLevel.set = function(val)
          nickel_saved.level = val
        end

        finally(function()
          G_defaults:delete("KOBO_SYNC_BRIGHTNESS_WITH_NICKEL")
          G_reader_settings.save = orig_save
          NickelConf.frontLightState.get = orig_state_get
          NickelConf.frontLightState.set = orig_state_set
          NickelConf.frontLightLevel.get = orig_level_get
          NickelConf.frontLightLevel.set = orig_level_set
        end)

        mock_powerd.device.hasFrontlight = function()
          return true
        end
        mock_powerd.fl_intensity = 55
        mock_powerd.is_fl_on = true
        mock_powerd.fl_warmth = nil

        mock_powerd:saveSettings()
        assert.are.equal(55, saved_settings["frontlight_intensity"])
        assert.is_true(saved_settings["is_frontlight_on"])
        assert.is_true(nickel_saved.state)
        assert.are.equal(55, nickel_saved.level)
      end
    )
  end)
end)
