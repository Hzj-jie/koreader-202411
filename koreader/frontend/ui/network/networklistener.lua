local BD = require("ui/bidi")
local Device = require("device")
local EventListener = require("ui/widget/eventlistener")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local gettext = require("gettext")
local logger = require("logger")
local util = require("util")
local T = require("ffi/util").template

local _pending_connected = {}
local _pending_online = {}
local _last_tx_packets = nil

local NetworkListener = EventListener:extend({})

if not Device:hasNetwork() or not Device:hasWifiToggle() then
  return NetworkListener
end

function NetworkListener:_wifiActivityCheck()
  if not G_reader_settings:isTrue("auto_disable_wifi") then
    return
  end
  if not NetworkMgr:isWifiOn() then
    return
  end

  local current_tx_packets = self:_getTxPackets()
  if _last_tx_packets == nil then -- Initial state
    _last_tx_packets = current_tx_packets
    return
  end
  -- Kindle emits ~4-5 (rarely 6) background TX packets/min while idle, so use
  -- a higher noise margin over the 5-minute window on Kindle devices.
  local noise_margin = Device:isKindle() and 30 or 12 -- unscaled_size_check: ignore
  local delta = current_tx_packets - _last_tx_packets
  logger.dbg(
    "NetworkListener: _wifiActivityCheck tx delta",
    delta,
    "margin",
    noise_margin
  )
  if delta > noise_margin then
    _last_tx_packets = current_tx_packets
    return
  end
  _last_tx_packets = nil
  NetworkMgr:toggleWifiOff()
end

function NetworkListener:onTimesChange_5M()
  self:_wifiActivityCheck()
end

function NetworkListener:onIgnoreTxPackets(count)
  assert(type(count) == "number" and count >= 0)
  if _last_tx_packets ~= nil then
    _last_tx_packets = _last_tx_packets + count
  end
end

function NetworkListener:onToggleWifi()
  -- This is not a bug, but to allow users connecting to the wifi network if the
  -- wifi is on but not connected.
  if not NetworkMgr:isConnected() then
    NetworkMgr:toggleWifiOn()
  else
    NetworkMgr:toggleWifiOff(true) -- flag it as interactive
  end
end

function NetworkListener:onInfoWifiOff()
  NetworkMgr:toggleWifiOff(true) -- flag it as interactive
end

function NetworkListener:onInfoWifiOn()
  -- This is not a bug, but to allow users connecting to the wifi network if the
  -- wifi is on but not connected.
  if not NetworkMgr:isConnected() then
    NetworkMgr:toggleWifiOn()
  else
    local info_text
    local current_network = NetworkMgr:getCurrentNetwork()
    -- this method is only available for some implementations
    if current_network and current_network.ssid then
      info_text = T(
        gettext("Already connected to network %1."),
        BD.wrap(current_network.ssid)
      )
    else
      info_text = gettext("Already connected.")
    end
    UIManager:show(InfoMessage:new({
      text = info_text,
      timeout = 1,
    }))
  end
end

-- Read the statistics/tx_packets sysfs entry for the current network interface.
-- It *should* be the least noisy entry on an idle network...
-- The fact that auto_disable_wifi is only available on devices that expose a
-- net sysfs entry allows us to get away with a Linux-only solution.
function NetworkListener:_getTxPackets()
  -- read tx_packets stats from sysfs (for the right network if)
  local file = io.open(
    "/sys/class/net/"
      .. NetworkMgr:getNetworkInterfaceName()
      .. "/statistics/tx_packets",
    "rb"
  )

  -- file exists only when Wi-Fi module is loaded.
  if not file then
    return 0
  end

  local tx_packets = file:read("*number")
  file:close()

  -- Will be 0 if NaN, just like we want it
  if tx_packets ~= tx_packets then
    return 0
  end
  return tx_packets
end

function NetworkListener:onNetworkConnected()
  logger.dbg("NetworkListener: onNetworkConnected")

  for _, v in pairs(_pending_connected) do
    UIManager:nextTick(v)
  end
  _pending_connected = {}
end

function NetworkListener:onNetworkStateChanged()
  -- Avoid being disabled right after connecting to the network.
  _last_tx_packets = nil
end

function NetworkListener:onNetworkOnline()
  logger.dbg("NetworkListener: onNetworkOnline")

  for _, v in pairs(_pending_online) do
    UIManager:nextTick(v)
  end
  _pending_online = {}
end

function NetworkListener:onPendingConnected(callback)
  assert(callback ~= nil)
  _pending_connected[util.functionFingerprint(callback)] = callback
end

function NetworkListener:onPendingOnline(callback)
  assert(callback ~= nil)
  _pending_online[util.functionFingerprint(callback)] = callback
end

-- Returns a human readable string to indicate the # of pending jobs.
function NetworkListener:countsOfPendingJobs()
  return string.format(
    "%d / %d",
    util.tableSize(_pending_connected),
    util.tableSize(_pending_online)
  )
end

function NetworkListener:pendingJobKeys()
  local c = {}
  for k, _ in pairs(_pending_connected) do
    table.insert(c, k)
  end
  local o = {}
  for k, _ in pairs(_pending_online) do
    table.insert(o, k)
  end
  return c, o
end

-- Also unschedule on suspend (and we happen to also kill Wi-Fi to do so, so resetting the stats is also relevant here)
function NetworkListener:onSuspend()
  logger.dbg("NetworkListener: onSuspend")

  -- If we haven't already (e.g., via Generic's handlePowerEvent), kill Wi-Fi.
  -- Do so only on devices where we have explicit management of Wi-Fi: assume the host system does things properly elsewhere.
  if Device:hasWifiManager() then
    NetworkMgr:toggleWifiOff()
  end
end

-- If the platform implements NetworkMgr:restoreWifiAsync, run it as needed
if Device:hasWifiRestore() then
  function NetworkListener:onResume()
    NetworkMgr:restoreWifiAndCheckAsync(
      "NetworkListener: onResume will restore Wi-Fi in the background"
    )
  end
end

function NetworkListener:onShowNetworkInfo()
  if not NetworkMgr:isWifiOn() then
    -- This shouldn't happen, but in case something is very weird happening
    -- right between showing the network menu and the ShowNetworkInfo event.
    UIManager:show(InfoMessage:new({
      text = gettext("Wi-Fi off."),
      timeout = 3,
    }))
    return
  end
  if not NetworkMgr:isConnected() then
    -- User action, interactive == true.
    NetworkMgr:reconnect(nil, true)
    return
  end
  if Device.retrieveNetworkInfo then
    UIManager:runWith(function()
      -- Since it's running with some display hints, we can spend some time to
      -- query the online state again in case the network dropped between two
      -- online state checks.
      NetworkMgr:queryOnlineState()
      UIManager:show(InfoMessage:new({
        text = table.concat(Device:retrieveNetworkInfo(), "\n")
          .. "\n"
          .. gettext("Internet")
          .. " "
          .. (NetworkMgr:isOnline() and gettext("online") or gettext("offline")),
        -- IPv6 addresses are *loooooong*!
        face = Font:getFace("x_smallinfofont"),
      }))
    end, gettext("Retrieving network information…"))
  else
    UIManager:show(InfoMessage:new({
      text = gettext("Could not retrieve network info."),
      timeout = 3,
    }))
  end
end

return NetworkListener
