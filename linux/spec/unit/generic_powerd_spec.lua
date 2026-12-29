-- luacheck: push ignore
require("commonrequire")

describe("device/generic/powerd", function()
  local BasePowerD
  local mock_device, mock_uimgr, mock_event
  local powerd

  setup(function()
    package.unload("device/generic/powerd")
    package.unload("ui/event")

    mock_event = {
      new = function(self, name, attributes, ges_attributes)
        return {
          name = name,
          attributes = attributes,
          ges_attributes = ges_attributes,
        }
      end,
    }
    package.loaded["ui/event"] = mock_event

    BasePowerD = require("device/generic/powerd")
  end)

  teardown(function()
    package.unload("device/generic/powerd")
    package.unload("ui/event")
  end)

  before_each(function()
    mock_device = {
      hasFrontlight = stub().returns(true),
      hasNaturalLight = stub().returns(true),
      disableKeyRepeat = stub(),
      restoreKeyRepeat = stub(),
      last_suspend_at = 0,
      last_resume_at = 0,
      total_suspend_time = 20,
    }

    mock_uimgr = {
      show = stub(),
      closeIfShown = stub(),
      forceRepaint = stub(),
      flushSettings = stub(),
      broadcastEvent = stub(),
      updateLastUserActionTime = stub(),
      getElapsedTimeSinceBoot = stub().returns(100),
    }

    -- Create an instance of BasePowerD with custom limits
    powerd = BasePowerD:new({
      fl_min = 0,
      fl_max = 24,
      fl_warmth_min = 0,
      fl_warmth_max = 15,
      device = mock_device,
    })

    -- Setup stub methods on our instance to simulate hardware
    powerd.frontlightIntensityHW = stub().returns(12)
    powerd.frontlightWarmthHW = stub().returns(6)
    powerd.setIntensityHW = stub()
    powerd.setWarmthHW = stub()
    powerd.getCapacityHW = stub().returns(75)
    powerd.getAuxCapacityHW = stub().returns(35)
    powerd.isAuxBatteryConnectedHW = stub().returns(false)
    powerd.isChargingHW = stub().returns(false)
    powerd.isChargedHW = stub().returns(false)
    powerd.isAuxChargingHW = stub().returns(false)
    powerd.isAuxChargedHW = stub().returns(false)
  end)

  describe("initialization", function()
    it("asserts if fl_min >= fl_max", function()
      assert.has_error(function()
        BasePowerD:new({ fl_min = 10, fl_max = 5 })
      end)
    end)

    it("asserts if fl_warmth_min >= fl_warmth_max", function()
      assert.has_error(function()
        BasePowerD:new({
          fl_min = 0,
          fl_max = 10,
          fl_warmth_min = 20,
          fl_warmth_max = 10,
        })
      end)
    end)

    it(
      "loads default hardware states when frontlight and natural light are present",
      function()
        local p = BasePowerD:new({
          fl_min = 0,
          fl_max = 24,
          fl_warmth_min = 0,
          fl_warmth_max = 15,
          device = mock_device,
          frontlightIntensityHW = function()
            return 12
          end,
          frontlightWarmthHW = function()
            return 6
          end,
          _decideFrontlightState = stub(),
          updateResumeFrontlightState = stub(),
        })

        assert.are.equal(12, p.fl_intensity)
        assert.are.equal(6, p.fl_warmth)
        assert.spy(p._decideFrontlightState).was.called()
        assert.spy(p.updateResumeFrontlightState).was.called()
      end
    )
  end)

  describe("frontlight status and toggling", function()
    before_each(function()
      powerd:UIManagerReady(mock_uimgr)
      -- Initialize internal status
      powerd.fl_intensity = 12
      powerd.is_fl_on = true
    end)

    it("correctly checks if frontlight is on or off", function()
      assert.is_true(powerd:isFrontlightOn())
      assert.is_false(powerd:isFrontlightOff())

      powerd.is_fl_on = false
      assert.is_false(powerd:isFrontlightOn())
      assert.is_true(powerd:isFrontlightOff())
    end)

    it("gets frontlight intensity (0 if off)", function()
      assert.are.equal(12, powerd:frontlightIntensity())

      powerd.is_fl_on = false
      assert.are.equal(0, powerd:frontlightIntensity())
    end)

    it("turns off the frontlight", function()
      local my_stub = stub(powerd, "turnOffFrontlightHW").returns(false)
      local cb = stub()

      local ok = powerd:turnOffFrontlight(cb)

      assert.is_true(ok)
      assert.is_false(powerd.is_fl_on)
      assert.spy(powerd.turnOffFrontlightHW).was.called()
      local call = powerd.turnOffFrontlightHW.calls[1]
      assert.are.equal(powerd, call.refs[1])
      assert.are.equal(cb, call.vals[2])
      assert.spy(cb).was.called()
      assert.spy(mock_uimgr.broadcastEvent).was.called()
      assert.are.equal(
        "FrontlightStateChanged",
        mock_uimgr.broadcastEvent.calls[1].vals[2].name
      )
    end)

    it("turns on the frontlight", function()
      powerd.is_fl_on = false
      stub(powerd, "turnOnFrontlightHW").returns(false)
      local cb = stub()

      local ok = powerd:turnOnFrontlight(cb)

      assert.is_true(ok)
      assert.is_true(powerd.is_fl_on)
      assert.spy(powerd.turnOnFrontlightHW).was.called()
      local call = powerd.turnOnFrontlightHW.calls[1]
      assert.are.equal(powerd, call.refs[1])
      assert.are.equal(cb, call.vals[2])
      assert.spy(cb).was.called()
    end)

    it("toggles frontlight state", function()
      spy.on(powerd, "turnOffFrontlight")
      spy.on(powerd, "turnOnFrontlight")

      powerd:toggleFrontlight()
      assert.spy(powerd.turnOffFrontlight).was.called()

      powerd.is_fl_on = false
      powerd:toggleFrontlight()
      assert.spy(powerd.turnOnFrontlight).was.called()
    end)
  end)

  describe("intensity and warmth setting", function()
    before_each(function()
      powerd:UIManagerReady(mock_uimgr)
      powerd.fl_intensity = 12
      powerd.is_fl_on = true
    end)

    it("normalizes and sets brightness intensity", function()
      powerd:setIntensity(18)
      assert.spy(powerd.setIntensityHW).was.called_with(powerd, 18)
      assert.are.equal(18, powerd.fl_intensity)

      -- Test boundaries
      powerd:setIntensity(30) -- exceeds max (24)
      assert.are.equal(24, powerd.fl_intensity)

      powerd:setIntensity(-5) -- below min (0)
      assert.are.equal(0, powerd.fl_intensity)
    end)

    it(
      "sets warmth converting KOReader [0..100] to hardware native scale [0..15]",
      function()
        -- Native scale is 0 to 15. warmth_scale is 100 / 15 = 6.666...
        -- KOReader warmth 50 maps to native warmth Math.round(50 / 6.6666...) = Math.round(7.5) = 8
        powerd:setWarmth(50)
        assert.spy(powerd.setWarmthHW).was.called_with(powerd, 8)
        assert.are.equal(50, powerd.fl_warmth)

        -- KOReader warmth 100 maps to native warmth 15
        powerd:setWarmth(100)
        assert.spy(powerd.setWarmthHW).was.called_with(powerd, 15)
        assert.are.equal(100, powerd.fl_warmth)
      end
    )
  end)

  describe("battery status and capacity caching", function()
    it("retrieves capacity from hardware and caches it", function()
      local time = require("ui/time")
      powerd:UIManagerReady(mock_uimgr)
      mock_uimgr.getElapsedTimeSinceBoot.returns(time.s(10)) -- t=10s

      local cap = powerd:getCapacity()
      assert.are.equal(75, cap)
      assert.spy(powerd.getCapacityHW).was.called()

      -- t=20s (< 60s limit), should return cached value
      powerd.getCapacityHW:clear()
      mock_uimgr.getElapsedTimeSinceBoot.returns(time.s(20))
      cap = powerd:getCapacity()
      assert.are.equal(75, cap)
      assert.spy(powerd.getCapacityHW).was.not_called()

      -- t=80s (>= 60s limit), should pull from hardware again
      mock_uimgr.getElapsedTimeSinceBoot.returns(time.s(80))
      cap = powerd:getCapacity()
      assert.are.equal(75, cap)
      assert.spy(powerd.getCapacityHW).was.called()
    end)

    it(
      "retrieves capacity using monotonic time if UIManager is not ready",
      function()
        powerd.device = mock_device
        -- Invalidate cached UIManager reference
        powerd:UIManagerReady(nil)

        -- Setup initial call
        local cap = powerd:getCapacity()
        assert.are.equal(75, cap)
        assert.spy(powerd.getCapacityHW).was.called()
      end
    )

    it("forces capacity update on cache invalidation", function()
      local time = require("ui/time")
      powerd:UIManagerReady(mock_uimgr)
      mock_uimgr.getElapsedTimeSinceBoot.returns(time.s(10))
      powerd:getCapacity()

      -- Invalidate
      powerd.getCapacityHW:clear()
      powerd:invalidateCapacityCache()

      -- Even if time didn't advance, invalidation triggers refresh
      powerd:getCapacity()
      assert.spy(powerd.getCapacityHW).was.called()
    end)
  end)

  describe("suspend and resume lifecycle", function()
    it(
      "triggers device hooks, broadcasts events, and invalidates caches on suspend/resume",
      function()
        powerd:UIManagerReady(mock_uimgr)
        powerd.beforeSuspendHW = stub()
        local last_resume_at_in_hw = nil
        local broadcast_count_in_hw = nil
        powerd.afterResumeHW = spy.new(function()
          last_resume_at_in_hw = mock_device.last_resume_at
          broadcast_count_in_hw = #mock_uimgr.broadcastEvent.calls
        end)
        mock_device.total_suspend_time = 0

        powerd:beforeSuspend()
        assert.spy(mock_uimgr.flushSettings).was.called()
        assert
          .spy(mock_uimgr.broadcastEvent).was
          .called_with(mock_uimgr, "Suspend")
        assert.is_true(mock_device.last_suspend_at > 0)
        assert.spy(mock_device.disableKeyRepeat).was.called()
        assert.spy(powerd.beforeSuspendHW).was.called()

        powerd:afterResume()
        assert.spy(powerd.afterResumeHW).was.called()
        assert.are.equal(0, last_resume_at_in_hw)
        assert.are.equal(1, broadcast_count_in_hw)
        assert.spy(mock_device.restoreKeyRepeat).was.called()
        assert.is_true(
          mock_device.last_resume_at >= mock_device.last_suspend_at
        )
        assert.is_true(mock_device.total_suspend_time >= 0)
        assert.spy(mock_uimgr.updateLastUserActionTime).was.called()
        assert.are.equal("Resume", mock_uimgr.broadcastEvent.calls[2].vals[2])
        -- Capacity caches should be invalidated (set to -61)
        local time = require("ui/time")
        assert.are.equal(time.s(-61), powerd.last_capacity_pull_time)
        assert.are.equal(time.s(-61), powerd.last_aux_capacity_pull_time)
      end
    )

    it(
      "tracks total_suspend_time with boottime_or_realtime across realtime clock jumps",
      function()
        local time = require("ui/time")
        local orig_realtime = time.realtime
        local orig_boottime = time.boottime_or_realtime
        finally(function()
          time.realtime = orig_realtime
          time.boottime_or_realtime = orig_boottime
        end)

        local now_realtime = time.s(2000)
        local now_boottime = time.s(100)
        time.realtime = function()
          return now_realtime
        end
        time.boottime_or_realtime = function()
          return now_boottime
        end

        powerd:UIManagerReady(mock_uimgr)
        mock_device.total_suspend_time = 0

        -- Suspend, then wall clock jumps backward while boottime advances 120s.
        powerd:beforeSuspend()
        assert.are.equal(time.s(2000), mock_device.last_suspend_at)
        now_realtime = time.s(1500)
        now_boottime = time.s(220)
        powerd:afterResume()
        assert.are.equal(time.s(1500), mock_device.last_resume_at)
        assert.are.equal(time.s(120), mock_device.total_suspend_time)

        -- Suspend again, then wall clock jumps forward while boottime advances 30s.
        now_boottime = time.s(300)
        powerd:beforeSuspend()
        now_realtime = time.s(1700000000)
        now_boottime = time.s(330)
        powerd:afterResume()
        assert.are.equal(time.s(1700000000), mock_device.last_resume_at)
        assert.are.equal(time.s(150), mock_device.total_suspend_time)
      end
    )

    it(
      "keeps total_suspend_time unchanged when afterResume is called without beforeSuspend",
      function()
        local time = require("ui/time")
        local orig_realtime = time.realtime
        local orig_boottime = time.boottime_or_realtime
        finally(function()
          time.realtime = orig_realtime
          time.boottime_or_realtime = orig_boottime
        end)

        local now_realtime = time.s(500)
        local now_boottime = time.s(100)
        time.realtime = function()
          return now_realtime
        end
        time.boottime_or_realtime = function()
          return now_boottime
        end

        powerd:UIManagerReady(mock_uimgr)
        mock_device.total_suspend_time = time.s(20)

        powerd:afterResume()
        assert.are.equal(time.s(20), mock_device.total_suspend_time)
        assert.are.equal(time.s(500), mock_device.last_resume_at)

        -- Duplicate afterResume after a real suspend/resume cycle also does not double-count.
        powerd:beforeSuspend()
        now_boottime = time.s(145)
        now_realtime = time.s(545)
        powerd:afterResume()
        assert.are.equal(time.s(65), mock_device.total_suspend_time)

        now_boottime = time.s(160)
        now_realtime = time.s(560)
        powerd:afterResume()
        assert.are.equal(time.s(65), mock_device.total_suspend_time)
      end
    )

    it(
      "skips restoreKeyRepeat on afterResume when input_no_key_repeat is true",
      function()
        local orig_no_key_repeat = G_reader_settings:read("input_no_key_repeat")
        G_reader_settings:save("input_no_key_repeat", true)
        finally(function()
          G_reader_settings:save("input_no_key_repeat", orig_no_key_repeat)
        end)

        powerd:UIManagerReady(mock_uimgr)
        powerd:afterResume()
        assert.spy(mock_device.restoreKeyRepeat).was_not.called()
      end
    )

    it(
      "shows Sleeping notification in initSuspend and closes it in beforeSuspend",
      function()
        local gettext = require("gettext")
        local orig_notification = package.loaded["ui/widget/notification"]
        local created_args = nil
        local fake_notif = { id = "sleeping" }
        package.loaded["ui/widget/notification"] = {
          new = function(_self, args)
            created_args = args
            return fake_notif
          end,
        }
        finally(function()
          package.loaded["ui/widget/notification"] = orig_notification
        end)

        powerd:UIManagerReady(mock_uimgr)
        powerd:initSuspend()
        assert.are.same({ text = gettext("Sleeping") }, created_args)
        assert.spy(mock_uimgr.show).was.called_with(mock_uimgr, fake_notif)
        assert.spy(mock_uimgr.forceRepaint).was.called(1)

        local calls = {}
        stub(mock_uimgr, "closeIfShown", function(_self, widget)
          if widget == fake_notif then
            table.insert(calls, "closeIfShown")
          end
        end)
        stub(mock_uimgr, "forceRepaint", function()
          table.insert(calls, "forceRepaint")
        end)
        stub(mock_uimgr, "flushSettings", function()
          table.insert(calls, "flushSettings")
        end)
        stub(mock_uimgr, "broadcastEvent", function(_self, ev)
          table.insert(calls, ev)
        end)
        powerd.beforeSuspendHW = spy.new(function()
          table.insert(calls, "beforeSuspendHW")
        end)

        powerd:beforeSuspend()
        assert.are.same({
          "closeIfShown",
          "flushSettings",
          "Suspend",
          "beforeSuspendHW",
        }, calls)

        -- Safe no-op when notification is nil
        calls = {}
        powerd:beforeSuspend()
        assert.are.same({
          "flushSettings",
          "Suspend",
          "beforeSuspendHW",
        }, calls)
      end
    )

    it(
      "shows Waking up notification in initWakeup and closes it in afterResume",
      function()
        local gettext = require("gettext")
        local orig_notification = package.loaded["ui/widget/notification"]
        local created_args = nil
        local fake_notif = { id = "wakeup" }
        package.loaded["ui/widget/notification"] = {
          new = function(_self, args)
            created_args = args
            return fake_notif
          end,
        }
        finally(function()
          package.loaded["ui/widget/notification"] = orig_notification
        end)

        powerd:UIManagerReady(mock_uimgr)
        powerd:initWakeup()
        assert.are.same({ text = gettext("Waking up") }, created_args)
        assert.spy(mock_uimgr.show).was.called_with(mock_uimgr, fake_notif)
        assert.spy(mock_uimgr.forceRepaint).was.called(1)

        local calls = {}
        stub(mock_uimgr, "closeIfShown", function(_self, widget)
          if widget == fake_notif then
            table.insert(calls, "closeIfShown")
          end
        end)
        stub(mock_uimgr, "forceRepaint", function()
          table.insert(calls, "forceRepaint")
        end)
        stub(mock_uimgr, "broadcastEvent", function(_self, ev)
          table.insert(calls, ev)
        end)
        powerd.afterResumeHW = spy.new(function()
          table.insert(calls, "afterResumeHW")
        end)

        powerd:afterResume()
        assert.are.same({
          "closeIfShown",
          "afterResumeHW",
          "Resume",
        }, calls)

        -- Safe no-op when notification is nil
        calls = {}
        powerd:afterResume()
        assert.are.same({
          "afterResumeHW",
          "Resume",
        }, calls)
      end
    )
  end)

  describe("getBatterySymbol", function()
    it(
      "returns correct battery icon corresponding to capacities and charging state",
      function()
        -- Charged state
        assert.are.equal("", powerd:getBatterySymbol(true, false, 100))
        -- Charging state
        assert.are.equal("", powerd:getBatterySymbol(false, true, 50))

        -- Normal discharging states
        assert.are.equal("", powerd:getBatterySymbol(false, false, 100))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 95))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 85))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 75))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 65))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 55))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 45))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 35))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 25))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 15))
        assert.are.equal("", powerd:getBatterySymbol(false, false, 5))
      end
    )
  end)

  describe("suspend and wakeup notifications", function()
    local function assertNoFixMeWarnings(warn_spy)
      for _, call in ipairs(warn_spy.calls) do
        for _, arg in ipairs(call.vals) do
          assert.is_nil(tostring(arg):match("FixMe"))
        end
      end
    end

    local function runWithRealUIManager(fn)
      local logger = require("logger")
      local warn_spy = spy.on(logger, "warn")
      local orig_event = package.loaded["ui/event"]
      local orig_uimgr = package.loaded["ui/uimanager"]
      local orig_notif = package.loaded["ui/widget/notification"]
      package.unload("ui/event")
      package.unload("ui/uimanager")
      package.unload("ui/widget/notification")

      local RealUIManager = require("ui/uimanager")
      powerd:UIManagerReady(RealUIManager)

      local shown_notifications = {}
      local orig_show = RealUIManager.show
      RealUIManager.show = function(uim, w, ...)
        table.insert(shown_notifications, w)
        return orig_show(uim, w, ...)
      end

      finally(function()
        RealUIManager.show = orig_show
        RealUIManager:quit()
        powerd:UIManagerReady(mock_uimgr)
        package.unload("ui/widget/notification")
        package.unload("ui/uimanager")
        package.unload("ui/event")
        package.loaded["ui/event"] = orig_event
        package.loaded["ui/uimanager"] = orig_uimgr
        package.loaded["ui/widget/notification"] = orig_notif
        warn_spy:revert()
      end)

      fn(RealUIManager, shown_notifications, warn_spy)
    end

    it(
      "overrides an active notification across initWakeup, initSuspend, and repeated initWakeup",
      function()
        runWithRealUIManager(
          function(RealUIManager, shown_notifications, warn_spy)
            local repaint_spy = spy.on(RealUIManager, "forceRepaint")

            powerd:initWakeup()
            assert.are.equal(1, #shown_notifications)
            assert.are.equal(1, #RealUIManager._window_stack)
            assert.is_true(RealUIManager:isWindowWidget(shown_notifications[1]))
            assert.are.equal(1, shown_notifications[1]._shown_idx)
            assert.spy(repaint_spy).was.called(1)

            -- initSuspend overrides an active wakeup notification.
            repaint_spy:clear()
            powerd:initSuspend()
            assert.are.equal(2, #shown_notifications)
            assert.are.equal(1, #RealUIManager._window_stack)
            assert.is_false(
              RealUIManager:isWindowWidget(shown_notifications[1])
            )
            assert.is_true(RealUIManager:isWindowWidget(shown_notifications[2]))
            assert.are.equal(1, shown_notifications[2]._shown_idx)
            assert.spy(repaint_spy).was.called(1)

            -- initWakeup overrides an active sleeping notification.
            repaint_spy:clear()
            powerd:initWakeup()
            assert.are.equal(3, #shown_notifications)
            assert.are.equal(1, #RealUIManager._window_stack)
            assert.is_false(
              RealUIManager:isWindowWidget(shown_notifications[2])
            )
            assert.is_true(RealUIManager:isWindowWidget(shown_notifications[3]))
            assert.are.equal(1, shown_notifications[3]._shown_idx)
            assert.spy(repaint_spy).was.called(1)

            -- Repeated initWakeup overrides the previous wakeup notification.
            repaint_spy:clear()
            powerd:initWakeup()
            assert.are.equal(4, #shown_notifications)
            assert.are.equal(1, #RealUIManager._window_stack)
            assert.is_false(
              RealUIManager:isWindowWidget(shown_notifications[3])
            )
            assert.is_true(RealUIManager:isWindowWidget(shown_notifications[4]))
            assert.are.equal(1, shown_notifications[4]._shown_idx)
            assert.spy(repaint_spy).was.called(1)

            repaint_spy:clear()
            powerd:afterResume()
            assert.is_false(
              RealUIManager:isWindowWidget(shown_notifications[4])
            )
            assert.are.equal(0, #RealUIManager._window_stack)
            assert.spy(repaint_spy).was_not_called()

            -- beforeSuspend closes an active Sleeping notification without forceRepaint.
            repaint_spy:clear()
            powerd:initSuspend()
            assert.are.equal(5, #shown_notifications)
            assert.are.equal(1, #RealUIManager._window_stack)
            assert.is_true(RealUIManager:isWindowWidget(shown_notifications[5]))
            assert.spy(repaint_spy).was.called(1)

            repaint_spy:clear()
            powerd:beforeSuspend()
            assert.is_false(
              RealUIManager:isWindowWidget(shown_notifications[5])
            )
            assert.are.equal(0, #RealUIManager._window_stack)
            assert.spy(repaint_spy).was_not_called()

            assertNoFixMeWarnings(warn_spy)
          end
        )
      end
    )

    it(
      "skips repaint and logs no FixMe when already-closed notification reaches beforeSuspend or afterResume",
      function()
        runWithRealUIManager(
          function(RealUIManager, shown_notifications, warn_spy)
            local close_if_shown_spy = spy.on(RealUIManager, "closeIfShown")
            local repaint_spy = spy.on(RealUIManager, "forceRepaint")

            -- Sequence: initWakeup -> toast dismissed -> beforeSuspend (without initSuspend).
            powerd:initWakeup()
            local wake_notif_1 = shown_notifications[1]
            assert.is_true(RealUIManager:isWindowWidget(wake_notif_1))
            RealUIManager:close(wake_notif_1)
            assert.is_false(RealUIManager:isWindowWidget(wake_notif_1))

            close_if_shown_spy:clear()
            repaint_spy:clear()
            powerd:beforeSuspend()
            assert.spy(close_if_shown_spy).was.called(1)
            assert.are.equal(RealUIManager, close_if_shown_spy.calls[1].refs[1])
            assert.are.equal(wake_notif_1, close_if_shown_spy.calls[1].refs[2])
            assert.spy(repaint_spy).was_not_called()

            -- Shared reference should now be cleared.
            close_if_shown_spy:clear()
            powerd:afterResume()
            assert.spy(close_if_shown_spy).was_not_called()
            assert.spy(repaint_spy).was_not_called()

            -- Sequence: initWakeup -> toast dismissed -> afterResume.
            powerd:initWakeup()
            local wake_notif_2 = shown_notifications[2]
            RealUIManager:close(wake_notif_2)
            close_if_shown_spy:clear()
            repaint_spy:clear()
            powerd:afterResume()
            assert.spy(close_if_shown_spy).was.called(1)
            assert.are.equal(RealUIManager, close_if_shown_spy.calls[1].refs[1])
            assert.are.equal(wake_notif_2, close_if_shown_spy.calls[1].refs[2])
            assert.spy(repaint_spy).was_not_called()

            -- Re-showing via initWakeup after external dismissal works with 0 FixMe warnings.
            powerd:initWakeup()
            local wake_notif_3 = shown_notifications[3]
            RealUIManager:close(wake_notif_3)
            repaint_spy:clear()
            powerd:initWakeup()
            local wake_notif_4 = shown_notifications[4]
            assert.is_true(RealUIManager:isWindowWidget(wake_notif_4))
            assert.spy(repaint_spy).was.called(1)

            repaint_spy:clear()
            powerd:afterResume()
            assert.is_false(RealUIManager:isWindowWidget(wake_notif_4))
            assert.spy(repaint_spy).was_not_called()

            assertNoFixMeWarnings(warn_spy)
          end
        )
      end
    )
  end)

  local ffiUtil = require("ffi/util")
  local lfs = require("libs/libkoreader-lfs")
  local root_seq = 0

  local function createTempTree()
    root_seq = root_seq + 1
    local base = "/tmp/test_generic_powerd_batt_" .. ffiUtil.getpid() .. "_" .. root_seq .. "_" .. os.time()
    assert(lfs.mkdir(base))
    local created_dirs = { base }
    local created_files = {}

    local function makeDir(rel)
      local full = base .. "/" .. rel
      assert(lfs.mkdir(full))
      table.insert(created_dirs, full)
      return full
    end

    local function writeAttr(dir, name, content)
      local path = dir .. "/" .. name
      local f = assert(io.open(path, "wb"))
      f:write(content)
      f:close()
      table.insert(created_files, path)
    end

    local function cleanup()
      for i = #created_files, 1, -1 do
        os.remove(created_files[i])
      end
      for i = #created_dirs, 1, -1 do
        lfs.rmdir(created_dirs[i])
      end
    end

    return base, makeDir, writeAttr, cleanup
  end

  local function assertFailsWith(fn, pattern)
    local ok, err = pcall(fn)
    assert.is_false(ok)
    assert.truthy(tostring(err):match(pattern), "unexpected error: " .. tostring(err))
  end

  describe("sysfs file readers", function()
    it("reads integers and trimmed strings via read_* and unchecked_read_* helpers", function()
      local base, _, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      writeAttr(base, "zero", "0\n")
      writeAttr(base, "int_val", "42\n")
      writeAttr(base, "empty", "")
      writeAttr(base, "spaces", "   \n")
      writeAttr(base, "padded", "  Charging \n")

      local missing = base .. "/missing"
      assert.is_nil(powerd:unchecked_read_int_file(missing))
      assert.are.equal(0, powerd:read_int_file(missing))
      assert.is_nil(powerd:unchecked_read_str_file(missing))
      assert.are.equal("", powerd:read_str_file(missing))

      assert.is_nil(powerd:unchecked_read_int_file(base .. "/empty"))
      assert.are.equal(0, powerd:read_int_file(base .. "/empty"))
      assert.is_nil(powerd:unchecked_read_int_file(base .. "/spaces"))
      assert.are.equal(0, powerd:read_int_file(base .. "/spaces"))
      assert.are.equal(0, powerd:unchecked_read_int_file(base .. "/zero"))
      assert.are.equal(0, powerd:read_int_file(base .. "/zero"))
      assert.are.equal(42, powerd:unchecked_read_int_file(base .. "/int_val"))
      assert.are.equal(42, powerd:read_int_file(base .. "/int_val"))

      assert.is_nil(powerd:unchecked_read_str_file(base .. "/empty"))
      assert.are.equal("", powerd:read_str_file(base .. "/empty"))
      assert.is_nil(powerd:unchecked_read_str_file(base .. "/spaces"))
      assert.are.equal("", powerd:read_str_file(base .. "/spaces"))
      assert.are.equal("Charging", powerd:unchecked_read_str_file(base .. "/padded"))
      assert.are.equal("Charging", powerd:read_str_file(base .. "/padded"))
    end)
  end)

  describe("battery sysfs stats", function()
    it("reads formatted strings for all 19 readBattery*StrOrNil methods from battery_sysfs", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "status", "  Discharging \n")
      writeAttr(bat_dir, "charge_type", "  Fast \n")
      writeAttr(bat_dir, "capacity", "82\n")
      writeAttr(bat_dir, "charge_full_design", "1500000\n")
      writeAttr(bat_dir, "charge_full", "1350000\n")
      writeAttr(bat_dir, "charge_now", "1107000\n")
      writeAttr(bat_dir, "current_now", "-125000\n")
      writeAttr(bat_dir, "current_avg", "-118400\n")
      writeAttr(bat_dir, "current_max", "500000\n")
      writeAttr(bat_dir, "voltage_now", "3950000\n")
      writeAttr(bat_dir, "voltage_avg", "3924000\n")
      writeAttr(bat_dir, "voltage_max", "4350000\n")
      writeAttr(bat_dir, "voltage_min", "3200000\n")
      writeAttr(bat_dir, "temp", "285\n")
      writeAttr(bat_dir, "time_to_empty_now", "3661\n")
      writeAttr(bat_dir, "time_to_full_now", "90061\n")
      writeAttr(bat_dir, "health", "  Good \n")
      writeAttr(bat_dir, "cycle_count", "19\n")
      writeAttr(bat_dir, "technology", "  Li-poly \n")

      local p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
      })
      assert.are.equal("Discharging", p:readBatteryStatusStrOrNil())
      assert.are.equal("Fast", p:readBatteryChargeTypeStrOrNil())
      assert.are.equal("82%", p:readBatteryCapacityStrOrNil())
      assert.are.equal("1500 mAh", p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("1350 mAh (90%)", p:readBatteryChargeFullStrOrNil())
      assert.are.equal("1107 mAh", p:readBatteryChargeNowStrOrNil())
      assert.are.equal("-125.0 mA", p:readBatteryCurrentStrOrNil())
      assert.are.equal("-118.4 mA", p:readBatteryCurrentAvgStrOrNil())
      assert.are.equal("500.0 mA", p:readBatteryCurrentMaxStrOrNil())
      assert.are.equal("3.95 V", p:readBatteryVoltageStrOrNil())
      assert.are.equal("3.92 V", p:readBatteryVoltageAvgStrOrNil())
      assert.are.equal("4.35 V", p:readBatteryVoltageMaxStrOrNil())
      assert.are.equal("3.20 V", p:readBatteryVoltageMinStrOrNil())
      assert.are.equal("28.5 °C", p:readBatteryTempStrOrNil())
      assert.are.equal("01:01:01", p:readBatteryTimeToEmptyStrOrNil())
      assert.are.equal("1d01:01:01", p:readBatteryTimeToFullStrOrNil())
      assert.are.equal("Good", p:readBatteryHealthStrOrNil())
      assert.are.equal("19", p:readBatteryCycleCountStrOrNil())
      assert.are.equal("Li-poly", p:readBatteryTechnologyStrOrNil())
    end)

    it("returns nil when battery_sysfs is unset or optional sysfs files are absent or empty", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local all_methods = {
        "readBatteryStatusStrOrNil",
        "readBatteryChargeTypeStrOrNil",
        "readBatteryCapacityStrOrNil",
        "readBatteryChargeFullDesignStrOrNil",
        "readBatteryChargeFullStrOrNil",
        "readBatteryChargeNowStrOrNil",
        "readBatteryCurrentStrOrNil",
        "readBatteryCurrentAvgStrOrNil",
        "readBatteryCurrentMaxStrOrNil",
        "readBatteryVoltageStrOrNil",
        "readBatteryVoltageAvgStrOrNil",
        "readBatteryVoltageMaxStrOrNil",
        "readBatteryVoltageMinStrOrNil",
        "readBatteryTempStrOrNil",
        "readBatteryTimeToEmptyStrOrNil",
        "readBatteryTimeToFullStrOrNil",
        "readBatteryHealthStrOrNil",
        "readBatteryCycleCountStrOrNil",
        "readBatteryTechnologyStrOrNil",
      }

      local unset_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
      })
      for _, method in ipairs(all_methods) do
        assert.is_nil(unset_p[method](unset_p))
      end

      local empty_bat = makeDir("empty_bat")
      writeAttr(empty_bat, "charge_type", "   \n")
      writeAttr(empty_bat, "health", "   \n")
      writeAttr(empty_bat, "capacity", "\n")
      writeAttr(empty_bat, "voltage_max", "\n")
      writeAttr(empty_bat, "time_to_empty_now", "\n")
      writeAttr(empty_bat, "technology", " \t \n")
      local empty_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = empty_bat,
      })
      for _, method in ipairs(all_methods) do
        assert.is_nil(empty_p[method](empty_p))
      end
    end)

    it("formats zeros, sub-threshold negative currents, negative temps, design voltages, and duration sentinels", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat_edge")
      writeAttr(bat_dir, "capacity", "0\n")
      writeAttr(bat_dir, "charge_full", "1350000\n")
      writeAttr(bat_dir, "current_now", "-10\n")
      writeAttr(bat_dir, "current_avg", "-49\n")
      writeAttr(bat_dir, "current_max", "-1\n")
      writeAttr(bat_dir, "voltage_now", "0\n")
      writeAttr(bat_dir, "voltage_max_design", "4200000\n")
      writeAttr(bat_dir, "voltage_min_design", "3000000\n")
      writeAttr(bat_dir, "temp", "0\n")
      writeAttr(bat_dir, "time_to_empty_now", "0\n")
      writeAttr(bat_dir, "time_to_full_now", "-5\n")
      writeAttr(bat_dir, "cycle_count", "0\n")

      local p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
      })
      assert.are.equal("0%", p:readBatteryCapacityStrOrNil())
      assert.are.equal("1350 mAh", p:readBatteryChargeFullStrOrNil())
      assert.are.equal("0.0 mA", p:readBatteryCurrentStrOrNil())
      assert.are.equal("0.0 mA", p:readBatteryCurrentAvgStrOrNil())
      assert.are.equal("0.0 mA", p:readBatteryCurrentMaxStrOrNil())
      assert.are.equal("0.00 V", p:readBatteryVoltageStrOrNil())
      assert.are.equal("4.20 V", p:readBatteryVoltageMaxStrOrNil())
      assert.are.equal("3.00 V", p:readBatteryVoltageMinStrOrNil())
      assert.are.equal("0.0 °C", p:readBatteryTempStrOrNil())
      assert.is_nil(p:readBatteryTimeToEmptyStrOrNil())
      assert.is_nil(p:readBatteryTimeToFullStrOrNil())
      assert.are.equal("0", p:readBatteryCycleCountStrOrNil())

      writeAttr(bat_dir, "voltage_max", "4350000\n")
      writeAttr(bat_dir, "voltage_min", "3200000\n")
      assert.are.equal("4.35 V", p:readBatteryVoltageMaxStrOrNil())
      assert.are.equal("3.20 V", p:readBatteryVoltageMinStrOrNil())

      writeAttr(bat_dir, "time_to_empty_now", "3932099\n")
      writeAttr(bat_dir, "time_to_full_now", "3932100\n")
      assert.are.equal("45d12:14:59", p:readBatteryTimeToEmptyStrOrNil())
      assert.is_nil(p:readBatteryTimeToFullStrOrNil())

      writeAttr(bat_dir, "charge_full_design", "0\n")
      writeAttr(bat_dir, "current_now", "-100\n")
      writeAttr(bat_dir, "temp", "-5\n")
      assert.are.equal("0 mAh", p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("1350 mAh", p:readBatteryChargeFullStrOrNil())
      assert.are.equal("-0.1 mA", p:readBatteryCurrentStrOrNil())
      assert.are.equal("-0.5 °C", p:readBatteryTempStrOrNil())

      writeAttr(bat_dir, "charge_full_design", "1500000\n")
      assert.are.equal("1500 mAh", p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("1350 mAh (90%)", p:readBatteryChargeFullStrOrNil())

      writeAttr(bat_dir, "charge_full", "1344600\n")
      assert.are.equal("1345 mAh (90%)", p:readBatteryChargeFullStrOrNil())
    end)

    it("honors charger_sysfs override in readBatteryStatusStrOrNil while keeping health on battery_sysfs", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "status", "Discharging\n")
      writeAttr(bat_dir, "health", "Good\n")
      local chg_dir = makeDir("chg0")
      writeAttr(chg_dir, "status", "Charging\n")
      writeAttr(chg_dir, "health", "Dead\n")
      local empty_chg_dir = makeDir("empty_chg")

      local split_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = chg_dir,
      })
      assert.are.equal("Charging", split_p:readBatteryStatusStrOrNil())
      assert.are.equal("Good", split_p:readBatteryHealthStrOrNil())

      local missing_status_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = empty_chg_dir,
      })
      assert.is_nil(missing_status_p:readBatteryStatusStrOrNil())
      assert.are.equal("Good", missing_status_p:readBatteryHealthStrOrNil())

      local chg_only_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        charger_sysfs = chg_dir,
      })
      assert.are.equal("Charging", chg_only_p:readBatteryStatusStrOrNil())
      assert.is_nil(chg_only_p:readBatteryHealthStrOrNil())
    end)

    it("asserts in readBattery*StrOrNil when configured battery_sysfs or charger_sysfs directory does not exist", function()
      local base, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "capacity", "55\n")
      writeAttr(base, "not_a_dir", "x\n")

      local missing_bat_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/missing_bat",
      })
      assertFailsWith(function()
        missing_bat_p:readBatteryStatusStrOrNil()
      end, "battery sysfs directory does not exist")
      assertFailsWith(function()
        missing_bat_p:readBatteryHealthStrOrNil()
      end, "battery sysfs directory does not exist")
      assertFailsWith(function()
        missing_bat_p:readBatteryCapacityStrOrNil()
      end, "battery sysfs directory does not exist")

      local file_bat_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/not_a_dir",
      })
      assertFailsWith(function()
        file_bat_p:readBatteryStatusStrOrNil()
      end, "battery sysfs directory does not exist")
      assertFailsWith(function()
        file_bat_p:readBatteryCycleCountStrOrNil()
      end, "battery sysfs directory does not exist")

      local missing_chg_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = base .. "/missing_chg",
      })
      assertFailsWith(function()
        missing_chg_p:readBatteryStatusStrOrNil()
      end, "battery sysfs directory does not exist")
      assert.are.equal("55%", missing_chg_p:readBatteryCapacityStrOrNil())

      local file_chg_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = base .. "/not_a_dir",
      })
      assertFailsWith(function()
        file_chg_p:readBatteryStatusStrOrNil()
      end, "battery sysfs directory does not exist")
    end)

    it("applies per-model scales and temperature units for Kindle PMIC configurations", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local wario_dir = makeDir("wario_bat")
      writeAttr(wario_dir, "status", "Discharging\n")
      writeAttr(wario_dir, "capacity", "39\n")
      writeAttr(wario_dir, "cycle_count", "5\n")
      writeAttr(wario_dir, "voltage_now", "3758\n")
      writeAttr(wario_dir, "voltage_avg", "3742\n")
      writeAttr(wario_dir, "voltage_max_design", "4200\n")
      writeAttr(wario_dir, "voltage_min", "3100\n")
      writeAttr(wario_dir, "current_now", "-115\n")
      writeAttr(wario_dir, "current_avg", "-110\n")
      writeAttr(wario_dir, "current_max", "500\n")
      writeAttr(wario_dir, "charge_full", "1293\n")
      writeAttr(wario_dir, "charge_now", "525\n")
      writeAttr(wario_dir, "charge_full_design", "790000\n")
      writeAttr(wario_dir, "temp", "75\n")

      local wario_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = wario_dir,
        battery_sysfs_units = {
          charge_scale = 1,
          design_charge_scale = false,
          current_scale = 1,
          voltage_scale = 1000,
          temp_unit = "f",
        },
      })
      assert.are.equal("Discharging", wario_p:readBatteryStatusStrOrNil())
      assert.are.equal("39%", wario_p:readBatteryCapacityStrOrNil())
      assert.are.equal("5", wario_p:readBatteryCycleCountStrOrNil())
      assert.are.equal("3.76 V", wario_p:readBatteryVoltageStrOrNil())
      assert.are.equal("3.74 V", wario_p:readBatteryVoltageAvgStrOrNil())
      assert.are.equal("4.20 V", wario_p:readBatteryVoltageMaxStrOrNil())
      assert.are.equal("3.10 V", wario_p:readBatteryVoltageMinStrOrNil())
      assert.are.equal("-115.0 mA", wario_p:readBatteryCurrentStrOrNil())
      assert.are.equal("-110.0 mA", wario_p:readBatteryCurrentAvgStrOrNil())
      assert.are.equal("500.0 mA", wario_p:readBatteryCurrentMaxStrOrNil())
      assert.are.equal("1293 mAh", wario_p:readBatteryChargeFullStrOrNil())
      assert.are.equal("525 mAh", wario_p:readBatteryChargeNowStrOrNil())
      assert.is_nil(wario_p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("23.9 °C", wario_p:readBatteryTempStrOrNil())

      writeAttr(wario_dir, "temp", "32\n")
      writeAttr(wario_dir, "current_now", "0\n")
      assert.are.equal("0.0 °C", wario_p:readBatteryTempStrOrNil())
      assert.are.equal("0.0 mA", wario_p:readBatteryCurrentStrOrNil())

      local oasis_dir = makeDir("oasis3_bat")
      writeAttr(oasis_dir, "charge_full", "1136\n")
      writeAttr(oasis_dir, "charge_full_design", "1136000\n")
      writeAttr(oasis_dir, "charge_now", "793\n")
      writeAttr(oasis_dir, "voltage_now", "4018\n")
      writeAttr(oasis_dir, "voltage_max", "4350\n")
      writeAttr(oasis_dir, "current_now", "-140\n")
      writeAttr(oasis_dir, "current_avg", "-135\n")
      writeAttr(oasis_dir, "temp", "222\n")
      writeAttr(oasis_dir, "time_to_empty_now", "329\n")
      writeAttr(oasis_dir, "time_to_full_now", "65535\n")

      local oasis_units = {
        charge_scale = 1,
        current_scale = 1,
        voltage_scale = 1000,
        time_unit = "m",
      }
      local oasis_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = oasis_dir,
        battery_sysfs_units = oasis_units,
      })
      assert.are.equal("1136 mAh", oasis_p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("1136 mAh (100%)", oasis_p:readBatteryChargeFullStrOrNil())
      assert.are.equal("793 mAh", oasis_p:readBatteryChargeNowStrOrNil())
      assert.are.equal("4.02 V", oasis_p:readBatteryVoltageStrOrNil())
      assert.are.equal("4.35 V", oasis_p:readBatteryVoltageMaxStrOrNil())
      assert.are.equal("-140.0 mA", oasis_p:readBatteryCurrentStrOrNil())
      assert.are.equal("-135.0 mA", oasis_p:readBatteryCurrentAvgStrOrNil())
      assert.are.equal("22.2 °C", oasis_p:readBatteryTempStrOrNil())
      assert.are.equal("05:29:00", oasis_p:readBatteryTimeToEmptyStrOrNil())
      assert.is_nil(oasis_p:readBatteryTimeToFullStrOrNil())
      assert.is_nil(oasis_units.design_charge_scale)
      assert.is_nil(oasis_units.temp_unit)

      local pw4_dir = makeDir("pw4_bat")
      writeAttr(pw4_dir, "temp", "26\n")
      writeAttr(pw4_dir, "voltage_now", "4101500\n")
      writeAttr(pw4_dir, "current_now", "-88578\n")
      writeAttr(pw4_dir, "charge_full_design", "1500000\n")
      writeAttr(pw4_dir, "charge_full", "1425000\n")
      writeAttr(pw4_dir, "charge_now", "1100000\n")

      local pw4_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = pw4_dir,
        battery_sysfs_units = {
          temp_unit = "c",
        },
      })
      assert.are.equal("26.0 °C", pw4_p:readBatteryTempStrOrNil())
      assert.are.equal("4.10 V", pw4_p:readBatteryVoltageStrOrNil())
      assert.are.equal("-88.6 mA", pw4_p:readBatteryCurrentStrOrNil())
      assert.are.equal("1500 mAh", pw4_p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("1425 mAh (95%)", pw4_p:readBatteryChargeFullStrOrNil())
      assert.are.equal("1100 mAh", pw4_p:readBatteryChargeNowStrOrNil())

      writeAttr(pw4_dir, "temp", "0\n")
      assert.are.equal("0.0 °C", pw4_p:readBatteryTempStrOrNil())
      writeAttr(pw4_dir, "temp", "-5\n")
      assert.are.equal("-5.0 °C", pw4_p:readBatteryTempStrOrNil())

      local design_false_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = oasis_dir,
        battery_sysfs_units = {
          charge_scale = 1,
          design_charge_scale = false,
        },
      })
      assert.is_nil(design_false_p:readBatteryChargeFullDesignStrOrNil())
      assert.are.equal("1136 mAh", design_false_p:readBatteryChargeFullStrOrNil())
      assert.are.equal("793 mAh", design_false_p:readBatteryChargeNowStrOrNil())
      assert.are.equal("22.2 °C", design_false_p:readBatteryTempStrOrNil())

      local bad_temp_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = pw4_dir,
        battery_sysfs_units = {
          temp_unit = "k",
        },
      })
      assertFailsWith(function()
        bad_temp_p:readBatteryTempStrOrNil()
      end, "unsupported temp_unit: k")

      writeAttr(pw4_dir, "time_to_empty_now", "10\n")
      local bad_time_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = pw4_dir,
        battery_sysfs_units = {
          time_unit = "h",
        },
      })
      assertFailsWith(function()
        bad_time_p:readBatteryTimeToEmptyStrOrNil()
      end, "unsupported time_unit: h")
    end)

    it("reads capacity and status via readBatteryCapacity, readBatteryStatus, and getCapacityHW", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "capacity", "80\n")
      writeAttr(bat_dir, "status", "  Charging \n")
      local chg_dir = makeDir("chg0")
      writeAttr(chg_dir, "status", "Full\n")

      local unset_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
      })
      assert.are.equal(0, unset_p:getCapacityHW())

      local single_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
      })
      assert.are.equal(80, single_p:readBatteryCapacity())
      assert.are.equal(80, single_p:getCapacityHW())
      assert.are.equal("Charging", single_p:readBatteryStatus())

      local child_proto = BasePowerD:new({
        battery_sysfs = bat_dir,
      })
      local child_p = child_proto:new({
        device = mock_device,
      })
      assert.are.equal(80, child_p:getCapacityHW())

      local split_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = chg_dir,
      })
      assert.are.equal(80, split_p:readBatteryCapacity())
      assert.are.equal("Full", split_p:readBatteryStatus())

      writeAttr(bat_dir, "capacity", "0\n")
      writeAttr(chg_dir, "status", "   \n")
      assert.are.equal(0, split_p:getCapacityHW())
      assert.are.equal("", split_p:readBatteryStatus())
    end)

    it("asserts when readBatteryCapacity, readBatteryStatus, or getCapacityHW dir or file is invalid", function()
      local base, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local unconfigured_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
      })
      assertFailsWith(function()
        unconfigured_p:readBatteryCapacity()
      end, "battery sysfs directory is not configured")
      assertFailsWith(function()
        unconfigured_p:readBatteryStatus()
      end, "battery sysfs directory is not configured")

      local empty_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = "",
      })
      assertFailsWith(function()
        empty_p:readBatteryCapacity()
      end, "battery sysfs directory does not exist")
      assertFailsWith(function()
        empty_p:getCapacityHW()
      end, "battery sysfs directory does not exist")

      local missing_dir_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/missing_bat",
      })
      assertFailsWith(function()
        missing_dir_p:readBatteryCapacity()
      end, "battery sysfs directory does not exist")

      writeAttr(base, "not_a_dir", "x\n")
      local non_dir_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/not_a_dir",
      })
      assertFailsWith(function()
        non_dir_p:readBatteryCapacity()
      end, "battery sysfs directory does not exist")

      local empty_bat = makeDir("empty_bat")
      local missing_files_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = empty_bat,
      })
      assertFailsWith(function()
        missing_files_p:readBatteryCapacity()
      end, "battery sysfs file does not exist")
      assertFailsWith(function()
        missing_files_p:getCapacityHW()
      end, "battery sysfs file does not exist")
      assertFailsWith(function()
        missing_files_p:readBatteryStatus()
      end, "battery sysfs file does not exist")

      local valid_bat = makeDir("valid_bat")
      writeAttr(valid_bat, "status", "Charging\n")
      local bad_chg_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = valid_bat,
        charger_sysfs = empty_bat,
      })
      assertFailsWith(function()
        bad_chg_p:readBatteryStatus()
      end, "battery sysfs file does not exist")
    end)

    it(
      "returns scaled numeric readings across standard, Wario, Oasis, Rex, and unset battery_sysfs",
      function()
        local _, makeDir, writeAttr, cleanup = createTempTree()
        finally(cleanup)

        -- Unset battery_sysfs returns nil for all numeric getters.
        local unset_p = BasePowerD:new({
          fl_min = 0,
          fl_max = 10,
          device = mock_device,
        })
        assert.is_nil(unset_p:readBatteryCurrentMaOrNil())
        assert.is_nil(unset_p:readBatteryCurrentAvgMaOrNil())
        assert.is_nil(unset_p:readBatteryVoltageVOrNil())
        assert.is_nil(unset_p:readBatteryVoltageAvgVOrNil())
        assert.is_nil(unset_p:readBatteryVoltageMaxVOrNil())
        assert.is_nil(unset_p:readBatteryVoltageMinVOrNil())
        assert.is_nil(unset_p:readBatteryChargeFullMahOrNil())
        assert.is_nil(unset_p:readBatteryChargeFullDesignMahOrNil())

        -- Standard Linux ABI (uA / uV / uAh) with *_design fallbacks.
        local std_dir = makeDir("std_bat")
        writeAttr(std_dir, "current_now", "-125500\n")
        writeAttr(std_dir, "current_avg", "-110000\n")
        writeAttr(std_dir, "voltage_now", "3850000\n")
        writeAttr(std_dir, "voltage_avg", "3825000\n")
        writeAttr(std_dir, "voltage_max_design", "4350000\n")
        writeAttr(std_dir, "voltage_min_design", "3200000\n")
        writeAttr(std_dir, "charge_full", "1425000\n")
        writeAttr(std_dir, "charge_full_design", "1500000\n")
        local std_p = BasePowerD:new({
          fl_min = 0,
          fl_max = 10,
          device = mock_device,
          battery_sysfs = std_dir,
        })
        assert.are.equal(-125.5, std_p:readBatteryCurrentMaOrNil())
        assert.are.equal(-110, std_p:readBatteryCurrentAvgMaOrNil())
        assert.are.equal(3.85, std_p:readBatteryVoltageVOrNil())
        assert.are.equal(3.825, std_p:readBatteryVoltageAvgVOrNil())
        assert.are.equal(4.35, std_p:readBatteryVoltageMaxVOrNil())
        assert.are.equal(3.2, std_p:readBatteryVoltageMinVOrNil())
        assert.are.equal(1425, std_p:readBatteryChargeFullMahOrNil())
        assert.are.equal(1500, std_p:readBatteryChargeFullDesignMahOrNil())

        -- Prefer voltage_max / voltage_min over *_design when present.
        writeAttr(std_dir, "voltage_max", "4200000\n")
        writeAttr(std_dir, "voltage_min", "3300000\n")
        assert.are.equal(4.2, std_p:readBatteryVoltageMaxVOrNil())
        assert.are.equal(3.3, std_p:readBatteryVoltageMinVOrNil())

        -- Wario: mA / mV / mAh with design_charge_scale = false.
        local wario_dir = makeDir("wario_num")
        writeAttr(wario_dir, "current_now", "-115\n")
        writeAttr(wario_dir, "current_avg", "-110\n")
        writeAttr(wario_dir, "voltage_now", "3758\n")
        writeAttr(wario_dir, "voltage_avg", "3742\n")
        writeAttr(wario_dir, "voltage_max_design", "4200\n")
        writeAttr(wario_dir, "voltage_min", "3100\n")
        writeAttr(wario_dir, "charge_full", "1293\n")
        writeAttr(wario_dir, "charge_full_design", "790000\n")
        local wario_p = BasePowerD:new({
          fl_min = 0,
          fl_max = 10,
          device = mock_device,
          battery_sysfs = wario_dir,
          battery_sysfs_units = {
            charge_scale = 1,
            design_charge_scale = false,
            current_scale = 1,
            voltage_scale = 1000,
            temp_unit = "f",
          },
        })
        assert.are.equal(-115, wario_p:readBatteryCurrentMaOrNil())
        assert.are.equal(-110, wario_p:readBatteryCurrentAvgMaOrNil())
        assert.are.equal(3.758, wario_p:readBatteryVoltageVOrNil())
        assert.are.equal(3.742, wario_p:readBatteryVoltageAvgVOrNil())
        assert.are.equal(4.2, wario_p:readBatteryVoltageMaxVOrNil())
        assert.are.equal(3.1, wario_p:readBatteryVoltageMinVOrNil())
        assert.are.equal(1293, wario_p:readBatteryChargeFullMahOrNil())
        assert.is_nil(wario_p:readBatteryChargeFullDesignMahOrNil())

        -- Oasis: charge_scale = 1, current_scale = 1, voltage_scale = 1000.
        local oasis_dir = makeDir("oasis_num")
        writeAttr(oasis_dir, "current_now", "-140\n")
        writeAttr(oasis_dir, "current_avg", "-135\n")
        writeAttr(oasis_dir, "voltage_now", "4018\n")
        writeAttr(oasis_dir, "voltage_max", "4350\n")
        writeAttr(oasis_dir, "charge_full", "1136\n")
        writeAttr(oasis_dir, "charge_full_design", "1136000\n")
        local oasis_p = BasePowerD:new({
          fl_min = 0,
          fl_max = 10,
          device = mock_device,
          battery_sysfs = oasis_dir,
          battery_sysfs_units = {
            charge_scale = 1,
            current_scale = 1,
            voltage_scale = 1000,
            time_unit = "m",
          },
        })
        assert.are.equal(-140, oasis_p:readBatteryCurrentMaOrNil())
        assert.are.equal(-135, oasis_p:readBatteryCurrentAvgMaOrNil())
        assert.are.equal(4.018, oasis_p:readBatteryVoltageVOrNil())
        assert.is_nil(oasis_p:readBatteryVoltageAvgVOrNil())
        assert.are.equal(4.35, oasis_p:readBatteryVoltageMaxVOrNil())
        assert.is_nil(oasis_p:readBatteryVoltageMinVOrNil())
        assert.are.equal(1136, oasis_p:readBatteryChargeFullMahOrNil())
        assert.are.equal(1136, oasis_p:readBatteryChargeFullDesignMahOrNil())

        -- Rex (PW4/Basic3): temp_unit = "c" with default uA/uV/uAh scales.
        local rex_dir = makeDir("rex_num")
        writeAttr(rex_dir, "current_now", "-88578\n")
        writeAttr(rex_dir, "voltage_now", "4101500\n")
        writeAttr(rex_dir, "charge_full", "1425000\n")
        writeAttr(rex_dir, "charge_full_design", "1500000\n")
        local rex_p = BasePowerD:new({
          fl_min = 0,
          fl_max = 10,
          device = mock_device,
          battery_sysfs = rex_dir,
          battery_sysfs_units = {
            temp_unit = "c",
          },
        })
        assert.are.equal(-88.578, rex_p:readBatteryCurrentMaOrNil())
        assert.are.equal(4.1015, rex_p:readBatteryVoltageVOrNil())
        assert.are.equal(1425, rex_p:readBatteryChargeFullMahOrNil())
        assert.are.equal(1500, rex_p:readBatteryChargeFullDesignMahOrNil())
      end
    )
  end)
end)
-- luacheck: pop
