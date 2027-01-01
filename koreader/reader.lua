#!./luajit -O3

-- Enforce line-buffering for stdout (this is the default if it points to a tty, but we redirect to a file on most platforms).
io.stdout:setvbuf("line")
-- Enforce a reliable locale for numerical representations
os.setlocale("C", "numeric")
math.randomseed(os.time() + os.clock() * 1000)

io.write(
  [[
---------------------------------------------
                launching...
  _  _____  ____                _
 | |/ / _ \|  _ \ ___  __ _  __| | ___ _ __
 | ' / | | | |_) / _ \/ _` |/ _` |/ _ \ '__|
 | . \ |_| |  _ <  __/ (_| | (_| |  __/ |
 |_|\_\___/|_| \_\___|\__,_|\__,_|\___|_|

 It's a scroll... It's a codex... It's KOReader!

 [*] Current time: ]],
  os.date("%x-%X"),
  "\n"
)

-- Set up Lua and ffi search paths
require("setupkoenv")

local Version = require("version")
io.write(" [*] Version: ", Version:getCurrentRevision(), "\n\n")

-- Load default settings
G_defaults = require("luadefaults"):open()

-- Read settings and check for language override
-- Has to be done before requiring other files because
-- they might call gettext on load
local DataStorage = require("datastorage")
G_reader_settings = require("luasettings"):open(
  DataStorage:getDataDir() .. "/settings.reader.lua"
)
-- Prune removed global settings in memory; persists on the next flush.
for _, key in ipairs({
  "auto_save_settings_interval_minutes",
  "auto_standby_timeout_seconds",
  "autodim_duration_seconds",
  "autodim_fraction",
  "autoshutdown_timeout_seconds",
  "autostart_profiles",
  "autoturn_distance",
  "autoturn_enabled",
  "autoturn_timeout_seconds",
  "calculator_round_places",
  "calibre_opds",
  "copt_page_margins",
  "copt_space_condensing",
  "cre_header_auto_refresh",
  "device_status_battery_interval",
  "device_status_battery_interval_minutes",
  "device_status_memory_interval",
  "device_status_memory_interval_minutes",
  "disable_out_of_order_taps",
  "flash_keyboard",
  "flash_ui",
  "frontlight_auto_warmth",
  "frontlight_max_warmth_hour",
  "ges_double_tap_interval",
  "ges_hold_interval",
  "ges_swipe_interval",
  "ges_tap_interval",
  "ges_tap_interval_on_keyboard",
  "ges_two_finger_tap_duration",
  "gesture_fm",
  "gesture_reader",
  "highlight_dialog_position",
  "highlight_long_hold_threshold",
  "highlight_write_into_pdf",
  "highlight_write_into_pdf_notify",
  "hyph_alg_default",
  "hyph_alg_fallback",
  "ignore_hold_corners",
  "last_migration_date",
  "metric_length",
  "night_full_refresh_count",
  "night_refresh_rate_1",
  "night_refresh_rate_2",
  "night_refresh_rate_3",
  "no_refresh_on_second_chapter_page",
  "notification_sources_to_show_mask",
  "ota_channel",
  "ota_server",
  "page_turns_tap_zone_backward_size_ratio",
  "refresh_on_chapter_boundaries",
  "refresh_on_pages_with_images",
  "refresh_rate_1",
  "refresh_rate_2",
  "refresh_rate_3",
  "save_document",
  "screensaver_background",
  "screensaver_no_background",
  "screensaver_white_background",
  "virtual_keyboard_enabled",
  "wifi_disable_action",
  "wifi_was_on",
  "zoom_factor",
  "zoom_mode",
}) do
  G_reader_settings:delete(key)
end
G_named_settings = require("named_settings")

-- Should check DEBUG option in arg and turn on DEBUG before loading other
-- modules, otherwise DEBUG in some modules may not be printed.
local dbg = require("dbg")
if G_reader_settings:isTrue("debug") then
  dbg:turnOn()
  if G_reader_settings:isTrue("debug_verbose") then
    dbg:setVerbose(true)
  end
else
  -- Disable logger after dbg takes effect, dbg sets the log level.
  if not G_defaults:isTrue("DEV_MODE") then
    local logger = require("logger")
    logger:setLevel(logger.levels.err)
  end
end

-- Apply the JIT opt tweaks ASAP when the C BB is disabled,
-- because we want to avoid the jit.flush() from bb:enableCBB,
-- which only makes the mcode allocation issues worse on Android...
local is_cbb_enabled = G_reader_settings:nilOrFalse("dev_no_c_blitter")
if not is_cbb_enabled then
  jit.opt.start("loopunroll=45")
end

local lang_locale = G_reader_settings:readStr("language")
-- Allow quick switching to Arabic for testing RTL/UI mirroring
if os.getenv("KO_RTL") then
  lang_locale = "ar"
end
local gettext = require("gettext")
if lang_locale then
  gettext.changeLang(lang_locale)
end

-- Try to turn the C blitter on/off, and synchronize setting so that UI config reflects real state
local bb = require("ffi/blitbuffer")
bb:setUseCBB(is_cbb_enabled)
is_cbb_enabled = bb:enableCBB(G_reader_settings:nilOrFalse("dev_no_c_blitter"))
G_reader_settings:save("dev_no_c_blitter", not is_cbb_enabled)

-- Option parsing:
local longopts = {
  debug = "d",
  verbose = "v",
  profile = "p",
  help = "h",
}

local function showusage()
  print("usage: ./reader.lua [OPTION] ... path")
  print("Read all the books on your E-Ink reader")
  print("")
  print("-d               start in debug mode")
  print("-v               debug in verbose mode")
  print("-p               enable Lua code profiling")
  print("-h               show this usage help")
  print("")
  print("If you give the name of a directory instead of a file path, a file")
  print("chooser will show up and let you select a file")
  print("")
  print("If you don't pass any path, the File Manager will be opened")
  print("")
  print("This software is licensed under the AGPLv3.")
  print("See http://github.com/koreader/koreader for more info.")
end

local function getPathFromURI(str)
  local hexToChar = function(x)
    return string.char(tonumber(x, 16))
  end

  local unescape = function(url)
    return url:gsub("%%(%x%x)", hexToChar)
  end

  local prefix = "file://"
  if str:sub(1, #prefix) ~= prefix then
    return str
  end
  return unescape(str):sub(#prefix + 1)
end

local lfs = require("libs/libkoreader-lfs")
local file
local directory
local Profiler = nil
local ARGV = arg
local argidx = 1
while argidx <= #ARGV do
  local arg = ARGV[argidx]
  argidx = argidx + 1
  if arg == "--" then
    break
  end
  -- parse longopts
  if arg:sub(1, 2) == "--" then
    local opt = longopts[arg:sub(3)]
    if opt ~= nil then
      arg = "-" .. opt
    end
  end
  -- code for each option
  if arg == "-h" then
    return showusage()
  elseif arg == "-d" then
    -- Still allows command line flags explicitly setting the log level.
    -- The flag should only take effect for developers.
    dbg:turnOn()
  elseif arg == "-v" then
    dbg:setVerbose(true)
  elseif arg == "-p" then
    Profiler = require("jit.p")
    Profiler.start("la")
  else
    -- not a recognized option, should be a filename or directory
    local sanitized_path = getPathFromURI(arg)
    local mode = lfs.attributes(sanitized_path, "mode")
    if mode == "file" then
      file = sanitized_path
    elseif mode == "directory" or mode == "link" then
      directory = sanitized_path
    end
    break
  end
end

-- Setup device
local Device = require("device")

-- Document renderers canvas
local CanvasContext = require("document/canvascontext")
CanvasContext:init(Device)

-- Update the version log file if there was an update or the device has changed
Version:updateVersionLog(Device.model)

-- UI mirroring for RTL languages, and text shaping configuration
local Bidi = require("ui/bidi")
Bidi.setup(lang_locale)
-- Avoid loading UIManager and widgets before here, as they may
-- cache Bidi mirroring settings. Check that with:
-- for name, _ in pairs(package.loaded) do print(name) end

-- User fonts override
local fontmap = G_reader_settings:readTable("fontmap")
if fontmap ~= nil then
  local Font = require("ui/font")
  for k, v in pairs(fontmap) do
    Font.fontmap[k] = v
  end
end

local UIManager = require("ui/uimanager")

require("background_jobs") -- Inject must-have background jobs.
require("docsettings").cleanHashLocationIfEmpty()

DataStorage:showStorageWarningIfNeeded()

-- Inform once about color rendering on newly supported devices
-- (there are some android devices that may not have a color screen,
-- and we are not (yet?) able to guess that fact)
if Device:hasColorScreen() and not G_reader_settings:has("color_rendering") then
  -- enable it to prevent further display of this message
  G_reader_settings:makeTrue("color_rendering")
  local InfoMessage = require("ui/widget/infomessage")
  UIManager:show(InfoMessage:new({
    text = gettext(
      "Documents will be rendered in color on this device.\nIf your device is grayscale, you can disable color rendering in the screen sub-menu for reduced memory usage."
    ),
  }))
end

-- Conversely, if color is enabled on a Grayscale screen (e.g., after importing settings from a color device), warn that it'll break stuff and adversely affect performance.
if
  G_reader_settings:isTrue("color_rendering") and not Device:hasColorScreen()
then
  local ConfirmBox = require("ui/widget/confirmbox")
  UIManager:show(ConfirmBox:new({
    text = gettext(
      "Color rendering is mistakenly enabled on your grayscale device.\nThis will subtly break some features, and adversely affect performance."
    ),
    cancel_text = gettext("Ignore"),
    cancel_callback = function()
      return
    end,
    ok_text = gettext("Disable"),
    ok_callback = function()
      local Event = require("ui/event")
      G_reader_settings:delete("color_rendering")
      CanvasContext:setColorRenderingEnabled(false)
      UIManager:broadcastEvent(Event:new("ColorRenderingUpdate"))
    end,
  }))
end

-- Get which file to start with
local last_file = G_reader_settings:readStr("lastfile")
local start_with = G_reader_settings:readStr("start_with", "filemanager")

-- Helpers
local function retryLastFile()
  local ConfirmBox = require("ui/widget/confirmbox")
  return ConfirmBox:new({
    text = gettext(
      "Cannot open last file.\nThis could be because it was deleted or because external storage is still being mounted.\nDo you want to retry?"
    ),
    ok_callback = function()
      if lfs.attributes(last_file, "mode") ~= "file" then
        UIManager:show(retryLastFile())
      end
    end,
    cancel_callback = function()
      start_with = "filemanager"
    end,
  })
end

-- Start app
if file then
  local ReaderUI = require("apps/reader/readerui")
  ReaderUI:showReader(file)
elseif directory then
  local FileManager = require("apps/filemanager/filemanager")
  FileManager:showFiles(directory)
else
  local QuickStart = require("ui/quickstart")
  if not QuickStart:isShown() then
    start_with = "last"
    last_file = QuickStart:getQuickStart()
  end

  if
    start_with == "last"
    and last_file
    and lfs.attributes(last_file, "mode") ~= "file"
  then
    UIManager:show(retryLastFile())
    -- We'll want to return from this without actually quitting,
    -- so this is a slightly mangled UIManager:run() call to coerce the main loop into submission...
    -- We'll call :run properly in either of the following branches once returning.
    UIManager:runOnce()
  end
  if start_with == "last" and last_file then
    local ReaderUI = require("apps/reader/readerui")
    -- Instantiate RD
    ReaderUI:showReader(last_file)
  else
    local FileManager = require("apps/filemanager/filemanager")
    -- Instantiate FM
    FileManager:showFiles(G_named_settings.home_dir())
    -- Always open FM modules on top of filemanager, so closing 'em doesn't result in an exit
    -- because of an empty widget stack, and so they can interact with the FM instance as expected.
    if start_with == "history" then
      FileManager.instance.history:onShowHist()
    elseif start_with == "favorites" then
      FileManager.instance.collections:onShowColl()
    elseif start_with == "folder_shortcuts" then
      FileManager.instance.folder_shortcuts:onShowFolderShortcutsDialog()
    end
  end
end
local exit_code = UIManager:run()

-- Exit
local function exitReader()
  -- Shutdown hardware abstraction (it'll also flush G_reader_settings to disk)
  Device:exit()

  if Profiler then
    Profiler.stop()
  end

  if type(exit_code) == "number" then
    return exit_code
  end
  return true
end

local reader_retval = exitReader()

-- Close the Lua state on exit
os.exit(reader_retval, true)
