local BD = require("ui/bidi")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local Screen = require("device").screen
local gettext = require("gettext")

local Screenshoter = {
  prefix = "Screenshot",
  default_dir = DataStorage:getFullDataDir() .. "/screenshots",
}

function Screenshoter:getScreenshotDir()
  local screenshot_dir = G_reader_settings:read("screenshot_dir")
  return screenshot_dir and screenshot_dir:gsub("/$", "") or self.default_dir
end

function Screenshoter:screenshot(screenshot_name, caller_callback)
  local reader_ui = require("apps/reader/readerui").instance
  local FileManager = require("apps/filemanager/filemanager")
  if not screenshot_name then
    screenshot_name = os.date(
      self:getScreenshotDir()
        .. "/"
        .. (reader_ui and "Reader" or (FileManager.instance and "FileManager" or self.prefix))
        .. "_%Y-%m-%d_%H%M%S.png"
    )
  end
  Screen:shot(screenshot_name)
  local file = reader_ui and reader_ui.document and reader_ui.document.file -- currently opened book
  local dialog
  local buttons = {
    {
      {
        text = gettext("Delete"),
        callback = function()
          os.remove(screenshot_name)
          dialog:onExit()
        end,
      },
      {
        text = gettext("Set as book cover"),
        enabled = file and true or false,
        callback = function()
          reader_ui.bookinfo:setCustomCoverFromImage(file, screenshot_name)
          os.remove(screenshot_name)
          dialog:onExit()
        end,
      },
    },
    {
      {
        text = gettext("View"),
        callback = function()
          local ImageViewer = require("ui/widget/imageviewer")
          local image_viewer = ImageViewer:new({
            file = screenshot_name,
            modal = true,
            with_title_bar = false,
            buttons_visible = true,
          })
          dialog:showWidget(image_viewer)
        end,
      },
      {
        text = gettext("Set as wallpaper"),
        callback = function()
          G_reader_settings:save("screensaver_type", "image_file")
          G_reader_settings:save("screensaver_image", screenshot_name)
          dialog:onExit()
        end,
      },
    },
  }
  dialog = ButtonDialog:new({
    title = gettext("Screenshot saved to:") .. "\n\n" .. BD.filepath(
      screenshot_name
    ) .. "\n",
    modal = true,
    buttons = buttons,
    tap_close_callback = function()
      if caller_callback then
        caller_callback()
      end
      local fm = FileManager.instance
      local current_path = fm and fm.file_chooser and fm.file_chooser.path
      if
        current_path and current_path .. "/" == screenshot_name:match(".*/")
      then
        fm.file_chooser:refreshPath()
      end
    end,
  })
  UIManager:show(dialog)
  -- trigger full refresh
  UIManager:scheduleRefresh("full")
  return true
end

function Screenshoter:chooseFolder()
  local title_header = gettext("Current screenshot folder:")
  local current_path = G_reader_settings:read("screenshot_dir")
  local default_path = self.default_dir
  local caller_callback = function(path)
    G_reader_settings:save("screenshot_dir", path)
  end
  filemanagerutil.showChooseDialog(
    title_header,
    caller_callback,
    current_path,
    default_path
  )
end

return Screenshoter
