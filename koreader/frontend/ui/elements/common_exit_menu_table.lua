local Device = require("device")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local Version = require("version")
local gettext = require("gettext")

local exit_settings = {}

exit_settings.exit_menu = {
  text = gettext("Exit"),
  hold_close_menu = true,
  hold_callback = function()
    UIManager:broadcastEvent("ExitKOReader")
  end,
  -- submenu entries will be appended by xyz_menu_order_lua
}
exit_settings.exit = {
  text = gettext("Exit"),
  close_menu = true,
  callback = function()
    UIManager:broadcastEvent("ExitKOReader")
  end,
}
exit_settings.restart_koreader = {
  text = gettext("Restart KOReader"),
  close_menu = true,
  callback = function()
    UIManager:broadcastEvent(Event:new("Restart"))
  end,
}
if require("ffi").arch ~= "riscv64" then
  exit_settings.switch_lua = {
    text = Version:isLuaJIT() and gettext("Switch to Lua")
      or gettext("Switch to LuaJIT"),
    close_menu = true,
    callback = function()
      UIManager:broadcastEvent(Event:new("Restart", 89))
    end,
  }
end
if not Device:canRestart() then
  exit_settings.exit_menu = exit_settings.exit
  exit_settings.exit = nil
  exit_settings.restart_koreader = nil
  exit_settings.switch_lua = nil
end
if Device:canSuspend() then
  exit_settings.sleep = {
    text = gettext("Sleep"),
    close_menu = true,
    callback = function()
      UIManager:suspend()
    end,
  }
end
if Device:canReboot() then
  exit_settings.reboot = {
    text = gettext("Reboot the device"),
    callback = function()
      UIManager:askForReboot()
    end,
  }
end
if Device:canPowerOff() then
  exit_settings.poweroff = {
    text = gettext("Power off"),
    callback = function()
      UIManager:askForPowerOff()
    end,
  }
end

if require("luadefaults"):open():isTrue("DO_NOT_EXIT") then
  exit_settings.exit = nil
  exit_settings.sleep = nil
  exit_settings.reboot = nil
  exit_settings.poweroff = nil
  if not Device:canRestart() then
    exit_settings.exit_menu = nil
  else
    exit_settings.exit_menu.hold_close_menu = nil
    exit_settings.exit_menu.hold_callback = nil
  end
end

return exit_settings
