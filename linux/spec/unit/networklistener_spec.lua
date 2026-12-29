describe("NetworkListener module", function()
  local NetworkListener, Device, NetworkMgr, UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Device = require("device")
    NetworkMgr = require("ui/network/manager")
    UIManager = require("ui/uimanager")

    UIManager.nextTick = function(arg1, arg2)
      local callback = type(arg1) == "function" and arg1 or arg2
      if callback then
        callback()
      end
    end

    local old_hasWifiToggle = Device.hasWifiToggle
    Device.hasWifiToggle = function()
      return true
    end

    NetworkListener = require("ui/network/networklistener")
    Device.hasWifiToggle = old_hasWifiToggle
  end)

  it("should register and report pending connection and online jobs", function()
    local listener = NetworkListener:new()

    local cb_connected_called = false
    local cb_online_called = false

    local job1 = function()
      cb_connected_called = true
    end

    local job2 = function()
      cb_online_called = true
    end

    listener:onPendingConnected(job1)
    listener:onPendingOnline(job2)

    assert.are.equal("1 / 1", listener:countsOfPendingJobs())

    local c_keys, o_keys = listener:pendingJobKeys()
    local util = require("util")
    assert.are.same({ util.functionFingerprint(job1) }, c_keys)
    assert.are.same({ util.functionFingerprint(job2) }, o_keys)

    listener:onNetworkConnected()
    assert.is_true(cb_connected_called)

    listener:onNetworkOnline()
    assert.is_true(cb_online_called)

    listener:onNetworkStateChanged()
  end)

  it("should handle Wi-Fi toggle and info events", function()
    local listener = NetworkListener:new()

    local old_isConnected = NetworkMgr.isConnected
    local old_toggleWifiOn = NetworkMgr.toggleWifiOn
    local old_toggleWifiOff = NetworkMgr.toggleWifiOff

    local toggled_on = false
    local toggled_off = false

    NetworkMgr.isConnected = function()
      return false
    end
    NetworkMgr.toggleWifiOn = function()
      toggled_on = true
    end
    NetworkMgr.toggleWifiOff = function()
      toggled_off = true
    end

    listener:onToggleWifi()
    assert.is_true(toggled_on)

    listener:onInfoWifiOff()
    assert.is_true(toggled_off)

    NetworkMgr.isConnected = old_isConnected
    NetworkMgr.toggleWifiOn = old_toggleWifiOn
    NetworkMgr.toggleWifiOff = old_toggleWifiOff
  end)

  it(
    "should automatically fingerprint and deduplicate identical closures without explicit keys",
    function()
      local listener = NetworkListener:new()

      local count1 = 0
      local count2 = 0

      local function makeTask(doc)
        return function()
          if doc == "docA" then
            count1 = count1 + 1
          else
            count2 = count2 + 1
          end
        end
      end

      -- Register same task closure twice without key
      listener:onPendingOnline(makeTask("docA"))
      listener:onPendingOnline(makeTask("docA"))

      -- Register different task closure without key
      listener:onPendingOnline(makeTask("docB"))

      -- Should have 2 unique pending jobs (docA deduped to 1, docB is 1)
      assert.are.equal("0 / 2", listener:countsOfPendingJobs())

      listener:onNetworkOnline()

      assert.is_equal(1, count1)
      assert.is_equal(1, count2)
      assert.are.equal("0 / 0", listener:countsOfPendingJobs())
    end
  )

  describe("Wi-Fi Activity Monitoring & Power Management", function()
    it("checks activity on 5M timer and toggles wifi off on idle", function()
      local listener = NetworkListener:new()
      local old_isTrue = G_reader_settings.isTrue
      local old_isWifiOn = NetworkMgr.isWifiOn
      local old_toggleWifiOff = NetworkMgr.toggleWifiOff

      local toggled_off = false
      G_reader_settings.isTrue = function(self, key)
        return key == "auto_disable_wifi"
      end
      NetworkMgr.isWifiOn = function()
        return true
      end
      NetworkMgr.toggleWifiOff = function()
        toggled_off = true
      end

      stub(listener, "_getTxPackets").returns(100)

      -- First check records initial packet count
      listener:onTimesChange_5M()
      assert.is_false(toggled_off)

      -- Second check with no activity (< margin) triggers toggleWifiOff
      listener._getTxPackets.returns(105)
      listener:onTimesChange_5M()
      assert.is_true(toggled_off)

      listener._getTxPackets:revert()
      G_reader_settings.isTrue = old_isTrue
      NetworkMgr.isWifiOn = old_isWifiOn
      NetworkMgr.toggleWifiOff = old_toggleWifiOff
    end)

    it(
      "validates IgnoreTxPackets counts and preserves nil TX baseline until sampled",
      function()
        local listener = NetworkListener:new()
        local orig_isTrue = G_reader_settings.isTrue
        local orig_isWifiOn = NetworkMgr.isWifiOn
        local orig_toggleWifiOff = NetworkMgr.toggleWifiOff
        local orig_getTxPackets = listener._getTxPackets

        finally(function()
          G_reader_settings.isTrue = orig_isTrue
          NetworkMgr.isWifiOn = orig_isWifiOn
          NetworkMgr.toggleWifiOff = orig_toggleWifiOff
          listener._getTxPackets = orig_getTxPackets
          listener:onNetworkStateChanged()
        end)

        assert.has_error(function()
          listener:onIgnoreTxPackets(nil)
        end)
        assert.has_error(function()
          listener:onIgnoreTxPackets("1")
        end)
        assert.has_error(function()
          listener:onIgnoreTxPackets(-1)
        end)
        assert.has_error(function()
          listener:onIgnoreTxPackets(0 / 0)
        end)

        local sysfs_tx = 100
        local toggled_off = 0
        G_reader_settings.isTrue = function(_self, key)
          return key == "auto_disable_wifi"
        end
        NetworkMgr.isWifiOn = function()
          return true
        end
        NetworkMgr.toggleWifiOff = function()
          toggled_off = toggled_off + 1
        end
        listener._getTxPackets = function()
          return sysfs_tx
        end

        -- IgnoreTxPackets before baseline is sampled does not crash or corrupt baseline.
        listener:onNetworkStateChanged()
        listener:onIgnoreTxPackets(0)
        listener:onIgnoreTxPackets(95)
        listener:onTimesChange_5M()
        assert.are.equal(0, toggled_off)

        -- With 0 additional packets since initial sample 100, idle window turns Wi-Fi off.
        listener:onTimesChange_5M()
        assert.are.equal(1, toggled_off)
      end
    )

    it(
      "ignores online-check TX packets delivered via NetworkMgr IgnoreTxPackets events end-to-end",
      function()
        local Widget = require("ui/widget/widget")
        local WidgetContainer = require("ui/widget/container/widgetcontainer")
        local util = require("util")
        local listener = NetworkListener:new()
        local container = WidgetContainer:new({
          dimen = Device.screen:getSize(),
          Widget:new({ dimen = Device.screen:getSize() }),
          listener,
        })
        UIManager:show(container)

        local orig_isTrue = G_reader_settings.isTrue
        local orig_isWifiOn = NetworkMgr.isWifiOn
        local orig_toggleWifiOff = NetworkMgr.toggleWifiOff
        local orig_isConnected = NetworkMgr.isConnected
        local orig_isOnline = NetworkMgr._isOnline
        local orig_was_online = NetworkMgr.was_online
        local orig_last_check = NetworkMgr.last_online_check_time
        local orig_getTxPackets = listener._getTxPackets

        finally(function()
          UIManager:close(container)
          G_reader_settings.isTrue = orig_isTrue
          NetworkMgr.isWifiOn = orig_isWifiOn
          NetworkMgr.toggleWifiOff = orig_toggleWifiOff
          NetworkMgr.isConnected = orig_isConnected
          NetworkMgr._isOnline = orig_isOnline
          NetworkMgr.was_online = orig_was_online
          NetworkMgr.last_online_check_time = orig_last_check
          listener._getTxPackets = orig_getTxPackets
          listener:onNetworkStateChanged()
        end)

        local sysfs_tx = 100
        local online_probe_result = true
        local toggled_off = 0
        G_reader_settings.isTrue = function(_self, key)
          return key == "auto_disable_wifi"
        end
        NetworkMgr.isWifiOn = util.yes
        NetworkMgr.isConnected = util.yes
        NetworkMgr.toggleWifiOff = function()
          toggled_off = toggled_off + 1
        end
        NetworkMgr._isOnline = function()
          sysfs_tx = sysfs_tx + (online_probe_result and 1 or 2)
          return online_probe_result
        end
        listener._getTxPackets = function()
          return sysfs_tx
        end

        listener:onNetworkStateChanged()
        -- First 5M sample sets baseline to 100.
        listener:onTimesChange_5M()
        assert.are.equal(0, toggled_off)

        -- 20 connected queryOnlineState() calls exceed noise margin 12,
        -- but IgnoreTxPackets(1) events advance baseline to 120 -> Wi-Fi turns off.
        NetworkMgr.was_online = true
        NetworkMgr.last_online_check_time = 0
        for _ = 1, 20 do
          NetworkMgr:queryOnlineState()
        end
        assert.are.equal(120, sysfs_tx)
        listener:onTimesChange_5M()
        assert.are.equal(1, toggled_off)

        -- Sample a live baseline (120), then reconnect (was_online false -> true) so IgnoreTxPackets(1)
        -- runs before NetworkStateChanged resets _last_tx_packets to nil.
        listener:onTimesChange_5M()
        assert.are.equal(1, toggled_off)
        NetworkMgr.was_online = false
        NetworkMgr:queryOnlineState()
        assert.are.equal(121, sysfs_tx)
        -- Sampling again at 121 must only set a fresh baseline rather than toggling Wi-Fi off.
        listener:onTimesChange_5M()
        assert.are.equal(1, toggled_off)

        -- 20 real packets + 5 probes keeps Wi-Fi on.
        for _ = 1, 5 do
          NetworkMgr:queryOnlineState()
        end
        sysfs_tx = sysfs_tx + 20
        listener:onTimesChange_5M()
        assert.are.equal(1, toggled_off)

        -- Next 5m idle window with 13 offline checks (2 DNS retries each = 26 TX; IgnoreTxPackets(1) would leave 13 > 12)
        -- still turns Wi-Fi off because offline _setOnlineState emits IgnoreTxPackets(2).
        online_probe_result = false
        NetworkMgr.was_online = false
        for _ = 1, 13 do
          NetworkMgr:queryOnlineState()
        end
        assert.are.equal(172, sysfs_tx)
        listener:onTimesChange_5M()
        assert.are.equal(2, toggled_off)
      end
    )

    it("handles onInfoWifiOn when already connected", function()
      local listener = NetworkListener:new()
      stub(NetworkMgr, "isConnected").returns(true)
      stub(NetworkMgr, "getCurrentNetwork").returns({ ssid = "TestWiFi" })
      stub(UIManager, "show")
      finally(function()
        NetworkMgr.isConnected:revert()
        NetworkMgr.getCurrentNetwork:revert()
        UIManager.show:revert()
      end)

      UIManager.show:clear()
      listener:onInfoWifiOn()
      assert.stub(UIManager.show).was_called(1)

      -- When SSID is nil
      UIManager.show:clear()
      NetworkMgr.getCurrentNetwork.returns(nil)
      listener:onInfoWifiOn()
      assert.stub(UIManager.show).was_called(1)
    end)

    it("handles onSuspend and onResume", function()
      local listener = NetworkListener:new()
      stub(Device, "hasWifiManager").returns(true)
      stub(NetworkMgr, "toggleWifiOff")
      finally(function()
        Device.hasWifiManager:revert()
        NetworkMgr.toggleWifiOff:revert()
      end)

      listener:onSuspend()
      assert.stub(NetworkMgr.toggleWifiOff).was_called(1)
    end)

    it("handles onShowNetworkInfo for various network states", function()
      local listener = NetworkListener:new()
      stub(UIManager, "show")
      stub(NetworkMgr, "isWifiOn")
      stub(NetworkMgr, "isConnected")
      stub(NetworkMgr, "reconnect")
      stub(Device, "retrieveNetworkInfo").returns({ "IP: 192.168.1.50" })
      stub(NetworkMgr, "queryOnlineState")
      stub(NetworkMgr, "isOnline").returns(true)
      stub(UIManager, "runWith").invokes(function(a, b)
        local callback = type(a) == "function" and a or b
        if callback then
          callback()
        end
      end)
      finally(function()
        NetworkMgr.isWifiOn:revert()
        NetworkMgr.isConnected:revert()
        NetworkMgr.reconnect:revert()
        Device.retrieveNetworkInfo:revert()
        NetworkMgr.queryOnlineState:revert()
        NetworkMgr.isOnline:revert()
        UIManager.runWith:revert()
        UIManager.show:revert()
      end)

      -- 1. Wi-Fi off
      UIManager.show:clear()
      NetworkMgr.isWifiOn.returns(false)
      listener:onShowNetworkInfo()
      assert.stub(UIManager.show).was_called(1)

      -- 2. Wi-Fi on, but disconnected -> calls reconnect
      UIManager.show:clear()
      NetworkMgr.reconnect:clear()
      NetworkMgr.isWifiOn.returns(true)
      NetworkMgr.isConnected.returns(false)
      listener:onShowNetworkInfo()
      assert.stub(NetworkMgr.reconnect).was_called(1)
      assert.stub(UIManager.show).was_not_called()

      -- 3. Connected with retrieveNetworkInfo available
      UIManager.show:clear()
      NetworkMgr.isConnected.returns(true)
      listener:onShowNetworkInfo()
      assert.stub(UIManager.show).was_called(1)
    end)

    it("returns empty listener table when Device:hasNetwork() is false", function()
      local orig_loaded = package.loaded["ui/network/networklistener"]
      local orig_has_network = Device.hasNetwork
      local orig_has_toggle = Device.hasWifiToggle
      finally(function()
        Device.hasNetwork = orig_has_network
        Device.hasWifiToggle = orig_has_toggle
        package.loaded["ui/network/networklistener"] = orig_loaded
      end)

      Device.hasNetwork = function()
        return false
      end
      Device.hasWifiToggle = function()
        return true
      end
      package.loaded["ui/network/networklistener"] = nil
      local disabled_listener = require("ui/network/networklistener")
      assert.is_nil(disabled_listener.onPendingOnline)
      assert.is_nil(disabled_listener.onPendingConnected)
      assert.is_nil(disabled_listener.onToggleWifi)
      assert.is_nil(disabled_listener.onShowNetworkInfo)
    end)
  end)

  it(
    "uses a higher auto_disable_wifi TX noise margin on Kindle than elsewhere",
    function()
      local listener = NetworkListener:new()
      local orig_is_kindle = Device.isKindle
      local orig_is_true = G_reader_settings.isTrue
      local orig_is_wifi_on = NetworkMgr.isWifiOn
      local orig_toggle_wifi_off = NetworkMgr.toggleWifiOff
      local orig_get_tx_packets = listener._getTxPackets
      finally(function()
        listener:onNetworkStateChanged()
        Device.isKindle = orig_is_kindle
        G_reader_settings.isTrue = orig_is_true
        NetworkMgr.isWifiOn = orig_is_wifi_on
        NetworkMgr.toggleWifiOff = orig_toggle_wifi_off
        listener._getTxPackets = orig_get_tx_packets
      end)

      listener:onNetworkStateChanged()
      local is_kindle = false
      local tx_packets = 0
      local disabled_calls = 0

      Device.isKindle = function()
        return is_kindle
      end
      G_reader_settings.isTrue = function(self, key)
        if key == "auto_disable_wifi" then
          return true
        end
        return orig_is_true(self, key)
      end
      NetworkMgr.isWifiOn = function()
        return true
      end
      NetworkMgr.toggleWifiOff = function()
        disabled_calls = disabled_calls + 1
      end
      listener._getTxPackets = function()
        return tx_packets
      end

      -- Non-Kindle: delta 13 keeps Wi-Fi on, delta 12 disables Wi-Fi.
      is_kindle = false
      tx_packets = 100
      listener:_wifiActivityCheck()
      assert.are.equal(0, disabled_calls)

      tx_packets = 113
      listener:_wifiActivityCheck()
      assert.are.equal(0, disabled_calls)

      tx_packets = 125
      listener:_wifiActivityCheck()
      assert.are.equal(1, disabled_calls)

      -- Kindle: delta 31 keeps Wi-Fi on, delta 30 disables Wi-Fi.
      is_kindle = true
      disabled_calls = 0
      tx_packets = 200
      listener:_wifiActivityCheck()
      assert.are.equal(0, disabled_calls)

      tx_packets = 231
      listener:_wifiActivityCheck()
      assert.are.equal(0, disabled_calls)

      tx_packets = 261
      listener:_wifiActivityCheck()
      assert.are.equal(1, disabled_calls)
    end
  )
end)
