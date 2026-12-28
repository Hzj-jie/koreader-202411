-- luacheck: ignore 122
describe("network_manager module", function()
  local Device
  local UIManager
  local gettext
  local turn_on_wifi_called
  local turn_off_wifi_called
  local obtain_ip_called
  local release_ip_called

  local function clearState()
    G_reader_settings:save("auto_restore_wifi", true)
    turn_on_wifi_called = 0
    turn_off_wifi_called = 0
    obtain_ip_called = 0
    release_ip_called = 0
  end

  setup(function()
    require("commonrequire")
    Device = require("device")
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    function Device:initNetworkManager(NetworkMgr)
      function NetworkMgr:turnOnWifi(callback)
        turn_on_wifi_called = turn_on_wifi_called + 1
        if callback then
          callback()
        end
      end
      function NetworkMgr:turnOffWifi(callback)
        turn_off_wifi_called = turn_off_wifi_called + 1
        if callback then
          callback()
        end
      end
      function NetworkMgr:obtainIP(callback)
        obtain_ip_called = obtain_ip_called + 1
        if callback then
          callback()
        end
      end
      function NetworkMgr:releaseIP(callback)
        release_ip_called = release_ip_called + 1
        if callback then
          callback()
        end
      end
      function NetworkMgr:restoreWifiAsync()
        self:turnOnWifi()
        self:obtainIP()
      end
    end
    function Device:hasWifiRestore()
      return true
    end
  end)

  it("should restore wifi in init if wifi was on", function()
    package.loaded["ui/network/manager"] = nil
    clearState()
    G_reader_settings:save("wifi_was_on", true)
    local network_manager = require("ui/network/manager") --luacheck: ignore
    UIManager:_checkTasks()
    assert.is.same(turn_on_wifi_called, 1)
    assert.is.same(turn_off_wifi_called, 0)
    assert.is.same(obtain_ip_called, 1)
    assert.is.same(release_ip_called, 0)
  end)

  it("should not restore wifi in init if auto_restore_wifi is off", function()
    package.loaded["ui/network/manager"] = nil
    clearState()
    G_reader_settings:save("auto_restore_wifi", false)
    local network_manager = require("ui/network/manager") --luacheck: ignore
    UIManager:_checkTasks()
    assert.is.same(turn_on_wifi_called, 0)
    assert.is.same(turn_off_wifi_called, 0)
    assert.is.same(obtain_ip_called, 0)
    assert.is.same(release_ip_called, 0)
  end)

  describe("ConnectivityChecker", function()
    local MockTime = require("mock_time")
    local PluginShare = require("pluginshare")
    local NetworkMgr
    local Checker
    local original_isConnected
    local original_networkConnected
    local original_abortWifiConnection
    local original_show
    local abort_called
    local connected_called
    local show_called
    local shown_message

    setup(function()
      -- Load the module
      package.loaded["ui/network/manager"] = nil
      NetworkMgr = require("ui/network/manager")
      Checker = NetworkMgr.ConnectivityChecker

      -- Save original methods
      original_isConnected = NetworkMgr.isConnected
      original_networkConnected = NetworkMgr._networkConnected
      original_abortWifiConnection = NetworkMgr._abortWifiConnection
      original_show = UIManager.show
      MockTime:install()
    end)

    before_each(function()
      abort_called = 0
      connected_called = 0
      show_called = 0
      shown_message = nil
      MockTime:set(100)

      -- Mock methods
      NetworkMgr.isConnected = function()
        return false
      end
      NetworkMgr._networkConnected = function()
        connected_called = connected_called + 1
      end
      NetworkMgr._abortWifiConnection = function()
        abort_called = abort_called + 1
      end
      UIManager.show = function(_self_ui, widget)
        show_called = show_called + 1
        shown_message = widget
      end

      Checker:stop()
    end)

    after_each(function()
      Checker:stop()
    end)

    teardown(function()
      -- Restore original methods
      NetworkMgr.isConnected = original_isConnected
      NetworkMgr._networkConnected = original_networkConnected
      NetworkMgr._abortWifiConnection = original_abortWifiConnection
      UIManager.show = original_show
      MockTime:uninstall()
    end)

    it("should not be running initially", function()
      assert.is_false(Checker:running())
    end)

    it("should start and stop correctly", function()
      Checker:start()
      assert.is_true(Checker:running())
      assert.is_nil(Checker.interactive)

      Checker:stop()
      assert.is_false(Checker:running())
    end)

    it("should start with interactive flag", function()
      Checker:start(true)
      assert.is_true(Checker:running())
      assert.is_true(Checker.interactive)
    end)

    it("should do nothing on execution if not running", function()
      Checker:executable()
      assert.is.same(connected_called, 0)
      assert.is.same(abort_called, 0)
      assert.is.same(show_called, 0)
    end)

    it("should restore network on execution if wifi is connected", function()
      NetworkMgr.isConnected = function()
        return true
      end
      Checker:start()
      Checker:executable()

      -- nextTick is asynchronous, so we must run UIManager tasks
      UIManager:_checkTasks()

      assert.is.same(connected_called, 1)
      assert.is_false(Checker:running())
      assert.is.same(abort_called, 0)
    end)

    it(
      "should do nothing on execution if not connected and within 60s",
      function()
        Checker:start()
        MockTime:increase(10) -- 10 seconds elapsed

        Checker:executable()

        assert.is.same(connected_called, 0)
        assert.is.same(abort_called, 0)
        assert.is.same(show_called, 0)
        assert.is_true(Checker:running())
      end
    )

    it(
      "should abort connection on execution if not connected after 60s (non-interactive)",
      function()
        Checker:start(false)
        MockTime:increase(61) -- 61 seconds elapsed

        Checker:executable()

        assert.is.same(connected_called, 0)
        assert.is.same(abort_called, 1)
        assert.is.same(show_called, 0)
        assert.is_false(Checker:running())
      end
    )

    it(
      "should abort connection and show warning on execution if not connected after 60s (interactive)",
      function()
        Checker:start(true)
        MockTime:increase(61) -- 61 seconds elapsed

        Checker:executable()

        assert.is.same(connected_called, 0)
        assert.is.same(abort_called, 1)
        assert.is.same(show_called, 1)
        assert.is_not_nil(shown_message)
        assert.is_false(Checker:running())
      end
    )

    it("aborts via monotonic wall time after 60s", function()
      Checker:start(false)
      MockTime:increase(59)
      Checker:executable()
      assert.is.same(0, abort_called)
      assert.is_true(Checker:running())

      MockTime:increase(1)
      Checker:executable()
      assert.is.same(1, abort_called)
      assert.is_false(Checker:running())
    end)

    it(
      "invalidates previous background jobs on rapid stop and start",
      function()
        local jobs = PluginShare.backgroundJobs
        local before_count = #jobs

        Checker:start(false)
        assert.is.same(before_count + 1, #jobs)
        local first_job = jobs[#jobs]
        assert.is_true(first_job.repeated())

        -- Restarting within the same timestamp updates interactive without inserting a duplicate job.
        Checker:start(true)
        assert.is_true(Checker.interactive)
        assert.is.same(before_count + 1, #jobs)
        assert.is_true(first_job.repeated())

        Checker:stop()
        assert.is_false(first_job.repeated())
        first_job.executable()
        assert.is.same(0, abort_called)

        MockTime:increase(0.001)
        Checker:start(false)
        assert.is.same(before_count + 2, #jobs)
        local second_job = jobs[#jobs]
        assert.is_false(first_job.repeated())
        assert.is_true(second_job.repeated())

        MockTime:increase(61)
        first_job.executable()
        assert.is.same(0, abort_called)
        assert.is_true(Checker:running())
        assert.is_true(second_job.repeated())

        second_job.executable()
        assert.is.same(1, abort_called)
        assert.is_false(Checker:running())
        assert.is_false(second_job.repeated())
      end
    )

    it(
      "restarts timeout window and invalidates old job when started while running",
      function()
        local jobs = PluginShare.backgroundJobs

        Checker:start(false)
        local first_job = jobs[#jobs]
        MockTime:increase(50)
        Checker:executable()
        assert.is.same(0, abort_called)

        -- Simulated resume restarts the 60s window instead of inheriting elapsed time.
        Checker:start(true)
        local second_job = jobs[#jobs]
        assert.is_false(first_job.repeated())
        assert.is_true(second_job.repeated())
        assert.is_true(Checker.interactive)

        MockTime:increase(20) -- 70s from first start, 20s from restart
        first_job.executable()
        Checker:executable()
        assert.is.same(0, abort_called)
        assert.is_true(Checker:running())

        MockTime:increase(40) -- 60s from restart
        Checker:executable()
        assert.is.same(1, abort_called)
        assert.is.same(1, show_called)
        assert.is_false(Checker:running())
      end
    )

    it(
      "restarts timeout window as interactive when toggleWifiOn runs while running",
      function()
        local orig_turn_on = NetworkMgr._turnOnWifi
        local orig_force = UIManager.forceRepaint
        finally(function()
          NetworkMgr._turnOnWifi = orig_turn_on
          UIManager.forceRepaint = orig_force
        end)
        NetworkMgr._turnOnWifi = function()
          return true
        end
        UIManager.forceRepaint = function() end

        local jobs = PluginShare.backgroundJobs
        Checker:start(false)
        local first_job = jobs[#jobs]
        MockTime:increase(50)

        NetworkMgr:toggleWifiOn()
        local second_job = jobs[#jobs]
        assert.is_false(first_job.repeated())
        assert.is_true(second_job.repeated())
        assert.is_true(Checker.interactive)

        show_called = 0
        MockTime:increase(20) -- 70s from initial restore, 20s since manual retry
        Checker:executable()
        assert.is.same(0, abort_called)
        assert.is_true(Checker:running())

        MockTime:increase(40) -- 60s since manual retry
        Checker:executable()
        assert.is.same(1, abort_called)
        assert.is.same(1, show_called)
        assert.are.equal(
          gettext("Error connecting to the network"),
          shown_message.text
        )
        assert.is_false(Checker:running())
      end
    )
  end)

  describe("ConnectivityChecker background fork job", function()
    it(
      "should update online state when background fork job queries _returnOnlineState",
      function()
        local NetworkMgr = require("ui/network/manager")
        local orig_wait = Device.input.waitEvent
        Device.input.waitEvent = function() end

        local orig_runForever = UIManager._run_forever
        UIManager:setRunForeverMode()

        local MockTime = require("mock_time")
        MockTime:install()

        requireBackgroundRunner():allowBlockingJobs(true)

        NetworkMgr.last_online_check_time = 0
        NetworkMgr.was_online = nil

        local mock_online = true
        NetworkMgr._returnOnlineState = function()
          return mock_online
        end

        local callback_count = 0
        require("background_jobs").insert({
          when = 1,
          repeated = 2,
          executable = "fork",
          action = function()
            return NetworkMgr:_returnOnlineState()
          end,
          callback = function(job)
            NetworkMgr:_setOnlineState(job.result == true, job.start_time)
            callback_count = callback_count + 1
          end,
        })
        notifyBackgroundJobsUpdated()

        local ffi = require("ffi")
        while callback_count < 1 do
          ffi.C.poll(nil, 0, 50)
          MockTime:increase(2)
          UIManager:handleInput()
        end

        assert.is_true(NetworkMgr.was_online)

        mock_online = false
        NetworkMgr.last_online_check_time = 0

        while callback_count < 2 do
          ffi.C.poll(nil, 0, 50)
          MockTime:increase(2)
          UIManager:handleInput()
        end

        assert.is_false(NetworkMgr.was_online)
        MockTime:uninstall()
        UIManager._run_forever = orig_runForever
        stopBackgroundRunner()
        Device.input.waitEvent = orig_wait
      end
    )
  end)

  describe("reconnect and showNetworkMenu", function()
    local NetworkMgr
    local network_connected_called
    local original_networkConnected

    setup(function()
      package.loaded["ui/network/manager"] = nil
      NetworkMgr = require("ui/network/manager")
      original_networkConnected = NetworkMgr._networkConnected
      NetworkMgr._networkConnected = function(self)
        network_connected_called = network_connected_called + 1
      end
    end)

    before_each(function()
      network_connected_called = 0
      -- Mock getNetworkList to return a mocked list
      NetworkMgr.getNetworkList = function()
        return {
          {
            ssid = "MockAP",
            signal_quality = 100,
            connected = true,
            flags = "WPA",
          },
        }
      end
    end)

    it(
      "should call _networkConnected when reconnect succeeds (auto-connect path)",
      function()
        local callback_ran = false
        local res = NetworkMgr:reconnect(function()
          callback_ran = true
        end, false)

        assert.is_true(res)
        assert.is_true(callback_ran)
        assert.is.same(network_connected_called, 1)
      end
    )

    it(
      "should call _networkConnected when showNetworkMenu is connected manually",
      function()
        local callback_ran = false
        local original_show = UIManager.show
        -- Mock UIManager.show to simulate connecting successfully from the network settings widget
        UIManager.show = function(_self_ui, widget)
          if widget.connect_callback then
            widget.connect_callback()
          end
        end

        local res = NetworkMgr:showNetworkMenu(function()
          callback_ran = true
        end)

        assert.is_true(res)
        assert.is_true(callback_ran)
        assert.is.same(network_connected_called, 1)

        UIManager.show = original_show
      end
    )

    teardown(function()
      NetworkMgr._networkConnected = original_networkConnected
    end)
  end)

  describe("runWhenOnline and _beforeWifiAction", function()
    local NetworkMgr
    local original_show
    local show_called_widgets
    local original_isOnline
    local original_isConnected

    setup(function()
      package.loaded["ui/network/manager"] = nil
      NetworkMgr = require("ui/network/manager")
      original_show = UIManager.show
      original_isOnline = NetworkMgr.isOnline
      original_isConnected = NetworkMgr.isConnected
    end)

    before_each(function()
      show_called_widgets = {}
      UIManager.show = function(_self_ui, widget)
        table.insert(show_called_widgets, widget)
        return widget
      end
    end)

    it(
      "should return false and prompt to select another Wi-Fi if already connected but offline",
      function()
        -- Mock connected but offline state
        NetworkMgr.isConnected = function()
          return true
        end
        NetworkMgr.isOnline = function()
          return false
        end

        local show_network_menu_called = false
        NetworkMgr.showNetworkMenu = function()
          show_network_menu_called = true
        end

        local callback_ran = false
        local res = NetworkMgr:runWhenOnline(function()
          callback_ran = true
        end)

        -- Assert the action was backlogged (runWhenOnline returned false)
        assert.is_false(res)
        assert.is_false(callback_ran)

        local confirm_box = nil
        for _, widget in ipairs(show_called_widgets) do
          if
            widget.ok_text and widget.ok_text:find("Select Wi-Fi", 1, true)
          then
            confirm_box = widget
          end
        end
        assert.is_not_nil(confirm_box)

        -- Simulate clicking "Select Wi-Fi"
        confirm_box.ok_callback()
        assert.is_true(show_network_menu_called)
      end
    )

    teardown(function()
      UIManager.show = original_show
      NetworkMgr.isOnline = original_isOnline
      NetworkMgr.isConnected = original_isConnected
    end)
  end)

  describe("queryOnlineState and _returnOnlineState", function()
    local NetworkMgr

    setup(function()
      package.loaded["ui/network/manager"] = nil
      NetworkMgr = require("ui/network/manager")
    end)

    it(
      "should return true in _returnOnlineState when hasWifiToggle is false and network is online",
      function()
        local orig_hasWifiToggle = Device.hasWifiToggle
        Device.hasWifiToggle = function()
          return false
        end

        local orig_hasDefaultRoute = NetworkMgr._hasDefaultRoute
        local orig_canResolve = NetworkMgr._canResolveHostnames
        NetworkMgr._hasDefaultRoute = function()
          return true
        end
        NetworkMgr._canResolveHostnames = function()
          return true
        end

        assert.is_true(NetworkMgr:_returnOnlineState())

        NetworkMgr._hasDefaultRoute = orig_hasDefaultRoute
        NetworkMgr._canResolveHostnames = orig_canResolve
        Device.hasWifiToggle = orig_hasWifiToggle
      end
    )

    it(
      "should return false in _returnOnlineState when hasWifiToggle is false and route or DNS fails",
      function()
        local orig_hasWifiToggle = Device.hasWifiToggle
        Device.hasWifiToggle = function()
          return false
        end

        local orig_hasDefaultRoute = NetworkMgr._hasDefaultRoute
        local orig_canResolve = NetworkMgr._canResolveHostnames
        NetworkMgr._hasDefaultRoute = function()
          return false
        end
        NetworkMgr._canResolveHostnames = function()
          return false
        end

        assert.is_false(NetworkMgr:_returnOnlineState())

        NetworkMgr._hasDefaultRoute = orig_hasDefaultRoute
        NetworkMgr._canResolveHostnames = orig_canResolve
        Device.hasWifiToggle = orig_hasWifiToggle
      end
    )

    it(
      "should return false in _returnOnlineState when hasWifiToggle is true and wifi is disconnected",
      function()
        local orig_hasWifiToggle = Device.hasWifiToggle
        Device.hasWifiToggle = function()
          return true
        end

        local orig_isConnected = NetworkMgr.isConnected
        NetworkMgr.isConnected = function()
          return false
        end

        assert.is_false(NetworkMgr:_returnOnlineState())

        NetworkMgr.isConnected = orig_isConnected
        Device.hasWifiToggle = orig_hasWifiToggle
      end
    )

    it(
      "should return true in _returnOnlineState when hasWifiToggle is true, wifi is connected, and network is online",
      function()
        local orig_hasWifiToggle = Device.hasWifiToggle
        Device.hasWifiToggle = function()
          return true
        end

        local orig_isConnected = NetworkMgr.isConnected
        local orig_hasDefaultRoute = NetworkMgr._hasDefaultRoute
        local orig_canResolve = NetworkMgr._canResolveHostnames

        NetworkMgr.isConnected = function()
          return true
        end
        NetworkMgr._hasDefaultRoute = function()
          return true
        end
        NetworkMgr._canResolveHostnames = function()
          return true
        end

        assert.is_true(NetworkMgr:_returnOnlineState())

        NetworkMgr.isConnected = orig_isConnected
        NetworkMgr._hasDefaultRoute = orig_hasDefaultRoute
        NetworkMgr._canResolveHostnames = orig_canResolve
        Device.hasWifiToggle = orig_hasWifiToggle
      end
    )

    it(
      "should return false in _returnOnlineState when hasWifiToggle is true, wifi is connected, but route/DNS fails",
      function()
        local orig_hasWifiToggle = Device.hasWifiToggle
        Device.hasWifiToggle = function()
          return true
        end

        local orig_isConnected = NetworkMgr.isConnected
        local orig_hasDefaultRoute = NetworkMgr._hasDefaultRoute
        local orig_canResolve = NetworkMgr._canResolveHostnames

        NetworkMgr.isConnected = function()
          return true
        end
        NetworkMgr._hasDefaultRoute = function()
          return false
        end
        NetworkMgr._canResolveHostnames = function()
          return false
        end

        assert.is_false(NetworkMgr:_returnOnlineState())

        NetworkMgr.isConnected = orig_isConnected
        NetworkMgr._hasDefaultRoute = orig_hasDefaultRoute
        NetworkMgr._canResolveHostnames = orig_canResolve
        Device.hasWifiToggle = orig_hasWifiToggle
      end
    )

    it(
      "should process subprocess _returnOnlineState result end-to-end via CommandRunner",
      function()
        local orig_wait = Device.input.waitEvent
        Device.input.waitEvent = function() end

        local orig_runForever = UIManager._run_forever
        UIManager:setRunForeverMode()

        local MockTime = require("mock_time")
        MockTime:install()

        requireBackgroundRunner():allowBlockingJobs(true)

        NetworkMgr.last_online_check_time = 0
        NetworkMgr.was_online = nil

        -- Use REAL NetworkMgr:_returnOnlineState with mock network layer
        local mock_route = true
        local mock_resolve = true
        local orig_hasDefaultRoute = NetworkMgr._hasDefaultRoute
        local orig_canResolve = NetworkMgr._canResolveHostnames
        local orig_isWifiOn = NetworkMgr.isWifiOn
        local orig_isConnected = NetworkMgr.isConnected
        NetworkMgr.isWifiOn = function()
          return true
        end
        NetworkMgr.isConnected = function()
          return true
        end
        NetworkMgr._hasDefaultRoute = function()
          return mock_route
        end
        NetworkMgr._canResolveHostnames = function()
          return mock_resolve
        end

        local callback_count = 0
        require("background_jobs").insert({
          when = 1,
          repeated = 2,
          executable = "fork",
          action = function()
            return NetworkMgr:_returnOnlineState()
          end,
          callback = function(job)
            NetworkMgr:_setOnlineState(job.result == true, job.start_time)
            callback_count = callback_count + 1
          end,
        })
        notifyBackgroundJobsUpdated()

        local ffi = require("ffi")
        while callback_count < 1 do
          ffi.C.poll(nil, 0, 50)
          MockTime:increase(2)
          UIManager:handleInput()
        end

        assert.is_true(NetworkMgr.was_online)

        mock_route = false
        mock_resolve = false
        NetworkMgr.last_online_check_time = 0

        while callback_count < 2 do
          ffi.C.poll(nil, 0, 50)
          MockTime:increase(2)
          UIManager:handleInput()
        end

        assert.is_false(NetworkMgr.was_online)

        NetworkMgr._hasDefaultRoute = orig_hasDefaultRoute
        NetworkMgr._canResolveHostnames = orig_canResolve
        NetworkMgr.isWifiOn = orig_isWifiOn
        NetworkMgr.isConnected = orig_isConnected
        MockTime:uninstall()
        UIManager._run_forever = orig_runForever
        stopBackgroundRunner()
        Device.input.waitEvent = orig_wait
      end
    )

    it(
      "should raise NetworkOnline or NetworkOffline from queryOnlineState on the next tick and only when the online state flips",
      function()
        local orig_returnOnlineState = NetworkMgr._returnOnlineState
        local orig_isConnected = NetworkMgr.isConnected
        local orig_broadcastEvent = UIManager.broadcastEvent
        local orig_nextTick = UIManager.nextTick
        local orig_was_online = NetworkMgr.was_online
        local orig_last_check = NetworkMgr.last_online_check_time
        finally(function()
          NetworkMgr._returnOnlineState = orig_returnOnlineState
          NetworkMgr.isConnected = orig_isConnected
          UIManager.broadcastEvent = orig_broadcastEvent
          UIManager.nextTick = orig_nextTick
          NetworkMgr.was_online = orig_was_online
          NetworkMgr.last_online_check_time = orig_last_check
        end)
        local util = require("util")
        NetworkMgr.isConnected = util.yes
        local states = { true, false, false, true, true }
        local calls = 0
        NetworkMgr._returnOnlineState = function()
          calls = calls + 1
          return states[calls]
        end
        local events = {}
        local ignored_counts = {}
        UIManager.broadcastEvent = function(_, event)
          table.insert(events, event.handler)
          if event.handler == "onIgnoreTxPackets" then
            table.insert(ignored_counts, event.args[1])
          end
        end
        local ticks = {}
        UIManager.nextTick = function(_, action)
          table.insert(ticks, action)
        end
        NetworkMgr.was_online = true
        NetworkMgr.last_online_check_time = 0

        for _ = 1, #states do
          NetworkMgr:queryOnlineState()
        end

        assert.are.equal(#states, calls)
        assert.are.same({ 1, 2, 2, 1, 1 }, ignored_counts)
        assert.are.same({
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
        }, events)
        for _, action in ipairs(ticks) do
          action()
        end
        assert.are.same({
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onIgnoreTxPackets",
          "onNetworkOffline",
          "onNetworkStateChanged",
          "onNetworkOnline",
          "onNetworkStateChanged",
        }, events)
      end
    )
  end)

  describe("background online check job scheduling in init", function()
    it(
      "skips background online check job on unmanaged network platforms",
      function()
        local background_jobs = require("background_jobs")
        local util = require("util")
        local orig_insert = background_jobs.insert
        local orig_hasNetwork = Device.hasNetwork
        local orig_hasWifiToggle = Device.hasWifiToggle
        finally(function()
          background_jobs.insert = orig_insert
          Device.hasNetwork = orig_hasNetwork
          Device.hasWifiToggle = orig_hasWifiToggle
          package.loaded["ui/network/manager"] = nil
        end)

        local inserted_jobs = {}
        background_jobs.insert = function(job)
          table.insert(inserted_jobs, job)
        end
        Device.hasNetwork = util.yes
        Device.hasWifiToggle = util.no

        package.loaded["ui/network/manager"] = nil
        require("ui/network/manager")
        UIManager:_checkTasks()

        assert.are.equal(0, #inserted_jobs)
      end
    )

    it(
      "checks isConnected in-process before dispatching fork and requires both _hasDefaultRoute and _canResolveHostnames in _isOnline",
      function()
        local background_jobs = require("background_jobs")
        local util = require("util")
        local orig_insert = background_jobs.insert
        local orig_insertKeyed = background_jobs.insertKeyed
        local orig_hasNetwork = Device.hasNetwork
        local orig_hasWifiToggle = Device.hasWifiToggle
        local orig_nextTick = UIManager.nextTick
        finally(function()
          background_jobs.insert = orig_insert
          background_jobs.insertKeyed = orig_insertKeyed
          Device.hasNetwork = orig_hasNetwork
          Device.hasWifiToggle = orig_hasWifiToggle
          UIManager.nextTick = orig_nextTick
          package.loaded["ui/network/manager"] = nil
        end)

        local inserted_jobs = {}
        local keyed_jobs = {}
        background_jobs.insert = function(job)
          table.insert(inserted_jobs, job)
        end
        background_jobs.insertKeyed = function(job)
          table.insert(keyed_jobs, job)
          return true
        end
        Device.hasNetwork = util.yes
        Device.hasWifiToggle = util.yes
        UIManager.nextTick = function(_self, fn)
          fn()
        end

        package.loaded["ui/network/manager"] = nil
        local mgr = require("ui/network/manager")
        local connected = false
        mgr.isConnected = function()
          return connected
        end

        assert.are.equal(1, #inserted_jobs)
        local job = inserted_jobs[1]
        assert.are.equal("best-effort", job.when)
        assert.is_true(job.repeated)
        assert.is_function(job.executable)

        -- Disconnected: marks offline directly without spawning a fork job.
        mgr.was_online = true
        job.executable()
        assert.is_false(mgr.was_online)
        assert.are.equal(0, #keyed_jobs)

        -- Stale fork callback started before disconnect cannot flip state back online.
        local disconnect_time = mgr.last_online_check_time
        connected = true
        job.executable()
        assert.are.equal(1, #keyed_jobs)
        local fork_job = keyed_jobs[1]
        assert.are.equal("fork", fork_job.executable)
        assert.is_function(fork_job.action)
        fork_job.callback({ result = true, start_time = disconnect_time - 1 })
        assert.is_false(mgr.was_online)

        -- Fresh fork callback updates online state cleanly.
        fork_job.callback({ result = true, start_time = disconnect_time + 1 })
        assert.is_true(mgr.was_online)

        local dr_result, rh_result = true, true
        local dr_calls, rh_calls = 0, 0
        mgr._hasDefaultRoute = function()
          dr_calls = dr_calls + 1
          return dr_result
        end
        mgr._canResolveHostnames = function()
          rh_calls = rh_calls + 1
          return rh_result
        end

        -- (true, true) -> true, both called once.
        assert.is_true(mgr:_isOnline())
        assert.are.same({ 1, 1 }, { dr_calls, rh_calls })

        -- (true, false) -> false, both called once.
        rh_result = false
        assert.is_false(mgr:_isOnline())
        assert.are.same({ 2, 2 }, { dr_calls, rh_calls })

        -- (false, true) -> false, short-circuits before _canResolveHostnames.
        dr_result, rh_result = false, true
        assert.is_false(mgr:_isOnline())
        assert.are.same({ 3, 2 }, { dr_calls, rh_calls })

        -- (false, false) -> false, short-circuits before _canResolveHostnames.
        rh_result = false
        assert.is_false(mgr:_isOnline())
        assert.are.same({ 4, 2 }, { dr_calls, rh_calls })
      end
    )

    it(
      "uses socket.dns.toip and emits IgnoreTxPackets only from connected queryOnlineState before _setOnlineState",
      function()
        local socket = require("socket")
        local util = require("util")
        local orig_toip = socket.dns.toip
        local orig_broadcast = UIManager.broadcastEvent
        local orig_nextTick = UIManager.nextTick
        finally(function()
          socket.dns.toip = orig_toip
          UIManager.broadcastEvent = orig_broadcast
          UIManager.nextTick = orig_nextTick
          package.loaded["ui/network/manager"] = nil
        end)

        package.loaded["ui/network/manager"] = nil
        local mgr = require("ui/network/manager")
        assert.is_nil(mgr._online_check_tx_packets)
        assert.is_nil(mgr.getOnlineCheckTxPackets)

        local queried_hosts = {}
        local toip_result = "131.107.255.255"
        socket.dns.toip = function(host)
          table.insert(queried_hosts, host)
          return toip_result
        end
        local ok = mgr:_canResolveHostnames()
        assert.is_true(ok)
        toip_result = nil
        assert.is_false(mgr:_canResolveHostnames())
        assert.are.same(
          { "dns.msftncsi.com", "dns.msftncsi.com" },
          queried_hosts
        )

        local events = {}
        local orig_setOnlineState = mgr._setOnlineState
        mgr._setOnlineState = function(self_m, new_state, check_time)
          table.insert(
            events,
            { handler = "setOnlineState", arg = new_state }
          )
          return orig_setOnlineState(self_m, new_state, check_time)
        end
        UIManager.broadcastEvent = function(_self, ev)
          table.insert(events, { handler = ev.handler, arg = ev.args[1] })
        end
        UIManager.nextTick = function(_self, fn)
          fn()
        end

        local is_online_calls = 0
        local online_value = true
        local orig_isOnline = mgr._isOnline
        mgr._isOnline = function()
          is_online_calls = is_online_calls + 1
          return online_value
        end

        -- Disconnected queryOnlineState, _networkDisconnected, and direct _setOnlineState emit zero IgnoreTxPackets.
        mgr.last_online_check_time = 0
        mgr.was_online = true
        mgr.isConnected = util.no
        mgr:queryOnlineState()
        assert.are.equal(0, is_online_calls)
        assert.is_false(mgr.was_online)
        assert.are.same({
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
        }, events)

        events = {}
        mgr.was_online = true
        mgr:_networkDisconnected()
        assert.are.same({
          { handler = "onNetworkDisconnected" },
          { handler = "onNetworkStateChanged" },
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
        }, events)

        events = {}
        mgr:_setOnlineState(true, mgr.last_online_check_time + 1)
        mgr:_setOnlineState(false, mgr.last_online_check_time + 1)
        assert.are.same({
          { handler = "setOnlineState", arg = true },
          { handler = "onNetworkOnline" },
          { handler = "onNetworkStateChanged" },
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
        }, events)

        -- Connected queryOnlineState emits IgnoreTxPackets(1) when online before _setOnlineState (flip and unchanged).
        events = {}
        mgr.isConnected = util.yes
        online_value = true
        mgr:queryOnlineState()
        mgr:queryOnlineState()
        assert.are.equal(2, is_online_calls)
        assert.is_true(mgr.was_online)
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 1 },
          { handler = "setOnlineState", arg = true },
          { handler = "onNetworkOnline" },
          { handler = "onNetworkStateChanged" },
          { handler = "onIgnoreTxPackets", arg = 1 },
          { handler = "setOnlineState", arg = true },
        }, events)

        -- Connected queryOnlineState emits IgnoreTxPackets(2) when offline before _setOnlineState (flip and unchanged).
        events = {}
        online_value = false
        mgr:queryOnlineState()
        mgr:queryOnlineState()
        assert.are.equal(4, is_online_calls)
        assert.is_false(mgr.was_online)
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 2 },
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
          { handler = "onIgnoreTxPackets", arg = 2 },
          { handler = "setOnlineState", arg = false },
        }, events)

        -- Real _isOnline on (dr=true, rh=false) marks offline and emits IgnoreTxPackets(2).
        events = {}
        mgr._isOnline = orig_isOnline
        mgr._hasDefaultRoute = util.yes
        toip_result = nil
        mgr.was_online = true
        mgr:queryOnlineState()
        assert.is_false(mgr.was_online)
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 2 },
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
        }, events)
      end
    )

    it(
      "deduplicates inline fork action via insertKeyed and emits IgnoreTxPackets only in connected fork callbacks",
      function()
        local background_jobs = require("background_jobs")
        local util = require("util")
        local orig_insert = background_jobs.insert
        local orig_insertKeyed = background_jobs.insertKeyed
        local orig_hasNetwork = Device.hasNetwork
        local orig_hasWifiToggle = Device.hasWifiToggle
        local orig_broadcast = UIManager.broadcastEvent
        local orig_nextTick = UIManager.nextTick
        background_jobs.clearKeys()
        finally(function()
          background_jobs.insert = orig_insert
          background_jobs.insertKeyed = orig_insertKeyed
          Device.hasNetwork = orig_hasNetwork
          Device.hasWifiToggle = orig_hasWifiToggle
          UIManager.broadcastEvent = orig_broadcast
          UIManager.nextTick = orig_nextTick
          background_jobs.clearKeys()
          package.loaded["ui/network/manager"] = nil
        end)

        local inserted_jobs = {}
        local insert_results = {}
        background_jobs.insert = function(job)
          table.insert(inserted_jobs, job)
        end
        background_jobs.insertKeyed = function(job)
          local ok = orig_insertKeyed(job)
          table.insert(insert_results, ok)
          return ok
        end
        Device.hasNetwork = util.yes
        Device.hasWifiToggle = util.yes

        local events = {}
        UIManager.broadcastEvent = function(_self, ev)
          table.insert(events, { handler = ev.handler, arg = ev.args[1] })
        end
        UIManager.nextTick = function(_self, fn)
          fn()
        end

        package.loaded["ui/network/manager"] = nil
        local mgr = require("ui/network/manager")
        local orig_setOnlineState = mgr._setOnlineState
        mgr._setOnlineState = function(self_m, new_state, check_time)
          table.insert(
            events,
            { handler = "setOnlineState", arg = new_state }
          )
          return orig_setOnlineState(self_m, new_state, check_time)
        end

        -- Disconnected periodic tick skips fork and emits zero IgnoreTxPackets.
        mgr.was_online = true
        mgr.isConnected = util.no
        inserted_jobs[1].executable()
        assert.is_false(mgr.was_online)
        assert.are.same({}, insert_results)
        assert.are.same({
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
        }, events)

        mgr.isConnected = util.yes
        mgr._hasDefaultRoute = util.yes
        mgr._canResolveHostnames = util.yes

        -- Two consecutive ticks must dedup via BackgroundJobs.insertKeyed despite inline action closure.
        events = {}
        inserted_jobs[1].executable()
        inserted_jobs[1].executable()
        assert.are.same({ true, false }, insert_results)
        assert.are.equal(2, #inserted_jobs)
        local fork_job = inserted_jobs[2]

        -- Fork child returns plain boolean and emits no UI events.
        assert.is_true(fork_job.action())
        mgr._hasDefaultRoute = util.no
        assert.is_false(fork_job.action())
        assert.are.same({}, events)

        -- Stale parent callback emits IgnoreTxPackets(2) before _setOnlineState skips state flip.
        mgr.was_online = true
        mgr.last_online_check_time = 100
        fork_job.callback({
          result = false,
          start_time = 99,
        })
        assert.is_true(mgr.was_online)
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 2 },
          { handler = "setOnlineState", arg = false },
        }, events)

        -- Completing callback clears dedup key; unchanged true parent callback emits IgnoreTxPackets(1).
        events = {}
        inserted_jobs[1].executable()
        assert.are.same({ true, false, true }, insert_results)
        assert.are.equal(3, #inserted_jobs)
        inserted_jobs[3].callback({
          result = true,
          start_time = 101,
        })
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 1 },
          { handler = "setOnlineState", arg = true },
        }, events)

        -- Timeout / non-boolean result emits IgnoreTxPackets(2) before _setOnlineState(false).
        events = {}
        inserted_jobs[1].executable()
        assert.are.equal(4, #inserted_jobs)
        inserted_jobs[4].callback({
          result = 255,
          timeout = true,
          start_time = 102,
        })
        assert.is_false(mgr.was_online)
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 2 },
          { handler = "setOnlineState", arg = false },
          { handler = "onNetworkOffline" },
          { handler = "onNetworkStateChanged" },
        }, events)

        -- Fresh true result emits IgnoreTxPackets(1) before _setOnlineState(true).
        events = {}
        inserted_jobs[1].executable()
        assert.are.equal(5, #inserted_jobs)
        inserted_jobs[5].callback({
          result = true,
          start_time = 103,
        })
        assert.is_true(mgr.was_online)
        assert.are.same({
          { handler = "onIgnoreTxPackets", arg = 1 },
          { handler = "setOnlineState", arg = true },
          { handler = "onNetworkOnline" },
          { handler = "onNetworkStateChanged" },
        }, events)
      end
    )
  end)

  describe("Menu tables, Proxy and Power settings", function()
    local NetworkMgr
    setup(function()
      package.loaded["ui/network/manager"] = nil
      NetworkMgr = require("ui/network/manager")
    end)

    it("configures HTTP proxy and updates menu table", function()
      NetworkMgr:setHTTPProxy("http://proxy.example.com:8080")
      assert.is_equal(
        "http://proxy.example.com:8080",
        G_reader_settings:read("http_proxy")
      )
      assert.is_true(G_reader_settings:isTrue("http_proxy_enabled"))

      local proxy_menu = NetworkMgr:getProxyMenuTable()
      assert.is_true(proxy_menu.checked_func())
      assert.is_truthy(
        proxy_menu.text_func():find("http://proxy.example.com:8080", 1, true)
      )

      -- Disable proxy
      proxy_menu.callback()
      assert.is_false(G_reader_settings:isTrue("http_proxy_enabled"))

      -- Reset proxy via nil
      NetworkMgr:setHTTPProxy(nil)
      assert.is_false(G_reader_settings:isTrue("http_proxy_enabled"))
    end)

    it("generates power save, restore, and wifi toggle menu tables", function()
      local powersave = NetworkMgr:getPowersaveMenuTable()
      assert.is_not_nil(powersave)
      local initial_val = powersave.checked_func()
      powersave.callback()
      assert.is_not_equal(initial_val, powersave.checked_func())

      local restore = NetworkMgr:getRestoreMenuTable()
      assert.is_not_nil(restore)
      assert.is_true(restore.enabled_func())
      local initial_restore = restore.checked_func()
      restore.callback()
      assert.is_not_equal(initial_restore, restore.checked_func())

      local toggle = NetworkMgr:getWifiToggleMenuTable()
      assert.is_not_nil(toggle)
      assert.is_true(toggle.enabled_func())
    end)

    it("generates beforeWifiAction and info menu tables", function()
      local before_action = NetworkMgr:getBeforeWifiActionMenuTable()
      assert.is_not_nil(before_action)
      assert.is_truthy(before_action.text_func())

      local orig_isWifiOn = NetworkMgr.isWifiOn
      local orig_isConnected = NetworkMgr.isConnected
      NetworkMgr.isWifiOn = function()
        return false
      end
      NetworkMgr.isConnected = function()
        return false
      end

      local info_menu = NetworkMgr:getInfoMenuTable()
      assert.is_not_nil(info_menu)
      assert.is_false(info_menu.enabled_func())

      NetworkMgr.isWifiOn = function()
        return true
      end
      assert.is_true(info_menu.enabled_func())

      NetworkMgr.isWifiOn = orig_isWifiOn
      NetworkMgr.isConnected = orig_isConnected
    end)

    it("wraps callbacks and triggers connection events", function()
      local ran = false
      local wrapped = NetworkMgr:wrapCallback(function()
        ran = true
      end)
      stub(NetworkMgr, "queryOnlineState")
      wrapped()
      assert.is_true(ran)
      NetworkMgr.queryOnlineState:revert()
    end)
  end)

  describe("connection actions, toggles, and saved networks", function()
    local NetworkMgr
    local Checker

    setup(function()
      package.loaded["ui/network/manager"] = nil
      NetworkMgr = require("ui/network/manager")
      Checker = NetworkMgr.ConnectivityChecker
    end)

    describe(
      "willRerunWhenOnline, willRerunWhenConnected, runWhenOnline, and runWhenConnected",
      function()
        it("raises an error when callback is nil", function()
          assert.has_error(function()
            NetworkMgr:willRerunWhenOnline(nil)
          end)
          assert.has_error(function()
            NetworkMgr:willRerunWhenConnected(nil)
          end)
        end)

        it(
          "handles willRerunWhenOnline and runWhenOnline when online",
          function()
            local orig_isOnline = NetworkMgr.isOnline
            local orig_before = NetworkMgr._beforeWifiAction
            finally(function()
              NetworkMgr.isOnline = orig_isOnline
              NetworkMgr._beforeWifiAction = orig_before
            end)

            NetworkMgr.isOnline = function()
              return true
            end
            local before_called = false
            NetworkMgr._beforeWifiAction = function()
              before_called = true
            end

            local cb_ran = false
            local res = NetworkMgr:willRerunWhenOnline(function()
              cb_ran = true
            end)
            assert.is_false(res)
            assert.is_true(cb_ran)

            local res_run = NetworkMgr:runWhenOnline(function() end)
            assert.is_true(res_run)
            assert.is_false(before_called)
          end
        )

        it(
          "handles willRerunWhenOnline and runWhenOnline when offline",
          function()
            local orig_isOnline = NetworkMgr.isOnline
            local orig_before = NetworkMgr._beforeWifiAction
            local orig_broadcast = UIManager.broadcastEvent
            finally(function()
              NetworkMgr.isOnline = orig_isOnline
              NetworkMgr._beforeWifiAction = orig_before
              UIManager.broadcastEvent = orig_broadcast
            end)

            NetworkMgr.isOnline = function()
              return false
            end
            local before_called = false
            NetworkMgr._beforeWifiAction = function()
              before_called = true
            end
            local broadcast_event = nil
            UIManager.broadcastEvent = function(_, ev)
              broadcast_event = ev
            end

            local cb = function() end
            local res = NetworkMgr:willRerunWhenOnline(cb)
            assert.is_true(res)
            assert.is_not_nil(broadcast_event)
            assert.are.equal("onPendingOnline", broadcast_event.handler)
            assert.are.equal(cb, broadcast_event.args[1])

            local res_run = NetworkMgr:runWhenOnline(cb)
            assert.is_false(res_run)
            assert.is_true(before_called)
          end
        )

        it(
          "handles willRerunWhenConnected and runWhenConnected when connected",
          function()
            local orig_isConnected = NetworkMgr.isConnected
            local orig_before = NetworkMgr._beforeWifiAction
            finally(function()
              NetworkMgr.isConnected = orig_isConnected
              NetworkMgr._beforeWifiAction = orig_before
            end)

            NetworkMgr.isConnected = function()
              return true
            end
            local before_called = false
            NetworkMgr._beforeWifiAction = function()
              before_called = true
            end

            local cb_ran = false
            local res = NetworkMgr:willRerunWhenConnected(function()
              cb_ran = true
            end)
            assert.is_false(res)
            assert.is_true(cb_ran)

            local res_run = NetworkMgr:runWhenConnected(function() end)
            assert.is_true(res_run)
            assert.is_false(before_called)
          end
        )

        it(
          "handles willRerunWhenConnected and runWhenConnected when disconnected",
          function()
            local orig_isConnected = NetworkMgr.isConnected
            local orig_before = NetworkMgr._beforeWifiAction
            local orig_broadcast = UIManager.broadcastEvent
            finally(function()
              NetworkMgr.isConnected = orig_isConnected
              NetworkMgr._beforeWifiAction = orig_before
              UIManager.broadcastEvent = orig_broadcast
            end)

            NetworkMgr.isConnected = function()
              return false
            end
            local before_called = false
            NetworkMgr._beforeWifiAction = function()
              before_called = true
            end
            local broadcast_event = nil
            UIManager.broadcastEvent = function(_, ev)
              broadcast_event = ev
            end

            local cb = function() end
            local res = NetworkMgr:willRerunWhenConnected(cb)
            assert.is_true(res)
            assert.is_not_nil(broadcast_event)
            assert.are.equal("onPendingConnected", broadcast_event.handler)
            assert.are.equal(cb, broadcast_event.args[1])

            local res_run = NetworkMgr:runWhenConnected(cb)
            assert.is_false(res_run)
            assert.is_true(before_called)
          end
        )
      end
    )

    describe("_beforeWifiAction branches", function()
      local orig_isConnected
      local orig_isOnline
      local orig_toggleWifiOn
      local orig_showNetworkMenu
      local orig_show
      local orig_isAndroid
      local orig_action_setting

      before_each(function()
        orig_isConnected = NetworkMgr.isConnected
        orig_isOnline = NetworkMgr.isOnline
        orig_toggleWifiOn = NetworkMgr.toggleWifiOn
        orig_showNetworkMenu = NetworkMgr.showNetworkMenu
        orig_show = UIManager.show
        orig_isAndroid = Device.isAndroid
        orig_action_setting = G_reader_settings:read("wifi_enable_action")
      end)

      after_each(function()
        NetworkMgr.isConnected = orig_isConnected
        NetworkMgr.isOnline = orig_isOnline
        NetworkMgr.toggleWifiOn = orig_toggleWifiOn
        NetworkMgr.showNetworkMenu = orig_showNetworkMenu
        UIManager.show = orig_show
        Device.isAndroid = orig_isAndroid
        G_reader_settings:save("wifi_enable_action", orig_action_setting)
        Checker:stop()
      end)

      it(
        "shows ConfirmBox to select another network when wifi is connected but offline",
        function()
          NetworkMgr.isConnected = function()
            return true
          end
          local shown_box = nil
          UIManager.show = function(_, widget)
            shown_box = widget
          end
          local menu_called = false
          NetworkMgr.showNetworkMenu = function()
            menu_called = true
          end

          NetworkMgr:_beforeWifiAction()

          assert.is_not_nil(shown_box)
          assert.is_function(shown_box.ok_callback)
          shown_box.ok_callback()
          assert.is_true(menu_called)
        end
      )

      it(
        "calls toggleWifiOn when disconnected and wifi_enable_action is turn_on",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          G_reader_settings:save("wifi_enable_action", "turn_on")
          local toggle_called = false
          NetworkMgr.toggleWifiOn = function()
            toggle_called = true
          end

          NetworkMgr:_beforeWifiAction()
          assert.is_true(toggle_called)
        end
      )

      it(
        "handles wifi_enable_action ignore on Android when online vs offline",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          G_reader_settings:save("wifi_enable_action", "ignore")
          Device.isAndroid = function()
            return true
          end

          -- Online: returns early without starting ConnectivityChecker
          NetworkMgr.isOnline = function()
            return true
          end
          NetworkMgr:_beforeWifiAction()
          assert.is_false(Checker:running())

          -- Offline: starts ConnectivityChecker
          NetworkMgr.isOnline = function()
            return false
          end
          NetworkMgr:_beforeWifiAction()
          assert.is_true(Checker:running())
          NetworkMgr:_dropPendingWifiConnection(false)
        end
      )

      it(
        "handles prompt action when ConnectivityChecker is running vs not running",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          G_reader_settings:save("wifi_enable_action", "prompt")

          local shown_box = nil
          UIManager.show = function(_, widget)
            shown_box = widget
          end
          local toggle_called = false
          NetworkMgr.toggleWifiOn = function()
            toggle_called = true
          end

          -- Not running: shows ConfirmBox
          Checker:stop()
          NetworkMgr:_beforeWifiAction()
          assert.is_not_nil(shown_box)
          shown_box.ok_callback()
          assert.is_true(toggle_called)

          -- Already running: returns early without showing ConfirmBox
          shown_box = nil
          Checker:start()
          NetworkMgr:_beforeWifiAction()
          assert.is_nil(shown_box)
        end
      )
    end)

    describe("toggleWifiOn and toggleWifiOff", function()
      local orig_isConnected
      local orig_isWifiOn
      local orig_turnOnWifi
      local orig_stopAsyncWifiRestoreIfSupported
      local orig_abortWifiConnection
      local orig_dropPendingWifiConnection
      local orig_networkDisconnected
      local orig_hasWifiRestore
      local orig_show
      local orig_close

      before_each(function()
        orig_isConnected = NetworkMgr.isConnected
        orig_isWifiOn = NetworkMgr.isWifiOn
        orig_turnOnWifi = NetworkMgr._turnOnWifi
        orig_stopAsyncWifiRestoreIfSupported =
          NetworkMgr._stopAsyncWifiRestoreIfSupported
        orig_abortWifiConnection = NetworkMgr._abortWifiConnection
        orig_dropPendingWifiConnection = NetworkMgr._dropPendingWifiConnection
        orig_networkDisconnected = NetworkMgr._networkDisconnected
        orig_hasWifiRestore = Device.hasWifiRestore
        orig_show = UIManager.show
        orig_close = UIManager.close
      end)

      after_each(function()
        NetworkMgr.isConnected = orig_isConnected
        NetworkMgr.isWifiOn = orig_isWifiOn
        NetworkMgr._turnOnWifi = orig_turnOnWifi
        NetworkMgr._stopAsyncWifiRestoreIfSupported =
          orig_stopAsyncWifiRestoreIfSupported
        NetworkMgr._abortWifiConnection = orig_abortWifiConnection
        NetworkMgr._dropPendingWifiConnection = orig_dropPendingWifiConnection
        NetworkMgr._networkDisconnected = orig_networkDisconnected
        Device.hasWifiRestore = orig_hasWifiRestore
        UIManager.show = orig_show
        UIManager.close = orig_close
        Checker:stop()
      end)

      it(
        "returns immediately from toggleWifiOn if already connected",
        function()
          NetworkMgr.isConnected = function()
            return true
          end
          local turn_on_called = false
          NetworkMgr._turnOnWifi = function()
            turn_on_called = true
          end

          NetworkMgr:toggleWifiOn()
          assert.is_false(turn_on_called)
        end
      )

      it(
        "starts ConnectivityChecker via callback when disconnected in toggleWifiOn",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          local passed_cb = nil
          local passed_interactive = nil
          NetworkMgr._turnOnWifi = function(_, cb, interactive)
            passed_cb = cb
            passed_interactive = interactive
            return true
          end

          NetworkMgr:toggleWifiOn()
          assert.is_function(passed_cb)
          assert.is_true(passed_interactive)

          passed_cb()
          assert.is_true(Checker:running())
          assert.is_true(Checker.interactive)
        end
      )

      it(
        "handles toggleWifiOn when ConnectivityChecker is already running",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          Device.hasWifiRestore = function()
            return true
          end
          Checker:start()

          local stop_called = false
          NetworkMgr.stopAsyncWifiRestore = function()
            stop_called = true
          end
          local turn_on_args = {}
          NetworkMgr._turnOnWifi = function(_, ...)
            turn_on_args = { ... }
            return true
          end

          NetworkMgr:toggleWifiOn()
          assert.is_true(stop_called)
          assert.are.equal(0, #turn_on_args)
        end
      )

      it(
        "shows error and aborts connection when _turnOnWifi returns false",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          NetworkMgr._turnOnWifi = function()
            return false
          end
          local abort_called = false
          NetworkMgr._abortWifiConnection = function()
            abort_called = true
          end
          local shown_error = nil
          UIManager.show = function(_, widget)
            if
              widget.text and widget.text:find("Error connecting", 1, true)
            then
              shown_error = widget
            end
          end

          NetworkMgr:toggleWifiOn()
          assert.is_not_nil(shown_error)
          assert.is_true(abort_called)
        end
      )

      it(
        "shows ongoing message and does not abort when _turnOnWifi returns EBUSY",
        function()
          NetworkMgr.isConnected = function()
            return false
          end
          NetworkMgr._turnOnWifi = function()
            return NetworkMgr.EBUSY
          end
          local abort_called = false
          NetworkMgr._abortWifiConnection = function()
            abort_called = true
          end
          local shown_busy = nil
          UIManager.show = function(_, widget)
            if widget.text and widget.text:find("ongoing", 1, true) then
              shown_busy = widget
            end
          end

          NetworkMgr:toggleWifiOn()
          assert.is_not_nil(shown_busy)
          assert.is_false(abort_called)
        end
      )

      it(
        "handles toggleWifiOff for off, interactive on, and non-interactive on",
        function()
          -- 1. If wifi is off: returns immediately
          NetworkMgr.isWifiOn = function()
            return false
          end
          local drop_called = false
          NetworkMgr._dropPendingWifiConnection = function()
            drop_called = true
          end
          NetworkMgr:toggleWifiOff(true)
          assert.is_false(drop_called)

          -- 2. If wifi is on and interactive == true
          NetworkMgr.isWifiOn = function()
            return true
          end
          local shown_info = nil
          local closed_info = nil
          UIManager.show = function(_, widget)
            shown_info = widget
          end
          UIManager.close = function(_, widget)
            closed_info = widget
          end
          local drop_arg = nil
          NetworkMgr._dropPendingWifiConnection = function(_, arg)
            drop_arg = arg
          end
          local disconnected_called = false
          NetworkMgr._networkDisconnected = function()
            disconnected_called = true
          end

          NetworkMgr:toggleWifiOff(true)
          assert.is_not_nil(shown_info)
          assert.are.equal(shown_info, closed_info)
          assert.is_true(drop_arg)
          assert.is_true(disconnected_called)

          -- 3. If wifi is on and interactive == false
          shown_info = nil
          closed_info = nil
          drop_arg = nil
          disconnected_called = false

          NetworkMgr:toggleWifiOff(false)
          assert.is_nil(shown_info)
          assert.is_nil(closed_info)
          assert.is_true(drop_arg)
          assert.is_true(disconnected_called)
        end
      )
    end)

    describe(
      "saved networks, asyncCheckWifiState, sysfsInterfaceOperational, and ipAddress",
      function()
        it(
          "lazily initializes nw_settings in saveNetwork, deleteNetwork, and getAllSavedNetworks",
          function()
            local settings_dir = require("datastorage"):getSettingsDir()
            local network_file = settings_dir .. "/network.lua"
            finally(function()
              os.remove(network_file)
              NetworkMgr.nw_settings = nil
            end)

            NetworkMgr.nw_settings = nil
            NetworkMgr:saveNetwork({
              ssid = "TestAP",
              password = "secret",
              psk = "psk1",
              flags = "[WPA2]",
            })
            assert.is_not_nil(NetworkMgr.nw_settings)
            local saved = NetworkMgr:getAllSavedNetworks():read("TestAP")
            assert.is_not_nil(saved)
            assert.are.equal("secret", saved.password)

            NetworkMgr.nw_settings = nil
            NetworkMgr:deleteNetwork({ ssid = "TestAP" })
            assert.is_not_nil(NetworkMgr.nw_settings)
            assert.is_nil(NetworkMgr:getAllSavedNetworks():read("TestAP"))
          end
        )

        it(
          "schedules _asyncCheckWifiState and reconnects when wifi is on but disconnected",
          function()
            local background_jobs = require("background_jobs")
            local orig_insert = background_jobs.insert
            local captured_job = nil
            background_jobs.insert = function(job)
              captured_job = job
            end
            local orig_isConnected = NetworkMgr.isConnected
            local orig_isWifiOn = NetworkMgr.isWifiOn
            local orig_reconnect = NetworkMgr.reconnect
            finally(function()
              background_jobs.insert = orig_insert
              NetworkMgr.isConnected = orig_isConnected
              NetworkMgr.isWifiOn = orig_isWifiOn
              NetworkMgr.reconnect = orig_reconnect
            end)

            NetworkMgr:_asyncCheckWifiState()
            assert.is_not_nil(captured_job)
            assert.are.equal(10, captured_job.when)
            assert.are.equal(12, captured_job.repeated)
            assert.is_function(captured_job.executable)

            local reconnected_with = nil
            NetworkMgr.reconnect = function(_, target, interactive)
              reconnected_with = { target, interactive }
            end

            NetworkMgr.isConnected = function()
              return false
            end
            NetworkMgr.isWifiOn = function()
              return true
            end

            captured_job.executable()
            assert.is_not_nil(reconnected_with)
            assert.is_nil(reconnected_with[1])
            assert.is_true(reconnected_with[2])
          end
        )

        it("checks sysfsInterfaceOperational via io.open operstate", function()
          local orig_io_open = io.open
          local orig_ifname = NetworkMgr.getNetworkInterfaceName
          finally(function()
            io.open = orig_io_open
            NetworkMgr.getNetworkInterfaceName = orig_ifname
          end)

          NetworkMgr.getNetworkInterfaceName = function()
            return "wlan0"
          end

          local mock_state = "up"
          io.open = function(path, mode)
            if path:find("operstate", 1, true) then
              return {
                read = function()
                  return mock_state
                end,
                close = function() end,
              }
            end
            return orig_io_open(path, mode)
          end

          assert.is_true(NetworkMgr:sysfsInterfaceOperational())

          mock_state = "down"
          assert.is_false(NetworkMgr:sysfsInterfaceOperational())

          io.open = function()
            return nil
          end
          assert.is_false(NetworkMgr:sysfsInterfaceOperational())
        end)

        it("reads ipAddress via io.popen", function()
          local orig_io_popen = io.popen
          local orig_ifname = NetworkMgr.getNetworkInterfaceName
          finally(function()
            io.popen = orig_io_popen
            NetworkMgr.getNetworkInterfaceName = orig_ifname
          end)

          NetworkMgr.getNetworkInterfaceName = function()
            return "wlan0"
          end

          io.popen = function()
            return nil
          end
          assert.is_nil(NetworkMgr:ipAddress())

          io.popen = function()
            return {
              read = function()
                return "192.168.1.42\n"
              end,
              close = function() end,
            }
          end
          assert.are.equal("192.168.1.42\n", NetworkMgr:ipAddress())
        end)
      end
    )

    describe("Defect verifications", function()
      it(
        "exposes ifHasAnAddress returning nil instead of false when interface has no inet address",
        function()
          local orig_op = NetworkMgr.sysfsInterfaceOperational
          local orig_ifname = NetworkMgr.getNetworkInterfaceName
          finally(function()
            NetworkMgr.sysfsInterfaceOperational = orig_op
            NetworkMgr.getNetworkInterfaceName = orig_ifname
          end)

          NetworkMgr.sysfsInterfaceOperational = function()
            return true
          end
          NetworkMgr.getNetworkInterfaceName = function()
            return "nonexistent_iface_no_addr"
          end

          assert.are.equal(false, NetworkMgr:ifHasAnAddress())
        end
      )

      it(
        "removes _isWifiConnected and checks isConnected without redundant isWifiOn calls",
        function()
          assert.is_nil(NetworkMgr._isWifiConnected)

          local orig_hasWifiToggle = Device.hasWifiToggle
          local orig_isWifiOn = NetworkMgr.isWifiOn
          local orig_isConnected = NetworkMgr.isConnected
          local orig_was_online = NetworkMgr.was_online
          local orig_turn_on = NetworkMgr._turnOnWifi
          local orig_network_connected = NetworkMgr._networkConnected
          local orig_show = UIManager.show
          local orig_close = UIManager.close
          local orig_force = UIManager.forceRepaint
          local wifi_on_calls = 0
          local connected_calls = 0
          local connected_state = false
          finally(function()
            Checker:stop()
            Device.hasWifiToggle = orig_hasWifiToggle
            NetworkMgr.isWifiOn = orig_isWifiOn
            NetworkMgr.isConnected = orig_isConnected
            NetworkMgr.was_online = orig_was_online
            NetworkMgr._turnOnWifi = orig_turn_on
            NetworkMgr._networkConnected = orig_network_connected
            UIManager.show = orig_show
            UIManager.close = orig_close
            UIManager.forceRepaint = orig_force
          end)

          UIManager:_checkTasks()
          Checker:stop()

          Device.hasWifiToggle = function()
            return true
          end
          NetworkMgr.isWifiOn = function()
            wifi_on_calls = wifi_on_calls + 1
            return true
          end
          NetworkMgr.isConnected = function()
            connected_calls = connected_calls + 1
            return connected_state
          end
          NetworkMgr._turnOnWifi = function()
            return true
          end
          NetworkMgr._networkConnected = function() end
          UIManager.show = function() end
          UIManager.close = function() end
          UIManager.forceRepaint = function() end

          connected_state = true
          NetworkMgr.was_online = nil
          assert.is_false(NetworkMgr:isOnline())
          assert.are.equal(0, connected_calls)

          NetworkMgr.was_online = false
          assert.is_false(NetworkMgr:isOnline())
          assert.are.equal(0, connected_calls)

          connected_state = false
          NetworkMgr.was_online = true
          assert.is_false(NetworkMgr:isOnline())
          assert.are.equal(0, wifi_on_calls)
          assert.are.equal(1, connected_calls)

          connected_state = true
          assert.is_true(NetworkMgr:isOnline())
          assert.are.equal(0, wifi_on_calls)
          assert.are.equal(2, connected_calls)

          NetworkMgr:toggleWifiOn()
          assert.are.equal(0, wifi_on_calls)
          assert.are.equal(3, connected_calls)

          connected_state = false
          NetworkMgr:toggleWifiOn()
          assert.are.equal(0, wifi_on_calls)
          assert.are.equal(4, connected_calls)

          connected_state = true
          Checker:start(false)
          Checker:executable()
          UIManager:_checkTasks()
          assert.are.equal(0, wifi_on_calls)
          assert.are.equal(5, connected_calls)
        end
      )

      it(
        "returns true from base isConnected and isOnline when device has no Wi-Fi toggle",
        function()
          local orig_hasWifiToggle = Device.hasWifiToggle
          finally(function()
            Device.hasWifiToggle = orig_hasWifiToggle
          end)
          Device.hasWifiToggle = function()
            return false
          end

          assert.is_true(NetworkMgr:isConnected())
          assert.is_true(NetworkMgr:isOnline())
        end
      )

      it(
        "returns false in real sysfs backend methods for a nonexistent interface",
        function()
          local orig_get_if = NetworkMgr.getNetworkInterfaceName
          local orig_isWifiOn = NetworkMgr.isWifiOn
          local orig_isConnected = NetworkMgr.isConnected
          finally(function()
            NetworkMgr.getNetworkInterfaceName = orig_get_if
            NetworkMgr.isWifiOn = orig_isWifiOn
            NetworkMgr.isConnected = orig_isConnected
          end)
          NetworkMgr.getNetworkInterfaceName = function()
            return "koreader_nonexistent0"
          end
          NetworkMgr.isWifiOn = NetworkMgr.sysfsWifiOn
          NetworkMgr.isConnected = NetworkMgr.ifHasAnAddress

          assert.is_false(NetworkMgr:sysfsWifiOn())
          assert.is_false(NetworkMgr:ifHasAnAddress())
          assert.is_false(NetworkMgr:isConnected())
        end
      )
    end)

    describe("Device:hasNetwork() == false gating", function()
      it(
        "skips init, proxy setup, online/connected state, and prompts when Device:hasNetwork() is false",
        function()
          local BackgroundJobs = require("background_jobs")
          local Notification = require("ui/widget/notification")
          local http = require("socket.http")
          local orig_mgr = package.loaded["ui/network/manager"]
          local orig_has_network = Device.hasNetwork
          local orig_has_toggle = Device.hasWifiToggle
          local orig_init_nm = Device.initNetworkManager
          local orig_next_tick = UIManager.nextTick
          local orig_bg_insert = BackgroundJobs.insert
          local orig_notify = Notification.notify
          local orig_show = UIManager.show
          local orig_proxy = http.PROXY
          local orig_proxy_enabled = G_reader_settings:read("http_proxy_enabled")
          local orig_proxy_val = G_reader_settings:read("http_proxy")
          local orig_wifi_action = G_reader_settings:read("wifi_enable_action")

          finally(function()
            Device.hasNetwork = orig_has_network
            Device.hasWifiToggle = orig_has_toggle
            Device.initNetworkManager = orig_init_nm
            UIManager.nextTick = orig_next_tick
            BackgroundJobs.insert = orig_bg_insert
            Notification.notify = orig_notify
            UIManager.show = orig_show
            http.PROXY = orig_proxy
            if orig_proxy_enabled ~= nil then
              G_reader_settings:save("http_proxy_enabled", orig_proxy_enabled)
            else
              G_reader_settings:delete("http_proxy_enabled")
            end
            if orig_proxy_val ~= nil then
              G_reader_settings:save("http_proxy", orig_proxy_val)
            else
              G_reader_settings:delete("http_proxy")
            end
            if orig_wifi_action ~= nil then
              G_reader_settings:save("wifi_enable_action", orig_wifi_action)
            else
              G_reader_settings:delete("wifi_enable_action")
            end
            package.loaded["ui/network/manager"] = orig_mgr
          end)

          local init_nm_calls = 0
          local next_tick_calls = 0
          local bg_insert_calls = 0
          local notify_calls = 0
          local show_calls = 0

          Device.hasNetwork = function()
            return false
          end
          Device.hasWifiToggle = function()
            return false
          end
          Device.initNetworkManager = function()
            init_nm_calls = init_nm_calls + 1
          end
          UIManager.nextTick = function()
            next_tick_calls = next_tick_calls + 1
          end
          BackgroundJobs.insert = function()
            bg_insert_calls = bg_insert_calls + 1
          end
          Notification.notify = function()
            notify_calls = notify_calls + 1
          end
          UIManager.show = function()
            show_calls = show_calls + 1
          end

          http.PROXY = nil
          G_reader_settings:makeTrue("http_proxy_enabled")
          G_reader_settings:save("http_proxy", "http://127.0.0.1:8888")
          G_reader_settings:save("wifi_enable_action", "turn_on")

          package.loaded["ui/network/manager"] = nil
          local no_net_mgr = require("ui/network/manager")

          -- init() skips proxy, initNetworkManager, and startup/background tasks
          assert.are.equal(0, init_nm_calls)
          assert.are.equal(0, next_tick_calls)
          assert.are.equal(0, bg_insert_calls)
          assert.is_nil(http.PROXY)

          -- Even with hasWifiToggle == false (PocketBook613), offline device reports false across all state helpers
          assert.is_false(no_net_mgr:isWifiOn())
          assert.is_false(no_net_mgr:isConnected())
          assert.is_false(no_net_mgr:isOnline())

          -- Even with hasWifiToggle == true (KindleDXG), all state helpers remain false and callbacks/prompts stay suppressed
          Device.hasWifiToggle = function()
            return true
          end
          assert.is_false(no_net_mgr:isWifiOn())
          assert.is_false(no_net_mgr:isConnected())
          assert.is_false(no_net_mgr:isOnline())

          local cb_calls = 0
          local cb = function()
            cb_calls = cb_calls + 1
          end
          assert.is_false(no_net_mgr:runWhenOnline(cb))
          assert.is_false(no_net_mgr:runWhenConnected(cb))
          no_net_mgr:_beforeWifiAction()
          assert.are.equal(0, cb_calls)
          assert.are.equal(0, notify_calls)
          assert.are.equal(0, show_calls)

          -- Unmanaged networked devices (hasNetwork == true and hasWifiToggle == false) still report online
          Device.hasNetwork = function()
            return true
          end
          Device.hasWifiToggle = function()
            return false
          end
          assert.is_true(no_net_mgr:isWifiOn())
          assert.is_true(no_net_mgr:isConnected())
          assert.is_true(no_net_mgr:isOnline())
        end
      )
    end)
    describe("menu item refresh and network events", function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Event = require("ui/event")
      local TouchMenu = require("ui/widget/touchmenu")

      it(
        "skips rebuilding or repainting Wi-Fi connection and Network info on unchanged Online/Offline/Connecting/Disconnecting states and refreshes only changed rows",
        function()
          local orig_has_net = Device.hasNetwork
          local orig_has_toggle = Device.hasWifiToggle
          local orig_is_wifi_on = NetworkMgr.isWifiOn
          local orig_is_connected = NetworkMgr.isConnected
          local orig_query = NetworkMgr.queryOnlineState
          local orig_broadcast = UIManager.broadcastEvent
          local orig_fast = UIManager.forceRepaintIfFastRefreshEnabled
          local orig_sched = UIManager.scheduleWidgetRepaint
          local wifi_on = false
          local connected = false
          local fast_repaints = 0
          local scheduled_repaints = {}
          Device.hasNetwork = function()
            return true
          end
          Device.hasWifiToggle = function()
            return true
          end
          NetworkMgr.isWifiOn = function()
            return wifi_on
          end
          NetworkMgr.isConnected = function()
            return connected
          end
          NetworkMgr.queryOnlineState = function() end
          UIManager.forceRepaintIfFastRefreshEnabled = function()
            fast_repaints = fast_repaints + 1
          end
          UIManager.scheduleWidgetRepaint = function(_, widget)
            table.insert(scheduled_repaints, widget)
          end

          local menu = TouchMenu:new({
            width = 500,
            tab_item_table = {
              {
                text = "Network",
                icon = "dummy",
                NetworkMgr:getWifiMenuTable(),
                NetworkMgr:getInfoMenuTable(),
              },
            },
          })

          local bb = Blitbuffer.new(600, 600)
          UIManager:show(menu)
          finally(function()
            UIManager:close(menu)
            UIManager:clearRenderStack()
            bb:free()
            Device.hasNetwork = orig_has_net
            Device.hasWifiToggle = orig_has_toggle
            NetworkMgr.isWifiOn = orig_is_wifi_on
            NetworkMgr.isConnected = orig_is_connected
            NetworkMgr.queryOnlineState = orig_query
            UIManager.broadcastEvent = orig_broadcast
            UIManager.forceRepaintIfFastRefreshEnabled = orig_fast
            UIManager.scheduleWidgetRepaint = orig_sched
          end)

          local items = {}
          for _, w in ipairs(menu.item_group) do
            if w.item_visible_index then
              table.insert(items, w)
            end
          end
          assert.are.equal(2, #items)
          menu:paintTo(bb, 0, 0)

          spy.on(menu, "updateItems")
          spy.on(items[1], "refresh")
          spy.on(items[2], "refresh")
          spy.on(items[1], "free")
          spy.on(items[2], "free")
          assert.is_false(items[2]:isEnabled())
          assert.are.equal(2, #menu.layout)

          UIManager.broadcastEvent = function(_, ev)
            menu:broadcastEvent(ev)
          end

          -- Unchanged Connecting/Disconnecting/Online/Offline state-change broadcasts invoke refresh()
          -- but bail out as no-ops (no free(), no full updateItems(), no scheduleWidgetRepaint).
          for _, ev_name in ipairs({
            "NetworkConnecting",
            "NetworkDisconnecting",
            "NetworkOnline",
            "NetworkOffline",
          }) do
            UIManager:broadcastEvent(Event:new(ev_name))
            UIManager:broadcastEvent(Event:new("NetworkStateChanged"))
          end
          assert.spy(menu.updateItems).was_not_called()
          assert.spy(items[1].refresh).was.called(4)
          assert.spy(items[2].refresh).was.called(4)
          assert.spy(items[1].free).was_not_called()
          assert.spy(items[2].free).was_not_called()
          assert.are.equal(8, fast_repaints)
          assert.are.equal(0, #scheduled_repaints)

          -- Connecting flips isWifiOn/isConnected -> rebuilds and schedules both rows cleanly.
          wifi_on = true
          connected = true
          NetworkMgr:_networkConnected()
          assert.spy(menu.updateItems).was_not_called()
          assert.spy(items[1].refresh).was.called(5)
          assert.spy(items[2].refresh).was.called(5)
          assert.spy(items[1].free).was.called(1)
          assert.spy(items[2].free).was.called(1)
          assert.is_true(items[2]:isEnabled())
          assert.are.equal(3, #menu.layout)
          assert.are.equal(10, fast_repaints)
          assert.are.same({ items[1], items[2] }, scheduled_repaints)

          -- Disconnecting flips isWifiOn/isConnected back -> rebuilds and removes Network info from layout.
          scheduled_repaints = {}
          wifi_on = false
          connected = false
          NetworkMgr:_networkDisconnected()
          assert.spy(menu.updateItems).was_not_called()
          assert.spy(items[1].refresh).was.called(6)
          assert.spy(items[2].refresh).was.called(6)
          assert.spy(items[1].free).was.called(2)
          assert.spy(items[2].free).was.called(2)
          assert.is_false(items[2]:isEnabled())
          assert.are.equal(2, #menu.layout)
          assert.are.equal(12, fast_repaints)
          assert.are.same({ items[1], items[2] }, scheduled_repaints)
        end
      )

      it(
        "emits all 6 network events (including Connecting and Disconnecting) alongside NetworkStateChanged",
        function()
          local orig_broadcast = UIManager.broadcastEvent
          local orig_show = UIManager.show
          local orig_close = UIManager.close
          local orig_force = UIManager.forceRepaint
          local orig_next_tick = UIManager.nextTick
          local orig_is_wifi_on = NetworkMgr.isWifiOn
          local orig_is_connected = NetworkMgr.isConnected
          local orig_has_restore = Device.hasWifiRestore
          local orig_auto_restore = G_reader_settings.data.auto_restore_wifi
          local orig_was_online = NetworkMgr.was_online
          local orig_last_check = NetworkMgr.last_online_check_time
          local orig_query = NetworkMgr.queryOnlineState
          local orig_drop = NetworkMgr._dropPendingWifiConnection

          local events = {}
          UIManager.broadcastEvent = function(_, ev)
            table.insert(events, ev.handler)
          end
          UIManager.show = function() end
          UIManager.close = function() end
          UIManager.forceRepaint = function() end
          UIManager.nextTick = function(_, fn)
            fn()
          end
          Device.hasWifiRestore = function()
            return true
          end
          G_reader_settings:save("auto_restore_wifi", true)
          NetworkMgr.queryOnlineState = function() end
          NetworkMgr._dropPendingWifiConnection = function() end
          NetworkMgr.was_online = false
          NetworkMgr.last_online_check_time = 0

          local wifi_on = false
          local connected = false
          NetworkMgr.isWifiOn = function()
            return wifi_on
          end
          NetworkMgr.isConnected = function()
            return connected
          end

          finally(function()
            NetworkMgr.ConnectivityChecker:stop()
            UIManager.broadcastEvent = orig_broadcast
            UIManager.show = orig_show
            UIManager.close = orig_close
            UIManager.forceRepaint = orig_force
            UIManager.nextTick = orig_next_tick
            NetworkMgr.isWifiOn = orig_is_wifi_on
            NetworkMgr.isConnected = orig_is_connected
            Device.hasWifiRestore = orig_has_restore
            G_reader_settings:save("auto_restore_wifi", orig_auto_restore)
            NetworkMgr.was_online = orig_was_online
            NetworkMgr.last_online_check_time = orig_last_check
            NetworkMgr.queryOnlineState = orig_query
            NetworkMgr._dropPendingWifiConnection = orig_drop
          end)

          NetworkMgr:restoreWifiAndCheckAsync()
          NetworkMgr.ConnectivityChecker:stop()
          NetworkMgr:toggleWifiOn()
          wifi_on = true
          connected = true
          NetworkMgr:_networkConnected()
          NetworkMgr:_setOnlineState(true, 100)
          NetworkMgr:_setOnlineState(false, 101)
          NetworkMgr:toggleWifiOff(false)

          assert.are.same({
            "onNetworkConnecting",
            "onNetworkStateChanged",
            "onNetworkConnecting",
            "onNetworkStateChanged",
            "onNetworkConnected",
            "onNetworkStateChanged",
            "onNetworkOnline",
            "onNetworkStateChanged",
            "onNetworkOffline",
            "onNetworkStateChanged",
            "onNetworkDisconnecting",
            "onNetworkStateChanged",
            "onNetworkDisconnected",
            "onNetworkStateChanged",
          }, events)
        end
      )

      it(
        "refreshes Wi-Fi connection in place when tapped with fast_screen_refresh disabled without FixMe warnings",
        function()
          local logger = require("logger")
          local orig_warn = logger.warn
          local orig_fast = G_named_settings.fast_screen_refresh
          local orig_has_net = Device.hasNetwork
          local orig_has_toggle = Device.hasWifiToggle
          local orig_is_wifi_on = NetworkMgr.isWifiOn
          local orig_is_connected = NetworkMgr.isConnected
          local orig_turn_on = NetworkMgr._turnOnWifi
          local orig_turn_off = NetworkMgr._turnOffWifi
          local orig_query = NetworkMgr.queryOnlineState
          local orig_was_online = NetworkMgr.was_online
          local orig_last_check = NetworkMgr.last_online_check_time

          local warn_msgs = {}
          logger.warn = function(...)
            local parts = {}
            for i = 1, select("#", ...) do
              table.insert(parts, tostring(select(i, ...)))
            end
            table.insert(warn_msgs, table.concat(parts))
          end
          G_named_settings.fast_screen_refresh = function()
            return false
          end

          local wifi_on = false
          Device.hasNetwork = function()
            return true
          end
          Device.hasWifiToggle = function()
            return true
          end
          NetworkMgr.isWifiOn = function()
            return wifi_on
          end
          NetworkMgr.isConnected = function()
            return false
          end
          NetworkMgr._turnOnWifi = function()
            wifi_on = true
            return true
          end
          NetworkMgr._turnOffWifi = function()
            wifi_on = false
          end
          NetworkMgr.queryOnlineState = function() end

          local menu
          finally(function()
            if menu then
              UIManager:close(menu)
              UIManager:_repaintDirtyWidgets()
            end
            UIManager:clearRenderStack()
            UIManager._dirty = {}
            NetworkMgr.ConnectivityChecker:stop()
            logger.warn = orig_warn
            G_named_settings.fast_screen_refresh = orig_fast
            Device.hasNetwork = orig_has_net
            Device.hasWifiToggle = orig_has_toggle
            NetworkMgr.isWifiOn = orig_is_wifi_on
            NetworkMgr.isConnected = orig_is_connected
            NetworkMgr._turnOnWifi = orig_turn_on
            NetworkMgr._turnOffWifi = orig_turn_off
            NetworkMgr.queryOnlineState = orig_query
            NetworkMgr.was_online = orig_was_online
            NetworkMgr.last_online_check_time = orig_last_check
          end)

          menu = TouchMenu:new({
            width = 500,
            tab_item_table = {
              {
                text = "Network",
                icon = "dummy",
                NetworkMgr:getWifiMenuTable(),
                NetworkMgr:getInfoMenuTable(),
              },
            },
          })

          UIManager:show(menu)
          UIManager:forceRepaint()

          local wifi_item = menu.item_group[2]
          local info_item = menu.item_group[3]
          assert.is_number(wifi_item.item_visible_index)
          assert.is_false(wifi_item._rendered_state.checked)
          assert.is_false(info_item:isEnabled())
          spy.on(menu, "updateItems")

          warn_msgs = {}
          wifi_item:onTapSelect(nil, { pos = { x = 100, y = 10 } })
          assert.spy(menu.updateItems).was_not_called()
          assert.are.equal(wifi_item, menu.item_group[2])
          assert.are.equal(info_item, menu.item_group[3])
          assert.is_true(wifi_item._rendered_state.checked)
          assert.is_true(info_item:isEnabled())

          UIManager:forceRepaint()
          assert.are.same({}, warn_msgs)

          -- Toggling OFF fires _turnOffWifi() (wifi_on = false) before Disconnected/NetworkStateChanged,
          -- dirtying both wifi_item and info_item inside callback(self) before _tapEventHandler flushes them.
          local wifi_schedule_spy = spy.on(wifi_item, "scheduleRepaint")
          local info_schedule_spy = spy.on(info_item, "scheduleRepaint")
          wifi_item:onTapSelect(nil, { pos = { x = 100, y = 10 } })
          assert.spy(menu.updateItems).was_not_called()
          assert.are.equal(wifi_item, menu.item_group[2])
          assert.are.equal(info_item, menu.item_group[3])
          assert.is_false(wifi_item._rendered_state.checked)
          assert.is_false(info_item:isEnabled())
          assert.spy(wifi_schedule_spy).was.called(1)
          assert.spy(info_schedule_spy).was.called(1)
          assert.is_nil(UIManager._dirty[wifi_item])
          assert.is_nil(UIManager._dirty[info_item])
          assert.are.same({}, warn_msgs)
          wifi_schedule_spy:revert()
          info_schedule_spy:revert()
        end
      )
    end)
  end)

  teardown(function()
    function Device:initNetworkManager() end
    function Device:hasWifiRestore()
      return false
    end
    package.loaded["ui/network/manager"] = nil
  end)
end)
