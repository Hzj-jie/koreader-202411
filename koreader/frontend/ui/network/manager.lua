local BD = require("ui/bidi")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local ffiutil = require("ffi/util")
local gettext = require("gettext")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")
local C = ffi.C
local T = ffiutil.template

-- We'll need a bunch of stuff for getifaddrs in NetworkMgr:ifHasAnAddress
require("ffi/posix_h")

local NetworkMgr = {
  -- Cache the last online state to sacrifice the accuracy in return of avoiding
  -- blocking UI for too long.
  was_online = false,
  -- We unfortunately don't have that one in ffi/posix_h :/
  EBUSY = 16,
}

local ConnectivityChecker = {
  start_time = nil,
}

function ConnectivityChecker:executable()
  if not self:running() then
    return
  end
  if NetworkMgr:isConnected() then
    logger.info(
      "Wi-Fi successfully restored (after",
      time.to_s(time.since(self.start_time)),
      "seconds)!"
    )
    -- Avoid causing timeout due to query online state.
    UIManager:nextTick(function()
      NetworkMgr:_networkConnected()
    end)
  else
    -- Up to 60s.
    if time.since(self.start_time) < time.s(60) then
      return
    end
    -- Last iteration, shutdown connection.
    NetworkMgr:_abortWifiConnection()

    -- Handle the UI warning if it's from a beforeWifiAction...
    if self.interactive then
      UIManager:show(
        InfoMessage:new({ text = gettext("Error connecting to the network") })
      )
    end
  end

  self:stop()
end

function ConnectivityChecker:start(interactive)
  self.interactive = interactive
  local start_time = time.monotonic()
  if self.start_time == start_time then
    return
  end
  self.start_time = start_time
  require("background_jobs").insert({
    when = 1,
    repeated = function()
      return self.start_time == start_time
    end,
    executable = function()
      if self.start_time == start_time then
        self:executable()
      end
    end,
  })
end

function ConnectivityChecker:stop()
  self.start_time = nil
end

function ConnectivityChecker:running()
  return self.start_time ~= nil
end

local function raiseNetworkEvent(t)
  UIManager:broadcastEvent(Event:new("Network" .. t))
  UIManager:broadcastEvent(Event:new("NetworkStateChanged"))
end

-- Account for online-check DNS probes (1 when online, 2 for glibc offline retries).
local function ignoreOnlineCheckTx(online)
  UIManager:broadcastEvent(Event:new("IgnoreTxPackets", online and 1 or 2))
  return online
end

function NetworkMgr:_networkConnected()
  -- A less preferred way to allow Emulator raising the events.
  raiseNetworkEvent("Connected")
  -- Ensure the state can be flipped.
  self.was_online = false
  self:queryOnlineState()
end

function NetworkMgr:wrapCallback(complete_callback)
  return function()
    self:_networkConnected()
    if complete_callback then
      complete_callback()
    end
  end
end

function NetworkMgr:_returnOnlineState()
  return self:isConnected() and self:_isOnline()
end

function NetworkMgr:queryOnlineState()
  -- This function is blocking, so only the start time needs to be recorded.
  if not self:isConnected() then
    self:_setOnlineState(false)
    return
  end
  self:_setOnlineState(ignoreOnlineCheckTx(self:_returnOnlineState()))
end

function NetworkMgr:_networkDisconnected()
  -- A less preferred way to allow Emulator raising the events.
  raiseNetworkEvent("Disconnected")
  self:_setOnlineState(false)
end

function NetworkMgr:_readNWSettings()
  self.nw_settings =
    LuaSettings:open(DataStorage:getSettingsDir() .. "/network.lua")
end

-- Common chunk of stuff we have to do when aborting a connection attempt
function NetworkMgr:_dropPendingWifiConnection(turn_off_wifi)
  -- Cancel any pending connectivity check, because it wouldn't achieve anything
  ConnectivityChecker:stop()
  -- Make sure we don't have an async script running...
  self:_stopAsyncWifiRestoreIfSupported()

  if turn_off_wifi then
    self:_turnOffWifi()
  end
end

function NetworkMgr:_abortWifiConnection()
  -- We only want to actually kill the WiFi on platforms where we can do that seamlessly.
  return self:_dropPendingWifiConnection(Device:hasSeamlessWifiToggle())
end

function NetworkMgr:shouldRestoreWifi()
  return Device:hasWifiRestore()
    and G_reader_settings:isTrue("auto_restore_wifi")
end

-- Provides a function to reconnect to the wifi after wifi is restored but not
-- connected.
function NetworkMgr:_asyncCheckWifiState()
  require("background_jobs").insert({
    when = 10,
    repeated = 12, -- up to 2 minutes
    executable = function()
      if self:isConnected() then
        -- Well, do not stop the repeating, it won't waste a dime.
        return
      end
      if self:isWifiOn() then
        -- The async restore function doesn't report back if the connection
        -- succeeded or not. Trigger reconnect manually to restore the wifi if
        -- the async restore doesn't automatically connect to a known hotspot.
        -- Technically speaking, this function should only be called once to
        -- avoid blocking UI. But unfortunately the network can be reached at
        -- anytimes, so retry this during the 2m window.
        -- Treat it as a user interaction to avoid UI irresponsiveness.
        self:reconnect(nil, true)
      end
    end,
  })
end

local function cancelPendingWifiOff(mgr)
  mgr._startup_restore_pending = nil
  if mgr._turn_off_wifi_task then
    UIManager:unschedule(mgr._turn_off_wifi_task)
  end
end

function NetworkMgr:restoreWifiAndCheckAsync(msg)
  if self:shouldRestoreWifi() then
    if self:isConnected() then
      self:_networkConnected()
    else
      -- Attempt to restore wifi in the background if necessary
      if msg then
        logger.dbg(msg)
      end
      raiseNetworkEvent("Connecting")
      self:restoreWifiAsync()
      ConnectivityChecker:start()
    end
  else
    -- Note, here it needs only to turn off the wifi without any events, just in
    -- case the native OS decides to turn on the wifi for whatever reason.
    if not self._turn_off_wifi_task then
      self._turn_off_wifi_task = function()
        self:_turnOffWifi()
      end
    end
    UIManager:unschedule(self._turn_off_wifi_task)
    UIManager:scheduleIn(2, self._turn_off_wifi_task)
  end
end

function NetworkMgr:_setOnlineState(new_state, check_time)
  check_time = check_time or time.monotonic()
  -- This field is used to decide if the result from a full background ping
  -- background job should be ignored.
  if self.last_online_check_time > check_time then
    -- Ignore the set state if a newer result was processed.
    return
  end
  self.last_online_check_time = check_time
  if self.was_online == new_state then
    return
  end
  self.was_online = new_state
  -- Handlers run on the next UI tick, so a forked child (which exits
  -- without returning to the UI loop) never runs them.
  UIManager:nextTick(function()
    if new_state then
      raiseNetworkEvent("Online")
    else
      raiseNetworkEvent("Offline")
    end
  end)
end

local function hasUnmanagedNetwork()
  return Device:hasNetwork() and not Device:hasWifiToggle()
end

function NetworkMgr:init()
  if not Device:hasNetwork() then
    return self
  end

  local http_proxy = G_reader_settings:isTrue("http_proxy_enabled")
    and G_reader_settings:readStr("http_proxy")
  if http_proxy then
    self:setHTTPProxy(http_proxy)
  else
    local default_proxy = G_defaults:readStr("NETWORK_PROXY")
    if default_proxy then
      self:setHTTPProxy(default_proxy)
    end
  end

  Device:initNetworkManager(self)
  self.last_online_check_time = 0

  -- Trigger an initial NetworkConnected event if WiFi was already up when we
  -- were launched
  -- NOTE: This needs to be delayed because we run on require, while
  -- NetworkListener gets spun up sliiightly later on FM/ReaderUI init...
  self._startup_restore_pending = true
  UIManager:nextTick(function()
    if self._startup_restore_pending then
      self._startup_restore_pending = nil
      self:restoreWifiAndCheckAsync(
        "NetworkMgr: init will restore Wi-Fi in the background"
      )
    end

    if not hasUnmanagedNetwork() then
      local BackgroundJobs = require("background_jobs")
      BackgroundJobs.insert({
        when = "best-effort",
        repeated = true,
        executable = function()
          if not self:isConnected() then
            self:_setOnlineState(false)
            return
          end
          BackgroundJobs.insertKeyed({
            executable = "fork",
            action = function()
              return self:_returnOnlineState()
            end,
            callback = function(job)
              self:_setOnlineState(
                ignoreOnlineCheckTx(job.result == true),
                job.start_time
              )
            end,
          })
        end,
      })
    end
  end)

  return self
end

-- The following methods are Device specific, and need to be initialized in Device:initNetworkManager.
-- Some of them can be set by calling NetworkMgr:setWirelessBackend
-- NOTE: The interactive flag is set by callers when the toggle was a *direct* user prompt (i.e., Menu or Gesture),
--     as opposed to an indirect one (like the beforeWifiAction framework).
--     It allows the backend to skip UI prompts for non-interactive use-cases.
-- NOTE: May optionally return a boolean, e.g., return false if the backend can guarantee the connection failed.
-- NOTE: These *must* run or appropriately forward complete_callback (e.g., to reconnect),
--     as said callback is responsible for schedulig the connectivity check,
--     which, in turn, is responsible for the Event signaling!
function NetworkMgr:_turnOnWifi(_complete_callback, _interactive) end
function NetworkMgr:_turnOffWifi() end

--- There are three states of the network.
--- 1. isWifiOn
---    wifi is on, not connected.
--- 2. isConnected
---    wifi is connected, usually the ip should be assigned via obtainIP, unless
---    the platform has no way to force obtaining IP address. may or may not
---    have the internet access.
--- 3. isOnline
---    have internet access.
--- isConnected implies isWifiOn, isOnline implies isConnected and isWifiOn - if
--- wifi is the only way of network access, i.e. not android.
--- There are 5 events (4 have been implemented)
--- Connecting, start connecting the wifi, raised before turning on wifi or
---             initiate the connection. isWifiOn may be true or false when this
---             event is raised, but isConnected is guranteed to be false.
--- Connected, the connection is generated, isConnected is true when this event
---            is raised.
--- Disconnecting, start disconnecting and turning off the wifi, raised before
---                turning off wifi. isConnected is guranteed to be true when
---                this event is raised.
--- Disconnected, the connection is dropped and the wifi is turned off, raised
---               after turning off wifi. isWifiOn is guranteed to be false when
---               this event is raised.
--- Onlined, the internet access is verified, raised after isOnline becoming
---          true.
--- Note, network access is not a reliable state, so the gurantees above only
--- indicates the states changes rather than the network state when the event
--- handles are executing. e.g. if isConnected is true, the logic of enabling
--- wifi will not be executed at all, thus the onNetworkConnecting event.
---
--- The uses of Connecting and Disconnecting events are questionable, and may
--- be removed sooner or later.

-- This function returns the current status of the WiFi radio
-- NOTE: On !hasWifiToggle platforms, we assume networking is always available,
--     so as not to confuse the whole beforeWifiAction framework
--     (and let it fail with network errors when offline, instead of looping on unimplemented stuff...).
-- It's expected to be a cheap operation; if the implementation is heavy, use a cache.
function NetworkMgr:isWifiOn()
  return hasUnmanagedNetwork()
end
-- This function is expected to be overridden by device, and must guarantee
-- that isConnected() implies isWifiOn().
-- The state of isConnected but !isWifiOn is in general not supported.
-- It's expected to be a cheap operation; if the implementation is heavy, use a cache.
function NetworkMgr:isConnected()
  return hasUnmanagedNetwork()
end

function NetworkMgr:getNetworkInterfaceName() end
function NetworkMgr:getConfiguredNetworks() end -- From the *backend*, e.g., wpa_cli list_networks (as opposed to `getAllSavedNetworks`)
function NetworkMgr:getNetworkList() end
function NetworkMgr:getCurrentNetwork() end
function NetworkMgr:authenticateNetwork(_network) end
function NetworkMgr:disconnectNetwork(_network) end
-- NOTE: This is currently only called on hasWifiManager platforms!
function NetworkMgr:obtainIP() end
function NetworkMgr:releaseIP() end
-- This function should call both turnOnWifi() and obtainIP() in a non-blocking manner.
function NetworkMgr:restoreWifiAsync() end
-- This function should stop the pending restoreWifiAsync if any.
function NetworkMgr:stopAsyncWifiRestore() end
-- End of device specific methods

-- Helper function if restore-wifi-async.sh is implemented.
function NetworkMgr:killRestoreWifiAsync()
  os.execute("pkill -TERM restore-wifi-async.sh 2>/dev/null")
end

-- Helper functions for devices that use sysfs entries to check connectivity.
function NetworkMgr:sysfsWifiOn()
  -- Network interface directory only exists as long as the Wi-Fi module is loaded
  return util.pathExists("/sys/class/net/" .. self:getNetworkInterfaceName())
end

function NetworkMgr:sysfsInterfaceOperational()
  -- Reads the interface's RFC2863 operational state from sysfs, and wait for it to be up
  -- (For Wi-Fi, that means associated & successfully authenticated)
  local out
  local file = io.open(
    "/sys/class/net/" .. self:getNetworkInterfaceName() .. "/operstate",
    "re"
  )

  -- Possible values: "unknown", "notpresent", "down", "lowerlayerdown", "testing", "dormant", "up"
  -- (c.f., Linux's <Documentation/ABI/testing/sysfs-class-net>)
  -- We're *assuming* all the drivers we care about implement this properly, so we can just rely on checking for "up".
  -- On unsupported drivers, this would be stuck on "unknown" (c.f., Linux's <Documentation/networking/operstates.rst>)
  -- NOTE: This does *NOT* mean the interface has been assigned an IP!
  if file then
    out = file:read("*l")
    file:close()
  end

  return out == "up"
end

-- This relies on the BSD API instead of the Linux ioctls (netdevice(7)), because handling IPv6 is slightly less painful this way...
function NetworkMgr:ifHasAnAddress()
  -- If the interface isn't operationally up, no need to go any further
  if not self:sysfsInterfaceOperational() then
    logger.dbg("NetworkMgr: interface is not operational yet")
    return false
  end

  -- It's up, do the getifaddrs dance to see if it was assigned an IP yet...
  -- c.f., getifaddrs(3)
  local ifaddr = ffi.new("struct ifaddrs *[1]")
  if C.getifaddrs(ifaddr) == -1 then
    local errno = ffi.errno()
    logger.err("NetworkMgr: getifaddrs:", ffi.string(C.strerror(errno)))
    return false
  end

  local ok = false
  local ifa = ifaddr[0]
  while ifa ~= nil do
    if
      ifa.ifa_addr ~= nil
      and C.strcmp(ifa.ifa_name, self:getNetworkInterfaceName()) == 0
    then
      local family = ifa.ifa_addr.sa_family
      if family == C.AF_INET or family == C.AF_INET6 then
        local host = ffi.new("char[?]", C.NI_MAXHOST)
        local s = C.getnameinfo(
          ifa.ifa_addr,
          family == C.AF_INET and ffi.sizeof("struct sockaddr_in")
            or ffi.sizeof("struct sockaddr_in6"),
          host,
          C.NI_MAXHOST,
          nil,
          0,
          C.NI_NUMERICHOST
        )
        if s ~= 0 then
          logger.err("NetworkMgr: getnameinfo:", ffi.string(C.gai_strerror(s)))
          ok = false
        else
          logger.dbg(
            "NetworkMgr: interface",
            self:getNetworkInterfaceName(),
            "is up @",
            ffi.string(host)
          )
          ok = true
        end
        -- Regardless of failure, we only check a single if, so we're done
        break
      end
    end
    ifa = ifa.ifa_next
  end
  C.freeifaddrs(ifaddr[0])

  return ok
end

-- This function costs 10ms on kindle with great wifi connection, it's slow naturally.
-- The socket API equivalent of "ip route get 203.0.113.1 || ip route get 2001:db8::1".
--
-- These addresses are from special ranges reserved for documentation
-- (RFC 5737, RFC 3849) and therefore likely to just use the default route.
function NetworkMgr:_hasDefaultRoute()
  local socket = require("socket")

  local s, ret, err
  s, err = socket.udp()
  if s == nil then
    logger.err("NetworkMgr: socket.udp:", err)
    return false
  end

  ret, err = s:setpeername("203.0.113.1", "53")
  if ret == nil then
    -- Most likely "Network is unreachable", meaning there's no route to that address.
    logger.dbg("NetworkMgr: socket.udp.setpeername:", err)

    -- Try IPv6, may still succeed if this is an IPv6-only network.
    ret, err = s:setpeername("2001:db8::1", "53")
    if ret == nil then
      -- Most likely "Network is unreachable", meaning there's no route to that address.
      logger.dbg("NetworkMgr: socket.udp.setpeername:", err)
    end
  end

  s:close()

  -- If setpeername succeeded, we have a default route.
  return ret ~= nil
end

-- Use microsoft services by default to allow accessing in mainland china.

-- This function costs 200ms to 300ms on kindle with great wifi connection, it's
-- slow naturally.
function NetworkMgr:_canResolveHostnames()
  -- Microsoft uses `dns.msftncsi.com` for Windows, see
  -- <https://technet.microsoft.com/en-us/library/ee126135#BKMK_How> for
  -- more information. They also check whether <http://www.msftncsi.com/ncsi.txt>
  -- returns `Microsoft NCSI`.
  return require("socket").dns.toip("dns.msftncsi.com") ~= nil
end

function NetworkMgr:_stopAsyncWifiRestoreIfSupported()
  if Device:hasWifiRestore() then
    self:stopAsyncWifiRestore()
  end
end

--[[
-- This function costs between 40 to 1000ms on kindle with great wifi
-- connection, it's slow naturally. Device:ping4 uses the default timeout of
-- 2000ms.
function NetworkMgr:_canPingMicrosoftCom()
  local ip = require("socket").dns.toip("www.microsoft.com")
  if ip == nil then
    return false
  end
  return Device:ping4(ip)
end
--]]

function NetworkMgr:enableWifi()
  cancelPendingWifiOff(self)
  if self:isWifiOn() then
    return true
  end
  raiseNetworkEvent("Connecting")
  if Device:hasWifiRestore() then
    self:restoreWifiAsync()
    return true
  end
  return self:_turnOnWifi()
end

function NetworkMgr:disableWifi()
  raiseNetworkEvent("Disconnecting")
  self:_dropPendingWifiConnection(true)
  self:_networkDisconnected()
end

function NetworkMgr:toggleWifiOn()
  cancelPendingWifiOff(self)
  if self:isConnected() then
    return
  end

  local info = InfoMessage:new({
    text = gettext("Turning on Wi-Fi…"),
  })
  UIManager:show(info)
  UIManager:forceRepaint()

  -- Some implementations (usually, hasWifiManager) can report whether they were successful
  local function requestToTurnOnWifi()
    if ConnectivityChecker:running() then
      -- We've already enabled WiFi, but let's just restore the wifi again in
      -- case something weird happened, e.g. _beforeWifiAction with
      -- wifi_enable_action == ignore.
      -- This behavior ensures if a user manually clicked on the Wi-Fi
      -- connection, it can actually do something instead of showing "Turn on
      -- wifi" then nothing.
      self:_stopAsyncWifiRestoreIfSupported()
      self:_turnOnWifi()
      ConnectivityChecker:start(true)
      return true
    end

    -- Connecting will take a few seconds, broadcast that information so affected modules/plugins can react.
    raiseNetworkEvent("Connecting")
    return self:_turnOnWifi(function()
      -- Interactive
      ConnectivityChecker:start(true)
    end, true)
  end

  local status = requestToTurnOnWifi()
  -- Note, when showing the network list, the callback would be heavily delayed, and the info will
  -- block the list.
  UIManager:close(info)
  -- If turnOnWifi failed, abort early
  if status == false then
    UIManager:show(InfoMessage:new({
      text = gettext("Error connecting to the network"),
      timeout = 3,
    }))
    self:_abortWifiConnection()
  elseif status == NetworkMgr.EBUSY then
    -- NOTE: This means turnOnWifi was *not* called (this time).
    -- This should almost never happen, but who knows.
    UIManager:show(InfoMessage:new({
      text = gettext(
        "A previous connection attempt is still ongoing, this one will be ignored!"
      ),
      timeout = 3,
    }))
  end
end

function NetworkMgr:toggleWifiOff(interactive)
  if not self:isWifiOn() then
    return
  end

  local info
  if interactive then
    info = InfoMessage:new({
      text = gettext("Turning off Wi-Fi…"),
    })
    UIManager:show(info)
    UIManager:forceRepaint()
  end

  self:disableWifi()

  if interactive then
    -- Note, similar to the toggleWifiOn, the info will be dismissed before the connection is fully
    -- dropped.
    UIManager:close(info)
  end
end

--- @note: The callback will only run *after* a *successful* network connection.
---    The only guarantee it provides is isConnected (i.e., an IP & a local gateway),
---    *NOT* isOnline (i.e., WAN), se be careful with recursive callbacks!
---    Should only return false on *explicit* failures,
---    in which case the backend will already have called _abortWifiConnection
function NetworkMgr:_beforeWifiAction(notify_msg)
  if not Device:hasNetwork() then
    return
  end
  if notify_msg then
    Notification:notify(notify_msg)
  end
  if self:isConnected() then
    UIManager:show(ConfirmBox:new({
      text = gettext(
        "You are connected to Wi-Fi, but have no Internet access."
      ) .. "\n" .. gettext("Do you want to select another Wi-Fi network?"),
      ok_text = gettext("Select Wi-Fi"),
      ok_callback = function()
        self:showNetworkMenu()
      end,
    }))
    return
  end
  local wifi_enable_action = G_reader_settings:readStr("wifi_enable_action")
  if wifi_enable_action == "turn_on" then
    self:toggleWifiOn()
  elseif wifi_enable_action == "ignore" then
    assert(Device:isAndroid())
    if self:isOnline() then
      return
    end

    ConnectivityChecker:start()
  else
    -- If there's already an ongoing connection attempt, don't even display the ConfirmBox,
    -- as that's just confusing, especially on Android, because you might have seen the one you tapped "Turn on" on disappear,
    -- and be surprised by new ones that popped up out of focus while the system settings were opened...
    if ConnectivityChecker:running() then
      -- Like other beforeWifiAction backends, the callback is forfeit anyway
      logger.warn(
        "NetworkMgr:promptWifiOn: A previous connection attempt is still ongoing!"
      )
      return
    end

    UIManager:show(ConfirmBox:new({
      text = gettext("Network connection is required to perform the action.")
        .. "\n"
        .. gettext("Do you want to turn on Wi-Fi?"),
      ok_text = gettext("Turn on"),
      ok_callback = function()
        self:toggleWifiOn()
      end,
    }))
  end
end

-- This function is slow naturally, especially on weak internet connections.
-- It's not expected to override this function, it provides platform independent ways of checking
-- internet access.
function NetworkMgr:_isOnline()
  --return self:_canPingMicrosoftCom()
  local dr = self:_hasDefaultRoute()
  local rh = self:_canResolveHostnames()
  if dr ~= rh then
    -- It's unexpected to have different results after the retry above.
    logger.warn(
      "_hasDefaultRoute ",
      tostring(dr),
      " returns different value compared with _canResolveHostnames ",
      tostring(rh)
    )
  end
  return dr or rh
end

-- Return a cached online state from the last _isOnline call.
function NetworkMgr:isOnline()
  -- For the same reasons as isWifiOn and isConnected above, bypass this on unmanaged-network platforms.
  if hasUnmanagedNetwork() then
    return true
  end

  -- Updating self.was_online may be delayed as long as 1 minute.
  return self.was_online == true and self:isConnected()
end

function NetworkMgr:setHTTPProxy(proxy)
  local http = require("socket.http")
  http.PROXY = proxy
  if proxy then
    G_reader_settings:save("http_proxy", proxy)
    G_reader_settings:makeTrue("http_proxy_enabled")
  else
    G_reader_settings:makeFalse("http_proxy_enabled")
  end
end

-- Run callback *now* if you're currently online (ie., isOnline),
-- or attempt to go online and run it *ASAP* without any more user interaction.
-- Returns true if the callback has been "run".
function NetworkMgr:runWhenOnline(callback)
  if self:willRerunWhenOnline(callback) then
    self:_beforeWifiAction(
      gettext("Action will be performed after network being online")
    )
    return false
  end
  return true
end

-- This one is for callbacks that only require isConnected, and since that's
-- guaranteed by beforeWifiAction, you also have a guarantee that the callback
-- *will* run.
-- Returns true if the callback has been "run"
function NetworkMgr:runWhenConnected(callback)
  if self:willRerunWhenConnected(callback) then
    self:_beforeWifiAction(
      gettext("Action will be performed after network being connected")
    )
    return false
  end
  return true
end

-- Mild variants that are used for recursive calls at the beginning of a complex function call.
-- Returns true when not yet online, in which case you should *abort* (i.e., return) the initial call,
-- and otherwise, go-on as planned.
-- Returns true if the callback "will be rerun", i.e. has been backlogged.
function NetworkMgr:willRerunWhenOnline(callback)
  assert(callback ~= nil)
  if self:isOnline() then
    callback()
    return false
  end
  UIManager:broadcastEvent(Event:new("PendingOnline", callback))
  return true
end

-- This one is for callbacks that only require isConnected, and since that's
-- guaranteed by beforeWifiAction, you also have a guarantee that the callback
-- *will* run.
-- Returns true if the callback "will be rerun", i.e. has been backlogged.
function NetworkMgr:willRerunWhenConnected(callback)
  assert(callback ~= nil)
  if self:isConnected() then
    callback()
    return false
  end
  UIManager:broadcastEvent(Event:new("PendingConnected", callback))
  return true
end

function NetworkMgr:getWifiMenuTable()
  if Device:isAndroid() then
    return {
      text = gettext("Wi-Fi settings"),
      callback = function()
        self:_openSettings()
      end,
    }
  else
    return self:getWifiToggleMenuTable()
  end
end

function NetworkMgr:getWifiToggleMenuTable()
  return {
    text = gettext("Wi-Fi connection"),
    enabled_func = function()
      return Device:hasWifiToggle()
    end,
    checked_func = function()
      return self:isWifiOn()
    end,
    callback = function(_menu)
      -- interactive
      if self:isWifiOn() then
        self:toggleWifiOff(true)
      else
        self:toggleWifiOn()
      end
    end,
    onNetworkStateChanged = function(menu)
      -- TODO: Using menuItem:init() and UIManager:scheduleWidgetRepaint(menuItem)
      -- shows significant blur even on the emulator.
      menu:updateItems()
    end,
    hold_callback = function(menu)
      if self:isWifiOn() then
        self:showNetworkMenu(function()
          menu:updateItems()
        end)
      end
    end,
  }
end

function NetworkMgr:getProxyMenuTable()
  local proxy_enabled = function()
    return G_reader_settings:isTrue("http_proxy_enabled")
  end
  local proxy = function()
    return G_reader_settings:readStr("http_proxy")
  end
  return {
    text_func = function()
      return T(
        gettext("HTTP proxy %1"),
        (proxy_enabled() and BD.url(proxy()) or "")
      )
    end,
    checked_func = function()
      return proxy_enabled()
    end,
    callback = function()
      if not proxy_enabled() and proxy() then
        self:setHTTPProxy(proxy())
      elseif proxy_enabled() then
        self:setHTTPProxy(nil)
      end
      if not proxy() then
        UIManager:show(InfoMessage:new({
          text = gettext(
            "Tip:\nLong press on this menu entry to configure HTTP proxy."
          ),
        }))
      end
    end,
    hold_input = {
      title = gettext("Enter proxy address"),
      hint = proxy(),
      callback = function(input)
        self:setHTTPProxy(input)
      end,
    },
  }
end

function NetworkMgr:getPowersaveMenuTable()
  return {
    text = gettext("Disable Wi-Fi connection when inactive"),
    help_text = Device:isKindle()
        and gettext(
          [[This is unlikely to function properly on a stock Kindle, given how much network activity the framework generates.]]
        )
      or gettext(
        [[This will automatically turn Wi-Fi off after a generous period of network inactivity, without disrupting workflows that require a network connection, so you can just keep reading without worrying about battery drain.]]
      ),
    checked_func = function()
      return G_reader_settings:isTrue("auto_disable_wifi")
    end,
    callback = function()
      G_reader_settings:flipNilOrFalse("auto_disable_wifi")
    end,
  }
end

function NetworkMgr:getRestoreMenuTable()
  return {
    text = gettext("Restore Wi-Fi connection on resume"),
    -- i.e., *everything* flips wifi_was_on true, but only direct user interaction (i.e., Menu & Gestures) will flip it off.
    help_text = gettext(
      [[This will attempt to automatically and silently re-connect to Wi-Fi on startup or on resume if Wi-Fi used to be enabled the last time you used KOReader, and you did not explicitly disable it.]]
    ),
    checked_func = function()
      return G_reader_settings:isTrue("auto_restore_wifi")
    end,
    enabled_func = function()
      return Device:hasWifiRestore()
    end,
    callback = function(_menu)
      G_reader_settings:flipNilOrFalse("auto_restore_wifi")
    end,
  }
end

function NetworkMgr:getInfoMenuTable()
  return {
    text = gettext("Network info"),
    keep_menu_open = true,
    enabled_func = function()
      -- Technically speaking self:isConnected() == true means
      -- self:isWifiOn() == true.
      return Device:isAndroid() or self:isConnected() or self:isWifiOn()
    end,
    callback = function()
      UIManager:broadcastEvent(Event:new("ShowNetworkInfo"))
    end,
    onNetworkStateChanged = function(menu)
      menu:updateItems()
    end,
  }
end

function NetworkMgr:getBeforeWifiActionMenuTable()
  local wifi_enable_action_setting = G_reader_settings:readStr(
    "wifi_enable_action"
  ) or "prompt"
  local wifi_enable_actions = {
    turn_on = { gettext("turn on"), gettext("Turn on") },
    prompt = { gettext("prompt"), gettext("Prompt") },
  }
  if Device:isAndroid() then
    wifi_enable_actions.ignore = { gettext("ignore"), gettext("Ignore") }
  end
  local action_table = function(wifi_enable_action)
    return {
      text = wifi_enable_actions[wifi_enable_action][2],
      checked_func = function()
        return wifi_enable_action_setting == wifi_enable_action
      end,
      callback = function()
        wifi_enable_action_setting = wifi_enable_action
        G_reader_settings:save("wifi_enable_action", wifi_enable_action)
      end,
    }
  end

  local t = {
    text_func = function()
      return T(
        gettext("Action when Wi-Fi is off: %1"),
        wifi_enable_actions[wifi_enable_action_setting][1]
      )
    end,
    sub_item_table = {
      action_table("turn_on"),
      action_table("prompt"),
    },
  }
  if Device:isAndroid() then
    table.insert(t.sub_item_table, action_table("ignore"))
  end

  return t
end

function NetworkMgr:getDismissScanMenuTable()
  return {
    text = gettext("Automatically connect to the known Wi-Fi"),
    help_text = gettext(
      "Instead of showing a list of Wi-Fi SSIDs, KOReader will connect to a known network automatically after turning on Wi-Fi."
    ),
    checked_func = function()
      return G_reader_settings:nilOrTrue("auto_dismiss_wifi_scan")
    end,
    callback = function()
      G_reader_settings:flipNilOrTrue("auto_dismiss_wifi_scan")
    end,
  }
end

function NetworkMgr:getMenuTable(common_settings)
  if Device:hasWifiToggle() then
    common_settings.network_wifi = self:getWifiMenuTable()
  end

  common_settings.network_proxy = self:getProxyMenuTable()
  common_settings.network_info = self:getInfoMenuTable()

  -- Allow auto_disable_wifi on devices where the net sysfs entry is exposed.
  if self:getNetworkInterfaceName() then
    common_settings.network_powersave = self:getPowersaveMenuTable()
  end

  if Device:hasWifiRestore() or Device:isEmulator() then
    common_settings.network_restore = self:getRestoreMenuTable()
  end

  common_settings.network_dismiss_scan = self:getDismissScanMenuTable()

  if Device:hasWifiToggle() then
    common_settings.network_before_wifi_action =
      self:getBeforeWifiActionMenuTable()
  end
end

-- Attempts to reconnect to a known network or shows the network selection menu.
-- @tparam function complete_callback Callback triggered upon successful connection.
-- @tparam boolean interactive True if triggered by direct user action (shows dialogs/info).
-- @tparam boolean prefer_list True to force showing the network list even if already connected.
-- @treturn bool|nil
--   * true: Successfully connected to a network.
--   * false: Explicit failure (e.g. scanning failed, should abort).
--   * nil: Connection attempt is ongoing in the background or the network list dialog is shown (should NOT abort).
local function getSortedNetworkList(self, interactive)
  local function scanNetworkList()
    -- NOTE: Fairly hackish workaround for #4387,
    --     rescan if the first scan appeared to yield an empty list.
    --- @fixme This *might* be an issue better handled in lj-wpaclient...
    local err
    for _ = 0, 3 do
      local network_list
      network_list, err = self:getNetworkList()
      if network_list ~= nil and #network_list > 0 then
        return network_list
      end
      -- The last rescanning won't happen, but I doubt even if it matters.
      logger.warn("Initial Wi-Fi scan yielded no results, rescanning")
    end
    if interactive then
      if err == nil or err == "" then
        -- Kindle won't return errors.
        err = gettext("No available wifi networks found.")
      end
      UIManager:show(InfoMessage:new({ text = err }))
    end
    return false
  end

  local network_list
  if interactive then
    local info = InfoMessage:new({ text = gettext("Scanning for networks…") })
    UIManager:show(info)
    UIManager:forceRepaint()
    network_list = scanNetworkList()
    UIManager:close(info)
  else
    network_list = scanNetworkList()
  end
  if network_list == false then
    return false
  end
  assert(type(network_list) == "table")

  table.sort(network_list, function(l, r)
    return l.signal_quality > r.signal_quality
  end)
  return network_list
end

-- @tparam function complete_callback Callback triggered upon successful connection.
-- @tparam boolean interactive True if triggered by direct user action (shows dialogs/info).
-- @treturn bool|nil
--   * true: Successfully connected to a network.
--   * false: Explicit failure (e.g. scanning failed, should abort).
--   * nil: Connection attempt is ongoing in the background or the network list dialog is shown (should NOT abort).
function NetworkMgr:reconnect(complete_callback, interactive)
  local network_list = getSortedNetworkList(self, interactive)
  if network_list == false then
    return false
  end

  -- ssid indicates the state of the connection; it's nil if not connected.
  local ssid
  -- We need to do two passes, as we may have *both* an already connected network (from the global wpa config),
  -- *and* preferred networks, and if the preferred networks have a better signal quality,
  -- they'll be sorted *earlier*, which would cause us to try to associate to a different AP than
  -- what wpa_supplicant is already trying to do...
  -- NOTE: We can't really skip this, even when we force showing the scan list,
  --     as the backend *will* connect in the background regardless of what we do,
  --     and we *need* our complete_callback to run,
  --     which would not be the case if we were to just dismiss the scan list,
  --     especially since it wouldn't show as "connected" in this case...
  for _, network in ipairs(network_list) do
    if network.connected then
      -- On platforms where we use wpa_supplicant (if we're calling this, we probably are),
      -- the invocation will check its global config, and if an AP configured there is reachable,
      -- it'll already have connected to it on its own.
      ssid = network.ssid
      break
    end
  end

  -- Next, look for our own preferred networks...
  -- Only auto connecting when user did not initiate the operation. I.e. when
  -- user clicks on the "Wi-Fi connection" menu, always prefer showing the
  -- menu.
  if
    ssid == nil
    and (
      not interactive or G_reader_settings:nilOrTrue("auto_dismiss_wifi_scan")
    )
  then
    for _, network in ipairs(network_list) do
      if network.password then
        -- If we hit a preferred network and we're not already connected,
        -- attempt to connect to said preferred network....
        logger.dbg(
          "NetworkMgr: Attempting to authenticate on preferred network",
          util.fixUtf8(network.ssid, "\xef\xbf\xbd")
        )
        local success, err_msg = self:authenticateNetwork(network)
        if success then
          ssid = network.ssid
          network.connected = true
          break
        else
          logger.dbg("NetworkMgr: authentication failed:", err_msg)
        end
      end
    end
  end

  -- If we haven't even seen any of our preferred networks, wait a bit to see if wpa_supplicant manages to connect in the background anyway...
  -- This happens when we break too early from re-scans triggered by wpa_supplicant itself,
  -- which shouldn't really ever happen since https://github.com/koreader/lj-wpaclient/pull/11
  -- c.f., WpaClient:scanThenGetResults in lj-wpaclient for more details.

  -- Connected, get ip address first anyway.
  if ssid ~= nil then
    self:obtainIP()
    if interactive then
      -- NOTE: On Kindle, we don't have an explicit obtainIP implementation,
      --     and authenticateNetwork is async,
      --     so we don't *actually* have a full connection yet,
      --     we've just *started* connecting to the requested network...
      UIManager:show(InfoMessage:new({
        text = T(
          Device:isKindle() and gettext("Connecting to network %1…")
            or gettext("Connected to network %1"),
          BD.wrap(util.fixUtf8(ssid, "\xef\xbf\xbd"))
        ),
        timeout = 3,
        dismiss_callback = self:wrapCallback(complete_callback),
      }))
      UIManager:forceRepaint()
    else
      self:wrapCallback(complete_callback)()
    end
    logger.dbg(
      "NetworkMgr: Connected to network",
      util.fixUtf8(ssid, "\xef\xbf\xbd")
    )
    return true
  end

  if interactive then
    self:showNetworkMenu(complete_callback, network_list)
  end
  return nil
end

-- @tparam function complete_callback Callback triggered upon successful connection from the menu.
-- @tparam table network_list Optional pre-scanned network list to avoid redundant scanning.
-- @treturn bool
--   * true: Settings menu is shown.
--   * false: Scanning failed.
function NetworkMgr:showNetworkMenu(complete_callback, network_list)
  if not network_list then
    network_list = getSortedNetworkList(self, true)
    if network_list == false then
      return false
    end
  end

  -- NOTE: Also supports a disconnect_callback, should we use it for something?
  --     Tearing down Wi-Fi completely when tapping "disconnect" would feel a bit harsh, though...
  -- We don't want to display the AP list for non-interactive callers (e.g., beforeWifiAction framework)...
  UIManager:show(require("ui/widget/networksetting"):new({
    network_list = network_list,
    connect_callback = self:wrapCallback(complete_callback),
  }))
  return true
end

function NetworkMgr:saveNetwork(setting)
  if not self.nw_settings then
    self:_readNWSettings()
  end

  self.nw_settings:save(setting.ssid, {
    ssid = setting.ssid,
    password = setting.password,
    psk = setting.psk,
    flags = setting.flags,
  })
  self.nw_settings:flush()
end

function NetworkMgr:deleteNetwork(setting)
  if not self.nw_settings then
    self:_readNWSettings()
  end
  self.nw_settings:delete(setting.ssid)
  self.nw_settings:flush()
end

function NetworkMgr:getAllSavedNetworks()
  if not self.nw_settings then
    self:_readNWSettings()
  end
  return self.nw_settings
end

function NetworkMgr:setWirelessBackend(name, options)
  require("ui/network/" .. name).init(self, options)
end

function NetworkMgr:ipAddress()
  -- This is a simple way of getting the ip address.
  local std_out = io.popen(
    string.format(
      "ip addr show %s | grep 'inet\\b' | awk '{print $2}' | cut -d/ -f1",
      self:getNetworkInterfaceName()
    )
  )
  if not std_out then
    return nil
  end
  local r = std_out:read("*a")
  std_out:close()
  return r
end

if util.isTesting() then
  NetworkMgr.ConnectivityChecker = ConnectivityChecker
end

return NetworkMgr:init()
