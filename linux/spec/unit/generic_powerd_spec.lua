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

    it("reads charge-family attributes from explicit battery_sysfs and strips trailing slash", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "status", "  Discharging \n")
      writeAttr(bat_dir, "capacity", "82\n")
      writeAttr(bat_dir, "health", "   \n")
      writeAttr(bat_dir, "cycle_count", "19\n")
      writeAttr(bat_dir, "charge_full_design", "1500000\n")
      writeAttr(bat_dir, "charge_full", "1350000\n")
      writeAttr(bat_dir, "charge_now", "1107000\n")
      writeAttr(bat_dir, "current_now", "-125000\n")
      writeAttr(bat_dir, "voltage_now", "3950000\n")
      writeAttr(bat_dir, "temp", "285\n")

      local p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir .. "///",
      })
      local stats = p:getBatteryStats()
      assert.are.same({
        status = "Discharging",
        capacity = 82,
        cycle_count = 19,
        charge_full_design = 1500000,
        charge_full = 1350000,
        charge_now = 1107000,
        current_now = -125000,
        voltage_now = 3950000,
        temp = 285,
      }, stats)
      assert.is_nil(stats.health)
      assert.is_nil(stats.power_now)
      assert.is_nil(stats.energy_full_design)
    end)

    it("reads energy-family attributes when charge metrics are absent", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat1")
      writeAttr(bat_dir, "status", "Charging\n")
      writeAttr(bat_dir, "health", "Good\n")
      writeAttr(bat_dir, "energy_full_design", "5700000\n")
      writeAttr(bat_dir, "energy_full", "5400000\n")
      writeAttr(bat_dir, "energy_now", "4050000\n")
      writeAttr(bat_dir, "power_now", "1850000\n")
      writeAttr(bat_dir, "voltage_now", "4120000\n")

      local p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        battery_sysfs = bat_dir,
      })
      assert.are.same({
        status = "Charging",
        health = "Good",
        energy_full_design = 5700000,
        energy_full = 5400000,
        energy_now = 4050000,
        power_now = 1850000,
        voltage_now = 4120000,
      }, p:getBatteryStats())
    end)

    it("returns nil without fallback when explicit battery_sysfs is missing or not a directory", function()
      local base, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local fallback_bat = makeDir("BAT0")
      writeAttr(fallback_bat, "type", "Battery\n")
      writeAttr(fallback_bat, "status", "Full\n")

      mock_device.hasBattery = function()
        return true
      end
      local missing_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/missing_bat",
        power_supply_root = base,
      })
      assert.is_nil(missing_p:getBatteryStats())

      local file_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = fallback_bat .. "/type",
        power_supply_root = base,
      })
      assert.is_nil(file_p:getBatteryStats())
    end)

    it("discovers first present Battery in sorted power_supply_root when battery_sysfs is unset", function()
      local base, makeDir, writeAttr, cleanup = createTempTree()
      local link_path = base .. "/BAT1"
      finally(function()
        os.remove(link_path)
        cleanup()
      end)

      local ac = makeDir("AC")
      writeAttr(ac, "type", "Mains\n")
      writeAttr(ac, "status", "Online\n")

      local bat0 = makeDir("BAT0")
      writeAttr(bat0, "type", "Battery\n")
      writeAttr(bat0, "present", "0\n")
      writeAttr(bat0, "capacity", "10\n")

      local bat2 = makeDir("BAT2")
      writeAttr(bat2, "type", "Battery\n")
      writeAttr(bat2, "capacity", "77\n")

      local bat1_target = makeDir("target_bat1")
      writeAttr(bat1_target, "type", "Battery\n")
      writeAttr(bat1_target, "present", "1\n")
      writeAttr(bat1_target, "capacity", "65\n")
      writeAttr(bat1_target, "status", "Discharging\n")

      -- Create a symlink BAT1 -> bat1_target to match Linux /sys/class/power_supply symlinks.
      assert(lfs.link(bat1_target, link_path, true))

      mock_device.hasBattery = function()
        return true
      end
      local p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        power_supply_root = base,
      })
      assert.are.same({
        status = "Discharging",
        capacity = 65,
      }, p:getBatteryStats())
    end)

    it("returns nil on fallback when hasBattery is false, device is nil, root is missing, or dir has no stats", function()
      local base, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local empty_bat = makeDir("BAT0")
      writeAttr(empty_bat, "type", "Battery\n")

      mock_device.hasBattery = function()
        return true
      end
      local empty_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        power_supply_root = base,
      })
      assert.is_nil(empty_p:getBatteryStats())

      writeAttr(empty_bat, "capacity", "50\n")
      mock_device.hasBattery = function()
        return false
      end
      assert.is_nil(empty_p:getBatteryStats())

      local no_dev_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        power_supply_root = base,
      })
      assert.is_nil(no_dev_p:getBatteryStats())

      mock_device.hasBattery = function()
        return true
      end
      local missing_root_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        power_supply_root = base .. "/does_not_exist",
      })
      assert.is_nil(missing_root_p:getBatteryStats())
    end)

    it("prefers charger_sysfs status in getBatteryStats and falls back when absent", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "status", "Discharging\n")
      writeAttr(bat_dir, "capacity", "88\n")
      local chg_dir = makeDir("chg0")
      writeAttr(chg_dir, "status", "Charging\n")
      local empty_chg_dir = makeDir("empty_chg")

      local split_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = chg_dir .. "///",
      })
      assert.are.same({
        status = "Charging",
        capacity = 88,
      }, split_p:getBatteryStats())

      local fallback_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = empty_chg_dir,
      })
      assert.are.same({
        status = "Discharging",
        capacity = 88,
      }, fallback_p:getBatteryStats())
    end)

    it("resolves capacity and status files and honors charger_sysfs override", function()
      local _, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local bat_dir = makeDir("bat0")
      writeAttr(bat_dir, "capacity", "80\n")
      writeAttr(bat_dir, "status", "Charging\n")
      local chg_dir = makeDir("chg0")
      writeAttr(chg_dir, "status", "Full\n")

      local single_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir .. "///",
      })
      assert.are.equal(bat_dir .. "/capacity", single_p:batteryCapacityFile())
      assert.are.equal(bat_dir .. "/status", single_p:batteryStatusFile())

      local split_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = bat_dir,
        charger_sysfs = chg_dir .. "/",
      })
      assert.are.equal(bat_dir .. "/capacity", split_p:batteryCapacityFile())
      assert.are.equal(chg_dir .. "/status", split_p:batteryStatusFile())
    end)

    it("asserts when batteryCapacityFile or batteryStatusFile dir or file is invalid", function()
      local base, makeDir, writeAttr, cleanup = createTempTree()
      finally(cleanup)

      local function assertFailsWith(fn, pattern)
        local ok, err = pcall(fn)
        assert.is_false(ok)
        assert.truthy(tostring(err):match(pattern), "unexpected error: " .. tostring(err))
      end

      local unconfigured_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
      })
      assertFailsWith(function()
        unconfigured_p:batteryCapacityFile()
      end, "battery sysfs directory is not configured")
      assertFailsWith(function()
        unconfigured_p:batteryStatusFile()
      end, "battery sysfs directory is not configured")

      local empty_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = "",
      })
      assertFailsWith(function()
        empty_p:batteryCapacityFile()
      end, "battery sysfs directory does not exist")

      local missing_dir_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/missing_bat",
      })
      assertFailsWith(function()
        missing_dir_p:batteryCapacityFile()
      end, "battery sysfs directory does not exist")

      writeAttr(base, "not_a_dir", "x\n")
      local non_dir_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = base .. "/not_a_dir",
      })
      assertFailsWith(function()
        non_dir_p:batteryCapacityFile()
      end, "battery sysfs directory does not exist")

      local empty_bat = makeDir("empty_bat")
      local missing_files_p = BasePowerD:new({
        fl_min = 0,
        fl_max = 10,
        device = mock_device,
        battery_sysfs = empty_bat,
      })
      assertFailsWith(function()
        missing_files_p:batteryCapacityFile()
      end, "battery sysfs file does not exist")
      assertFailsWith(function()
        missing_files_p:batteryStatusFile()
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
        bad_chg_p:batteryStatusFile()
      end, "battery sysfs file does not exist")
    end)
  end)
end)
-- luacheck: pop
