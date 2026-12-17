local ffiUtil = require("ffi/util")
local util = require("util")

describe("Kobo device", function()
  local Kobo
  local tmp_files = {}

  setup(function()
    require("commonrequire")
    local ffi = require("ffi")
    pcall(function()
      ffi.cdef([[
        int setenv(const char *name, const char *value, int overwrite);
        int unsetenv(const char *name);
      ]])
    end)
    ffi.C.setenv("PRODUCT", "monza", 1)
    Kobo = require("device/kobo/device")
  end)

  local function create_temp_file(content)
    local path = "/tmp/test_kobo_dev_" .. ffiUtil.getpid() .. "_" .. #tmp_files
    local f = io.open(path, "w")
    if content then
      f:write(content)
    end
    f:close()
    table.insert(tmp_files, path)
    return path
  end

  teardown(function()
    pcall(function()
      local ffi = require("ffi")
      ffi.C.unsetenv("PRODUCT")
    end)
    for _, path in ipairs(tmp_files) do
      os.remove(path)
    end
  end)

  describe("Device properties and flags", function()
    it("should report basic model and capabilities", function()
      assert.are.equal("Kobo_monza", Kobo.model)
      assert.are.equal("kobo", Kobo.ota_model)
      assert.is_true(Kobo:isKobo())
      assert.is_true(Kobo:isTouchDevice())
      assert.is_true(Kobo:canKeepAlive())
      assert.are.equal(15, Kobo.suspend_wait_timeout)
    end)

    it("toggles pause_auto_suspend via toggleKeepAlive", function()
      local PluginShare = require("pluginshare")
      local orig_pause = PluginShare.pause_auto_suspend
      finally(function()
        PluginShare.pause_auto_suspend = orig_pause
      end)

      Kobo:toggleKeepAlive(true)
      assert.is_true(PluginShare.pause_auto_suspend)
      Kobo:toggleKeepAlive(false)
      assert.is_false(PluginShare.pause_auto_suspend)
      assert.has.errors(function()
        Kobo:toggleKeepAlive(nil)
      end)
    end)

    it(
      "triggers non-blocking Wi-Fi scan via WpaClient and handles unavailable socket",
      function()
        local orig_wpa = package.loaded["lj-wpaclient/wpaclient"]
        local orig_getenv = os.getenv
        local env_iface
        local opened_paths = {}
        local mock_scan_reply, mock_scan_err
        local mock_new_err
        local scan_calls = 0
        local close_calls = 0

        finally(function()
          package.loaded["lj-wpaclient/wpaclient"] = orig_wpa
          os.getenv = orig_getenv
        end)

        os.getenv = function(var)
          if var == "INTERFACE" then
            return env_iface
          end
          return orig_getenv(var)
        end

        package.loaded["lj-wpaclient/wpaclient"] = {
          new = function(path)
            table.insert(opened_paths, path)
            if mock_new_err then
              return nil, mock_new_err
            end
            return {
              doScan = function()
                scan_calls = scan_calls + 1
                return mock_scan_reply, mock_scan_err
              end,
              close = function()
                close_calls = close_calls + 1
              end,
            }
          end,
        }

        -- Uses INTERFACE when set and closes socket after doScan
        env_iface = "wlan0"
        mock_scan_reply = "OK"
        local ok, err = Kobo:triggerWifiScan()
        assert.is_true(ok)
        assert.is_nil(err)
        assert.are.same({ "/var/run/wpa_supplicant/wlan0" }, opened_paths)
        assert.are.equal(1, scan_calls)
        assert.are.equal(1, close_calls)

        -- Falls back to eth0 when INTERFACE is unset
        env_iface = nil
        ok, err = Kobo:triggerWifiScan()
        assert.is_true(ok)
        assert.is_nil(err)
        assert.are.equal("/var/run/wpa_supplicant/eth0", opened_paths[2])
        assert.are.equal(2, close_calls)

        -- Closes socket and returns false, err if doScan fails
        mock_scan_reply = nil
        mock_scan_err = "Timed out"
        ok, err = Kobo:triggerWifiScan()
        assert.is_false(ok)
        assert.are.equal("Timed out", err)
        assert.are.equal(3, close_calls)

        -- Returns false, err cleanly if wpa_supplicant socket is not ready
        mock_new_err = "No such file or directory"
        ok, err = Kobo:triggerWifiScan()
        assert.is_false(ok)
        assert.are.equal("No such file or directory", err)
        assert.are.equal(3, close_calls)
      end
    )
  end)

  describe("CPU cores and governor management", function()
    it("should enable and disable cpu cores via sysfs", function()
      local written = {}
      local orig_write = ffiUtil.writeToSysfs
      ffiUtil.writeToSysfs = function(val, path)
        written[path] = val
      end
      finally(function()
        ffiUtil.writeToSysfs = orig_write
      end)

      local test_dev = setmetatable({ cpu_count = 3 }, { __index = Kobo })
      test_dev:enableCPUCores(2)

      assert.are.equal("1", written["/sys/devices/system/cpu/cpu1/online"])
      assert.are.equal("0", written["/sys/devices/system/cpu/cpu2/online"])
      assert.are.equal("0", written["/sys/devices/system/cpu/cpu3/online"])
    end)

    it("should switch between performance and default cpu governor", function()
      local written = {}
      local orig_write = ffiUtil.writeToSysfs
      ffiUtil.writeToSysfs = function(val, path)
        written[path] = val
      end
      finally(function()
        ffiUtil.writeToSysfs = orig_write
      end)

      local test_dev = setmetatable({
        cpu_governor_knob = "/tmp/mock_cpu_governor",
        default_cpu_governor = "ondemand",
      }, { __index = Kobo })

      test_dev:performanceCPUGovernor()
      assert.are.equal("performance", written["/tmp/mock_cpu_governor"])

      test_dev:defaultCPUGovernor()
      assert.are.equal("ondemand", written["/tmp/mock_cpu_governor"])
    end)

    it(
      "should return fallback CPU core index 1 when sysfs file is absent",
      function()
        local orig_io_open = io.open
        io.open = function(path, mode)
          if path == "/sys/devices/system/cpu/possible" then
            return nil
          end
          return orig_io_open(path, mode)
        end
        finally(function()
          io.open = orig_io_open
        end)

        assert.are.equal(1, Kobo:getCPUCount())
      end
    )

    it("should return highest core number from sysfs", function()
      local orig_io_open = io.open
      io.open = function(path, mode)
        if path == "/sys/devices/system/cpu/possible" then
          return {
            read = function(self, _fmt)
              return "0-3"
            end,
            close = function(self) end,
          }
        end
        return orig_io_open(path, mode)
      end
      finally(function()
        io.open = orig_io_open
      end)

      assert.are.equal(3, Kobo:getCPUCount())
    end)
  end)

  describe("Startup script verification", function()
    it(
      "should verify active startup script against installed script",
      function()
        local MD5 = require("ffi/MD5")
        local orig_sumFile = MD5.sumFile
        local hashes = {}
        MD5.sumFile = function(filepath)
          return hashes[filepath]
        end

        local orig_getenv = os.getenv
        os.getenv = function(var)
          if var == "KOREADER_DIR" then
            return "/dummy/koreader"
          end
          return orig_getenv(var)
        end

        finally(function()
          MD5.sumFile = orig_sumFile
          os.getenv = orig_getenv
        end)

        hashes["/tmp/koreader.sh"] = "same_hash_123"
        hashes["/dummy/koreader/koreader.sh"] = "same_hash_123"
        assert.is_true(Kobo:isStartupScriptUpToDate())

        hashes["/dummy/koreader/koreader.sh"] = "updated_hash_456"
        assert.is_false(Kobo:isStartupScriptUpToDate())
      end
    )
  end)
end)
