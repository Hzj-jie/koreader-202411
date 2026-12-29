describe("BatteryState plugin tests #nocov", function()
  local MockTime, gettext, module, time

  local stub_ui = {
    menu = {
      registerToMainMenu = function() end,
    },
  }

  local stat = function() --luacheck: ignore
    return module:new({ ui = stub_ui }):stat()
  end

  local function resetAll(widget)
    widget:reset(true, true, "test reset", true)
    local State = getmetatable(widget.awake_state)
    widget.charging_state = State:new()
    widget.awake_state = State:new()
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    gettext = require("gettext")
    require("document/canvascontext"):init(require("device"))
    time = require("ui/time")
    MockTime = require("mock_time")
    MockTime:install()
  end)

  teardown(function()
    MockTime:uninstall()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    local Device = require("device")
    local PowerD = Device:getPowerDevice()
    stub(PowerD, "isCharging")
    PowerD.isCharging.returns(false)
    stub(PowerD, "isCharged")
    PowerD.isCharged.returns(false)

    module = dofile("plugins/batterystat.koplugin/main.lua")
    G_defaults:save("BATTERY_STAT_DO_NOT_RESET", false)
  end)

  after_each(function()
    local Device = require("device")
    local PowerD = Device:getPowerDevice()
    PowerD.isCharging:revert()
    PowerD.isCharged:revert()
  end)

  it("should record charging time", function()
    local widget = stat()
    assert.is_false(widget.was_charging)
    assert.is_false(widget.was_suspending)
    resetAll(widget)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(time.s(1), widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(0, widget.charging.time)

    widget:onCharging()
    assert.are.equal(0, widget.awake.time)
    assert.is_true(widget.was_charging)
    assert.is_false(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    -- Awake charging time should be reset.
    assert.are.equal(0, widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(time.s(1), widget.charging.time)

    widget:onNotCharging()
    assert.is_false(widget.was_charging)
    assert.is_false(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    -- awake & discharging time should be reset.
    assert.are.equal(time.s(1), widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(time.s(1), widget.charging.time)

    widget:onCharging()
    assert.is_true(widget.was_charging)
    assert.is_false(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    -- Awake charging time should be reset.
    assert.are.equal(0, widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(time.s(1), widget.charging.time)
  end)

  it("should record suspending time", function()
    local widget = stat()
    assert.is_false(widget.was_charging)
    assert.is_false(widget.was_suspending)
    resetAll(widget)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(time.s(1), widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(0, widget.charging.time)

    widget:onSuspend()
    assert.is_false(widget.was_charging)
    assert.is_true(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(time.s(1), widget.awake.time)
    assert.are.equal(time.s(1), widget.sleeping.time)
    assert.are.equal(time.s(2), widget.discharging.time)
    assert.are.equal(0, widget.charging.time)

    widget:onResume()
    assert.is_false(widget.was_charging)
    assert.is_false(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(time.s(2), widget.awake.time)
    assert.are.equal(time.s(1), widget.sleeping.time)
    assert.are.equal(time.s(3), widget.discharging.time)
    assert.are.equal(0, widget.charging.time)

    widget:onSuspend()
    assert.is_false(widget.was_charging)
    assert.is_true(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(time.s(2), widget.awake.time)
    assert.are.equal(time.s(2), widget.sleeping.time)
    assert.are.equal(time.s(4), widget.discharging.time)
    assert.are.equal(0, widget.charging.time)
  end)

  it("should not swap the state when several charging events fired", function()
    local widget = stat()
    assert.is_false(widget.was_charging)
    assert.is_false(widget.was_suspending)
    resetAll(widget)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(time.s(1), widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(0, widget.charging.time)

    widget:onCharging()
    assert.is_true(widget.was_charging)
    assert.is_false(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    -- Awake charging time should be reset.
    assert.are.equal(0, widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(time.s(1), widget.charging.time)

    widget:onCharging()
    assert.is_true(widget.was_charging)
    assert.is_false(widget.was_suspending)
    MockTime:increase(1)
    widget:accumulate()
    assert.are.equal(0, widget.awake.time)
    assert.are.equal(0, widget.sleeping.time)
    assert.are.equal(time.s(1), widget.discharging.time)
    assert.are.equal(time.s(2), widget.charging.time)
  end)

  it(
    "should not swap the state when several suspending events fired",
    function()
      local widget = stat()
      assert.is_false(widget.was_charging)
      assert.is_false(widget.was_suspending)
      resetAll(widget)
      MockTime:increase(1)
      widget:accumulate()
      assert.are.equal(time.s(1), widget.awake.time)
      assert.are.equal(0, widget.sleeping.time)
      assert.are.equal(time.s(1), widget.discharging.time)
      assert.are.equal(0, widget.charging.time)

      widget:onSuspend()
      assert.is_false(widget.was_charging)
      assert.is_true(widget.was_suspending)
      MockTime:increase(1)
      widget:accumulate()
      assert.are.equal(time.s(1), widget.awake.time)
      assert.are.equal(time.s(1), widget.sleeping.time)
      assert.are.equal(time.s(2), widget.discharging.time)
      assert.are.equal(0, widget.charging.time)

      widget:onSuspend()
      assert.is_false(widget.was_charging)
      assert.is_true(widget.was_suspending)
      MockTime:increase(1)
      widget:accumulate()
      assert.are.equal(time.s(1), widget.awake.time)
      assert.are.equal(time.s(2), widget.sleeping.time)
      assert.are.equal(time.s(3), widget.discharging.time)
      assert.are.equal(0, widget.charging.time)

      widget:onSuspend()
      assert.is_false(widget.was_charging)
      assert.is_true(widget.was_suspending)
      MockTime:increase(1)
      widget:accumulate()
      assert.are.equal(time.s(1), widget.awake.time)
      assert.are.equal(time.s(3), widget.sleeping.time)
      assert.are.equal(time.s(4), widget.discharging.time)
      assert.are.equal(0, widget.charging.time)
    end
  )

  it(
    "should not include link to open log file when it does not exist",
    function()
      local widget = stat()
      local UIManager = require("ui/uimanager")
      stub(UIManager, "show")

      os.remove(widget.dump_file)

      widget:showStatistics()

      assert.stub(UIManager.show).was.called(1)
      local kv_page = widget.kv_page
      assert.is_not_nil(kv_page)
      assert.is_table(kv_page.kv_pairs)

      local log_entry = nil
      for _, pair in ipairs(kv_page.kv_pairs) do
        if
          type(pair) == "table"
          and pair[1]
          and pair[1] == gettext("Tap to open batterystat.log.")
        then
          log_entry = pair
          break
        end
      end
      assert.is_nil(log_entry)

      UIManager.show:revert()
    end
  )

  it("should include link to open log file when it exists", function()
    local widget = stat()
    local UIManager = require("ui/uimanager")
    stub(UIManager, "show")
    stub(UIManager, "close")

    local file = assert(io.open(widget.dump_file, "w"))
    file:write("dummy log\n")
    file:close()

    widget:showStatistics()

    assert.stub(UIManager.show).was.called(1)
    local kv_page = widget.kv_page
    assert.is_not_nil(kv_page)
    assert.is_table(kv_page.kv_pairs)

    local log_entry = nil
    for _, pair in ipairs(kv_page.kv_pairs) do
      if
        type(pair) == "table"
        and pair[1]
        and pair[1] == gettext("Tap to open batterystat.log.")
      then
        log_entry = pair
        break
      end
    end
    assert.is_not_nil(log_entry)
    assert.is_function(log_entry.callback)

    local mock_readerui = { showReader = stub() }
    package.loaded["apps/reader/readerui"] = mock_readerui

    log_entry.callback()

    assert.stub(UIManager.close).was.called(1)
    assert.are.equal(UIManager, UIManager.close.calls[1].refs[1])
    assert.are.equal(kv_page, UIManager.close.calls[1].refs[2])
    assert
      .stub(mock_readerui.showReader)
      .was_called_with(mock_readerui, widget.dump_file)

    package.loaded["apps/reader/readerui"] = nil
    UIManager.close:revert()
    UIManager.show:revert()
    os.remove(widget.dump_file)
  end)

  describe("Usage methods", function()
    local widget, Usage, State

    before_each(function()
      widget = stat()
      Usage = getmetatable(widget.awake)
      State = getmetatable(widget.awake_state)
    end)

    it("should initialize Usage with default values", function()
      local u = Usage:new()
      assert.are.equal(0, u.percentage)
      assert.are.equal(0, u.time)
      assert.are.equal(0, u:percentageRate())
      assert.are.equal(0, u:percentageRatePerHour())
      assert.are.equal("N/A", u:remainingTime())
      assert.are.equal("N/A", u:chargingTime())
    end)

    it("should append state delta correctly", function()
      local u = Usage:new()
      local s = State:new()
      MockTime:increase(60)
      u:append(s)
      assert.are.equal(time.s(60), u.time)
      assert.is_number(u.percentage)
    end)

    it("should compute percentage rates and estimates", function()
      local u = Usage:new({ percentage = 10, time = time.s(3600) })
      assert.are.equal(10 / 3600, u:percentageRate())
      assert.are.equal(10, u:percentageRatePerHour())
      assert.is_number(u:remainingTime())
      assert.is_number(u:chargingTime())
    end)

    it("should dump usage metrics into key-value pairs", function()
      local u = Usage:new({ percentage = 5, time = time.s(1800) })
      local kv = {}
      u:dump(kv, "Custom label:")
      assert.is_true(#kv >= 3)

      u:dumpRemaining(kv)
      assert.is_true(#kv >= 4)

      u:dumpCharging(kv)
      assert.is_true(#kv >= 5)
    end)
  end)

  describe("dumpToText and showStatistics", function()
    local widget, shown_widgets, dumped_lines
    local UIManager

    before_each(function()
      UIManager = require("ui/uimanager")
      widget = stat()
      shown_widgets = {}
      dumped_lines = {}

      widget.dumpOrLog = function(_, content)
        table.insert(dumped_lines, content)
      end
    end)

    it("should dump text when BATTERY_STAT_DO_NOT_DUMP is false", function()
      local T = require("ffi/util").template
      local orig_date = os.date
      local fixed_date = "Fri Dec  4 18:35:51 2026"
      os.date = function(fmt, ...)
        if fmt == "%c" then
          return fixed_date
        end
        return orig_date(fmt, ...)
      end
      finally(function()
        os.date = orig_date
      end)

      G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", false)
      widget.awake.time = time.s(30)
      widget:dumpToText("test dump")
      assert.are.equal(1, #dumped_lines)
      assert.are.equal(
        T(gettext("Dump at %1"), fixed_date) .. " (test dump)",
        dumped_lines[1]:match("^([^\n]+)")
      )
    end)

    it(
      "should suppress text dump when BATTERY_STAT_DO_NOT_DUMP is true",
      function()
        G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", true)
        widget.awake.time = time.s(30)
        widget:dumpToText("test dump")
        assert.are.equal(0, #dumped_lines)
        G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", false)
      end
    )

    it("should display statistics KeyValuePage on showStatistics", function()
      local orig_show = UIManager.show
      UIManager.show = function(_, w)
        table.insert(shown_widgets, w)
      end

      widget:showStatistics()
      assert.are.equal(1, #shown_widgets)
      assert.is_not_nil(widget.kv_page)
      assert.are.equal(widget.kv_page, shown_widgets[1])

      UIManager.show = orig_show
    end)

    it(
      "gates recalibrate battery entry by Device capabilities and confirms Restart(91)",
      function()
        local Device = require("device")
        local lfs = require("libs/libkoreader-lfs")
        local saved_can_restart = Device.canRestart
        local saved_is_kindle = Device.isKindle
        local saved_is_kobo = Device.isKobo
        local saved_attrs = lfs.attributes
        local saved_show = UIManager.show
        local saved_broadcast = UIManager.broadcastEvent

        finally(function()
          Device.canRestart = saved_can_restart
          Device.isKindle = saved_is_kindle
          Device.isKobo = saved_is_kobo
          lfs.attributes = saved_attrs
          UIManager.show = saved_show
          UIManager.broadcastEvent = saved_broadcast
        end)

        local shown = {}
        local broadcasts = {}
        UIManager.show = function(_, w)
          table.insert(shown, w)
        end
        UIManager.broadcastEvent = function(_, ev)
          table.insert(broadcasts, ev)
        end

        local function findRecalibrate(kv_pairs)
          for idx, pair in ipairs(kv_pairs) do
            if
              type(pair) == "table"
              and pair[1] == gettext("Tap to recalibrate battery.")
            then
              return idx, pair
            end
          end
        end

        -- 1. Omitted on non-Kindle/non-Kobo devices
        Device.canRestart = function()
          return true
        end
        Device.isKindle = function()
          return false
        end
        Device.isKobo = function()
          return false
        end
        widget:showStatistics()
        assert.is_nil(findRecalibrate(widget.kv_page.kv_pairs))

        -- 2. Omitted when Device:canRestart() is false even on Kindle
        Device.canRestart = function()
          return false
        end
        Device.isKindle = function()
          return true
        end
        widget:showStatistics()
        assert.is_nil(findRecalibrate(widget.kv_page.kv_pairs))

        -- 3. Asserts when Kindle/Kobo + canRestart but script is absent
        Device.canRestart = function()
          return true
        end
        lfs.attributes = function(path, attr)
          if
            path == "./tools/run_battery_calibrate.sh"
            and attr == "mode"
          then
            return nil
          end
          return saved_attrs(path, attr)
        end
        assert.has.errors(function()
          widget:showStatistics()
        end)

        -- 4. Shown on Kindle/Kobo below reset entry; ConfirmBox emits Restart(91)
        lfs.attributes = saved_attrs
        for _, target in ipairs({ "kindle", "kobo" }) do
          Device.isKindle = function()
            return target == "kindle"
          end
          Device.isKobo = function()
            return target == "kobo"
          end
          shown = {}
          broadcasts = {}
          widget:showStatistics()
          local reset_idx
          for i, pair in ipairs(widget.kv_page.kv_pairs) do
            if
              type(pair) == "table"
              and pair[1] == gettext("Tap to reset the data.")
            then
              reset_idx = i
            end
          end
          local cal_idx, cal_entry = findRecalibrate(widget.kv_page.kv_pairs)
          assert.is_not_nil(reset_idx)
          assert.is_not_nil(cal_idx)
          assert.is_true(cal_idx > reset_idx)

          cal_entry.callback()
          local confirm = shown[#shown]
          assert.are.equal(
            gettext(
              "KOReader will close and run a dedicated tool to drain the battery as fast as possible (with the frontlight off) until the device powers itself off. During calibration, it will also estimate the battery capacity from the current drain, voltage, and battery percentage; this estimate may differ from the value reported by the hardware fuel gauge. Afterward, charge the device uninterrupted to 100% — it may take longer than usual, and this adds a full discharge cycle of battery wear. Continue?"
            ),
            confirm.text
          )
          assert.are.equal(gettext("Continue"), confirm.ok_text)
          confirm.ok_callback()
          assert.are.equal(1, #broadcasts)
          assert.are.equal("onRestart", broadcasts[1].handler)
          assert.are.equal(91, broadcasts[1].args[1])
        end
      end
    )
  end)

  describe("BatteryStatWidget callbacks and menu registration", function()
    it("should forward events from BatteryStatWidget to BatteryStat", function()
      local plugin_widget = module:new({ ui = stub_ui })
      local bs = plugin_widget:stat()
      local flushed, suspended, resumed = false, false, false
      local orig_flush = bs.onFlushSettings
      local orig_suspend = bs.onSuspend
      local orig_resume = bs.onResume

      bs.onFlushSettings = function()
        flushed = true
      end
      bs.onSuspend = function()
        suspended = true
      end
      bs.onResume = function()
        resumed = true
      end

      plugin_widget:onFlushSettings()
      assert.is_true(flushed)

      plugin_widget:onSuspend()
      assert.is_true(suspended)

      plugin_widget:onResume()
      assert.is_true(resumed)

      bs.onFlushSettings = orig_flush
      bs.onSuspend = orig_suspend
      bs.onResume = orig_resume
    end)

    it("should register battery statistics in main menu", function()
      local plugin_widget = module:new({ ui = stub_ui })
      local menu_items = {}
      plugin_widget:addToMainMenu(menu_items)

      assert.is_table(menu_items.battery_statistics)
      assert.is_function(menu_items.battery_statistics.callback)
    end)
  end)

  describe(
    "Accumulation vs reset ordering bugs in onCharging and onNotCharging",
    function()
      it(
        "should call accumulate before reset on onCharging transition",
        function()
          local widget = stat()
          local call_order = {}
          local orig_accumulate = widget.accumulate
          local orig_reset = widget.reset
          widget.accumulate = function(self)
            table.insert(call_order, "accumulate")
            return orig_accumulate(self)
          end
          widget.reset = function(self, ...)
            table.insert(call_order, "reset")
            return orig_reset(self, ...)
          end

          widget.was_charging = false
          widget:onCharging()

          assert.are.same({ "accumulate", "reset" }, call_order)
        end
      )

      it(
        "should call accumulate before reset on onNotCharging transition",
        function()
          local widget = stat()
          local call_order = {}
          local orig_accumulate = widget.accumulate
          local orig_reset = widget.reset
          widget.accumulate = function(self)
            table.insert(call_order, "accumulate")
            return orig_accumulate(self)
          end
          widget.reset = function(self, ...)
            table.insert(call_order, "reset")
            return orig_reset(self, ...)
          end

          widget.was_charging = true
          widget:onNotCharging()

          assert.are.same({ "accumulate", "reset" }, call_order)
        end
      )

      it(
        "validates Usage settings via LuaSettings.checkSchema and guards non-numeric awake_state percentage",
        function()
          local Device = require("device")
          local PowerD = Device:getPowerDevice()
          stub(PowerD, "getCapacityHW")
          PowerD.getCapacityHW.returns(50)
          finally(function()
            PowerD.getCapacityHW:revert()
            os.remove(require("datastorage"):getSettingsDir() .. "/battery_stats.lua")
          end)

          local bs = stat()
          bs.settings:reset({
            awake = { percentage = "bad", time = 0 / 0, extra = "keep" },
            sleeping = "corrupt",
            charging = { percentage = 10, time = "bad" },
            discharging = { percentage = 2, time = 5 },
            awake_state = { percentage = "bad" },
          })

          bs:init()
          assert.are.equal(0, bs.awake.percentage)
          assert.are.equal(0, bs.awake.time)
          assert.are.equal("keep", bs.awake.extra)
          assert.are.equal(0, bs.sleeping.percentage)
          assert.are.equal(10, bs.charging.percentage)
          assert.are.equal(0, bs.charging.time)
          assert.are.equal(2, bs.discharging.percentage)
          assert.are.equal(5, bs.discharging.time)

          -- Missing awake_state.percentage on first run must not trigger reset().
          bs.settings:reset({
            awake = { percentage = 4, time = 123 },
          })
          bs:init()
          assert.are.equal(4, bs.awake.percentage)
          assert.are.equal(123, bs.awake.time)
        end
      )
    end
  )

  it("includes trigger reason in dump headers and rejects missing reason", function()
    local Device = require("device")
    local PowerD = Device:getPowerDevice()
    local UIManager = require("ui/uimanager")
    local gettext = require("gettext")
    local T = require("ffi/util").template
    local widget = stat()

    local orig_dump_or_log = widget.dumpOrLog
    local orig_date = os.date
    local orig_get_cap_hw = PowerD.getCapacityHW
    local orig_awake_state = widget.settings.data.awake_state
    local orig_discharging = widget.settings.data.discharging
    local orig_do_not_dump = G_defaults:read("BATTERY_STAT_DO_NOT_DUMP")
    local orig_do_not_reset = G_defaults:read("BATTERY_STAT_DO_NOT_RESET")
    local orig_show = UIManager.show
    local orig_close = UIManager.close
    local orig_set_dirty = UIManager.setDirty
    local orig_schedule_in = UIManager.scheduleIn

    local fixed_date = "Fri Dec  4 18:35:51 2026"
    local dumps = {}
    local shown = {}
    os.date = function(fmt, ...)
      if fmt == "%c" then
        return fixed_date
      end
      return orig_date(fmt, ...)
    end
    widget.dumpOrLog = function(_, content)
      table.insert(dumps, content)
    end
    G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", false)

    finally(function()
      widget.dumpOrLog = orig_dump_or_log
      os.date = orig_date
      PowerD.getCapacityHW = orig_get_cap_hw
      widget.settings.data.awake_state = orig_awake_state
      widget.settings.data.discharging = orig_discharging
      G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", orig_do_not_dump)
      G_defaults:save("BATTERY_STAT_DO_NOT_RESET", orig_do_not_reset)
      UIManager.show = orig_show
      UIManager.close = orig_close
      UIManager.setDirty = orig_set_dirty
      UIManager.scheduleIn = orig_schedule_in
    end)

    local function expectedHeader(reason)
      return T(gettext("Dump at %1"), fixed_date) .. " (" .. reason .. ")"
    end

    resetAll(widget)
    assert.has_error(function()
      widget:dumpToText()
    end)
    assert.has_error(function()
      widget:dumpToText("")
    end)
    assert.has_error(function()
      widget:reset(true, true, nil, true)
    end)
    assert.has_error(function()
      widget:reset(true, true, true)
    end)
    G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", true)
    assert.has_error(function()
      widget:dumpToText()
    end)
    assert.has_error(function()
      widget:dumpToText("")
    end)
    G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", false)

    dumps = {}

    MockTime:increase(30)
    widget:accumulate()
    widget:onCharging()
    assert.are.equal(expectedHeader("onCharging"), dumps[1]:match("^([^\n]+)"))

    MockTime:increase(30)
    widget:accumulate()
    widget:onNotCharging()
    assert.are.equal(expectedHeader("onNotCharging"), dumps[2]:match("^([^\n]+)"))

    -- init: charging
    PowerD.getCapacityHW = function()
      return 50
    end
    PowerD.isCharging.returns(true)
    widget.settings:save("discharging", { time = time.s(30), percentage = 0 })
    widget.settings:save("awake_state", { percentage = 50 })
    widget:init()
    assert.are.equal(expectedHeader("init: charging"), dumps[3]:match("^([^\n]+)"))

    -- init: charged while off
    PowerD.isCharging.returns(false)
    widget.settings:save("awake_state", { percentage = 40 })
    widget:init()
    assert.are.equal(
      expectedHeader("init: charged while off"),
      dumps[4]:match("^([^\n]+)")
    )

    -- manual reset via showStatistics
    UIManager.show = function(_, w)
      table.insert(shown, w)
    end
    UIManager.close = function() end
    UIManager.setDirty = function() end
    UIManager.scheduleIn = function(_, _, fn)
      fn()
    end

    MockTime:increase(30)
    widget:showStatistics()
    local kv_page = shown[#shown]
    local reset_entry
    for _, pair in ipairs(kv_page.kv_pairs) do
      if type(pair) == "table" and pair[1] == gettext("Tap to reset the data.") then
        reset_entry = pair
        break
      end
    end
    assert.is_table(reset_entry)
    reset_entry.callback()
    local confirm_box = shown[#shown]
    assert.are.equal(
      gettext("Are you sure that you want to clear battery statistics?"),
      confirm_box.text
    )
    widget.sleeping.time = time.s(30)
    widget.charging.time = time.s(30)
    assert.is_true(widget.awake.time > 0)
    assert.is_true(widget.discharging.time > 0)
    G_defaults:save("BATTERY_STAT_DO_NOT_RESET", true)
    confirm_box.ok_callback()
    assert.are.equal(expectedHeader("manual reset"), dumps[5]:match("^([^\n]+)"))
    for _, bucket in ipairs({ "awake", "sleeping", "charging", "discharging" }) do
      assert.are.equal(0, widget[bucket].time)
      assert.are.equal(0, widget[bucket].percentage)
    end
  end)

  it(
    "skips dumping when all usage buckets are empty and dumps once any bucket reaches threshold",
    function()
      local widget = stat()
      local orig_dump_or_log = widget.dumpOrLog
      local orig_do_not_dump = G_defaults:read("BATTERY_STAT_DO_NOT_DUMP")
      local dumps = {}

      widget.dumpOrLog = function(_, content)
        table.insert(dumps, content)
      end
      G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", false)

      finally(function()
        widget.dumpOrLog = orig_dump_or_log
        G_defaults:save("BATTERY_STAT_DO_NOT_DUMP", orig_do_not_dump)
      end)

      local buckets = { "awake", "sleeping", "charging", "discharging" }

      -- Zero usage and sub-30s (0%) duration across all buckets skip dumping.
      resetAll(widget)
      widget:dumpToText("zero usage")
      assert.are.equal(0, #dumps)

      for _, bucket in ipairs(buckets) do
        widget[bucket].time = time.s(29)
      end
      widget:dumpToText("29s usage")
      assert.are.equal(0, #dumps)

      for _, bucket in ipairs(buckets) do
        widget[bucket].time = time.s(30) - 1
      end
      widget:dumpToText("sub-30s boundary")
      assert.are.equal(0, #dumps)

      -- Non-empty usage in any single bucket (>= 30s or non-zero %) dumps cleanly.
      for _, bucket in ipairs(buckets) do
        resetAll(widget)
        dumps = {}
        widget[bucket].time = time.s(30)
        widget:dumpToText("time boundary")
        assert.are.equal(1, #dumps)

        resetAll(widget)
        dumps = {}
        widget[bucket].percentage = 1
        widget:dumpToText("percentage boundary")
        assert.are.equal(1, #dumps)
      end
    end
  )
end)
