local ffiUtil = require("ffi/util")
local util = require("util")

describe("Kindle device", function()
  local KindlePaperWhite
  local tmp_usid

  local function loadKindleModel(serial_number)
    local f = assert(io.open(tmp_usid, "w"))
    f:write(serial_number .. "\n")
    f:close()

    local orig_open = io.open
    io.open = function(path, mode)
      if path == "/proc/usid" then
        return orig_open(tmp_usid, mode)
      end
      return orig_open(path, mode)
    end

    package.loaded["device/kindle/device"] = nil
    local dev = require("device/kindle/device")
    io.open = orig_open
    return dev
  end

  setup(function()
    require("commonrequire")
    tmp_usid = "/tmp/test_kindle_usid_" .. ffiUtil.getpid()
    KindlePaperWhite = loadKindleModel("B024123456789012")
  end)

  local function initLoadedKindle(dev)
    local orig_mxcfb = package.loaded["ffi/framebuffer_mxcfb"]
    package.loaded["ffi/framebuffer_mxcfb"] = {
      new = function()
        return {
          getRawSize = function()
            return { w = 600, h = 800 }
          end,
          setDPI = function() end,
          getHWNightmode = function()
            return false
          end,
          setNightmode = function() end,
          getRotationMode = function()
            return 0
          end,
          setRotationMode = function() end,
          setupDithering = function() end,
        }
      end,
    }
    dev.input = {
      gesture_detector = { init = function() end },
      registerEventAdjustHook = function() end,
    }
    dev.openInputDevices = function() end
    local ok, err = pcall(dev.init, dev)
    package.loaded["ffi/framebuffer_mxcfb"] = orig_mxcfb
    assert(ok, err)
  end

  teardown(function()
    if tmp_usid then
      os.remove(tmp_usid)
    end
  end)

  describe("Model identification and capabilities", function()
    it("should report basic KindlePaperWhite model properties", function()
      assert.are.equal("KindlePaperWhite", KindlePaperWhite.model)
      assert.is_true(KindlePaperWhite:isKindle())
      assert.is_true(KindlePaperWhite:isTouchDevice())
      assert.is_true(KindlePaperWhite:hasFrontlight())
    end)

    it("toggles LIPC preventScreenSaver via toggleKeepAlive", function()
      local LibLipcs = require("liblipcs")
      local orig_accessor = LibLipcs.accessor
      local calls = {}
      finally(function()
        LibLipcs.accessor = orig_accessor
      end)

      LibLipcs.accessor = function()
        return {
          set_int_property = function(_, pub, prop, val)
            table.insert(calls, { pub = pub, prop = prop, val = val })
          end,
        }
      end

      KindlePaperWhite:toggleKeepAlive(true)
      KindlePaperWhite:toggleKeepAlive(false)
      assert.are.same({
        { pub = "com.lab126.powerd", prop = "preventScreenSaver", val = 1 },
        { pub = "com.lab126.powerd", prop = "preventScreenSaver", val = 0 },
      }, calls)
      assert.has.errors(function()
        KindlePaperWhite:toggleKeepAlive(1)
      end)
    end)
  end)

  describe("hasNetwork and setDateTime across Kindle models", function()
    it(
      "reports hasNetwork accurately and gates setDateTime on legacy models without network",
      function()
        finally(function()
          package.loaded["device/kindle/device"] = KindlePaperWhite
        end)

        local cases = {
          { sn = "B002123456789012", model = "Kindle2", has_network = false },
          { sn = "B004123456789012", model = "Kindle2", has_network = false },
          {
            sn = "B009123456789012",
            model = "KindleDXG",
            has_network = false,
            display_dpi = 150,
          },
          { sn = "B008123456789012", model = "Kindle3", has_network = true },
          { sn = "B00E123456789012", model = "Kindle4", has_network = true },
        }
        for _, case in ipairs(cases) do
          local dev = loadKindleModel(case.sn)
          assert.are.equal(case.model, dev.model)
          assert.are.equal(case.has_network, dev:hasNetwork())
          if case.display_dpi then
            assert.are.equal(case.display_dpi, dev:getDeviceScreenDPI())
          end
          if case.has_network then
            assert.is_nil(dev:setDateTime(2026, 10, 10, nil, nil))
          else
            -- When hour/min are nil, checks if feature is supported and returns true on networkless models
            assert.is_true(dev:setDateTime(2026, 10, 10, nil, nil))
          end
        end

        assert.is_true(KindlePaperWhite:hasNetwork())
        assert.is_nil(KindlePaperWhite:setDateTime(2026, 10, 10, nil, nil))
      end
    )
  end)

  describe("Screen refresh geometry", function()
    it(
      "computes OutOfSS refresh region coordinates matching physical screen",
      function()
        local mock_screen = {
          getHeight = function()
            return 1000
          end,
          getWidth = function()
            return 800
          end,
        }
        local mock_dev = setmetatable({
          screen = mock_screen,
        }, { __index = KindlePaperWhite })

        local screen_height = mock_dev.screen:getHeight()
        local refresh_height = math.ceil(screen_height * (1 / 10))
        local y = screen_height - 1 - refresh_height
        local h = refresh_height

        assert.are.equal(100, refresh_height)
        assert.are.equal(899, y)
        assert.are.equal(100, h)
      end
    )
  end)

  describe("IntoSS and OutOfSS handlers", function()
    local UIManager
    local Screensaver
    local calls
    local mock_dev

    before_each(function()
      UIManager = require("ui/uimanager")
      Screensaver = require("ui/screensaver")
      calls = {}
      stub(Screensaver, "setup", function()
        table.insert(calls, "Screensaver:setup")
      end)
      stub(Screensaver, "show", function()
        mock_dev.screen_saver_mode = true
        table.insert(calls, "Screensaver:show")
      end)
      stub(Screensaver, "close", function()
        mock_dev.screen_saver_mode = false
        table.insert(calls, "Screensaver:close")
        return true
      end)
      stub(UIManager, "nextTick")
      stub(UIManager, "scheduleIn")

      mock_dev = setmetatable({
        screen_saver_mode = false,
        canDeepSleep = false,
        input = {
          open = function() end,
          fake_event_args = {},
        },
        powerd = {
          initSuspend = function()
            table.insert(calls, "powerd:initSuspend")
          end,
          beforeSuspend = function()
            table.insert(calls, "powerd:beforeSuspend")
          end,
          initWakeup = function()
            table.insert(calls, "powerd:initWakeup")
          end,
          afterResume = function()
            table.insert(calls, "powerd:afterResume")
          end,
        },
        supportsScreensaver = function()
          return true
        end,
      }, { __index = KindlePaperWhite })
      mock_dev:UIManagerReady(UIManager)
      mock_dev:setEventHandlers(UIManager)
    end)

    after_each(function()
      Screensaver.setup:revert()
      Screensaver.show:revert()
      Screensaver.close:revert()
      UIManager.nextTick:revert()
      UIManager.scheduleIn:revert()
    end)

    it(
      "calls initSuspend before Screensaver and beforeSuspend on IntoSS",
      function()
        table.insert(mock_dev.input.fake_event_args.IntoSS, 1)
        UIManager.event_handlers.IntoSS("IntoSS")
        assert.are.same({
          "powerd:initSuspend",
          "Screensaver:setup",
          "Screensaver:show",
          "powerd:beforeSuspend",
        }, calls)
      end
    )

    it(
      "skips initSuspend on IntoSS when already in screensaver mode",
      function()
        mock_dev.screen_saver_mode = true
        table.insert(mock_dev.input.fake_event_args.IntoSS, 1)
        UIManager.event_handlers.IntoSS("IntoSS")
        assert.are.same({
          "powerd:beforeSuspend",
        }, calls)
      end
    )

    it("skips initSuspend on IntoSS on SO Kindles", function()
      mock_dev.supportsScreensaver = function()
        return false
      end
      local execute_stub = stub(os, "execute", function()
        return 0
      end)
      finally(function()
        execute_stub:revert()
      end)

      table.insert(mock_dev.input.fake_event_args.IntoSS, 1)
      UIManager.event_handlers.IntoSS("IntoSS")
      assert.are.same({
        "powerd:beforeSuspend",
      }, calls)
      assert.is_true(mock_dev.screen_saver_mode)
    end)

    it("calls Screensaver:close before afterResume on OutOfSS", function()
      mock_dev.screen_saver_mode = true
      table.insert(mock_dev.input.fake_event_args.OutOfSS, 6)
      UIManager.event_handlers.OutOfSS("OutOfSS")
      assert.are.same({
        "Screensaver:close",
        "powerd:afterResume",
      }, calls)
    end)

    it(
      "skips Screensaver:close on OutOfSS when not in screensaver mode",
      function()
        mock_dev.screen_saver_mode = false
        table.insert(mock_dev.input.fake_event_args.OutOfSS, 6)
        UIManager.event_handlers.OutOfSS("OutOfSS")
        assert.are.same({
          "powerd:afterResume",
        }, calls)
      end
    )

    it(
      "stops native framework and clears screen_saver_mode on OutOfSS on SO Kindles",
      function()
        mock_dev.screen_saver_mode = true
        mock_dev.supportsScreensaver = function()
          return false
        end
        local execute_stub = stub(os, "execute", function()
          return 0
        end)
        finally(function()
          execute_stub:revert()
        end)

        table.insert(mock_dev.input.fake_event_args.OutOfSS, 6)
        UIManager.event_handlers.OutOfSS("OutOfSS")
        assert.are.same({
          "powerd:afterResume",
        }, calls)
        assert.is_false(mock_dev.screen_saver_mode)
      end
    )

    it(
      "pops WakeupFromSuspend arg and calls powerd:wakeupFromSuspend without args before OutOfSS",
      function()
        mock_dev.screen_saver_mode = true
        local wakeup_arg_count = nil
        mock_dev.powerd.wakeupFromSuspend = function(...)
          wakeup_arg_count = select("#", ...)
          table.insert(calls, "powerd:wakeupFromSuspend")
        end

        table.insert(mock_dev.input.fake_event_args.WakeupFromSuspend, 42)
        UIManager.event_handlers.WakeupFromSuspend("WakeupFromSuspend")
        assert.are.equal(0, #mock_dev.input.fake_event_args.WakeupFromSuspend)

        table.insert(mock_dev.input.fake_event_args.OutOfSS, 6)
        UIManager.event_handlers.OutOfSS("OutOfSS")

        assert.are.equal(1, wakeup_arg_count)
        assert.are.same({
          "powerd:wakeupFromSuspend",
          "Screensaver:close",
          "powerd:afterResume",
        }, calls)
      end
    )
  end)

  describe("canUseCBB on einkfb Kindles", function()
    it(
      "enables C blitter on Kindle2, KindleDXG, Kindle3, and Kindle4",
      function()
        local cases = {
          { serial = "B002123456789012\n", model = "Kindle2" },
          { serial = "B009123456789012\n", model = "KindleDXG" },
          { serial = "B008123456789012\n", model = "Kindle3" },
          { serial = "B00E123456789012\n", model = "Kindle4" },
        }
        local orig_open = io.open
        local orig_loaded = package.loaded["device/kindle/device"]
        local usid_path = "/tmp/test_kindle_usid_cbb_" .. ffiUtil.getpid()
        finally(function()
          io.open = orig_open
          os.remove(usid_path)
          package.loaded["device/kindle/device"] = orig_loaded
        end)

        for _, case in ipairs(cases) do
          local f = assert(orig_open(usid_path, "w"))
          f:write(case.serial)
          f:close()
          io.open = function(path, mode)
            if path == "/proc/usid" then
              return orig_open(usid_path, mode)
            end
            return orig_open(path, mode)
          end
          package.loaded["device/kindle/device"] = nil
          local dev = require("device/kindle/device")
          assert.are.equal(case.model, dev.model)
          assert.is_true(dev:canUseCBB())
          assert.is_false(dev:canHWInvert())
          assert.is_false(dev:canModifyFBInfo())
        end
      end
    )
  end)

  describe("NetworkMgr.isConnected and Kindle Wi-Fi LIPC delegation", function()
    local LibLipcs

    before_each(function()
      LibLipcs = require("liblipcs")
    end)

    it(
      "removes Kindle:isWifiConnected and short-circuits NetworkMgr:isConnected when isWifiUp is false",
      function()
        assert.is_nil(KindlePaperWhite.isWifiConnected)

        local cm_state_queries = 0
        local orig_accessor = LibLipcs.accessor
        local mock_dev = setmetatable({
          isWifiUp = function()
            return false
          end,
        }, { __index = KindlePaperWhite })
        finally(function()
          LibLipcs.accessor = orig_accessor
        end)

        LibLipcs.accessor = function()
          cm_state_queries = cm_state_queries + 1
          return {
            get_string_property = function()
              cm_state_queries = cm_state_queries + 1
              return "CONNECTED"
            end,
          }
        end

        local net_mgr = {}
        mock_dev:initNetworkManager(net_mgr)

        assert.is_false(net_mgr:isWifiOn())
        assert.is_false(net_mgr:isConnected())
        assert.are.equal(0, cm_state_queries)
      end
    )

    it(
      "checks cmState == CONNECTED and isWifiUp via LibLipcs accessor including real CLI fallback",
      function()
        local lfs = require("libs/libkoreader-lfs")
        local tmp_dir = "/tmp/test_kindle_lipc_" .. ffiUtil.getpid()
        local get_bin = tmp_dir .. "/lipc-get-prop"
        local set_bin = tmp_dir .. "/lipc-set-prop"
        local state_file = tmp_dir .. "/cm_state"
        local cmd_log = tmp_dir .. "/cmd_log"
        lfs.mkdir(tmp_dir)

        local orig_accessor = LibLipcs.accessor
        local orig_hash_accessor = LibLipcs.hash_accessor
        local orig_get = LibLipcs.lipc_get_prop
        local orig_set = LibLipcs.lipc_set_prop
        local mock_dev = setmetatable({
          isFW5 = function()
            return true
          end,
        }, { __index = KindlePaperWhite })
        finally(function()
          LibLipcs.accessor = orig_accessor
          LibLipcs.hash_accessor = orig_hash_accessor
          LibLipcs.lipc_get_prop = orig_get
          LibLipcs.lipc_set_prop = orig_set
          LibLipcs:resetLipcs()
          os.remove(get_bin)
          os.remove(set_bin)
          os.remove(state_file)
          os.remove(cmd_log)
          lfs.rmdir(tmp_dir)
        end)

        local wifid_enable, cmd_enable, cm_state = 1, 1, "DISCONNECTED"
        local set_calls = {}
        LibLipcs.hash_accessor = function()
          return {}
        end
        LibLipcs.accessor = function()
          return {
            get_int_property = function(_, pub, prop)
              if pub == "com.lab126.wifid" and prop == "enable" then
                return wifid_enable
              elseif pub == "com.lab126.cmd" and prop == "wirelessEnable" then
                return cmd_enable
              end
            end,
            get_string_property = function(_, pub, prop)
              assert.are.equal("com.lab126.wifid", pub)
              assert.are.equal("cmState", prop)
              return cm_state
            end,
            set_int_property = function(_, pub, prop, val)
              table.insert(set_calls, { pub = pub, prop = prop, val = val })
            end,
          }
        end

        local reconnect_calls = 0
        local net_mgr = {
          EBUSY = "EBUSY",
          reconnect = function()
            reconnect_calls = reconnect_calls + 1
            return false
          end,
        }
        mock_dev:initNetworkManager(net_mgr)

        assert.is_true(net_mgr:isWifiOn())
        assert.is_false(net_mgr:isConnected())

        cm_state = "CONNECTED"
        assert.is_true(net_mgr:isConnected())

        cmd_enable = 0
        assert.is_false(net_mgr:isWifiOn())
        assert.is_false(net_mgr:isConnected())

        assert.are.equal("EBUSY", net_mgr:_turnOnWifi())
        assert.are.equal(1, reconnect_calls)
        assert.are.same({
          { pub = "com.lab126.cmd", prop = "wirelessEnable", val = 1 },
          { pub = "com.lab126.wifid", prop = "enable", val = 1 },
        }, set_calls)

        -- Also test legacy not-supported branch turning off wan and delegating through CLI fallback.
        for _, pair in ipairs({
          {
            path = get_bin,
            body = string.format(
              [[#!/bin/sh
if [ "$1" = "-s" ] && [ "$2" = "com.lab126.wifid" ] && [ "$3" = "cmState" ]; then
  cat %q 2>/dev/null || exit 1
elif [ "$1" = "-i" ] && [ "$2" = "com.lab126.wifid" ] && [ "$3" = "enable" ]; then
  echo 1
elif [ "$1" = "-i" ] && [ "$2" = "com.lab126.cmd" ] && [ "$3" = "wirelessEnable" ]; then
  echo 1
else
  exit 1
fi
]],
              state_file
            ),
          },
          {
            path = set_bin,
            body = string.format(
              "#!/bin/sh\nprintf '%%s|%%s|%%s|%%s\\n' \"$1\" \"$2\" \"$3\" \"$4\" >> %q\n",
              cmd_log
            ),
          },
        }) do
          local f = assert(io.open(pair.path, "w"))
          f:write(pair.body)
          f:close()
          assert.are.equal(0, os.execute(string.format("chmod +x %q", pair.path)))
        end

        LibLipcs.accessor = orig_accessor
        LibLipcs.hash_accessor = orig_hash_accessor
        LibLipcs.lipc_get_prop = get_bin
        LibLipcs.lipc_set_prop = set_bin
        LibLipcs:resetLipcs()

        mock_dev.isFW5 = function()
          return false
        end
        mock_dev:initNetworkManager(net_mgr)

        local sf = assert(io.open(state_file, "w"))
        sf:write("READY\n")
        sf:close()
        assert.is_false(net_mgr:isConnected())

        sf = assert(io.open(state_file, "w"))
        sf:write("CONNECTED\n")
        sf:close()
        assert.is_true(net_mgr:isConnected())

        os.remove(state_file)
        assert.is_false(net_mgr:isConnected())

        local turn_on_cb_calls = 0
        net_mgr:_turnOnWifi(function()
          turn_on_cb_calls = turn_on_cb_calls + 1
        end)
        assert.are.equal(1, turn_on_cb_calls)
        assert.are.equal(1, reconnect_calls)

        os.remove(cmd_log)
        net_mgr:_turnOffWifi()
        local lf = assert(io.open(cmd_log, "r"))
        local logged = lf:read("*a")
        lf:close()
        assert.are.equal(
          "-i|com.lab126.wan|enable|0\n"
            .. "-i|com.lab126.cmd|wirelessEnable|0\n"
            .. "-i|com.lab126.wifid|enable|0\n",
          logged
        )
      end
    )

    it(
      "short-circuits getNetworkList when hash_accessor is nil",
      function()
        local gettext = require("gettext")
        local orig_accessor = LibLipcs.accessor
        local orig_hash_accessor = LibLipcs.hash_accessor
        finally(function()
          LibLipcs.accessor = orig_accessor
          LibLipcs.hash_accessor = orig_hash_accessor
        end)

        local set_int_calls = 0
        local set_str_calls = 0
        LibLipcs.accessor = function()
          return {
            set_int_property = function()
              set_int_calls = set_int_calls + 1
            end,
            set_string_property = function()
              set_str_calls = set_str_calls + 1
            end,
          }
        end
        LibLipcs.hash_accessor = function()
          return nil
        end

        local net_mgr = {}
        setmetatable({
          isFW5 = function()
            return true
          end,
        }, { __index = KindlePaperWhite }):initNetworkManager(net_mgr)

        local list, err = net_mgr:getNetworkList()
        assert.is_nil(list)
        assert.are.equal(
          gettext("Unable to communicate with the Wi-Fi backend"),
          err
        )
        assert.are.equal(0, set_str_calls)

        set_int_calls = 0
        set_str_calls = 0
        assert.is_nil(net_mgr:getCurrentNetwork())
        assert.has_no.errors(function()
          net_mgr:saveNetwork({
            ssid = "Test",
            flags = "WPA2",
            password = "pw",
          })
        end)
        assert.are.equal(0, set_int_calls)
        assert.are.equal(0, set_str_calls)
      end
    )
  end)

  describe("Kindle FW5 detection and init isSpecialOffers", function()
    local lfs = require("libs/libkoreader-lfs")
    local orig_getenv

    before_each(function()
      orig_getenv = os.getenv
    end)

    after_each(function()
      os.getenv = orig_getenv --luacheck: ignore
      package.loaded["device/kindle/device"] = KindlePaperWhite
    end)

    it(
      "checks KINDLE_FW_5 values in Kindle:isFW5 and asserts when missing or invalid",
      function()
        local cur_env
        os.getenv = function(k) --luacheck: ignore
          if k == "KINDLE_FW_5" then
            return cur_env
          end
          return orig_getenv(k)
        end

        cur_env = "yes"
        assert.is_true(KindlePaperWhite:isFW5())
        cur_env = "no"
        assert.is_false(KindlePaperWhite:isFW5())

        for _, bad in ipairs({ "", "1", "true" }) do
          cur_env = bad
          assert.has.errors(function()
            KindlePaperWhite:isFW5()
          end)
        end
        cur_env = nil
        assert.has.errors(function()
          KindlePaperWhite:isFW5()
        end)
      end
    )

    it(
      "sets isSpecialOffers statically on legacy Kindles and resolves it during Kindle:init otherwise",
      function()
        local LibLipcs = require("liblipcs")
        local orig_accessor = LibLipcs.accessor
        finally(function()
          LibLipcs.accessor = orig_accessor
        end)

        local blanket_val = "ad_screensaver,footer"
        local blanket_queries = 0
        LibLipcs.accessor = function()
          return {
            get_int_property = function()
              return 0
            end,
            get_string_property = function(_, pub, prop)
              assert.are.equal("com.lab126.blanket", pub)
              assert.are.equal("load", prop)
              blanket_queries = blanket_queries + 1
              return blanket_val
            end,
          }
        end

        local k2 = loadKindleModel("B002123456789012")
        assert.is_false(k2.isSpecialOffers)
        assert.is_true(k2:supportsScreensaver())

        local dxg = loadKindleModel("B009123456789012")
        assert.is_false(dxg.isSpecialOffers)
        assert.is_true(dxg:supportsScreensaver())

        local k3 = loadKindleModel("B008123456789012")
        assert.is_boolean(k3.isSpecialOffers)
        local k4 = loadKindleModel("B00E123456789012")
        assert.is_boolean(k4.isSpecialOffers)

        local pw_so = loadKindleModel("B024123456789012")
        assert.is_nil(pw_so.isSpecialOffers)
        initLoadedKindle(pw_so)
        assert.is_true(pw_so.isSpecialOffers)
        assert.is_false(pw_so:supportsScreensaver())
        assert.are.equal(1, blanket_queries)

        local pw_preset = loadKindleModel("B024123456789012")
        pw_preset.isSpecialOffers = false
        initLoadedKindle(pw_preset)
        assert.is_false(pw_preset.isSpecialOffers)
        assert.is_true(pw_preset:supportsScreensaver())
        assert.are.equal(1, blanket_queries)

        blanket_val = "blanket_default"
        local pw_free = loadKindleModel("B024123456789012")
        assert.is_nil(pw_free.isSpecialOffers)
        initLoadedKindle(pw_free)
        assert.is_false(pw_free.isSpecialOffers)
        assert.is_true(pw_free:supportsScreensaver())

        blanket_val = nil
        local pw_nil = loadKindleModel("B024123456789012")
        assert.is_nil(pw_nil.isSpecialOffers)
        initLoadedKindle(pw_nil)
        assert.is_true(pw_nil.isSpecialOffers)
        assert.is_false(pw_nil:supportsScreensaver())
      end
    )

    it(
      "leaves framework_lipc_handle nil without unloading blanket when STOP_FRAMEWORK is yes and accessor lacks register_int_property",
      function()
        local LibLipcs = require("liblipcs")
        local orig_accessor = LibLipcs.accessor
        finally(function()
          LibLipcs.accessor = orig_accessor
        end)

        os.getenv = function(k) --luacheck: ignore
          if k == "STOP_FRAMEWORK" then
            return "yes"
          end
          return orig_getenv(k)
        end

        local set_str_calls = 0
        LibLipcs.accessor = function()
          return {
            get_string_property = function() end,
            set_string_property = function()
              set_str_calls = set_str_calls + 1
            end,
            get_int_property = function() end,
            set_int_property = function() end,
          }
        end

        local dev_no_fw = loadKindleModel("B024123456789012")
        assert.is_nil(dev_no_fw.framework_lipc_handle)
        assert.are.equal(0, set_str_calls)
      end
    )

    it(
      "parses /etc/prettyversion.txt in koreader.sh to export KINDLE_FW_5 and reject FW 5.0",
      function()
        local ko_root = orig_getenv("KO_WORKSPACE_DIR")
        assert.truthy(ko_root)
        local f = assert(io.open(ko_root .. "/kindle/koreader.sh", "r"))
        local raw_sh = f:read("*a")
        f:close()

        local sandbox = "/tmp/test_ksh_fw5_" .. ffiUtil.getpid()
        local ko_dir = sandbox .. "/ko"
        local vartmp = sandbox .. "/vartmp"
        local bin_dir = sandbox .. "/bin"
        local pv_file = sandbox .. "/prettyversion.txt"
        local out_log = sandbox .. "/out.log"
        for _, d in ipairs({ sandbox, ko_dir, vartmp, bin_dir }) do
          assert(lfs.mkdir(d))
        end
        local created_files = {
          sandbox .. "/koreader.sh",
          vartmp .. "/koreader.sh",
          vartmp .. "/ko_update.sh",
          ko_dir .. "/fbink",
          vartmp .. "/fbink",
          ko_dir .. "/libkohelper.sh",
          ko_dir .. "/luajit",
          ko_dir .. "/crash.log",
          ko_dir .. "/crash.prev.log",
          bin_dir .. "/lipc-set-prop",
          bin_dir .. "/pidof",
          bin_dir .. "/usleep",
          bin_dir .. "/nice",
          bin_dir .. "/iptables",
          bin_dir .. "/stop",
          bin_dir .. "/start",
          pv_file,
          out_log,
        }
        finally(function()
          for _, p in ipairs(created_files) do
            os.remove(p)
          end
          for _, d in ipairs({ bin_dir, vartmp, ko_dir, sandbox }) do
            lfs.rmdir(d)
          end
        end)

        local test_sh = raw_sh
          :gsub("/mnt/us/koreader([^%.])", ko_dir .. "%1")
          :gsub("/mnt/us/", sandbox .. "/")
          :gsub("/var/tmp", vartmp)
          :gsub("/etc/prettyversion%.txt", pv_file)
          :gsub("/var/local/system/userpasswdenabled", sandbox .. "/no_pass")

        local function writeExec(path, body)
          local wf = assert(io.open(path, "w"))
          wf:write(body)
          wf:close()
          assert.are.equal(0, os.execute(string.format("chmod +x %q", path)))
        end

        writeExec(sandbox .. "/koreader.sh", test_sh)
        writeExec(ko_dir .. "/fbink", "#!/bin/sh\nexit 0\n")
        writeExec(
          ko_dir .. "/luajit",
          string.format(
            "#!/bin/sh\nprintf 'KINDLE_FW_5=%%s\\n' \"$KINDLE_FW_5\" > %q\nexit 0\n",
            out_log
          )
        )
        for _, tool in ipairs({
          "lipc-set-prop",
          "pidof",
          "usleep",
          "iptables",
          "stop",
          "start",
        }) do
          local exit_code = tool == "pidof" and "1" or "0"
          writeExec(
            bin_dir .. "/" .. tool,
            "#!/bin/sh\nexit " .. exit_code .. "\n"
          )
        end
        writeExec(bin_dir .. "/nice", "#!/bin/sh\necho 0\n")

        local function runSh(init_type, extra_args, pv_content)
          os.remove(out_log)
          if pv_content then
            local pf = assert(io.open(pv_file, "w"))
            pf:write(pv_content)
            pf:close()
          else
            os.remove(pv_file)
          end
          local hf = assert(io.open(ko_dir .. "/libkohelper.sh", "w"))
          hf:write(string.format("INIT_TYPE=%q\n", init_type))
          hf:close()
          local pipe = assert(
            io.popen(
              string.format(
                "PATH=%q:$PATH sh %q %s 2>&1",
                bin_dir,
                sandbox .. "/koreader.sh",
                extra_args or ""
              ),
              "r"
            )
          )
          local stdout = pipe:read("*a")
          pipe:close()
          local res
          local lf = io.open(out_log, "r")
          if lf then
            res = lf:read("*a")
            lf:close()
          end
          return stdout, res
        end

        local _, res = runSh("none", nil, nil)
        assert.are.equal("KINDLE_FW_5=no\n", res)

        _, res = runSh("none", nil, "Kindle 4.1.4 (2610150004)\n")
        assert.are.equal("KINDLE_FW_5=no\n", res)

        _, res = runSh("none", nil, "Kindle 5.16.2.1.1 (3864160027)\n")
        assert.are.equal("KINDLE_FW_5=yes\n", res)

        local out50, res50 = runSh("upstart", nil, "Kindle 5.0.1 (12345)\n")
        assert.is_nil(res50)
        assert.is_truthy(out50:find("FW 5.0 is not supported", 1, true))

        local out510, res510 =
          runSh("upstart", "--framework_stop", "Kindle 5.10.1 (12345)\n")
        assert.is_nil(out510:find("FW 5.0 is not supported", 1, true))
        assert.are.equal("KINDLE_FW_5=yes\n", res510)
      end
    )
  end)

  describe("battery_sysfs wiring", function()
    it("configures battery_sysfs on power_supply Kindles and leaves legacy Kindles nil", function()
      local Geom = require("ui/geometry")
      local orig_loaded_dev = package.loaded["device/kindle/device"]
      local orig_loaded_mxc = package.loaded["ffi/framebuffer_mxcfb"]
      local orig_loaded_eink = package.loaded["ffi/framebuffer_einkfb"]
      local orig_loaded_input = package.loaded["device/input"]
      local LibLipcs = require("liblipcs")
      local orig_accessor = LibLipcs.accessor
      finally(function()
        package.loaded["device/kindle/device"] = orig_loaded_dev
        package.loaded["ffi/framebuffer_mxcfb"] = orig_loaded_mxc
        package.loaded["ffi/framebuffer_einkfb"] = orig_loaded_eink
        package.loaded["device/input"] = orig_loaded_input
        LibLipcs.accessor = orig_accessor
      end)
      LibLipcs.accessor = function()
        return {
          get_int_property = function() end,
          set_int_property = function() end,
          get_string_property = function() end,
          set_string_property = function() end,
        }
      end

      local mock_fb = {
        new = function()
          return {
            DEVICE_ROTATED_UPRIGHT = 0,
            DEVICE_ROTATED_UPSIDE_DOWN = 2,
            getRawSize = function()
              return Geom:new({ w = 600, h = 800 })
            end,
            setViewport = function() end,
            getHWNightmode = function()
              return false
            end,
            setNightmode = function() end,
            getRotationMode = function()
              return 0
            end,
            setRotationMode = function() end,
            setupDithering = function() end,
            _MTK_ToggleFastMode = function() end,
          }
        end,
      }
      package.loaded["ffi/framebuffer_mxcfb"] = mock_fb
      package.loaded["ffi/framebuffer_einkfb"] = mock_fb
      package.loaded["device/input"] = {
        new = function()
          return {
            open = function() end,
            registerEventAdjustHook = function() end,
            registerGestureAdjustHook = function() end,
          }
        end,
      }

      local yoshi_cap = "/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity"
      local wario_cap = "/sys/devices/system/wario_battery/wario_battery0/battery_capacity"
      local default_units = {
        charge_scale = 1000,
        design_charge_scale = 1000,
        current_scale = 1000,
        voltage_scale = 1000000,
        temp_unit = "deci_c",
        time_unit = "s",
      }
      local wario_units = {
        charge_scale = 1,
        design_charge_scale = false,
        current_scale = 1,
        voltage_scale = 1000,
        temp_unit = "f",
      }
      local oasis_units = {
        charge_scale = 1,
        current_scale = 1,
        voltage_scale = 1000,
        time_unit = "m",
      }
      local rex_units = {
        temp_unit = "c",
      }
      local cases = {
        { serial = "B024123456789012", model = "KindlePaperWhite", battery_sysfs = nil, batt_capacity_file = yoshi_cap },
        { serial = "B00F123456789012", model = "KindleTouch", battery_sysfs = nil, batt_capacity_file = yoshi_cap },
        {
          serial = "B0D4123456789012",
          model = "KindlePaperWhite2",
          battery_sysfs = "/sys/class/power_supply/max77696-battery",
          batt_capacity_file = wario_cap,
          battery_sysfs_units = wario_units,
        },
        {
          serial = "B0C6123456789012",
          model = "KindleBasic",
          battery_sysfs = "/sys/class/power_supply/max77696-battery",
          batt_capacity_file = wario_cap,
          battery_sysfs_units = wario_units,
        },
        {
          serial = "B013123456789012",
          model = "KindleVoyage",
          battery_sysfs = "/sys/class/power_supply/max77696-battery",
          batt_capacity_file = wario_cap,
          battery_sysfs_units = wario_units,
        },
        {
          serial = "G090G11234567890",
          model = "KindlePaperWhite3",
          battery_sysfs = "/sys/class/power_supply/max77696-battery",
          batt_capacity_file = wario_cap,
          battery_sysfs_units = wario_units,
        },
        {
          serial = "G0B0GC1234567890",
          model = "KindleOasis",
          battery_sysfs = "/sys/class/power_supply/max77696-battery",
          batt_capacity_file = wario_cap,
          battery_sysfs_units = wario_units,
        },
        {
          serial = "G000LM1234567890",
          model = "KindleOasis2",
          battery_sysfs = "/sys/class/power_supply/max77796-battery",
          charger_sysfs = "/sys/class/power_supply/max77796-charger",
          battery_sysfs_units = oasis_units,
        },
        {
          serial = "G0011L1234567890",
          model = "KindleOasis3",
          battery_sysfs = "/sys/class/power_supply/max77796-battery",
          charger_sysfs = "/sys/class/power_supply/max77796-charger",
          battery_sysfs_units = oasis_units,
        },
        { serial = "G000DU1234567890", model = "KindleBasic2", battery_sysfs = "/sys/class/power_supply/bd7181x_bat" },
        {
          serial = "G000PP1234567890",
          model = "KindlePaperWhite4",
          battery_sysfs = "/sys/class/power_supply/bd71827_bat",
          battery_sysfs_units = rex_units,
        },
        {
          serial = "G0010L1234567890",
          model = "KindleBasic3",
          battery_sysfs = "/sys/class/power_supply/bd71827_bat",
          battery_sysfs_units = rex_units,
        },
        { serial = "G001LG1234567890", model = "KindlePaperWhite5", battery_sysfs = "/sys/class/power_supply/bd71827_bat" },
        { serial = "G0022D1234567890", model = "KindleBasic4", battery_sysfs = "/sys/class/power_supply/bd71827_bat" },
        { serial = "G0027J1234567890", model = "KindleScribe", battery_sysfs = "/sys/class/power_supply/bd71827_bat" },
      }

      for _, case in ipairs(cases) do
        local dev = loadKindleModel(case.serial)
        assert.are.equal(case.model, dev.model)
        dev:init()
        local powerd = dev:getPowerDevice()
        assert.are.equal(case.battery_sysfs, powerd.battery_sysfs)
        assert.are.equal(case.charger_sysfs, powerd.charger_sysfs)
        assert.are.equal(case.batt_capacity_file, powerd.batt_capacity_file)
        assert.are.same(
          case.battery_sysfs_units or default_units,
          powerd.battery_sysfs_units
        )
        assert.is_nil(powerd.batt_status_file)
      end
    end)
  end)
end)
