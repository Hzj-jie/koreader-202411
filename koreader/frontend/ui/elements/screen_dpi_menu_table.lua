local Device = require("device")
local gettext = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template

local function isAutoDPI()
  return Screen.dpi_override == nil
end

local function dpi()
  return Screen:getDPI()
end

local function custom()
  return G_reader_settings:readInt("custom_screen_dpi")
end

local function setDPI(dpi_val)
  local UIManager = require("ui/uimanager")
  local text = dpi_val
      and T(
        gettext("DPI set to %1. This will take effect after restarting."),
        dpi_val
      )
    or gettext("DPI set to auto. This will take effect after restarting.")
  -- If this is set to nil, reader.lua doesn't call setScreenDPI
  G_reader_settings:save("screen_dpi", dpi_val)
  -- Passing a nil properly resets to defaults/auto
  Device:setScreenDPI(dpi_val)
  UIManager:askForRestart(text)
end

local function spinWidgetSetDPI(menu)
  local SpinWidget = require("ui/widget/spinwidget")
  local UIManager = require("ui/uimanager")
  local items = SpinWidget:new({
    value = custom() or dpi(),
    value_min = 90,
    value_max = 900,
    value_step = 10,
    value_hold_step = 50,
    ok_text = gettext("Set DPI"),
    title_text = gettext("Set custom screen DPI"),
    callback = function(spin)
      G_reader_settings:save("custom_screen_dpi", spin.value)
      setDPI(spin.value)
      menu:updateItems()
    end,
  })
  UIManager:show(items)
end

local function predefined_dpi_menu_item(text, dpi_value, lower, upper)
  return {
    text = T(gettext("%1 (%2 DPI)"), text, dpi_value),
    checked_func = function()
      if isAutoDPI() then
        return false
      end
      local _dpi = dpi()
      return _dpi and _dpi > lower and _dpi <= upper and _dpi ~= custom()
    end,
    callback = function()
      setDPI(dpi_value)
    end,
    radio = true,
  }
end

return {
  text = gettext("Size of user interface (Screen DPI)"),
  sub_item_table = {
    {
      text = T(
        gettext("Normal - Auto DPI (%1)"),
        Device:getDeviceScreenDPI() or 160
      ),
      help_text = gettext(
        "The DPI of your screen is automatically detected so items can be drawn with the right amount of pixels. This will usually display at (roughly) the same size on different devices, while remaining sharp. Increasing the DPI setting will result in larger text and icons, while a lower DPI setting will look smaller on the screen."
      ),
      checked_func = isAutoDPI,
      callback = function()
        setDPI()
      end,
      radio = true,
    },
    predefined_dpi_menu_item(gettext("Small"), 120, 0, 140),
    predefined_dpi_menu_item(gettext("Medium"), 160, 140, 200),
    predefined_dpi_menu_item(gettext("Large"), 240, 200, 280),
    predefined_dpi_menu_item(gettext("Extra Large"), 320, 280, 400),
    predefined_dpi_menu_item(gettext("Extra-Extra Large"), 480, 400, 560),
    predefined_dpi_menu_item(
      gettext("Extra-Extra-Extra Large"),
      640,
      560,
      1000000000
    ),
    {
      text_func = function()
        local custom_dpi = custom()
        if custom_dpi then
          return T(gettext("Custom DPI: %1 (hold to set)"), custom_dpi)
        else
          return gettext("Custom DPI")
        end
      end,
      checked_func = function()
        if isAutoDPI() then
          return false
        end
        local _dpi, _custom = dpi(), custom()
        return _custom and _dpi == _custom
      end,
      callback = function(menu)
        local custom_dpi = custom()
        if custom_dpi then
          setDPI(custom_dpi)
        else
          spinWidgetSetDPI(menu)
        end
      end,
      hold_callback = function(menu)
        spinWidgetSetDPI(menu)
      end,
      radio = true,
    },
  },
}
