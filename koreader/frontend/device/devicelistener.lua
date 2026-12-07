local Device = require("device")
local Event = require("ui/event")
local EventListener = require("ui/widget/eventlistener")
local Notification = require("ui/widget/notification")
local Screen = Device.screen
local Screenshoter = require("ui/widget/screenshoter")
local UIManager = require("ui/uimanager")
local bit = require("bit")
local gettext = require("gettext")
local T = require("ffi/util").template

local active_listeners = {}
local key_hijacker = {
  key_events = {},
}

function key_hijacker:handleEvent(event)
  if event.handler == "onKeyPress" then
    local seq = self.key_events.KeyPressShoot
    if seq then
      local key = event.args[1]
      for _, oneseq in ipairs(seq) do
        if key:match(oneseq) then
          local active = active_listeners[#active_listeners]
          return active and active:onScreenshot() or false
        end
      end
    end
  end
  return false
end

local DeviceListener = EventListener:extend({})

function DeviceListener:init()
  table.insert(active_listeners, self)
  self:registerKeyEvents()
  UIManager:registerUserInputHijacker(key_hijacker)
end

function DeviceListener:onClose()
  local removed = false
  for i = #active_listeners, 1, -1 do
    if active_listeners[i] == self then
      table.remove(active_listeners, i)
      removed = true
    end
  end
  if removed and #active_listeners == 0 then
    UIManager:unregisterUserInputHijacker(key_hijacker)
  end
end

function DeviceListener:registerKeyEvents()
  if Device:hasKeyboard() then
    key_hijacker.key_events.KeyPressShoot = {
      { "Alt", "Shift", "G" }, -- same as stock Kindle firmware
    }
  elseif Device:hasScreenKB() then
    -- kindle 4 case: same as stock firmware.
    key_hijacker.key_events.KeyPressShoot = {
      { "ScreenKB", "Menu" },
    }
  else
    key_hijacker.key_events.KeyPressShoot = nil
  end
end

DeviceListener.onPhysicalKeyboardConnected = DeviceListener.registerKeyEvents
DeviceListener.onPhysicalKeyboardDisconnected = DeviceListener.registerKeyEvents

function DeviceListener:onScreenshot(screenshot_name, caller_callback)
  if not screenshot_name then
    local top = UIManager:getTopmostVisibleWidget()
    if top and top.onSaveImageView then
      return top:onSaveImageView()
    end
  end
  return Screenshoter:screenshot(screenshot_name, caller_callback)
end

function DeviceListener:onToggleNightMode(night_mode)
  if night_mode == nil then
    night_mode = G_reader_settings:nilOrFalse("night_mode")
  elseif night_mode == G_reader_settings:isTrue("night_mode") then
    return
  end
  G_reader_settings:save("night_mode", night_mode, false)
  Screen:setNightmode(night_mode)
  -- Make sure CRe will bypass the call cache
  if
    self.ui
    and self.ui.document
    and self.ui.document.provider == "crengine"
  then
    self.ui.document:resetCallCache()
  end
  UIManager:toggleNightMode()
end

-- frontlight controller
if Device:hasFrontlight() then
  local function calculateGestureDelta(ges, direction, max)
    local delta_int
    if type(ges) == "table" then
      local gesture_multiplier
      if ges.ges == "two_finger_swipe" or ges.ges == "swipe" then
        gesture_multiplier = 0.8
      else
        gesture_multiplier = 1
      end

      local gestureScale
      if ges.direction == "south" or ges.direction == "north" then
        gestureScale = Screen:getHeight() * gesture_multiplier
      elseif ges.direction == "west" or ges.direction == "east" then
        gestureScale = Screen:getWidth() * gesture_multiplier
      else
        local width = Screen:getWidth()
        local height = Screen:getHeight()
        -- diagonal
        gestureScale = math.sqrt(width ^ 2 + height ^ 2) * gesture_multiplier
      end

      -- In case we're passed a gesture that doesn't imply movement (e.g., tap or hold)
      if ges.distance == nil then
        ges.distance = 1
      end

      -- delta_int is calculated by a function f(x) = coeff * x^2
      -- *) f(x) has the boundary condition: f(1) = max/2;
      -- *) x is roughly the swipe distance as a fraction of the screen geometry,
      --    clamped between 0 and 1
      local x = math.min(1, ges.distance / gestureScale)
      delta_int = math.ceil(1 / 2 * max * x ^ 2)
    else
      -- The ges arg passed by our caller wasn't a gesture, but an absolute integer increment
      delta_int = ges
    end
    if direction ~= -1 and direction ~= 1 then
      -- If the caller didn't specify, opt to *increase* by default
      direction = 1
    end
    return direction * delta_int
  end

  -- direction +1 - increase frontlight
  -- direction -1 - decrease frontlight
  function DeviceListener:changeFlIntensity(ges, direction)
    -- TODO: Should assert.
    if not Device:hasFrontlight() then
      return false
    end
    local powerd = Device:getPowerDevice()
    local delta = calculateGestureDelta(ges, direction, powerd.fl_max)
    return self:onSetFlIntensity(powerd:frontlightIntensity() + delta)
  end

  function DeviceListener:onSetFlIntensity(new_intensity)
    -- TODO: Should assert.
    if not Device:hasFrontlight() then
      return false
    end
    local powerd = Device:getPowerDevice()
    if powerd:frontlightIntensity() == new_intensity then
      -- This may not be accurate, the powerd can adjust the frontlight
      -- intensity. So even the new_intensity does not equal to the
      -- powerd:frontlightIntensity(), the following set calls may have no
      -- effect.
      return true
    end
    local new_text
    if new_intensity <= 0 then
      powerd:turnOffFrontlight()
      new_text = gettext("Frontlight disabled.")
    else
      powerd:setIntensity(new_intensity)
      -- Allow powerd adjusting the frontlight intensity.
      new_text = T(
        gettext("Frontlight intensity set to %1."),
        powerd:frontlightIntensity()
      )
    end
    powerd:updateResumeFrontlightState()
    Notification:notify(new_text)
    return true
  end

  function DeviceListener:onIncreaseFlIntensity(ges)
    return self:changeFlIntensity(ges, 1)
  end

  function DeviceListener:onDecreaseFlIntensity(ges)
    return self:changeFlIntensity(ges, -1)
  end

  -- direction +1 - increase frontlight warmth
  -- direction -1 - decrease frontlight warmth
  function DeviceListener:changeFlWarmth(ges, direction)
    -- TODO: Should assert.
    if not Device:hasNaturalLight() then
      return false
    end

    local powerd = Device:getPowerDevice()
    local delta = calculateGestureDelta(ges, direction, powerd.fl_warmth_max)

    -- Given that the native warmth ranges are usually pretty restrictive (e.g., [0, 10] or [0, 24]),
    -- do the computations in the native scale, to ensure we always actually *change* something,
    -- in case both the old and new value would round to the same native step,
    -- despite being different in the API scale, which is stupidly fixed at [0, 100]...
    local warmth = powerd:fromNativeWarmth(
      powerd:toNativeWarmth(powerd:frontlightWarmth()) + delta
    )

    return self:onSetFlWarmth(warmth)
  end

  function DeviceListener:onSetFlWarmth(warmth)
    -- TODO: Should assert.
    if not Device:hasNaturalLight() then
      return false
    end
    local powerd = Device:getPowerDevice()
    if warmth > 100 then
      warmth = 100
    elseif warmth < 0 then
      warmth = 0
    end
    powerd:setWarmth(warmth)
    -- Allow powerd adjusting warmth.
    Notification:notify(
      T(
        gettext("Warmth set to %1."),
        powerd:toNativeWarmth(powerd:frontlightWarmth())
      )
    )
    return true
  end

  function DeviceListener:onIncreaseFlWarmth(ges)
    return self:changeFlWarmth(ges, 1)
  end

  function DeviceListener:onDecreaseFlWarmth(ges)
    return self:changeFlWarmth(ges, -1)
  end

  function DeviceListener:onToggleFrontlight()
    local powerd = Device:getPowerDevice()
    local new_text
    if powerd:isFrontlightOn() then
      new_text = gettext("Frontlight disabled.")
    else
      new_text = gettext("Frontlight enabled.")
    end
    -- We defer displaying the Notification to PowerD, as the toggle may be a ramp, and we both want to make sure the refresh fencing won't affect it, and that we only display the Notification at the end...
    local notif_source = Notification.notify_source
    local notif_cb = function()
      Notification:notify(new_text, notif_source)
    end
    if not powerd:toggleFrontlight(notif_cb) then
      Notification:notify(gettext("Frontlight unchanged."), notif_source)
    end
    powerd:updateResumeFrontlightState()
  end

  function DeviceListener:onShowFlDialog()
    Device:showLightDialog()
  end
end

if Device:hasGSensor() then
  function DeviceListener:onToggleGSensor()
    G_reader_settings:flipNilOrFalse("input_ignore_gsensor")
    Device:toggleGSensor(not G_reader_settings:isTrue("input_ignore_gsensor"))
    local new_text
    if G_reader_settings:isTrue("input_ignore_gsensor") then
      new_text = gettext("Accelerometer rotation events off.")
    else
      new_text = gettext("Accelerometer rotation events on.")
    end
    Notification:notify(new_text)
    return true
  end

  function DeviceListener:onTempGSensorOn()
    local new_text
    if G_reader_settings:nilOrFalse("input_ignore_gsensor") then
      new_text = gettext("Accelerometer rotation events already on.")
    else
      Device:toggleGSensor(true)
      new_text = gettext("Accelerometer rotation events on for 5 seconds.")
      UIManager:scheduleIn(5.0, function()
        Device:toggleGSensor(false)
      end)
    end
    Notification:notify(new_text)
    return true
  end

  function DeviceListener:onLockGSensor()
    G_reader_settings:flipNilOrFalse("input_lock_gsensor")
    Device:lockGSensor(G_reader_settings:isTrue("input_lock_gsensor"))
    local new_text
    if G_reader_settings:isTrue("input_lock_gsensor") then
      new_text = gettext("Orientation locked.")
    else
      new_text = gettext("Orientation unlocked.")
    end
    Notification:notify(new_text)
    return true
  end
end

if not Device:isAlwaysFullscreen() then
  function DeviceListener:onToggleFullscreen()
    Device:toggleFullscreen()
  end
end

function DeviceListener:onIterateRotation(ccw)
  -- Simply rotate by 90° CW or CCW
  local step = ccw and -1 or 1
  local arg = bit.band(Screen:getRotationMode() + step, 3)
  UIManager:broadcastEvent(Event:new("SetRotationMode", arg))
  return true
end

function DeviceListener:onInvertRotation()
  -- Invert is always rota + 2, w/ wraparound
  local arg = bit.band(Screen:getRotationMode() + 2, 3)
  UIManager:broadcastEvent(Event:new("SetRotationMode", arg))
  return true
end

function DeviceListener:onSwapRotation()
  local rota = Screen:getRotationMode()
  -- Portrait is always even, Landscape is always odd. For each of 'em, Landscape = Portrait + 1.
  -- As such...
  local arg
  if bit.band(rota, 1) == 0 then
    -- If Portrait, Landscape is +1
    arg = bit.band(rota + 1, 3)
  else
    -- If Landscape, Portrait is -1
    arg = bit.band(rota - 1, 3)
  end
  UIManager:broadcastEvent(Event:new("SetRotationMode", arg))
  return true
end

function DeviceListener:onSetRefreshRate(rate)
  G_named_settings.set.full_refresh_count(rate)
  UIManager:updateRefreshRate()
end

function DeviceListener:onSwapPageTurnButtons(side)
  local new_text
  if side == "left" then
    -- Revert any prior global inversions first, as we could end up with an all greyed out menu.
    if G_reader_settings:isTrue("input_invert_page_turn_keys") then
      G_reader_settings:makeFalse("input_invert_page_turn_keys")
      Device:invertButtons()
    end
    G_reader_settings:flipNilOrFalse("input_invert_left_page_turn_keys")
    Device:invertButtonsLeft()
    if G_reader_settings:isTrue("input_invert_left_page_turn_keys") then
      new_text = gettext("Left-side page-turn buttons inverted.")
    else
      new_text = gettext("Left-side page-turn buttons no longer inverted.")
    end
  elseif side == "right" then
    -- Revert any prior global inversions first, as we could end up with an all greyed out menu.
    if G_reader_settings:isTrue("input_invert_page_turn_keys") then
      G_reader_settings:makeFalse("input_invert_page_turn_keys")
      Device:invertButtons()
    end
    G_reader_settings:flipNilOrFalse("input_invert_right_page_turn_keys")
    Device:invertButtonsRight()
    if G_reader_settings:isTrue("input_invert_right_page_turn_keys") then
      new_text = gettext("Right-side page-turn buttons inverted.")
    else
      new_text = gettext("Right-side page-turn buttons no longer inverted.")
    end
  else
    -- Revert any prior inversions first, as we could end up with an all greyed out menu.
    if
      G_reader_settings:isTrue("input_invert_left_page_turn_keys")
      and G_reader_settings:isTrue("input_invert_right_page_turn_keys")
    then
      G_reader_settings:makeFalse("input_invert_left_page_turn_keys")
      G_reader_settings:makeFalse("input_invert_right_page_turn_keys")
      G_reader_settings:makeFalse("input_invert_page_turn_keys")
      Device:invertButtons()
      new_text = gettext("Page-turn buttons no longer inverted.")
      Notification:notify(new_text)
      return true
    elseif G_reader_settings:isTrue("input_invert_left_page_turn_keys") then
      G_reader_settings:makeFalse("input_invert_left_page_turn_keys")
      Device:invertButtonsLeft()
    elseif G_reader_settings:isTrue("input_invert_right_page_turn_keys") then
      G_reader_settings:makeFalse("input_invert_right_page_turn_keys")
      Device:invertButtonsRight()
    end
    G_reader_settings:flipNilOrFalse("input_invert_page_turn_keys")
    Device:invertButtons()
    if G_reader_settings:isTrue("input_invert_page_turn_keys") then
      new_text = gettext("Page-turn buttons inverted.")
    else
      new_text = gettext("Page-turn buttons no longer inverted.")
    end
  end
  Notification:notify(new_text)
  return true
end

function DeviceListener:onToggleKeyRepeat(toggle)
  if toggle == true then
    G_reader_settings:makeFalse("input_no_key_repeat")
  elseif toggle == false then
    G_reader_settings:makeTrue("input_no_key_repeat")
  else
    G_reader_settings:flipNilOrFalse("input_no_key_repeat")
  end
  Device:toggleKeyRepeat(G_reader_settings:nilOrFalse("input_no_key_repeat"))
end

function DeviceListener:onRequestUSBMS()
  local MassStorage = require("ui/elements/mass_storage")
  -- It already takes care of the canToggleMassStorage cap check for us
  -- NOTE: Never request confirmation, it's sorted right next to exit, restart & friends in Dispatcher,
  --       and they don't either...
  MassStorage:start(false)
end

function DeviceListener:onExitKOReader(callback)
  self.ui.menu:exitOrRestart(callback)
end

function DeviceListener:onRestart(exit_code)
  self.ui.menu:exitOrRestart(function()
    UIManager:restartKOReader(exit_code)
  end)
end

function DeviceListener:onRequestSuspend()
  UIManager:suspend()
end

function DeviceListener:onRequestReboot()
  UIManager:askForReboot()
end

function DeviceListener:onRequestPowerOff()
  UIManager:askForPowerOff()
end

function DeviceListener:onFullRefresh()
  UIManager:scheduleRefresh("full")
end

-- On resume, make sure we restore Gestures handling in InputContainer, to avoid confusion for scatter-brained users ;).
-- It's also helpful when the IgnoreTouchInput event is emitted by Dispatcher through other means than Gestures.
function DeviceListener:onResume()
  UIManager:setIgnoreTouchInput(false)
end

function DeviceListener:onForkedProcess()
  if Device:isKindle() then
    require("liblipcs"):resetLipcs()
  end
  -- Avoid eagerly loading libkoreader-cre if it hasn't been initialized in this
  -- process, as we only need to bypass teardown when it is already active.
  local cre = package.loaded["libs/libkoreader-cre"]
  if cre then
    cre.setSkipTearDown(true)
  end
end

return DeviceListener
