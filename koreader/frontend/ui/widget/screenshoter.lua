local BD = require("ui/bidi")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local Screen = require("device").screen
local gettext = require("gettext")

local Screenshoter = InputContainer:extend({
  prefix = "Screenshot",
  default_dir = DataStorage:getFullDataDir() .. "/screenshots",
})

function Screenshoter:_updateSwipeDiagonal()
  if self.ges_events and self.ges_events.SwipeDiagonal then
    local diagonal = math.sqrt(Screen:getWidth() ^ 2 + Screen:getHeight() ^ 2)
    self.ges_events.SwipeDiagonal[1].scale = {
      diagonal - Screen:scaleBySize(200),
      diagonal,
    }
  end
end

Screenshoter.onScreenResize = Screenshoter._updateSwipeDiagonal
Screenshoter.onSetDimensions = Screenshoter._updateSwipeDiagonal

function Screenshoter:init()
  self:registerKeyEvents()
  if not Device:isTouchDevice() then
    return
  end

  self.ges_events = {
    TapDiagonal = {
      GestureRange:new({
        ges = "two_finger_tap",
        rate = 1.0,
      }),
    },
    SwipeDiagonal = {
      GestureRange:new({
        ges = "swipe",
        rate = 1.0,
      }),
    },
  }
  self:_updateSwipeDiagonal()
end

function Screenshoter:getScreenshotDir()
  local screenshot_dir = G_reader_settings:read("screenshot_dir")
  return screenshot_dir and screenshot_dir:gsub("/$", "") or self.default_dir
end

function Screenshoter:onScreenshot(screenshot_name, caller_callback)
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

function Screenshoter:onKeyPressShoot()
  return self:onScreenshot()
end

function Screenshoter:onTapDiagonal()
  local top = UIManager:getTopmostVisibleWidget()
  if top and top.onTapDiagonal then
    return top:onTapDiagonal()
  end
  return self:onScreenshot()
end

function Screenshoter:onSwipeDiagonal()
  return self:onScreenshot()
end

function Screenshoter:registerKeyEvents()
  if Device:hasKeyboard() then
    self.key_events.KeyPressShoot = {
      { "Alt", "Shift", "G" }, -- same as stock Kindle firmware
    }
  elseif Device:hasScreenKB() then
    -- kindle 4 case: same as stock firmware.
    self.key_events.KeyPressShoot = {
      { "ScreenKB", "Menu" },
    }
    -- unable to add other non-touch devices as simultaneous key presses won't work without modifiers
  else
    self.key_events.KeyPressShoot = nil
  end
end

Screenshoter.onPhysicalKeyboardConnected = Screenshoter.registerKeyEvents
Screenshoter.onPhysicalKeyboardDisconnected = Screenshoter.registerKeyEvents

return Screenshoter
