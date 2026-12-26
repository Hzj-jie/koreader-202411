local BD = require("ui/bidi")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Event = require("ui/event")
local FfiUtil = require("ffi/util")
local KeyValuePage = require("ui/widget/keyvaluepage")
local Menu = require("ui/widget/menu")
local Notification = require("ui/widget/notification")
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local Version = require("version")
local dbg = require("dbg")
local dump = require("dump")
local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local C_ = gettext.pgettext
local T = FfiUtil.template

local common_info = {}

-- main tab

if
  not G_defaults:isTrue("DISABLE_OTA_UPDATE")
  and Device:hasNetwork()
  and (Device:isKindle() or Device:isKobo())
then
  assert(lfs.attributes("./ko_update.sh", "mode") == "file")
  common_info.ota_update = {
    text = C_("Application update | Menu", "Update"),
    callback = function()
      require("ui/updater"):update()
    end,
  }
end

common_info.help = {
  text = gettext("Help"),
}
if Device:hasKeyboard() then
  common_info.keyboard_shortcuts = {
    text = gettext("Keyboard shortcuts"),
    callback = function()
      local kv_pairs = {}
      for k, v in UIManager:keyEvents() do
        table.insert(kv_pairs, {
          k,
          dump(v[1])
            :gsub("%s+", "")
            :gsub('"', "")
            :gsub("%[%d+%]=", "")
            :gsub(",}", "}")
            :gsub(",", ", ")
            :gsub("^{", "")
            :gsub("}$", ""),
        })
      end
      UIManager:show(KeyValuePage:new({
        title = gettext("Keyboard shortcuts"),
        kv_pairs = kv_pairs,
      }))
    end,
  }
end
if G_defaults:isTrue("DEV_MODE") then
  common_info.common_log_files = {
    -- Need l11n
    text = gettext("Common log files"),
    sub_item_table = {},
  }
  for _, file in ipairs({
    "batterystat.log",
    "crash.log",
    "crash.prev.log",
  }) do
    local fullpath =
      FfiUtil.realpath(DataStorage:getFullDataDir() .. "/" .. file)
    table.insert(common_info.common_log_files.sub_item_table, {
      text = file,
      enabled_func = function()
        return fullpath ~= nil and lfs.attributes(fullpath, "mode") == "file"
      end,
      callback = function()
        require("apps/reader/readerui"):showReader(fullpath)
      end,
    })
  end

  common_info.advanced_settings =
    require("ui/elements/advanced_settings_menu_table")
  common_info.developer_options = require("ui/elements/dev_opt_menu_table")
end

common_info.quickstart_guide = {
  text = gettext("Quickstart guide"),
  callback = function()
    require("apps/reader/readerui"):showReader(
      require("ui/quickstart"):getQuickStart()
    )
  end,
}
common_info.search_menu = {
  text = gettext("Menu search"),
  callback = function()
    UIManager:broadcastEvent(Event:new("ShowMenuSearch"))
  end,
  keep_menu_open = true,
}
common_info.report_bug = {
  text_func = function()
    local label = gettext("Report a bug")
    if G_reader_settings:isTrue("debug_verbose") then
      label = label .. " " .. gettext("(verbose logging is enabled)")
    end
    return label
  end,
  keep_menu_open = true,
  callback = function(menu)
    local log_path =
      string.format("%s/%s", DataStorage:getDataDir(), "crash.log")
    local common_msg = T(
      gettext(
        "Please report bugs to \nhttps://github.com/koreader/koreader/issues\n\nVersion:\n%1\n\nDetected device:\n%2"
      ),
      Version:getCurrentRevision(),
      Device:info()
    ):gsub("koreader/koreader", "Hzj-jie/koreader-202411")
    local log_msg = T(
      gettext(
        "Verbose logs will make our investigations easier. If possible, try to reproduce the issue while it's enabled, and attach %1 to your bug report."
      ),
      log_path
    )

    if Device:isAndroid() then
      local android = require("android")
      android.dumpLogs()
    end

    local msg
    if lfs.attributes(log_path, "mode") == "file" then
      msg = string.format("%s\n\n%s", common_msg, log_msg)
    else
      msg = common_msg
    end
    UIManager:show(ConfirmBox:new({
      text = msg,
      icon = "notice-info",
      no_ok_button = true,
      other_buttons_first = true,
      other_buttons = {
        {
          {
            text = G_reader_settings:isTrue("debug_verbose") and gettext(
              "Disable verbose logging"
            ) or gettext("Enable verbose logging"),
            callback = function()
              -- Flip verbose logging on dismissal
              -- Unlike in the dev options, we flip everything at once.
              if G_reader_settings:isTrue("debug_verbose") then
                dbg:setVerbose(false)
                dbg:turnOff()
                G_reader_settings:makeFalse("debug_verbose")
                G_reader_settings:makeFalse("debug")
                Notification:notify(gettext("Verbose logging disabled"))
              else
                dbg:turnOn()
                dbg:setVerbose(true)
                G_reader_settings:makeTrue("debug")
                G_reader_settings:makeTrue("debug_verbose")
                Notification:notify(gettext("Verbose logging enabled"))
              end
              menu:updateItems()
              -- Also unlike the dev options, explicitly ask for a restart,
              -- to make sure framebuffer pulls in a logger.dbg ref that doesn't point to noop on init ;).
              UIManager:askForRestart()
            end,
          },
        },
      },
    }))
  end,
}
common_info.about = {
  -- Concatenation to avoid changing translations.
  text = gettext("About")
    .. " - "
    .. T(gettext("Version: %1"), Version:getShortVersion()),
  keep_menu_open = true,
  callback = function()
    local current_rev = Version:getCurrentRevision()
    local uncached_rev = Version:getUncachedCurrentRevision()
    local version_mismatch = uncached_rev ~= current_rev
    UIManager:show(ConfirmBox:new({
      width = version_mismatch and Device.screen:getWidth() - 2 * Size.margin.default or nil,
      text = T(
        gettext(
          "KOReader %1\n\nA document viewer for E Ink devices.\n\n"
            .. "Licensed under Affero GPL v3. All dependencies are free software.\n\n"
            .. "http://koreader.rocks"
        ),
        BD.ltr(current_rev)
      ):gsub("koreader.rocks", "github.com/Hzj-jie/koreader-202411")
        .. (
          version_mismatch
            and "\n\n" .. T(
              gettext(
                "Running version may not match source code version %1.\n"
                  .. "Please consider restarting KOReader at the ealiest convenience."
              ),
              uncached_rev
            )
          or ""
        ),
      icon = "koreader",
      no_ok_button = not (version_mismatch and Device:canRestart()),
      ok_text = gettext("Restart KOReader"),
      ok_callback = function()
        UIManager:broadcastEvent("Restart")
      end,
      other_buttons_first = true,
      other_buttons = {
        {
          {
            text = gettext("Binary versions"),
            callback = function()
              UIManager:show(Menu:new({
                title = gettext("Binary versions"),
                item_table = require("binary_versions"):getMenuItems(),
                is_borderless = true,
                is_popout = false,
                title_bar_fm_style = true,
                multilines_show_more_text = true,
              }))
            end,
          },
        },
      },
    }))
  end,
}

if Device:canRestart() then
  assert(lfs.attributes("./tools/run_benchmark.sh", "mode") == "file")
  common_info.lua_benchmark = {
    text = gettext("Lua vs LuaJIT benchmark"),
    callback = function()
      UIManager:show(ConfirmBox:new({
        text = gettext(
          "KOReader will restart to run the Lua vs LuaJIT benchmark (this can take several minutes on slower devices) and reopen automatically afterward.\n\nStart benchmark now?"
        ),
        ok_text = gettext("Benchmark"),
        ok_callback = function()
          UIManager:broadcastEvent(Event:new("Restart", 90))
        end,
      }))
    end,
  }
end

return common_info
