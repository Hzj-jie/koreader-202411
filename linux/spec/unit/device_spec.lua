describe("device module", function()
  -- luacheck: push ignore
  local mock_fb, mock_input
  local iopen = io.open
  local ipopen = io.popen
  local osgetenv = os.getenv
  local ffi, C

  setup(function()
    local fb = require("ffi/framebuffer")
    mock_fb = {
      new = function()
        return {
          device = package.loaded.device,
          bb = require("ffi/blitbuffer").new(600, 800, 1),
          getRawSize = function()
            return { w = 600, h = 800 }
          end,
          getWidth = function()
            return 600
          end,
          getHeight = function()
            return 800
          end,
          getArea = function()
            return 600 * 800
          end,
          getDPI = function()
            return 72
          end,
          setViewport = function() end,
          getRotationMode = function()
            return 0
          end,
          getScreenMode = function()
            return "portrait"
          end,
          setRotationMode = function() end,
          scaleByDPI = fb.scaleByDPI,
          setWindowTitle = function() end,
          refreshFull = function() end,
          refreshA2 = function() end,
          refreshFast = function() end,
          refreshUI = function() end,
          refreshPartial = function() end,
          refreshNoMergeUI = function() end,
          refreshNoMergePartial = function() end,
          refreshFlashUI = function() end,
          refreshFlashPartial = function() end,
          getHWNightmode = function()
            return false
          end,
          setNightmode = function() end,
          beforePaint = function() end,
          afterPaint = function() end,
          setupDithering = function() end,
        }
      end,
    }
    require("commonrequire")
    package.unloadAll()
    ffi = require("ffi")
    C = ffi.C
    require("ffi/linux_input_h")
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    package.loaded["ffi/framebuffer_mxcfb"] = mock_fb
    mock_input = require("device/input")
    mock_input.input = {}
    mock_input.gameControllerRumble = function()
      return false
    end
    stub(mock_input, "open")
    stub(os, "getenv")
    stub(os, "execute")
    G_reader_settings:save("plugins_disabled", {
      statistics = true,
    })
  end)

  after_each(function()
    -- Don't let UIManager hang on to a stale Device reference, and vice-versa...
    package.unload("device")
    package.unload("device/generic/device")
    package.unload("device/generic/powerd")
    package.unload("ui/uimanager")
    package.unload("apps/reader/readerui")
    mock_input.open:revert()
    os.getenv:revert()
    os.execute:revert()

    os.getenv = osgetenv
    io.open = iopen
    io.popen = ipopen
  end)

  describe("kobo", function()
    local time
    local NickelConf
    setup(function()
      time = require("ui/time")
      NickelConf = require("device/kobo/nickel_conf")
    end)

    before_each(function()
      stub(NickelConf.frontLightLevel, "get")
      NickelConf.frontLightLevel.get.returns(0)
      stub(NickelConf.frontLightState, "get")
    end)

    after_each(function()
      NickelConf.frontLightLevel.get:revert()
      NickelConf.frontLightState.get:revert()
    end)

    it("should initialize properly on Kobo dahlia", function()
      os.getenv.returns("dahlia")
      local kobo_dev = require("device/kobo/device")

      kobo_dev:init()
      assert.is.same("Kobo_dahlia", kobo_dev.model)
    end)

    it(
      "should setup eventAdjustHooks properly for input on trilogy C",
      function()
        os.getenv.invokes(function(key)
          if key == "PRODUCT" then
            return "trilogy"
          elseif key == "MODEL_NUMBER" then
            return "320"
          else
            return osgetenv(key)
          end
        end)

        package.loaded["device/kobo/device"] = nil
        local kobo_dev = require("device/kobo/device")
        kobo_dev:init()
        local Screen = kobo_dev.screen

        assert.is.same("Kobo_trilogy_C", kobo_dev.model)
        local x, y = Screen:getWidth() - 5, 10
        -- mirror x, then switch_xy
        local ev_x = {
          type = C.EV_ABS,
          code = C.ABS_X,
          value = y,
          time = time:realtime(),
        }
        local ev_y = {
          type = C.EV_ABS,
          code = C.ABS_Y,
          value = Screen:getWidth() - 1 - x,
          time = time:realtime(),
        }

        kobo_dev.input:eventAdjustHook(ev_x)
        kobo_dev.input:eventAdjustHook(ev_y)
        assert.is.same(x, ev_y.value)
        assert.is.same(C.ABS_X, ev_y.code)
        assert.is.same(y, ev_x.value)
        assert.is.same(C.ABS_Y, ev_x.code)

        -- reset eventAdjustHook
        kobo_dev.input.eventAdjustHook = function() end
      end
    )

    it(
      "should setup eventAdjustHooks properly for trilogy with non-epoch ev time",
      function()
        -- This has no more value since #6798 as ev time can now stay
        -- non-epoch. Adjustments are made on first event handled, and
        -- have only effects when handling long-press (so, the long-press
        -- for dict lookup tests with test this).
        -- We just check here it still works with non-epoch ev time, as previous test
        os.getenv.invokes(function(key)
          if key == "PRODUCT" then
            return "trilogy"
          elseif key == "MODEL_NUMBER" then
            return "320"
          else
            return osgetenv(key)
          end
        end)

        package.loaded["device/kobo/device"] = nil
        local kobo_dev = require("device/kobo/device")
        kobo_dev:init()
        local Screen = kobo_dev.screen

        assert.is.same("Kobo_trilogy_C", kobo_dev.model)
        local x, y = Screen:getWidth() - 5, 10
        local ev_x = {
          type = C.EV_ABS,
          code = C.ABS_X,
          value = y,
          time = { sec = 1000 },
        }
        local ev_y = {
          type = C.EV_ABS,
          code = C.ABS_Y,
          value = Screen:getWidth() - 1 - x,
          time = { sec = 1000 },
        }

        kobo_dev.input:eventAdjustHook(ev_x)
        kobo_dev.input:eventAdjustHook(ev_y)
        assert.is.same(x, ev_y.value)
        assert.is.same(C.ABS_X, ev_y.code)
        assert.is.same(y, ev_x.value)
        assert.is.same(C.ABS_Y, ev_x.code)

        -- reset eventAdjustHook
        kobo_dev.input.eventAdjustHook = function() end
      end
    )

    it(
      "discovers bd71827_bat directory via automagic_sysfs on Libra 2",
      function()
        local lfs = require("libs/libkoreader-lfs")
        local orig_attrs = lfs.attributes
        local orig_loaded = package.loaded["device/kobo/device"]
        finally(function()
          lfs.attributes = orig_attrs
          package.loaded["device/kobo/device"] = orig_loaded
        end)

        os.getenv.invokes(function(key)
          if key == "PRODUCT" then
            return "io"
          elseif key == "MODEL_NUMBER" then
            return "384"
          else
            return osgetenv(key)
          end
        end)

        lfs.attributes = function(path, attr)
          if path == "/sys/class/power_supply/bd71827_bat" then
            return attr == "mode" and "directory" or { mode = "directory" }
          elseif path == "/sys/class/power_supply/battery" then
            return nil
          end
          return orig_attrs(path, attr)
        end

        package.loaded["device/kobo/device"] = nil
        local kobo_dev = require("device/kobo/device")
        kobo_dev:init()

        assert.are.equal(
          "/sys/class/power_supply/bd71827_bat",
          kobo_dev.battery_sysfs
        )
        assert.are.equal(
          "/sys/class/power_supply/bd71827_bat",
          kobo_dev:getPowerDevice().battery_sysfs
        )
      end
    )
  end)

  describe("kindle", function()
    local function stub_liblipcs_accessor()
      local LibLipcs = require("liblipcs")
      local orig_accessor = LibLipcs.accessor
      finally(function()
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
    end

    local function make_io_open_kindle_model_override(model_no)
      return function(filename, mode)
        if filename == "/proc/usid" then
          return {
            read = function()
              return model_no
            end,
            close = function() end,
          }
        else
          return iopen(filename, mode)
        end
      end
    end

    insulate("without framework", function()
      local mock_lipc = {
        init = function()
          return {
            set_int_property = mock(function() end),
            get_int_property = function()
              return 0
            end,
            get_string_property = function()
              return "string prop"
            end,
            set_string_property = function() end,
            register_int_property = function()
              return {}
            end,
            close = function() end,
          }
        end,
      }
      package.loaded["liblipclua"] = mock_lipc
      package.loaded["libopenlipclua"] = mock_lipc

      before_each(function()
        os.getenv.invokes(function(e)
          if e == "STOP_FRAMEWORK" then
            return "yes"
          else
            return osgetenv(e)
          end
        end)
      end)

      it("sets framework_lipc_handle", function()
        io.open = make_io_open_kindle_model_override("B013XX")

        local kindle_dev = require("device/kindle/device")
        assert.is.truthy(kindle_dev.framework_lipc_handle)
      end)

      it("reactivates voyage whispertouch keys", function()
        io.open = make_io_open_kindle_model_override("B013XX")

        local kindle_dev = require("device/kindle/device")
        local fw_lipc_handle = kindle_dev.framework_lipc_handle

        kindle_dev:init()

        for _, fsr_prop in pairs({
          "fsrkeypadEnable",
          "fsrkeypadPrevEnable",
          "fsrkeypadNextEnable",
        }) do
          assert
            .spy(fw_lipc_handle.l.set_int_property).was
            .called_with(fw_lipc_handle.l, "com.lab126.deviced", fsr_prop, 1)
        end
      end)
    end)

    insulate("with framework", function()
      it("does not set framework_lipc_handle", function()
        io.open = make_io_open_kindle_model_override("B013XX")

        local kindle_dev = require("device/kindle/device")
        assert.is.falsy(kindle_dev.framework_lipc_handle)
      end)
    end)

    it("should initialize voyage without error", function()
      stub_liblipcs_accessor()
      io.open = make_io_open_kindle_model_override("B013XX")

      local kindle_dev = require("device/kindle/device")
      assert.is.same(kindle_dev.model, "KindleVoyage")
      kindle_dev:init()
      assert.is.same(kindle_dev.input.event_map[104], "LPgBack")
      assert.is.same(kindle_dev.input.event_map[109], "LPgFwd")
      assert.is.same(kindle_dev.powerd.fl_min, 0)
      -- NOTE: fl_max + 1 since #5989
      assert.is.same(kindle_dev.powerd.fl_max, 25)
    end)

    it("should toggle frontlight", function()
      stub_liblipcs_accessor()
      io.open = function(filename, mode)
        if filename == "/proc/usid" then
          return {
            read = function()
              return "B013XX"
            end,
            close = function() end,
          }
        elseif filename == "/sys/class/backlight/max77696-bl/brightness" then
          return {
            read = function()
              return 12
            end,
            close = function() end,
          }
        else
          return iopen(filename, mode)
        end
      end

      local kindle_dev = require("device/kindle/device")
      kindle_dev:init()

      assert.is.same(kindle_dev.powerd.fl_intensity, 12)
      kindle_dev.powerd:setIntensity(5)
      assert.is.same(kindle_dev.powerd.fl_intensity, 5)

      kindle_dev.powerd:toggleFrontlight()
      -- Here be shenanigans: we don't override powerd's fl_intensity when we turn the light off,
      -- so that we can properly turn it back on at the previous intensity ;)
      assert.is.same(kindle_dev.powerd.fl_intensity, 5)
      -- But if we were to cat /sys/class/backlight/max77696-bl/brightness, it should now be 0.

      kindle_dev.powerd:toggleFrontlight()
      assert.is.same(kindle_dev.powerd.fl_intensity, 5)
      -- And /sys/class/backlight/max77696-bl/brightness is now !0
      -- (exact value is HW-dependent, each model has a different curve, we let lipc do the work for us).
    end)

    it("oasis should interpret orientation event", function()
      stub_liblipcs_accessor()
      package.unload("device/kindle/device")
      io.open = make_io_open_kindle_model_override("G0B0GCXXX")

      stub(mock_input.input, "waitForEvent")
      mock_input.input.waitForEvent.returns(true, {
        {
          type = C.EV_ABS,
          time = {
            usec = 450565,
            sec = 1471081881,
          },
          code = 24, -- C.ABS_PRESSURE
          value = 16,
        },
      })

      local UIManager = require("ui/uimanager")
      stub(UIManager, "onRotation")

      local kindle_dev = require("device/kindle/device")
      assert.is.same("KindleOasis", kindle_dev.model)
      kindle_dev:init()
      kindle_dev:lockGSensor(true)

      kindle_dev.input:waitEvent()
      assert.stub(UIManager.onRotation).was_called()

      mock_input.input.waitForEvent:revert()
      UIManager.onRotation:revert()
    end)
  end)

  describe("Flush book Settings for", function()
    local ffiUtil = require("ffi/util")
    local lfs = require("libs/libkoreader-lfs")
    local tmp_bat_dir

    setup(function()
      tmp_bat_dir = "/tmp/test_device_spec_bat_" .. ffiUtil.getpid()
      assert(lfs.mkdir(tmp_bat_dir))
      for name, content in pairs({ capacity = "80\n", status = "Discharging\n" }) do
        local f = assert(io.open(tmp_bat_dir .. "/" .. name, "w"))
        f:write(content)
        f:close()
      end
    end)

    teardown(function()
      if tmp_bat_dir then
        os.remove(tmp_bat_dir .. "/capacity")
        os.remove(tmp_bat_dir .. "/status")
        lfs.rmdir(tmp_bat_dir)
      end
    end)

    it("Kobo", function()
      os.getenv.invokes(function(key)
        if key == "PRODUCT" then
          return "trilogy"
        elseif key == "MODEL_NUMBER" then
          return "320"
        else
          return osgetenv(key)
        end
      end)
      -- Bypass frontend/device probeDevice, while making sure that it points to the right implementation
      local Device = require("device/kobo/device")
      -- Apparently common isn't setup properly in the testsuite, so we can't have nice things
      stub(Device, "initNetworkManager")
      stub(Device, "suspend")
      Device:init()
      -- Don't poke the fl or require real hardware sysfs in the test sandbox
      Device.powerd.fl = nil
      Device.powerd.battery_sysfs = tmp_bat_dir
      package.loaded.device = Device

      local UIManager = require("ui/uimanager")
      -- Generic's onPowerEvent may request a repaint, but we can't do that
      stub(UIManager, "forceRepaint")
      UIManager:init()

      local sample_pdf = "spec/front/unit/data/tall.pdf"
      local ReaderUI = require("apps/reader/readerui")
      ReaderUI:showReader(sample_pdf)
      local readerui = ReaderUI.instance
      -- Busted stub table is incompatible with EventListener:handleEvent array check
      local onFlushSettings_called = 0
      readerui.onFlushSettings = function(self, ...)
        onFlushSettings_called = onFlushSettings_called + 1
      end
      UIManager.event_handlers.PowerPress()
      UIManager.event_handlers.PowerRelease()
      assert.is.same(1, onFlushSettings_called)

      UIManager.forceRepaint:revert()
      Device.initNetworkManager:revert()
      Device.suspend:revert()
      Device.screen_saver_mode = false
      readerui:onClose()
    end)

    it("Cervantes", function()
      io.popen = function(filename, mode)
        if filename:find("/usr/bin/ntxinfo") then
          return {
            read = function()
              return 68 -- Cervantes4
            end,
            close = function() end,
          }
        else
          return ipopen(filename, mode)
        end
      end

      local Device = require("device/cervantes/device")
      stub(Device, "initNetworkManager")
      stub(Device, "suspend")
      Device:init()
      Device.powerd.fl = nil
      Device.powerd.battery_sysfs = tmp_bat_dir
      package.loaded.device = Device

      local UIManager = require("ui/uimanager")
      stub(UIManager, "forceRepaint")
      UIManager:init()

      local sample_pdf = "spec/front/unit/data/tall.pdf"
      local ReaderUI = require("apps/reader/readerui")
      ReaderUI:showReader(sample_pdf)
      local readerui = ReaderUI.instance
      local onFlushSettings_called = 0
      readerui.onFlushSettings = function(self, ...)
        onFlushSettings_called = onFlushSettings_called + 1
      end
      UIManager.event_handlers.PowerPress()
      UIManager.event_handlers.PowerRelease()
      assert.is.same(1, onFlushSettings_called)

      UIManager.forceRepaint:revert()
      Device.initNetworkManager:revert()
      Device.suspend:revert()
      Device.screen_saver_mode = false
      readerui:onClose()
    end)

    it("Remarkable", function()
      io.open = function(filename, mode)
        if filename == "/usr/bin/xochitl" then
          return {
            read = function()
              return true
            end,
            close = function() end,
          }
        elseif filename == "/sys/devices/soc0/machine" then
          return {
            read = function()
              return "reMarkable", "generic"
            end,
            close = function() end,
          }
        else
          return iopen(filename, mode)
        end
      end
      local Device = require("device/remarkable/device")
      stub(Device, "initNetworkManager")
      stub(Device, "suspend")
      Device:init()
      Device.powerd.fl = nil
      Device.powerd.battery_sysfs = tmp_bat_dir
      package.loaded.device = Device

      local UIManager = require("ui/uimanager")
      stub(UIManager, "forceRepaint")
      UIManager:init()

      local sample_pdf = "spec/front/unit/data/tall.pdf"
      local ReaderUI = require("apps/reader/readerui")
      ReaderUI:showReader(sample_pdf)
      local readerui = ReaderUI.instance
      local onFlushSettings_called = 0
      readerui.onFlushSettings = function(self, ...)
        onFlushSettings_called = onFlushSettings_called + 1
      end
      UIManager.event_handlers.PowerPress()
      UIManager.event_handlers.PowerRelease()
      assert.is.same(1, onFlushSettings_called)

      UIManager.forceRepaint:revert()
      Device.initNetworkManager:revert()
      Device.suspend:revert()
      Device.screen_saver_mode = false
      readerui:onClose()
    end)

    it("SDL", function()
      local Device = require("device/sdl/device")
      stub(Device, "initNetworkManager")
      stub(Device, "suspend")
      Device:init()
      package.loaded.device = Device

      local UIManager = require("ui/uimanager")
      stub(UIManager, "forceRepaint")
      UIManager:init()

      local sample_pdf = "spec/front/unit/data/tall.pdf"
      local ReaderUI = require("apps/reader/readerui")
      ReaderUI:showReader(sample_pdf)
      local readerui = ReaderUI.instance
      local onFlushSettings_called = 0
      readerui.onFlushSettings = function(self, ...)
        onFlushSettings_called = onFlushSettings_called + 1
      end
      -- UIManager.event_handlers.PowerPress() -- We only fake a Release event on the Emu
      UIManager.event_handlers.PowerRelease()
      assert.is.same(1, onFlushSettings_called)

      UIManager.forceRepaint:revert()
      Device.initNetworkManager:revert()
      Device.suspend:revert()
      Device.screen_saver_mode = false
      readerui:onClose()
    end)
  end)

  describe("generic device", function()
    local Generic, Screen
    local test_dev
    local util = require("util")

    before_each(function()
      Generic = require("device/generic/device")
      Screen = mock_fb.new()
      Screen.setDPI = spy(function() end)
      Screen.getHWNightmode = function()
        return false
      end
      Screen.setNightmode = spy(function() end)
      Screen.setupDithering = spy(function() end)
      Screen.toggleHWDithering = spy(function() end)
      Screen.toggleSWDithering = spy(function() end)
      Screen.close = spy(function() end)
      Screen.refreshFull = spy(function() end)

      test_dev = Generic:extend({
        model = "GenericTestModel",
        screen = Screen,
        hasKeys = util.yes,
        hasGSensor = util.yes,
        hasEinkScreen = util.yes,
        hasWifiToggle = util.yes,
        isTouchDevice = util.yes,
        canUseCBB = util.no,
        canHWDither = util.yes,
        disableKeyRepeat = spy(function() end),
        restoreKeyRepeat = spy(function() end),
        setupChargingLED = spy(function() end),
        saveSettings = spy(function() end),
        suspend = spy(function() end),
        resume = spy(function() end),
      })

      test_dev.input = {
        event_map = {
          [104] = "LPgBack",
          [109] = "LPgFwd",
          [114] = "RPgBack",
          [119] = "RPgFwd",
        },
        toggleGyroEvents = spy(function() end),
        registerEventAdjustHook = spy(function() end),
        adjustTouchTranslate = function() end,
        gesture_detector = {
          init = spy(function() end),
        },
        UIManagerReady = spy(function() end),
        teardown = spy(function() end),
      }

      test_dev.powerd = {
        UIManagerReady = spy(function() end),
        initSuspend = spy(function() end),
        initWakeup = spy(function() end),
        beforeSuspend = spy(function() end),
        afterResume = spy(function() end),
        invalidateCapacityCache = spy(function() end),
      }

      local UIManager = require("ui/uimanager")
      test_dev:_UIManagerReady(UIManager)
    end)

    describe("button inversion", function()
      it("inverts all page turn buttons", function()
        test_dev:invertButtons()
        assert.is_equal("LPgFwd", test_dev.input.event_map[104])
        assert.is_equal("LPgBack", test_dev.input.event_map[109])
        assert.is_equal("RPgFwd", test_dev.input.event_map[114])
        assert.is_equal("RPgBack", test_dev.input.event_map[119])
      end)

      it("inverts left page turn buttons only", function()
        test_dev:invertButtonsLeft()
        assert.is_equal("LPgFwd", test_dev.input.event_map[104])
        assert.is_equal("LPgBack", test_dev.input.event_map[109])
        assert.is_equal("RPgBack", test_dev.input.event_map[114])
        assert.is_equal("RPgFwd", test_dev.input.event_map[119])
      end)

      it("inverts right page turn buttons only", function()
        test_dev:invertButtonsRight()
        assert.is_equal("LPgBack", test_dev.input.event_map[104])
        assert.is_equal("LPgFwd", test_dev.input.event_map[109])
        assert.is_equal("RPgFwd", test_dev.input.event_map[114])
        assert.is_equal("RPgBack", test_dev.input.event_map[119])
      end)

      it("handles button inversion safely when hasKeys is false", function()
        test_dev.hasKeys = util.no
        test_dev:invertButtons()
        assert.is_equal("LPgBack", test_dev.input.event_map[104])
      end)
    end)

    describe("gsensor and gyro controls", function()
      it("toggles gsensor", function()
        test_dev:toggleGSensor(true)
        assert
          .spy(test_dev.input.toggleGyroEvents).was
          .called_with(test_dev.input, true)

        test_dev:toggleGSensor(false)
        assert
          .spy(test_dev.input.toggleGyroEvents).was
          .called_with(test_dev.input, false)
      end)

      it("locks and unlocks gsensor", function()
        test_dev:lockGSensor(true)
        assert.is_true(test_dev:isGSensorLocked())

        test_dev:lockGSensor(false)
        assert.is_false(test_dev:isGSensorLocked())

        -- Toggle mode
        test_dev:lockGSensor()
        assert.is_true(test_dev:isGSensorLocked())
        test_dev:lockGSensor()
        assert.is_false(test_dev:isGSensorLocked())
      end)

      it("does nothing when device has no gsensor", function()
        test_dev.hasGSensor = util.no
        test_dev:toggleGSensor(true)
        test_dev:lockGSensor(true)
        assert.is_false(test_dev:isGSensorLocked())
      end)
    end)

    describe("init and viewport", function()
      it("raises error if screen is not provided", function()
        test_dev.screen = nil
        assert.has_error(function()
          test_dev:init()
        end)
      end)

      it(
        "initializes device, registers viewport hook, and sets properties",
        function()
          test_dev.viewport = { x = 10, y = 20 }
          test_dev.screen.setViewport = spy(function() end)
          test_dev:init()

          assert.spy(test_dev.screen.setViewport).was_called()
          assert.spy(test_dev.input.registerEventAdjustHook).was_called()
          assert.is_function(test_dev.screen.getSize)
          local sz = test_dev.screen:getSize()
          assert.is_equal(600, sz.w)
          assert.is_equal(800, sz.h)
          assert.is_nil(rawget(sz, "x"))
          assert.is_nil(rawget(sz, "y"))

          local orig_raw = test_dev.screen.getRawSize
          test_dev.screen.getRawSize = function()
            return { x = 10, y = 20, w = 600, h = 800 }
          end
          finally(function()
            test_dev.screen.getRawSize = orig_raw
          end)
          local offset_sz = test_dev.screen:getSize()
          assert.is_equal(10, rawget(offset_sz, "x"))
          assert.is_equal(20, rawget(offset_sz, "y"))
        end
      )

      it("initializes color rendering settings", function()
        test_dev.hasColorScreen = util.yes
        test_dev:init()
        assert.is_true(test_dev.screen:isColorEnabled())
      end)

      it("sets screen DPI and triggers gesture detector init", function()
        test_dev.display_dpi = 300
        assert.is_equal(300, test_dev:getDeviceScreenDPI())
        assert.is_equal(test_dev.powerd, test_dev:getPowerDevice())

        test_dev:setScreenDPI(212)
        assert.spy(test_dev.screen.setDPI).was_called_with(test_dev.screen, 212)
        assert.spy(test_dev.input.gesture_detector.init).was_called()
      end)
    end)

    describe("power and lifecycle hooks", function()
      it("handles _UIManagerReady and sets event handlers", function()
        local UIManager = require("ui/uimanager")
        test_dev:_UIManagerReady(UIManager)
        assert.is_function(UIManager.event_handlers.Suspend)
        assert.is_function(UIManager.event_handlers.Resume)

        UIManager.event_handlers.Suspend()
        assert.spy(test_dev.powerd.beforeSuspend).was_called()

        UIManager.event_handlers.Resume()
        assert.spy(test_dev.powerd.afterResume).was_called()
      end)

      it("executes _beforeCharging and _afterNotCharging", function()
        local UIManager = require("ui/uimanager")
        stub(UIManager, "broadcastEvent")
        finally(function()
          UIManager.broadcastEvent:revert()
        end)
        test_dev._updateChargingLED = spy(function() end)

        test_dev.powerd.invalidateCapacityCache:clear()
        test_dev._updateChargingLED:clear()
        UIManager.broadcastEvent:clear()
        test_dev:_beforeCharging()
        assert.spy(test_dev.powerd.invalidateCapacityCache).was_called(1)
        assert.spy(test_dev._updateChargingLED).was_called(1)
        assert.stub(UIManager.broadcastEvent).was_called(1)

        test_dev.powerd.invalidateCapacityCache:clear()
        test_dev._updateChargingLED:clear()
        UIManager.broadcastEvent:clear()
        test_dev:_afterNotCharging()
        assert.spy(test_dev.powerd.invalidateCapacityCache).was_called(1)
        assert.spy(test_dev._updateChargingLED).was_called(1)
        assert.stub(UIManager.broadcastEvent).was_called(1)
      end)

      it(
        "handles handlePowerEvent in screensaver mode with closed cover",
        function()
          test_dev.screen_saver_mode = true
          test_dev.is_cover_closed = true
          test_dev.rescheduleSuspend = spy(function() end)

          test_dev:handlePowerEvent("Power")
          assert.spy(test_dev.rescheduleSuspend).was_called()
        end
      )

      it(
        "handles handlePowerEvent in screensaver mode with open cover",
        function()
          test_dev.screen_saver_mode = true
          test_dev.is_cover_closed = false
          local Screensaver = require("ui/screensaver")
          local calls = {}
          stub(test_dev, "resume", function()
            table.insert(calls, "resume")
          end)
          stub(test_dev.powerd, "initWakeup", function()
            table.insert(calls, "powerd:initWakeup")
          end)
          stub(Screensaver, "close", function()
            table.insert(calls, "Screensaver:close")
            return true
          end)
          stub(test_dev.powerd, "afterResume", function()
            table.insert(calls, "powerd:afterResume")
          end)
          finally(function()
            Screensaver.close:revert()
          end)

          test_dev:handlePowerEvent("Power")
          assert.are.same({
            "resume",
            "powerd:initWakeup",
            "Screensaver:close",
            "powerd:afterResume",
          }, calls)
        end
      )

      it("handles handlePowerEvent suspending when awake", function()
        test_dev.screen_saver_mode = false
        local Screensaver = require("ui/screensaver")
        local NetworkMgr = require("ui/network/manager")
        local calls = {}
        test_dev.hasWifiToggle = function()
          return true
        end
        test_dev.needsScreenRefreshAfterResume = function()
          return true
        end
        stub(test_dev.powerd, "initSuspend", function()
          table.insert(calls, "powerd:initSuspend")
        end)
        stub(Screensaver, "setup", function()
          table.insert(calls, "Screensaver:setup")
        end)
        stub(NetworkMgr, "toggleWifiOff", function()
          table.insert(calls, "NetworkMgr:toggleWifiOff")
        end)
        stub(Screensaver, "show", function()
          table.insert(calls, "Screensaver:show")
        end)
        stub(test_dev.screen, "refreshFull", function()
          table.insert(calls, "screen:refreshFull")
        end)
        stub(test_dev.powerd, "beforeSuspend", function()
          table.insert(calls, "powerd:beforeSuspend")
        end)
        test_dev.rescheduleSuspend = spy(function()
          table.insert(calls, "rescheduleSuspend")
        end)
        finally(function()
          Screensaver.setup:revert()
          NetworkMgr.toggleWifiOff:revert()
          Screensaver.show:revert()
          test_dev.screen.refreshFull:revert()
        end)

        test_dev:handlePowerEvent("Power")
        assert.are.same({
          "powerd:initSuspend",
          "Screensaver:setup",
          "NetworkMgr:toggleWifiOff",
          "Screensaver:show",
          "screen:refreshFull",
          "powerd:beforeSuspend",
          "rescheduleSuspend",
        }, calls)
      end)

      it(
        "handles handlePowerEvent re-suspending with screen_saver_lock",
        function()
          test_dev.screen_saver_mode = true
          test_dev.screen_saver_lock = true
          local NetworkMgr = require("ui/network/manager")
          local calls = {}
          test_dev.hasWifiToggle = function()
            return true
          end
          stub(test_dev.powerd, "initSuspend", function()
            table.insert(calls, "powerd:initSuspend")
          end)
          stub(NetworkMgr, "toggleWifiOff", function()
            table.insert(calls, "NetworkMgr:toggleWifiOff")
          end)
          stub(test_dev.powerd, "beforeSuspend", function()
            table.insert(calls, "powerd:beforeSuspend")
          end)
          test_dev.rescheduleSuspend = spy(function()
            table.insert(calls, "rescheduleSuspend")
          end)
          finally(function()
            NetworkMgr.toggleWifiOff:revert()
          end)

          test_dev:handlePowerEvent("Suspend")
          assert.are.same({
            "powerd:initSuspend",
            "powerd:beforeSuspend",
            "NetworkMgr:toggleWifiOff",
            "rescheduleSuspend",
          }, calls)
        end
      )
    end)

    describe("helper methods", function()
      it("checks canExecuteScript for supported extensions", function()
        assert.is_true(test_dev:canExecuteScript("test.sh"))
        assert.is_true(test_dev:canExecuteScript("SCRIPT.PY"))
        assert.is_nil(test_dev:canExecuteScript("test.lua"))
        assert.is_nil(test_dev:canExecuteScript("test.txt"))
      end)

      it("checks path validation, info, and ota model", function()
        assert.is_equal("GenericTestModel", test_dev:info())
        test_dev.ota_model = "test_ota"
        local model, typ = test_dev:otaModel()
        assert.is_equal("test_ota", model)
        assert.is_equal("ota", typ)
        assert.is_equal(0, test_dev:ambientBrightnessLevel())
        assert.is_true(test_dev:isStartupScriptUpToDate())
        assert.is_true(test_dev:isAlwaysFullscreen())
        assert.is_false(test_dev:supportsScreensaver())
      end)

      describe("Device:unpackArchive", function()
        local ffiUtil = require("ffi/util")
        local base_tmp_dir = (os.getenv("TMPDIR") or "/tmp") .. "/device_spec_" .. ffiUtil.getpid()

        local function rm_rf(path)
          local lfs = require("libs/libkoreader-lfs")
          local attr = lfs.attributes(path)
          if not attr then return end
          if attr.mode == "directory" then
            for file in lfs.dir(path) do
              if file ~= "." and file ~= ".." then
                rm_rf(path .. "/" .. file)
              end
            end
            lfs.rmdir(path)
          else
            os.remove(path)
          end
        end

        local function mkdir_p(path)
          local lfs = require("libs/libkoreader-lfs")
          local current = ""
          for part in path:gmatch("[^/]+") do
            current = current .. "/" .. part
            lfs.mkdir(current)
          end
        end

        local function write_ustar_archive(path, entries)
          local function make_tar_header(name, typeflag, linkname, size)
            size = size or 0
            local b = {}
            for i = 1, 512 do b[i] = 0 end
            local function put(offset, str)
              for i = 1, #str do
                b[offset + i] = str:byte(i)
              end
            end
            put(0, name)
            put(100, "0000644\0")
            put(108, "0000000\0")
            put(116, "0000000\0")
            put(124, string.format("%011o\0", size))
            put(136, "00000000000\0")
            put(156, typeflag)
            if linkname then
              put(157, linkname)
            end
            put(257, "ustar\0")
            put(263, "00")
            local sum = 8 * 32
            for i = 1, 512 do
              if i < 149 or i > 156 then
                sum = sum + b[i]
              end
            end
            put(148, string.format("%06o\0 ", sum))
            local chars = {}
            for i = 1, 512 do
              chars[i] = string.char(b[i])
            end
            return table.concat(chars)
          end

          local f = assert(io.open(path, "wb"))
          for __, e in ipairs(entries) do
            local data = e.data or ""
            f:write(make_tar_header(e.name, e.typeflag, e.linkname, #data))
            if #data > 0 then
              f:write(data)
              local pad = (512 - (#data % 512)) % 512
              if pad > 0 then
                f:write(string.rep("\0", pad))
              end
            end
          end
          f:write(string.rep("\0", 1024))
          f:close()
        end

        it("unpacks archives using libarchive including stripped root", function()
          finally(function()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(base_tmp_dir)

          local ZipWriter = require("ffi/zipwriter")
          local test_zip = base_tmp_dir .. "/test_archive.zip"
          local zw = ZipWriter:new()
          assert.is_true(zw:open(test_zip))
          zw:add("root_folder/hello.txt", "hello archive world\n", true)
          assert.is_true(zw:close())

          local out_normal = base_tmp_dir .. "/test_unpack_normal"
          local out_stripped = base_tmp_dir .. "/test_unpack_stripped"

          local ok, err = test_dev:unpackArchive(test_zip, out_normal, false)
          assert.is_true(ok)
          assert.is_nil(err)
          local f1 = io.open(out_normal .. "/root_folder/hello.txt", "r")
          assert.is_not_nil(f1)
          assert.are.equal("hello archive world", f1:read("*l"))
          f1:close()

          local ok_strip, err_strip =
            test_dev:unpackArchive(test_zip, out_stripped, true)
          assert.is_true(ok_strip)
          assert.is_nil(err_strip)
          local f2 = io.open(out_stripped .. "/hello.txt", "r")
          assert.is_not_nil(f2)
          assert.are.equal("hello archive world", f2:read("*l"))
          f2:close()

          local bad_ok, bad_err =
            test_dev:unpackArchive(base_tmp_dir .. "/nonexistent_archive.zip", base_tmp_dir .. "/test_unpack_bad")
          assert.is_false(bad_ok)
          assert.is_string(bad_err)

          local inv_ok, inv_err =
            test_dev:unpackArchive("spec/unit/data/sample.txt", base_tmp_dir .. "/test_unpack_bad")
          assert.is_false(inv_ok)
          assert.is_string(inv_err)
        end)

        it("refuses to extract symlinks and prevents writing outside destination", function()
          finally(function()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          local outside_dir = base_tmp_dir .. "/outside"
          local extract_to = base_tmp_dir .. "/extract"
          local tar_path = base_tmp_dir .. "/symlink_attack.tar"
          mkdir_p(outside_dir)
          mkdir_p(extract_to)

          write_ustar_archive(tar_path, {
            { name = "dict/link", typeflag = "2", linkname = outside_dir },
            { name = "dict/link/pwned.txt", typeflag = "0", data = "pwned\n" },
          })

          local ok, err = test_dev:unpackArchive(tar_path, extract_to, false)
          assert.is_false(ok)
          assert.is_string(err)

          local f = io.open(outside_dir .. "/pwned.txt", "r")
          assert.is_nil(f)
        end)

        it("refuses to extract hardlinks and preserves outside target files", function()
          finally(function()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          local outside_target = base_tmp_dir .. "/outside_target.ifo"
          local extract_to = base_tmp_dir .. "/extract"
          local tar_path = base_tmp_dir .. "/hardlink_attack.tar"
          mkdir_p(extract_to)

          local f_target = assert(io.open(outside_target, "w"))
          f_target:write("original target content\n")
          f_target:close()

          write_ustar_archive(tar_path, {
            { name = "dict/x.ifo", typeflag = "1", linkname = outside_target },
          })

          local ok, err = test_dev:unpackArchive(tar_path, extract_to, false)
          assert.is_false(ok)
          assert.is_string(err)

          local f_extracted = io.open(extract_to .. "/dict/x.ifo", "r")
          assert.is_nil(f_extracted)

          local lfs = require("libs/libkoreader-lfs")
          assert.are.equal(1, lfs.attributes(outside_target, "nlink"))
          local f_read = assert(io.open(outside_target, "r"))
          assert.are.equal("original target content\n", f_read:read("*a"))
          f_read:close()
        end)

        it("sets err when Reader:extractToPath receives a missing entry key", function()
          local arc = require("ffi/archiver").Reader:new()
          finally(function()
            arc:close()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(base_tmp_dir)

          local tar_path = base_tmp_dir .. "/missing_key.tar"
          write_ustar_archive(tar_path, {
            { name = "present.txt", typeflag = "0", data = "ok\n" },
          })
          assert.is_true(arc:open(tar_path))

          local ok, err = arc:extractToPath("missing.txt", base_tmp_dir .. "/out.txt")
          assert.is_false(ok)
          assert.are.equal("no such path", err)
          assert.are.equal("no such path", arc.err)
        end)

        it("fails unpackArchive when extractToPath returns false with nil arc.err", function()
          local Reader = require("ffi/archiver").Reader
          stub(Reader, "extractToPath", function()
            return false
          end)
          finally(function()
            Reader.extractToPath:revert()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(base_tmp_dir .. "/extract")

          local tar_path = base_tmp_dir .. "/extract_fail.tar"
          write_ustar_archive(tar_path, {
            { name = "dict/a.txt", typeflag = "0", data = "hello\n" },
          })

          local ok, err = test_dev:unpackArchive(tar_path, base_tmp_dir .. "/extract", false)
          assert.is_false(ok)
          assert.is_string(err)
        end)

        it("returns error string from Reader:extractToPath when libarchive extraction fails", function()
          local arc = require("ffi/archiver").Reader:new()
          finally(function()
            arc:close()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(base_tmp_dir .. "/extract")

          local tar_path = base_tmp_dir .. "/dotdot_attack.tar"
          write_ustar_archive(tar_path, {
            { name = "sub/../escape.txt", typeflag = "0", data = "escape\n" },
          })
          assert.is_true(arc:open(tar_path))

          local entry = arc:next()
          assert.is_not_nil(entry)
          local ok, err = arc:extractToPath(entry.path, base_tmp_dir .. "/extract/" .. entry.path)
          assert.is_false(ok)
          assert.is_string(err)
          assert.are.equal(arc.err, err)
          assert.is_nil(io.open(base_tmp_dir .. "/extract/escape.txt", "r"))
        end)

        it("seeks and extracts after Reader:close(true)", function()
          local arc = require("ffi/archiver").Reader:new()
          finally(function()
            arc:close()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(base_tmp_dir .. "/out")

          local tar_path = base_tmp_dir .. "/reopen_seek.tar"
          write_ustar_archive(tar_path, {
            { name = "first.txt", typeflag = "0", data = "first\n" },
            { name = "second.txt", typeflag = "0", data = "second\n" },
          })
          assert.is_true(arc:open(tar_path))
          for _ in arc:iterate() do end

          arc:close(true)
          local found = arc:seek("first.txt")
          assert.is_not_nil(found)
          assert.are.equal("first.txt", found.path)

          local out_file = base_tmp_dir .. "/out/first.txt"
          local ok, err = arc:extractToPath("first.txt", out_file)
          assert.is_true(ok)
          assert.is_nil(err)
          local f = assert(io.open(out_file, "r"))
          assert.are.equal("first", f:read("*l"))
          f:close()
        end)

        it("refuses to extract through pre-existing symlinks in destination directory", function()
          local lfs = require("libs/libkoreader-lfs")
          local outside_dir = base_tmp_dir .. "/outside_pre"
          local extract_to = base_tmp_dir .. "/extract_pre"
          local link_path = extract_to .. "/linked_sub"
          finally(function()
            os.remove(link_path)
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(outside_dir)
          mkdir_p(extract_to)
          assert(lfs.link(outside_dir, link_path, true))

          local tar_path = base_tmp_dir .. "/preexisting_symlink.tar"
          write_ustar_archive(tar_path, {
            { name = "linked_sub/pwned.txt", typeflag = "0", data = "pwned\n" },
          })

          local ok, err = test_dev:unpackArchive(tar_path, extract_to, false)
          assert.is_false(ok)
          assert.is_string(err)
          assert.is_nil(io.open(outside_dir .. "/pwned.txt", "r"))
        end)

        it("logs arc.err and appends it to the error message on failure", function()
          local logger = require("logger")
          local gettext = require("gettext")
          local BD = require("ui/bidi")
          local warn_calls = {}
          stub(logger, "warn", function(...)
            table.insert(warn_calls, { ... })
          end)
          finally(function()
            logger.warn:revert()
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(base_tmp_dir .. "/extract")

          local bad_archive = "spec/unit/data/sample.txt"
          local open_ok, open_err = test_dev:unpackArchive(bad_archive, base_tmp_dir .. "/extract", false)
          assert.is_false(open_ok)
          assert.are.equal(1, #warn_calls)
          assert.is_string(warn_calls[1][3])
          assert.is_true(#warn_calls[1][3] > 0)
          assert.are.equal(
            ffiUtil.template(gettext("Extracting archive failed:\n\n%1"), BD.filepath(bad_archive))
              .. "\n\n"
              .. warn_calls[1][3],
            open_err
          )

          local tar_path = base_tmp_dir .. "/escape.tar"
          write_ustar_archive(tar_path, {
            { name = "sub/../escape.txt", typeflag = "0", data = "bad\n" },
          })
          local ext_ok, ext_err = test_dev:unpackArchive(tar_path, base_tmp_dir .. "/extract", false)
          assert.is_false(ext_ok)
          assert.are.equal(2, #warn_calls)
          assert.is_string(warn_calls[2][3])
          assert.is_true(#warn_calls[2][3] > 0)
          assert.are.equal(
            ffiUtil.template(gettext("Extracting archive failed:\n\n%1"), BD.filepath(tar_path))
              .. "\n\n"
              .. warn_calls[2][3],
            ext_err
          )
        end)

        it("extracts into existing and new dirs under a symlinked ancestor", function()
          local lfs = require("libs/libkoreader-lfs")
          local real_parent = base_tmp_dir .. "/real_parent"
          local sym_parent = base_tmp_dir .. "/sym_parent"
          local sym_extract = base_tmp_dir .. "/sym_extract"
          finally(function()
            os.remove(sym_parent)
            os.remove(sym_extract)
            rm_rf(base_tmp_dir)
          end)
          rm_rf(base_tmp_dir)
          mkdir_p(real_parent .. "/existing")
          mkdir_p(real_parent .. "/direct_target")
          assert(lfs.link(real_parent, sym_parent, true))
          assert(lfs.link(real_parent .. "/direct_target", sym_extract, true))

          local tar_path = base_tmp_dir .. "/valid.tar"
          write_ustar_archive(tar_path, {
            { name = "a.txt", typeflag = "0", data = "hello\n" },
          })

          for _, case in ipairs({
            { dest = sym_parent .. "/existing", verify = real_parent .. "/existing/a.txt" },
            { dest = sym_parent .. "/new_sub/nested", verify = real_parent .. "/new_sub/nested/a.txt" },
            { dest = sym_extract, verify = real_parent .. "/direct_target/a.txt" },
          }) do
            local ok, err = test_dev:unpackArchive(tar_path, case.dest, false)
            assert.is_true(ok)
            assert.is_nil(err)
            local f = assert(io.open(case.verify, "r"))
            assert.are.equal("hello", f:read("*l"))
            f:close()
          end
        end)
      end)

      it(
        "shows dismissable InfoMessage on install Later and quits 85 on Install",
        function()
          local UIManager = require("ui/uimanager")
          local shown = {}
          stub(UIManager, "show", function(_, widget)
            table.insert(shown, widget)
          end)
          stub(UIManager, "quit")
          stub(UIManager, "broadcastEvent", function(_, event)
            if event.handler == "onExitKOReader" and event.args[1] then
              event.args[1]()
            end
          end)
          finally(function()
            UIManager.show:revert()
            UIManager.quit:revert()
            UIManager.broadcastEvent:revert()
          end)

          test_dev:install()
          local confirm = shown[1]
          assert.is_table(confirm)

          confirm.cancel_callback()
          local later_info = shown[2]
          assert.is_table(later_info)
          assert.is_true(later_info.dismissable)
          assert.is_not_nil(later_info.key_events.AnyKeyPressed)

          confirm.ok_callback()
          assert.spy(test_dev.saveSettings).was_called()
          assert.stub(UIManager.quit).was_called_with(UIManager, 85)
        end
      )

      it("executes exit teardown cleanly", function()
        test_dev.orig_hw_nightmode = false
        test_dev:exit()
        assert.spy(test_dev.saveSettings).was_called()
        assert.spy(test_dev.screen.close).was_called()
        assert.spy(test_dev.input.teardown).was_called()
      end)
    end)

    describe("route and network diagnostics", function()
      it("parses routing table in getDefaultRoute", function()
        local sample_route = "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n"
          .. "eth0\t00000000\t0101A8C0\t0003\t0\t0\t0\t00000000\t0\t0\t0\n"
          .. "wlan0\t00000000\t010010AC\t0003\t0\t0\t0\t00000000\t0\t0\t0\n"

        io.open = function(path, mode)
          if path == "/proc/net/route" then
            local lines = {}
            for line in sample_route:gmatch("([^\n]+)") do
              table.insert(lines, line)
            end
            local idx = 0
            return {
              lines = function()
                return function()
                  idx = idx + 1
                  return lines[idx]
                end
              end,
              close = function() end,
            }
          end
          return iopen(path, mode)
        end

        local gw = test_dev:getDefaultRoute("eth0")
        assert.is_string(gw)
        assert.is_equal("192.168.1.1", gw)

        local gw_wlan = test_dev:getDefaultRoute("wlan0")
        assert.is_string(gw_wlan)
        assert.is_equal("172.16.0.1", gw_wlan)
      end)

      it("computes internet checksum according to RFC 1071", function()
        local get_upvalue = function(fn, target_name)
          for i = 1, 50 do
            local name, val = debug.getupvalue(fn, i)
            if not name then
              break
            end
            if name == target_name then
              return val
            end
          end
        end
        local inet_cksum = get_upvalue(test_dev.ping4, "inet_cksum")
        assert.is_function(inet_cksum)
        local bytes = ffi.new(
          "uint8_t[8]",
          { 0x00, 0x01, 0xf2, 0x03, 0xf4, 0xf5, 0xf6, 0xf7 }
        )
        local cksum = inet_cksum(ffi.cast("const void *", bytes), 8)
        assert.are.equal(0x0d22, tonumber(cksum))

        local odd_bytes = ffi.new("uint8_t[3]", { 0x01, 0x02, 0x03 })
        local odd_cksum = inet_cksum(ffi.cast("const void *", odd_bytes), 3)
        assert.are.equal(0xfdfb, tonumber(odd_cksum))
      end)
    end)

    it("leaves toggleKeepAlive nil on Generic device", function()
      local Generic = require("device/generic/device")
      assert.is_nil(Generic.toggleKeepAlive)
    end)
  end)
  -- luacheck: pop
end)
