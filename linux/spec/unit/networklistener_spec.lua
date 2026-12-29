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

    listener:onPendingConnected(function()
      cb_connected_called = true
    end, "job1")

    listener:onPendingOnline(function()
      cb_online_called = true
    end, "job2")

    assert.are.equal("1 / 1", listener:countsOfPendingJobs())

    local c_keys, o_keys = listener:pendingJobKeys()
    assert.are.same({ "job1" }, c_keys)
    assert.are.same({ "job2" }, o_keys)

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
