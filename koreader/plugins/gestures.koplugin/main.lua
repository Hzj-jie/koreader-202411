local BD = require("ui/bidi")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local FFIUtil = require("ffi/util")
local Geom = require("ui/geometry")
local GestureDetector = require("device/gesturedetector")
local GestureRange = require("ui/gesturerange")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local Screen = require("device").screen
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local T = FFIUtil.template
local gettext = require("gettext")
local time = require("ui/time")
local C_ = gettext.pgettext

if not Device:isTouchDevice() then
  return { disabled = true }
end

local Gestures = WidgetContainer:extend({
  name = "gestures",
  settings_data = nil,
  gestures = nil,
  defaults = nil,
  custom_multiswipes = nil,
  updated = false,
})
local gestures_path =
  FFIUtil.joinPath(DataStorage:getSettingsDir(), "gestures.lua")
local active_instances = {}
local gestures_hijacker = {}
local handling_gesture = false

local gestures_list = {
  tap_top_left_corner = gettext("Top left"),
  tap_top_right_corner = gettext("Top right"),
  tap_left_bottom_corner = gettext("Bottom left"),
  tap_right_bottom_corner = gettext("Bottom right"),
  hold_top_left_corner = gettext("Top left"),
  hold_top_right_corner = gettext("Top right"),
  hold_bottom_left_corner = gettext("Bottom left"),
  hold_bottom_right_corner = gettext("Bottom right"),
  one_finger_swipe_left_edge_down = gettext("Left edge down"),
  one_finger_swipe_left_edge_up = gettext("Left edge up"),
  one_finger_swipe_right_edge_down = gettext("Right edge down"),
  one_finger_swipe_right_edge_up = gettext("Right edge up"),
  one_finger_swipe_top_edge_right = gettext("Top edge right"),
  one_finger_swipe_top_edge_left = gettext("Top edge left"),
  one_finger_swipe_bottom_edge_right = gettext("Bottom edge right"),
  one_finger_swipe_bottom_edge_left = gettext("Bottom edge left"),
  double_tap_left_side = gettext("Left side"),
  double_tap_right_side = gettext("Right side"),
  double_tap_top_left_corner = gettext("Top left"),
  double_tap_top_right_corner = gettext("Top right"),
  double_tap_bottom_left_corner = gettext("Bottom left"),
  double_tap_bottom_right_corner = gettext("Bottom right"),
  two_finger_tap_top_left_corner = gettext("Top left"),
  two_finger_tap_top_right_corner = gettext("Top right"),
  two_finger_tap_bottom_left_corner = gettext("Bottom left"),
  two_finger_tap_bottom_right_corner = gettext("Bottom right"),
  two_finger_tap_diagonal = gettext("Diagonal"),
  long_diagonal_swipe = gettext("Long diagonal swipe"),
  short_diagonal_swipe = gettext("Short diagonal swipe"),
  two_finger_swipe_east = "⇒",
  two_finger_swipe_west = "⇐",
  two_finger_swipe_south = "⇓",
  two_finger_swipe_north = "⇑",
  two_finger_swipe_northeast = "⇗",
  two_finger_swipe_northwest = "⇖",
  two_finger_swipe_southeast = "⇘",
  two_finger_swipe_southwest = "⇙",
  spread_gesture = gettext("Spread"),
  pinch_gesture = gettext("Pinch"),
  rotate_cw = gettext("Rotate clockwise ⤸ 90°"),
  rotate_ccw = gettext("Rotate counterclockwise ⤹ 90°"),
  multiswipe_west_east = "⬅ ➡",
  multiswipe_east_west = "➡ ⬅",
  multiswipe_north_east = "⬆ ➡",
  multiswipe_north_west = "⬆ ⬅",
  multiswipe_north_south = "⬆ ⬇",
  multiswipe_east_north = "➡ ⬆",
  multiswipe_west_north = "⬅ ⬆",
  multiswipe_east_south = "➡ ⬇",
  multiswipe_south_north = "⬇ ⬆",
  multiswipe_south_east = "⬇ ➡",
  multiswipe_south_west = "⬇ ⬅",
  multiswipe_west_south = "⬅ ⬇",
  multiswipe_north_south_north = "⬆ ⬇ ⬆",
  multiswipe_south_north_south = "⬇ ⬆ ⬇",
  multiswipe_west_east_west = "⬅ ➡ ⬅",
  multiswipe_east_west_east = "➡ ⬅ ➡",
  multiswipe_south_west_north = "⬇ ⬅ ⬆",
  multiswipe_north_east_south = "⬆ ➡ ⬇",
  multiswipe_north_west_south = "⬆ ⬅ ⬇",
  multiswipe_west_south_east = "⬅ ⬇ ➡",
  multiswipe_west_north_east = "⬅ ⬆ ➡",
  multiswipe_east_south_west = "➡ ⬇ ⬅",
  multiswipe_east_north_west = "➡ ⬆ ⬅",
  multiswipe_south_east_north = "⬇ ➡ ⬆",
  multiswipe_east_north_west_east = "➡ ⬆ ⬅ ➡",
  multiswipe_south_east_north_south = "⬇ ➡ ⬆ ⬇",
  multiswipe_east_south_west_north = "➡ ⬇ ⬅ ⬆",
  multiswipe_west_south_east_north = "⬅ ⬇ ➡ ⬆",
  multiswipe_south_east_north_west = "⬇ ➡ ⬆ ⬅",
  multiswipe_south_west_north_east = "⬇ ⬅ ⬆ ➡",
  multiswipe_southeast_northeast = "⬊ ⬈",
  multiswipe_northeast_southeast = "⬈ ⬊",
  multiswipe_northwest_southwest_northwest = "⬉ ⬋ ⬉",
  multiswipe_southeast_southwest_northwest = "⬊ ⬋ ⬉",
  multiswipe_southeast_northeast_northwest = "⬊ ⬈ ⬉",
}

local multiswipes_info_text = gettext(
  [[
Multiswipes allow you to perform complex gestures built up out of multiple swipe directions, never losing touch with the screen.

These advanced gestures consist of either straight swipes or diagonal swipes. To ensure accuracy, they can't be mixed.]]
)

-- If the gesture contains "toggle_touch_input" or "touch_input_on" actions, or is set "Always active" manually,
-- mark it "always active" to make sure that InputContainer won't block it after the IgnoreTouchInput Event.
function Gestures:isGestureAlwaysActive(ges, multiswipe_directions)
  -- Handle multiswipes properly
  -- NOTE: This is a bit clunky, as ges comes from the list of registered touch zones,
  --     while multiswipe_directions comes from the actual input event.
  --     Alas, all our multiswipe gestures are handled by a single "multiswipe" zone.
  if self.multiswipes_enabled then
    if ges == "multiswipe" and multiswipe_directions then
      ges = "multiswipe_" .. self:safeMultiswipeName(multiswipe_directions)
    end
  end

  local gest = self.gestures[ges]
  return gest
    and (
      gest.toggle_touch_input
      or gest.touch_input_on
      or (gest.settings and gest.settings.always_active)
    )
end

function Gestures:init()
  local defaults_path = FFIUtil.joinPath(self.path, "defaults.lua")
  if not lfs.attributes(gestures_path, "mode") then
    FFIUtil.copyFile(defaults_path, gestures_path)
  end
  self.ignore_hold_corners = G_reader_settings:isTrue("ignore_hold_corners")
  self.multiswipes_enabled = G_reader_settings:isTrue("multiswipes_enabled")
  self.is_docless = self.ui == nil or self.ui.document == nil
  self.ges_mode = self.is_docless and "gesture_fm" or "gesture_reader"
  self.defaults = LuaSettings:open(defaults_path).data[self.ges_mode]
  if not self.settings_data then
    self.settings_data = LuaSettings:open(gestures_path)
  end
  if type(self.settings_data.data) ~= "table" then
    self.settings_data.data = {}
  end
  for key, value in pairs(self.settings_data.data) do
    if type(value) ~= "table" then
      self.settings_data.data[key] = nil
    end
  end
  self.settings_data.data[self.ges_mode] = self.settings_data.data[self.ges_mode]
    or util.tableDeepCopy(self.defaults)
  self.settings_data.data["custom_multiswipes"] = self.settings_data.data["custom_multiswipes"]
    or {}
  self.gestures = self.settings_data.data[self.ges_mode]
  self.custom_multiswipes = self.settings_data.data["custom_multiswipes"]

  -- Empty gesture tables ("Nothing") previously migrated/stored are no longer distinct from Pass through (nil).
  for k, action_list in pairs(self.gestures) do
    if
      type(action_list) ~= "table" or Dispatcher:_itemsCount(action_list) == 0
    then
      self.gestures[k] = nil
      self.updated = true
    end
  end

  -- Some of these defaults need to be reversed in RTL mirrored UI,
  -- and as we set them in the saved gestures, we need to reset them
  -- to the defaults in case of UI language's direction change.
  local mirrored_if_rtl = {
    tap_top_left_corner = "tap_top_right_corner",
    tap_right_bottom_corner = "tap_left_bottom_corner",
    double_tap_left_side = "double_tap_right_side",
  }

  local is_rtl = BD.mirroredUILayout()
  if is_rtl then
    for k, v in pairs(mirrored_if_rtl) do
      self.defaults[k], self.defaults[v] = self.defaults[v], self.defaults[k]
    end
  end
  -- We remember the last UI direction gestures were made on. If it changes,
  -- reset the mirrored_if_rtl ones to the default for the new direction.
  local ges_dir_setting = self.ges_mode .. "ui_lang_direction_rtl"
  local prev_lang_dir_rtl = G_reader_settings:isTrue(ges_dir_setting)
  if
    (is_rtl and not prev_lang_dir_rtl) or (not is_rtl and prev_lang_dir_rtl)
  then
    local reset = false
    for k, v in pairs(mirrored_if_rtl) do
      -- We only replace them if they are still the other direction's default.
      -- If not, the user has changed them: let him deal with setting new ones if needed.
      if util.tableEquals(self.gestures[k], self.defaults[v]) then
        self.gestures[k] = self.defaults[k]
        reset = true
      end
      if util.tableEquals(self.gestures[v], self.defaults[k]) then
        self.gestures[v] = self.defaults[v]
        reset = true
      end
    end
    if reset then
      self.updated = true
      logger.info(
        "UI language direction changed: resetting some gestures to direction default"
      )
    end
    G_reader_settings:flipNilOrFalse(ges_dir_setting)
  end

  local migration_key = "gestures_screenshot_defaults_migrated_"
    .. self.ges_mode
  if not G_reader_settings:isTrue(migration_key) then
    for _, key in ipairs({ "two_finger_tap_diagonal", "long_diagonal_swipe" }) do
      if self.gestures[key] == nil and self.defaults[key] ~= nil then
        self.gestures[key] = util.tableDeepCopy(self.defaults[key])
        self.updated = true
      end
    end
    G_reader_settings:makeTrue(migration_key)
  end

  self.ui.menu:registerToMainMenu(self)
  Dispatcher:init()
  self:initGesture()
  table.insert(active_instances, self)
  UIManager:registerUserInputHijacker(gestures_hijacker)
  -- Overload InputContainer's stub to allow it to recognize "always active" gestures
  InputContainer.isGestureAlwaysActive = function(
    _this,
    ges,
    multiswipe_directions
  )
    return self:isGestureAlwaysActive(ges, multiswipe_directions)
  end
end

function Gestures:onClose()
  for i = #active_instances, 1, -1 do
    if active_instances[i] == self then
      table.remove(active_instances, i)
    end
  end
  local remaining = active_instances[#active_instances]
  if remaining then
    InputContainer.isGestureAlwaysActive = function(
      _this,
      ges,
      multiswipe_directions
    )
      return remaining:isGestureAlwaysActive(ges, multiswipe_directions)
    end
  else
    UIManager:unregisterUserInputHijacker(gestures_hijacker)
    -- Restore the stub implementation on teardown, to avoid pinning a stale instance of ourselves
    InputContainer.isGestureAlwaysActive = InputContainer._isGestureAlwaysActive
  end
end

function Gestures:gestureTitleFunc(ges)
  local title = gestures_list[ges] or self:friendlyMultiswipeName(ges)
  return T(
    gettext("%1   (%2)"),
    title,
    Dispatcher:menuTextFunc(self.gestures[ges])
  )
end

function Gestures:genMenu(ges)
  local sub_items = {}
  if gestures_list[ges] ~= nil then
    table.insert(sub_items, {
      text = T(
        gettext("%1 (default)"),
        Dispatcher:menuTextFunc(self.defaults[ges])
      ),
      keep_menu_open = true,
      separator = true,
      checked_func = function()
        return util.tableEquals(self.gestures[ges], self.defaults[ges])
      end,
      callback = function()
        self.gestures[ges] = util.tableDeepCopy(self.defaults[ges])
        self.updated = true
      end,
    })
  end
  table.insert(sub_items, {
    text = gettext("Pass through"),
    keep_menu_open = true,
    separator = true,
    checked_func = function()
      return self.gestures[ges] == nil
    end,
    callback = function()
      self.gestures[ges] = nil
      self.updated = true
    end,
  })
  Dispatcher:addSubMenu(self, sub_items, self.gestures, ges, false)
  table.insert(sub_items, {
    text = gettext("Anchor QuickMenu to gesture position"),
    checked_func = function()
      return self.gestures[ges] ~= nil
        and self.gestures[ges].settings ~= nil
        and self.gestures[ges].settings.anchor_quickmenu
    end,
    callback = function()
      if self.gestures[ges] then
        if self.gestures[ges].settings then
          if self.gestures[ges].settings.anchor_quickmenu then
            self.gestures[ges].settings.anchor_quickmenu = nil
            if next(self.gestures[ges].settings) == nil then
              self.gestures[ges].settings = nil
            end
          else
            self.gestures[ges].settings.anchor_quickmenu = true
          end
        else
          self.gestures[ges].settings = { ["anchor_quickmenu"] = true }
        end
        self.updated = true
      end
    end,
  })
  table.insert(sub_items, {
    text = gettext("Always active"),
    checked_func = function()
      return self.gestures[ges] ~= nil
        and self.gestures[ges].settings ~= nil
        and self.gestures[ges].settings.always_active
    end,
    callback = function()
      if self.gestures[ges] then
        if self.gestures[ges].settings then
          if self.gestures[ges].settings.always_active then
            self.gestures[ges].settings.always_active = nil
            if next(self.gestures[ges].settings) == nil then
              self.gestures[ges].settings = nil
            end
          else
            self.gestures[ges].settings.always_active = true
          end
        else
          self.gestures[ges].settings = { ["always_active"] = true }
        end
        self.updated = true
      end
    end,
  })
  return sub_items
end

function Gestures:genSubItem(ges, separator, hold_callback)
  local reader_only = {
    tap_top_left_corner = true,
    tap_top_right_corner = true,
    hold_top_left_corner = true,
  }
  local enabled_func
  if reader_only[ges] then
    enabled_func = function()
      return self.ges_mode == "gesture_reader"
    end
  end
  return {
    text_func = function()
      return self:gestureTitleFunc(ges)
    end,
    enabled_func = enabled_func,
    sub_item_table_func = function()
      return self:genMenu(ges)
    end,
    separator = separator,
    hold_callback = hold_callback,
    ignored_by_menu_search = true, -- This item is not strictly duplicated, but its subitems are.
    -- Ignoring it speeds up search.
  }
end

function Gestures:genSubItemTable(gestures)
  local sub_item_table = {}
  for _, item in ipairs(gestures) do
    table.insert(sub_item_table, self:genSubItem(item))
  end
  return sub_item_table
end

function Gestures:genMultiswipeMenu()
  local sub_item_table = {}
  -- { multiswipe name, separator }
  local multiswipe_list = {
    { "multiswipe_west_east" },
    { "multiswipe_east_west" },
    { "multiswipe_north_south" },
    { "multiswipe_south_north", true },
    { "multiswipe_north_west" },
    { "multiswipe_north_east" },
    { "multiswipe_south_west" },
    { "multiswipe_south_east" },
    { "multiswipe_east_north" },
    { "multiswipe_west_north" },
    { "multiswipe_east_south" },
    { "multiswipe_west_south", true },
    { "multiswipe_north_south_north" },
    { "multiswipe_south_north_south" },
    { "multiswipe_west_east_west" },
    { "multiswipe_east_west_east", true },
    { "multiswipe_south_west_north" },
    { "multiswipe_north_east_south" },
    { "multiswipe_north_west_south" },
    { "multiswipe_west_south_east" },
    { "multiswipe_west_north_east" },
    { "multiswipe_east_south_west" },
    { "multiswipe_east_north_west" },
    { "multiswipe_south_east_north", true },
    { "multiswipe_east_north_west_east" },
    { "multiswipe_south_east_north_south", true },
    { "multiswipe_east_south_west_north" },
    { "multiswipe_west_south_east_north" },
    { "multiswipe_south_east_north_west" },
    { "multiswipe_south_west_north_east", true },
    { "multiswipe_southeast_northeast" },
    { "multiswipe_northeast_southeast" },
    { "multiswipe_northwest_southwest_northwest" },
    { "multiswipe_southeast_southwest_northwest" },
    { "multiswipe_southeast_northeast_northwest" },
  }
  for _, item in ipairs(multiswipe_list) do
    table.insert(sub_item_table, self:genSubItem(item[1], item[2]))
  end
  return sub_item_table
end

local multiswipe_to_arrow = {
  east = "➡",
  west = "⬅",
  north = "⬆",
  south = "⬇",
  northeast = "⬈",
  northwest = "⬉",
  southeast = "⬊",
  southwest = "⬋",
}
function Gestures:friendlyMultiswipeName(multiswipe)
  return multiswipe
    :gsub("^multiswipe_?", "")
    :gsub("_", " ")
    :gsub("%S+", multiswipe_to_arrow)
end

function Gestures:safeMultiswipeName(multiswipe)
  return multiswipe:gsub(" ", "_")
end

function Gestures:multiswipeRecorder(menu)
  local multiswipe_recorder
  multiswipe_recorder = InputDialog:new({
    title = gettext("Multiswipe recorder"),
    input_hint = gettext("Make a multiswipe gesture"),
    buttons = {
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            UIManager:close(multiswipe_recorder)
          end,
        },
        {
          text = gettext("Save"),
          is_enter_default = true,
          callback = function()
            local recorded_multiswipe = multiswipe_recorder._raw_multiswipe
            if not recorded_multiswipe then
              return
            end
            logger.dbg("Multiswipe recorder detected:", recorded_multiswipe)

            if gestures_list[recorded_multiswipe] ~= nil then
              UIManager:show(InfoMessage:new({
                text = gettext("Recorded multiswipe already exists."),
                show_icon = false,
                timeout = 5,
              }))
              return
            end

            self.custom_multiswipes[recorded_multiswipe] = true
            self.updated = true
            --menu.item_table = self:genMultiswipeMenu()
            -- We need to update menu.item_table in-place for the upper
            -- menu to have it updated too
            local item_table = menu.item_table
            while #item_table > 0 do
              table.remove(item_table, #item_table)
            end
            for __, v in ipairs(self:genCustomMultiswipeSubmenu()) do
              table.insert(item_table, v)
            end
            menu:updateItems()
            UIManager:close(multiswipe_recorder)
          end,
        },
      },
    },
  })

  multiswipe_recorder.ges_events.Multiswipe = {
    GestureRange:new({
      ges = "multiswipe",
      range = Geom:new({
        x = 0,
        y = 0,
        w = Screen:getWidth(),
        h = Screen:getHeight(),
      }),
    }),
  }

  function multiswipe_recorder:onMultiswipe(arg, ges)
    multiswipe_recorder._raw_multiswipe = "multiswipe_"
      .. Gestures:safeMultiswipeName(ges.multiswipe_directions)
    multiswipe_recorder:setInputText(
      Gestures:friendlyMultiswipeName(ges.multiswipe_directions)
    )
  end

  UIManager:show(multiswipe_recorder)
end

function Gestures:genCustomMultiswipeSubmenu()
  local submenu = {
    {
      text = gettext("Multiswipe recorder"),
      keep_menu_open = true,
      callback = function(menu)
        self:multiswipeRecorder(menu)
      end,
      help_text = gettext(
        "The number of possible multiswipe gestures is theoretically infinite. With the multiswipe recorder you can easily record your own."
      ),
    },
  }
  for item in FFIUtil.orderedPairs(self.custom_multiswipes) do
    local hold_callback = function(menu)
      UIManager:show(ConfirmBox:new({
        text = T(
          gettext("Remove custom multiswipe %1?"),
          self:friendlyMultiswipeName(item)
        ),
        ok_text = gettext("Remove"),
        ok_callback = function()
          -- remove from list of custom multiswipes
          self.custom_multiswipes[item] = nil
          -- remove any settings for the muliswipe
          for _, section in ipairs({ "gesture_fm", "gesture_reader" }) do
            if self.settings_data.data[section] then
              self.settings_data.data[section][item] = nil
            end
          end
          self.updated = true

          --menu.item_table = self:genMultiswipeMenu()
          -- We need to update menu.item_table in-place for the upper
          -- menu to have it updated too
          local item_table = menu.item_table
          while #item_table > 0 do
            table.remove(item_table, #item_table)
          end
          for __, v in ipairs(self:genCustomMultiswipeSubmenu()) do
            table.insert(item_table, v)
          end
          menu:updateItems()
        end,
      }))
    end
    table.insert(submenu, self:genSubItem(item, nil, hold_callback))
  end
  return submenu
end

function Gestures:addIntervals(menu_items)
  menu_items.gesture_intervals = {
    text = gettext("Gesture intervals"),
    sub_item_table = {
      {
        text = gettext("Text selection rate"),
        keep_menu_open = true,
        callback = function()
          local default_value = G_named_settings.low_pan_rate_or_full(5.0)
          local current_value = G_reader_settings:read("hold_pan_rate")
            or default_value
          local items = SpinWidget:new({
            title_text = gettext("Text selection rate"),
            info_text = gettext([[
The rate is how often screen will be refreshed per second while selecting text.
Higher values mean faster screen updates, but also use more CPU.]]),
            width = math.floor(Screen:getWidth() * 0.75),
            value = current_value,
            value_min = 1.0,
            value_max = 60.0,
            value_step = 1,
            value_hold_step = 15,
            unit = C_("Frequency", "Hz"),
            ok_text = gettext("Set rate"),
            default_value = default_value,
            callback = function(spin)
              G_reader_settings:save("hold_pan_rate", spin.value)
              UIManager:userInput(Event:new("UpdateHoldPanRate"))
            end,
          })
          UIManager:show(items)
        end,
        separator = true,
      },
      {
        text = gettext("Tap interval"),
        keep_menu_open = true,
        callback = function()
          local items = SpinWidget:new({
            title_text = gettext("Tap interval"),
            info_text = gettext(
              [[
Any other taps made within this interval after a first tap will be considered accidental and ignored.

The interval value is in milliseconds and can range from 0 (0 seconds) to 2000 (2 seconds).]]
            ),
            width = math.floor(Screen:getWidth() * 0.75),
            value = time.to_ms(GestureDetector.ges_tap_interval),
            value_min = 0,
            value_max = 2000,
            value_step = 50,
            value_hold_step = 200,
            unit = C_("Time", "ms"),
            ok_text = gettext("Set interval"),
            default_value = GestureDetector.TAP_INTERVAL_MS,
            callback = function(spin)
              G_reader_settings:save("ges_tap_interval_ms", spin.value)
              GestureDetector.ges_tap_interval = time.ms(spin.value)
            end,
          })
          UIManager:show(items)
        end,
      },
      {
        text = gettext("Tap interval on keyboard"),
        keep_menu_open = true,
        callback = function()
          local items = SpinWidget:new({
            title_text = gettext("Tap interval on keyboard"),
            info_text = gettext(
              [[
Any other taps made within this interval after a first tap will be considered accidental and ignored.

The interval value is in milliseconds and can range from 0 (0 seconds) to 2000 (2 seconds).]]
            ),
            width = math.floor(Screen:getWidth() * 0.75),
            value = G_reader_settings:read("ges_tap_interval_on_keyboard_ms")
              or 0,
            value_min = 0,
            value_max = 2000,
            value_step = 50,
            value_hold_step = 200,
            unit = C_("Time", "ms"),
            ok_text = gettext("Set interval"),
            default_value = 0,
            callback = function(spin)
              G_reader_settings:save(
                "ges_tap_interval_on_keyboard_ms",
                spin.value,
                0
              )
            end,
          })
          UIManager:show(items)
        end,
      },
      {
        text = gettext("Double tap interval"),
        keep_menu_open = true,
        callback = function()
          local items = SpinWidget:new({
            title_text = gettext("Double tap interval"),
            info_text = gettext(
              [[
When double tap is enabled, this sets the time to wait for the second tap. A single tap will take at least this long to be detected.

The interval value is in milliseconds and can range from 100 (0.1 seconds) to 2000 (2 seconds).]]
            ),
            width = math.floor(Screen:getWidth() * 0.75),
            value = time.to_ms(GestureDetector.ges_double_tap_interval),
            value_min = 100,
            value_max = 2000,
            value_step = 100,
            value_hold_step = 500,
            unit = C_("Time", "ms"),
            ok_text = gettext("Set interval"),
            default_value = GestureDetector.DOUBLE_TAP_INTERVAL_MS,
            callback = function(spin)
              G_reader_settings:save("ges_double_tap_interval_ms", spin.value)
              GestureDetector.ges_double_tap_interval = time.ms(spin.value)
            end,
          })
          UIManager:show(items)
        end,
      },
      {
        text = gettext("Two finger tap duration"),
        keep_menu_open = true,
        callback = function()
          local items = SpinWidget:new({
            title_text = gettext("Two finger tap duration"),
            info_text = gettext(
              [[
This sets the allowed duration of any of the two fingers touch/release for the combined event to be considered a two finger tap.

The duration value is in milliseconds and can range from 100 (0.1 seconds) to 2000 (2 seconds).]]
            ),
            width = math.floor(Screen:getWidth() * 0.75),
            value = time.to_ms(GestureDetector.ges_two_finger_tap_duration),
            value_min = 100,
            value_max = 2000,
            value_step = 100,
            value_hold_step = 500,
            unit = C_("Time", "ms"),
            ok_text = gettext("Set duration"),
            default_value = GestureDetector.TWO_FINGER_TAP_DURATION_MS,
            callback = function(spin)
              G_reader_settings:save(
                "ges_two_finger_tap_duration_ms",
                spin.value
              )
              GestureDetector.ges_two_finger_tap_duration = time.ms(spin.value)
            end,
          })
          UIManager:show(items)
        end,
      },
      {
        text = gettext("Long-press interval"),
        keep_menu_open = true,
        callback = function()
          local items = SpinWidget:new({
            title_text = gettext("Long-press interval"),
            info_text = gettext(
              [[
If a touch is not released in this interval, it is considered a long-press. On document text, single word selection will then be triggered.

The interval value is in milliseconds and can range from 100 (0.1 seconds) to 2000 (2 seconds).]]
            ),
            width = math.floor(Screen:getWidth() * 0.75),
            value = time.to_ms(GestureDetector.ges_hold_interval),
            value_min = 100,
            value_max = 2000,
            value_step = 100,
            value_hold_step = 500,
            unit = C_("Time", "ms"),
            ok_text = gettext("Set interval"),
            default_value = GestureDetector.HOLD_INTERVAL_MS,
            callback = function(spin)
              G_reader_settings:save("ges_hold_interval_ms", spin.value)
              GestureDetector.ges_hold_interval = time.ms(spin.value)
            end,
          })
          UIManager:show(items)
        end,
      },
      {
        text = gettext("Swipe interval"),
        keep_menu_open = true,
        callback = function()
          local items = SpinWidget:new({
            title_text = gettext("Swipe interval"),
            info_text = gettext(
              [[
This sets the maximum delay between the start and the end of a swipe for it to be considered a swipe. Above this interval, it's considered panning.

The interval value is in milliseconds and can range from 100 (0.1 seconds) to 2000 (2 seconds).]]
            ),
            width = math.floor(Screen:getWidth() * 0.75),
            value = time.to_ms(GestureDetector.ges_swipe_interval),
            value_min = 100,
            value_max = 2000,
            value_step = 100,
            unit = C_("Time", "ms"),
            value_hold_step = 500,
            ok_text = gettext("Set interval"),
            default_value = GestureDetector.SWIPE_INTERVAL_MS,
            callback = function(spin)
              G_reader_settings:save("ges_swipe_interval_ms", spin.value)
              GestureDetector.ges_swipe_interval = time.ms(spin.value)
            end,
          })
          UIManager:show(items)
        end,
      },
    },
  }
end

function Gestures:addToMainMenu(menu_items)
  menu_items.gesture_manager = {
    text = gettext("Gesture manager"),
    sub_item_table = {
      {
        text = gettext("Turn on multiswipes"),
        checked_func = function()
          return self.multiswipes_enabled
        end,
        callback = function()
          G_reader_settings:flipNilOrFalse("multiswipes_enabled")
          self.multiswipes_enabled =
            G_reader_settings:isTrue("multiswipes_enabled")
        end,
        help_text = multiswipes_info_text,
      },
      {
        text = gettext("Multiswipes"),
        sub_item_table = self:genMultiswipeMenu(),
        enabled_func = function()
          return self.multiswipes_enabled
        end,
      },
      {
        text = gettext("Custom multiswipes"),
        sub_item_table = self:genCustomMultiswipeSubmenu(),
        enabled_func = function()
          return self.multiswipes_enabled
        end,
        separator = true,
      },
      {
        text = gettext("Tap corner"),
        sub_item_table = self:genSubItemTable({
          "tap_top_left_corner",
          "tap_top_right_corner",
          "tap_left_bottom_corner",
          "tap_right_bottom_corner",
        }),
      },
      {
        text = gettext("Long-press on corner"),
        sub_item_table = self:genSubItemTable({
          "hold_top_left_corner",
          "hold_top_right_corner",
          "hold_bottom_left_corner",
          "hold_bottom_right_corner",
        }),
      },
      {
        text = gettext("One-finger swipe"),
        sub_item_table = self:genSubItemTable({
          "long_diagonal_swipe",
          "short_diagonal_swipe",
          "one_finger_swipe_left_edge_down",
          "one_finger_swipe_left_edge_up",
          "one_finger_swipe_right_edge_down",
          "one_finger_swipe_right_edge_up",
          "one_finger_swipe_top_edge_right",
          "one_finger_swipe_top_edge_left",
          "one_finger_swipe_bottom_edge_right",
          "one_finger_swipe_bottom_edge_left",
        }),
      },
      {
        text = gettext("Double tap"),
        enabled_func = function()
          return self.ges_mode == "gesture_reader"
            and self.ui.disable_double_tap ~= true
        end,
        sub_item_table = self:genSubItemTable({
          "double_tap_left_side",
          "double_tap_right_side",
          "double_tap_top_left_corner",
          "double_tap_top_right_corner",
          "double_tap_bottom_left_corner",
          "double_tap_bottom_right_corner",
        }),
      },
    },
  }

  if Device:hasMultitouch() then
    table.insert(menu_items.gesture_manager.sub_item_table, {
      text = gettext("Two-finger tap corner"),
      sub_item_table = self:genSubItemTable({
        "two_finger_tap_top_left_corner",
        "two_finger_tap_top_right_corner",
        "two_finger_tap_bottom_left_corner",
        "two_finger_tap_bottom_right_corner",
        "two_finger_tap_diagonal",
      }),
    })
    table.insert(menu_items.gesture_manager.sub_item_table, {
      text = gettext("Two-finger swipe"),
      sub_item_table = self:genSubItemTable({
        "two_finger_swipe_east",
        "two_finger_swipe_west",
        "two_finger_swipe_south",
        "two_finger_swipe_north",
        "two_finger_swipe_northeast",
        "two_finger_swipe_northwest",
        "two_finger_swipe_southeast",
        "two_finger_swipe_southwest",
      }),
    })
    table.insert(menu_items.gesture_manager.sub_item_table, {
      text = gettext("Spread and pinch"),
      sub_item_table = self:genSubItemTable({
        "spread_gesture",
        "pinch_gesture",
      }),
    })
    table.insert(menu_items.gesture_manager.sub_item_table, {
      text = gettext("Two-finger rotation"),
      sub_item_table = self:genSubItemTable({ "rotate_cw", "rotate_ccw" }),
    })
  end

  self:addIntervals(menu_items)
end

local function matchHijackedZone(z, ges)
  if ges.ges ~= z.ges then
    return false
  end
  if z.direction and not z.direction[ges.direction] then
    return false
  end
  if z.gs_range.range and not z.gs_range.range:contains(ges.pos) then
    return false
  end
  if z.gs_range.scale then
    local scale = ges.distance or ges.span
    if
      not scale
      or z.gs_range.scale[1] > scale
      or z.gs_range.scale[2] < scale
    then
      return false
    end
  end
  return true
end

function gestures_hijacker:handleEvent(event)
  if handling_gesture or event.handler ~= "onGesture" then
    return false
  end
  local instance = active_instances[#active_instances]
  local ges = event.args[1]
  if not instance or not ges then
    return false
  end
  if ges.ges == "multiswipe" then
    for win in UIManager:topdown_windows_iter() do
      if win.widget == instance.ui then
        break
      end
      if win.widget.onMultiswipe then
        return false
      end
      if win.widget:isShownModal() then
        break
      end
    end
  end
  local touch_locked = UIManager._input_gestures_disabled
  local covered = not touch_locked and instance:isCoveredByOverlay()
  for _, z in ipairs(instance.hijacker_zones) do
    if
      (touch_locked or not z.touch_lock_only) and matchHijackedZone(z, ges)
    then
      local eligible
      if touch_locked then
        eligible =
          instance:isGestureAlwaysActive(z.id, ges.multiswipe_directions)
      elseif z.id == "multiswipe" then
        if instance.multiswipes_enabled then
          local action_list =
            instance.gestures["multiswipe_" .. instance:safeMultiswipeName(
              ges.multiswipe_directions
            )]
          eligible = action_list ~= nil
            and (not covered or Dispatcher:hasGlobalAction(action_list))
        else
          eligible = instance.multiswipes_enabled == nil and not covered
        end
      else
        local action_list = instance.gestures[z.id]
        eligible = action_list ~= nil
          and not (ges.ges == "hold" and instance.ignore_hold_corners)
          and (not covered or Dispatcher:hasGlobalAction(action_list))
      end
      if eligible and z.gs_range:match(ges) then
        handling_gesture = true
        local ok, res = pcall(function()
          if z.id == "multiswipe" then
            return instance:multiswipeAction(ges.multiswipe_directions, ges)
          end
          return instance:gestureAction(z.id, ges)
        end)
        handling_gesture = false
        if not ok then
          error(res)
        end
        if res then
          return true
        end
      end
    end
  end
  return false
end

function Gestures:isCoveredByOverlay()
  for win in UIManager:topdown_windows_iter() do
    local widget = win.widget
    if widget == self.ui then
      return false
    end
    if not widget.invisible and not widget.toast then
      return true
    end
  end
  return false
end

local function ratioZone(rect)
  return {
    ratio_x = rect.x,
    ratio_y = rect.y,
    ratio_w = rect.w,
    ratio_h = rect.h,
  }
end

local function getScreenZones()
  return {
    fullscreen = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
    left_edge = ratioZone(G_defaults:read("DSWIPE_ZONE_LEFT_EDGE")),
    right_edge = ratioZone(G_defaults:read("DSWIPE_ZONE_RIGHT_EDGE")),
    top_edge = ratioZone(G_defaults:read("DSWIPE_ZONE_TOP_EDGE")),
    bottom_edge = ratioZone(G_defaults:read("DSWIPE_ZONE_BOTTOM_EDGE")),
    top_left_corner = ratioZone(G_defaults:read("DTAP_ZONE_TOP_LEFT")),
    top_right_corner = ratioZone(G_defaults:read("DTAP_ZONE_TOP_RIGHT")),
    bottom_left_corner = ratioZone(G_defaults:read("DTAP_ZONE_BOTTOM_LEFT")),
    bottom_right_corner = ratioZone(G_defaults:read("DTAP_ZONE_BOTTOM_RIGHT")),
    left = ratioZone(G_defaults:read("DDOUBLE_TAP_ZONE_PREV_CHAPTER")),
    right = ratioZone(G_defaults:read("DDOUBLE_TAP_ZONE_NEXT_CHAPTER")),
  }
end

function Gestures:updateHijackerZones()
  local screen_dimen = Geom:new({
    x = 0,
    y = 0,
    w = Screen:getWidth(),
    h = Screen:getHeight(),
  })
  local diagonal = math.sqrt(screen_dimen.w ^ 2 + screen_dimen.h ^ 2)
  for _, z in ipairs(self.hijacker_zones) do
    z.gs_range.range = screen_dimen:copy():resize(z.screen_zone)
    if z.id == "long_diagonal_swipe" then
      z.gs_range.scale = { diagonal - Screen:scaleBySize(200), diagonal }
    end
  end
end

Gestures.onScreenResize = Gestures.updateHijackerZones
Gestures.onSetDimensions = Gestures.updateHijackerZones

function Gestures:initGesture()
  local zones = getScreenZones()
  local diag_dirs = {
    northeast = true,
    northwest = true,
    southeast = true,
    southwest = true,
  }
  local all_dirs = {
    northeast = true,
    northwest = true,
    southeast = true,
    southwest = true,
    east = true,
    west = true,
    north = true,
    south = true,
  }
  local hijacker_specs = {
    {
      id = "long_diagonal_swipe",
      ges = "swipe",
      screen_zone = zones.fullscreen,
      direction = diag_dirs,
      rate = 1.0,
    },
    {
      id = "short_diagonal_swipe",
      ges = "swipe",
      screen_zone = zones.fullscreen,
      direction = diag_dirs,
    },
    {
      id = "one_finger_swipe_left_edge_down",
      ges = "swipe",
      screen_zone = zones.left_edge,
      direction = { south = true },
    },
    {
      id = "one_finger_swipe_left_edge_up",
      ges = "swipe",
      screen_zone = zones.left_edge,
      direction = { north = true },
    },
    {
      id = "one_finger_swipe_right_edge_down",
      ges = "swipe",
      screen_zone = zones.right_edge,
      direction = { south = true },
    },
    {
      id = "one_finger_swipe_right_edge_up",
      ges = "swipe",
      screen_zone = zones.right_edge,
      direction = { north = true },
    },
    {
      id = "one_finger_swipe_top_edge_right",
      ges = "swipe",
      screen_zone = zones.top_edge,
      direction = { east = true },
    },
    {
      id = "one_finger_swipe_top_edge_left",
      ges = "swipe",
      screen_zone = zones.top_edge,
      direction = { west = true },
    },
    {
      id = "one_finger_swipe_bottom_edge_right",
      ges = "swipe",
      screen_zone = zones.bottom_edge,
      direction = { east = true },
    },
    {
      id = "one_finger_swipe_bottom_edge_left",
      ges = "swipe",
      screen_zone = zones.bottom_edge,
      direction = { west = true },
    },
    {
      id = "two_finger_tap_top_left_corner",
      ges = "two_finger_tap",
      screen_zone = zones.top_left_corner,
    },
    {
      id = "two_finger_tap_top_right_corner",
      ges = "two_finger_tap",
      screen_zone = zones.top_right_corner,
    },
    {
      id = "two_finger_tap_bottom_right_corner",
      ges = "two_finger_tap",
      screen_zone = zones.bottom_right_corner,
    },
    {
      id = "two_finger_tap_bottom_left_corner",
      ges = "two_finger_tap",
      screen_zone = zones.bottom_left_corner,
    },
    {
      id = "two_finger_tap_diagonal",
      ges = "two_finger_tap",
      screen_zone = zones.fullscreen,
      rate = 1.0,
    },
    {
      id = "two_finger_swipe_west",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { west = true },
    },
    {
      id = "two_finger_swipe_east",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { east = true },
    },
    {
      id = "two_finger_swipe_south",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { south = true },
    },
    {
      id = "two_finger_swipe_north",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { north = true },
    },
    {
      id = "two_finger_swipe_northwest",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { northwest = true },
    },
    {
      id = "two_finger_swipe_northeast",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { northeast = true },
    },
    {
      id = "two_finger_swipe_southwest",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { southwest = true },
    },
    {
      id = "two_finger_swipe_southeast",
      ges = "two_finger_swipe",
      screen_zone = zones.fullscreen,
      direction = { southeast = true },
    },
    {
      id = "spread_gesture",
      ges = "spread",
      screen_zone = zones.fullscreen,
    },
    {
      id = "pinch_gesture",
      ges = "pinch",
      screen_zone = zones.fullscreen,
    },
    {
      id = "rotate_cw",
      ges = "rotate",
      screen_zone = zones.fullscreen,
      direction = { cw = true },
    },
    {
      id = "rotate_ccw",
      ges = "rotate",
      screen_zone = zones.fullscreen,
      direction = { ccw = true },
    },
    {
      id = "multiswipe",
      ges = "multiswipe",
      screen_zone = zones.fullscreen,
      direction = all_dirs,
    },
    -- Window-stack zones kept on self.ui also need unlock evaluation when touch-locked under popups
    {
      id = "tap_top_left_corner",
      ges = "tap",
      screen_zone = zones.top_left_corner,
      touch_lock_only = true,
    },
    {
      id = "tap_top_right_corner",
      ges = "tap",
      screen_zone = zones.top_right_corner,
      touch_lock_only = true,
    },
    {
      id = "tap_right_bottom_corner",
      ges = "tap",
      screen_zone = zones.bottom_right_corner,
      touch_lock_only = true,
    },
    {
      id = "tap_left_bottom_corner",
      ges = "tap",
      screen_zone = zones.bottom_left_corner,
      touch_lock_only = true,
    },
    {
      id = "double_tap_top_left_corner",
      ges = "double_tap",
      screen_zone = zones.top_left_corner,
      touch_lock_only = true,
    },
    {
      id = "double_tap_top_right_corner",
      ges = "double_tap",
      screen_zone = zones.top_right_corner,
      touch_lock_only = true,
    },
    {
      id = "double_tap_bottom_right_corner",
      ges = "double_tap",
      screen_zone = zones.bottom_right_corner,
      touch_lock_only = true,
    },
    {
      id = "double_tap_bottom_left_corner",
      ges = "double_tap",
      screen_zone = zones.bottom_left_corner,
      touch_lock_only = true,
    },
    {
      id = "double_tap_left_side",
      ges = "double_tap",
      screen_zone = zones.left,
      touch_lock_only = true,
    },
    {
      id = "double_tap_right_side",
      ges = "double_tap",
      screen_zone = zones.right,
      touch_lock_only = true,
    },
    {
      id = "hold_top_left_corner",
      ges = "hold",
      screen_zone = zones.top_left_corner,
      touch_lock_only = true,
    },
    {
      id = "hold_top_right_corner",
      ges = "hold",
      screen_zone = zones.top_right_corner,
      touch_lock_only = true,
    },
    {
      id = "hold_bottom_right_corner",
      ges = "hold",
      screen_zone = zones.bottom_right_corner,
      touch_lock_only = true,
    },
    {
      id = "hold_bottom_left_corner",
      ges = "hold",
      screen_zone = zones.bottom_left_corner,
      touch_lock_only = true,
    },
  }
  self.hijacker_zones = {}
  for _, spec in ipairs(hijacker_specs) do
    table.insert(self.hijacker_zones, {
      id = spec.id,
      ges = spec.ges,
      screen_zone = spec.screen_zone,
      direction = spec.direction,
      touch_lock_only = spec.touch_lock_only,
      gs_range = GestureRange:new({
        ges = spec.ges,
        rate = spec.rate,
      }),
    })
  end
  self:updateHijackerZones()

  for ges, _ in pairs(gestures_list) do
    self:setupGesture(ges, zones)
  end
end

function Gestures:setupGesture(ges, zones)
  local ges_type
  local zone
  local overrides
  local direction

  local overrides_tap_corner
  local overrides_double_tap_corner
  local overrides_hold_corner
  local overrides_pan, overrides_pan_release
  local overrides_swipe_pan, overrides_swipe_pan_release
  if self.is_docless then
    overrides_tap_corner = {
      "filemanager_ext_tap",
      "filemanager_tap",
    }
  else
    overrides_tap_corner = {
      "readerfooter_tap",
      "readerconfigmenu_ext_tap",
      "readerconfigmenu_tap",
      "readermenu_ext_tap",
      "readermenu_tap",
      "tap_forward",
      "tap_backward",
    }
    overrides_double_tap_corner = {
      "double_tap_left_side",
      "double_tap_right_side",
    }
    overrides_hold_corner = {
      -- As hold corners are "ignored" by default, and we have
      -- a "Ignore hold on corners" menu item and gesture, let
      -- them have priority over word lookup and text selection.
      "readerhighlight_hold",
      "readerfooter_hold",
    }
    overrides_pan = {
      "paging_swipe",
      "rolling_swipe",
    }
    overrides_pan_release = {
      "paging_pan_release",
    }
  end

  if ges == "tap_top_left_corner" then
    ges_type = "tap"
    zone = zones.top_left_corner
    overrides = overrides_tap_corner
  elseif ges == "tap_top_right_corner" then
    ges_type = "tap"
    zone = zones.top_right_corner
    overrides = overrides_tap_corner
  elseif ges == "tap_right_bottom_corner" then
    ges_type = "tap"
    zone = zones.bottom_right_corner
    overrides = overrides_tap_corner
  elseif ges == "tap_left_bottom_corner" then
    ges_type = "tap"
    zone = zones.bottom_left_corner
    overrides = overrides_tap_corner
  elseif ges == "double_tap_left_side" then
    ges_type = "double_tap"
    zone = zones.left
  elseif ges == "double_tap_right_side" then
    ges_type = "double_tap"
    zone = zones.right
  elseif ges == "double_tap_top_left_corner" then
    ges_type = "double_tap"
    zone = zones.top_left_corner
    overrides = overrides_double_tap_corner
  elseif ges == "double_tap_top_right_corner" then
    ges_type = "double_tap"
    zone = zones.top_right_corner
    overrides = overrides_double_tap_corner
  elseif ges == "double_tap_bottom_right_corner" then
    ges_type = "double_tap"
    zone = zones.bottom_right_corner
    overrides = overrides_double_tap_corner
  elseif ges == "double_tap_bottom_left_corner" then
    ges_type = "double_tap"
    zone = zones.bottom_left_corner
    overrides = overrides_double_tap_corner
  elseif ges == "hold_top_left_corner" then
    ges_type = "hold"
    zone = zones.top_left_corner
    overrides = overrides_hold_corner
  elseif ges == "hold_top_right_corner" then
    ges_type = "hold"
    zone = zones.top_right_corner
    overrides = overrides_hold_corner
  elseif ges == "hold_bottom_right_corner" then
    ges_type = "hold"
    zone = zones.bottom_right_corner
    overrides = overrides_hold_corner
  elseif ges == "hold_bottom_left_corner" then
    ges_type = "hold"
    zone = zones.bottom_left_corner
    overrides = overrides_hold_corner
  elseif ges == "one_finger_swipe_left_edge_down" then
    ges_type = "swipe"
    zone = zones.left_edge
    direction = { south = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_left_edge_up" then
    ges_type = "swipe"
    zone = zones.left_edge
    direction = { north = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_right_edge_down" then
    ges_type = "swipe"
    zone = zones.right_edge
    direction = { south = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_right_edge_up" then
    ges_type = "swipe"
    zone = zones.right_edge
    direction = { north = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_top_edge_right" then
    ges_type = "swipe"
    zone = zones.top_edge
    direction = { east = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_top_edge_left" then
    ges_type = "swipe"
    zone = zones.top_edge
    direction = { west = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_bottom_edge_right" then
    ges_type = "swipe"
    zone = zones.bottom_edge
    direction = { east = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  elseif ges == "one_finger_swipe_bottom_edge_left" then
    ges_type = "swipe"
    zone = zones.bottom_edge
    direction = { west = true }
    overrides_swipe_pan = overrides_pan
    overrides_swipe_pan_release = overrides_pan_release
  else
    return
  end
  -- Edge swipes themselves are handled by gestures_hijacker; only keep dummy pan suppression zones on self.ui
  if ges_type == "swipe" then
    self:registerGesture(
      ges .. "_pan",
      "pan",
      zone,
      overrides_swipe_pan,
      direction
    )
    self:registerGesture(
      ges .. "_pan_release",
      "pan_release",
      zone,
      overrides_swipe_pan_release,
      direction
    )
  else
    self:registerGesture(ges, ges_type, zone, overrides, direction)
  end
end

function Gestures:registerGesture(ges, ges_type, zone, overrides, direction)
  self.ui:registerTouchZones({
    {
      id = ges,
      ges = ges_type,
      screen_zone = zone,
      handler = function(gest)
        if direction and not direction[gest.direction] then
          return
        end

        if ges == "multiswipe" then
          return self:multiswipeAction(gest.multiswipe_directions, gest)
        end

        return self:gestureAction(ges, gest)
      end,
      overrides = overrides,
    },
  })
end

function Gestures:gestureAction(action, ges)
  if G_reader_settings:isTrue("gestures_migrated") then
    UIManager:show(InfoMessage:new({
      text = gettext(
        "Gestures have been upgraded. You may now set more than one action per gesture."
      ),
      show_icon = false,
    }))
    G_reader_settings:delete("gestures_migrated")
    return true
  end
  local action_list = self.gestures[action]
  if action_list == nil or (ges.ges == "hold" and self.ignore_hold_corners) then
    return
  else
    UIManager:userInput(Event:new("HandledAsSwipe"))
    local exec_props = { gesture = ges }
    if action_list.settings and action_list.settings.anchor_quickmenu then
      exec_props.qm_anchor = ges.end_pos or ges.pos
    end
    Dispatcher:execute(action_list, exec_props)
  end
  return true
end

function Gestures:multiswipeAction(multiswipe_directions, ges)
  if self.multiswipes_enabled == nil then
    UIManager:show(ConfirmBox:new({
      text = gettext("You have just performed your first multiswipe gesture.")
        .. "\n\n"
        .. multiswipes_info_text,
      ok_text = gettext("Turn on"),
      ok_callback = function()
        G_reader_settings:makeTrue("multiswipes_enabled")
        self.multiswipes_enabled = true
      end,
      cancel_text = gettext("Turn off"),
      cancel_callback = function()
        G_reader_settings:makeFalse("multiswipes_enabled")
        self.multiswipes_enabled = false
      end,
    }))
    return
  else
    if not self.multiswipes_enabled then
      return
    end
    local multiswipe_gesture_name = "multiswipe_"
      .. self:safeMultiswipeName(multiswipe_directions)
    return self:gestureAction(multiswipe_gesture_name, ges)
  end
end

function Gestures:onIgnoreHoldCorners(ignore_hold_corners)
  if ignore_hold_corners == nil then
    G_reader_settings:flipNilOrFalse("ignore_hold_corners")
  else
    G_reader_settings:save("ignore_hold_corners", ignore_hold_corners)
  end
  self.ignore_hold_corners = G_reader_settings:isTrue("ignore_hold_corners")
  return true
end

function Gestures:onFlushSettings()
  if self.settings_data and self.updated then
    self.settings_data:flush()
    self.updated = false
  end
end

function Gestures:updateProfiles(action_old_name, action_new_name)
  for _, section in ipairs({ "gesture_fm", "gesture_reader" }) do
    local gestures = self.settings_data.data[section]
    if gestures then
      for gesture_name, gesture in pairs(gestures) do
        if gesture[action_old_name] then
          if gesture.settings and gesture.settings.order then
            for i, action in ipairs(gesture.settings.order) do
              if action == action_old_name then
                if action_new_name then
                  gesture.settings.order[i] = action_new_name
                else
                  table.remove(gesture.settings.order, i)
                  if #gesture.settings.order == 0 then
                    gesture.settings.order = nil
                    if next(gesture.settings) == nil then
                      gesture.settings = nil
                    end
                  end
                end
                break
              end
            end
          end
          gesture[action_old_name] = nil
          if action_new_name then
            gesture[action_new_name] = true
          else
            if Dispatcher:_itemsCount(gesture) == 0 then
              self.settings_data.data[section][gesture_name] = nil
            end
          end
          self.updated = true
        end
      end
    end
  end
end

return Gestures
