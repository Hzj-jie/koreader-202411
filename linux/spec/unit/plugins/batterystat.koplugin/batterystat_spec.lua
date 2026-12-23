describe("BatteryState plugin tests #nocov", function()
  local MockTime, module, time

  local stat = function() --luacheck: ignore
    return module:new():stat()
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
