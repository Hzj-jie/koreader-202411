--[[--
A simple plugin for getting the weather forcast on your KOReader

@module koplugin.Weather
--]]
--

local DataStorage = require("datastorage")
local Device = require("device")
if not Device:hasNetwork() then
  return { disabled = true }
end
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LuaSettings = require("luasettings")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local WeatherApi = require("plugins/weather.koplugin/weatherapi")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen
local Composer = require("plugins/weather.koplugin/composer")
local ffiutil = require("ffi/util")
local gettext = require("gettext")
local T = ffiutil.template

local Weather = WidgetContainer:new({
  name = "weather",
  settings_file = DataStorage:getSettingsDir() .. "/weather.lua",
  settings = nil,
  default_postal_code = "X0A0H0",
  default_api_key = "2eec368fb9a149dd8a4224549212507",
  default_temp_scale = "C",
  default_clock_style = "12",
  composer = nil,
  kv = nil,
})

function Weather:init()
  self.ui.menu:registerToMainMenu(self)
end

function Weather:loadSettings()
  if self.settings then
    return
  end
  -- Load the default settings
  self.settings = LuaSettings:open(self.settings_file)
  LuaSettings.checkSchema(self.settings.data, {
    postal_code = self.default_postal_code,
    api_key = self.default_api_key,
    temp_scale = self.default_temp_scale,
    clock_style = self.default_clock_style,
  })
  self.postal_code = self.settings:readStr("postal_code")
    or self.default_postal_code
  self.api_key = self.settings:readStr("api_key") or self.default_api_key
  self.temp_scale = self.settings:readStr("temp_scale")
    or self.default_temp_scale
  self.clock_style = self.settings:readStr("clock_style")
    or self.default_clock_style
  -- Pollinate the other objects that require settings
  self.composer = Composer:new({
    settings = self,
  })
end

function Weather:clock_12()
  return self.clock_style == "12"
end

function Weather:clock_24()
  return self.clock_style == "24"
end

function Weather:celsius()
  return self.temp_scale == "C"
end

function Weather:fahrenheit()
  return self.temp_scale == "F"
end

--
-- Add Weather to the device's menu
--
function Weather:addToMainMenu(menu_items)
  menu_items.weather = {
    text = gettext("Weather"),
    sub_item_table_func = function()
      return self:getSubMenuItems()
    end,
  }
end
--
-- Create and return the list of submenu items
--
-- return @array
--
function Weather:getSubMenuItems()
  self:loadSettings()
  local sub_item_table = {
    {
      text = gettext("Settings"),
      sub_item_table = {
        {
          text_func = function()
            return T(gettext("Postal Code (%1)"), self.postal_code)
          end,
          keep_menu_open = true,
          callback = function(menu)
            local postal_code = self.postal_code
            local input
            input = InputDialog:new({
              title = gettext("Postal Code"),
              input = postal_code,
              input_hint = gettext("Format: ") .. self.default_postal_code,
              input_type = "string",
              buttons = {
                {
                  {
                    text = gettext("Cancel"),
                    callback = function()
                      UIManager:close(input)
                    end,
                  },
                  {
                    text = gettext("Save"),
                    is_enter_default = true,
                    callback = function()
                      self.postal_code = input:getInputValue()
                      UIManager:close(input)
                      menu:updateItems()
                    end,
                  },
                },
              },
            })
            UIManager:show(input)
          end,
        },
        {
          text_func = function()
            return T(gettext("Auth Token (%1)"), self.api_key)
          end,
          keep_menu_open = true,
          callback = function(menu)
            local api_key = self.api_key
            local input
            input = InputDialog:new({
              title = gettext("Auth token"),
              input = api_key,
              input_type = "string",
              description = gettext(
                "An auth token can be obtained from WeatherAPI.com. Simply signup for an account and request a token."
              ),
              buttons = {
                {
                  {
                    text = gettext("Cancel"),
                    callback = function()
                      UIManager:close(input)
                    end,
                  },
                  {
                    text = gettext("Save"),
                    is_enter_default = true,
                    callback = function()
                      self.api_key = input:getInputValue()
                      UIManager:close(input)
                      menu:updateItems()
                    end,
                  },
                },
              },
            })
            UIManager:show(input)
          end,
        },
        {
          text_func = function()
            return T(gettext("Temperature Scale (%1)"), self.temp_scale)
          end,
          sub_item_table = {
            {
              text = gettext("Celsius"),
              checked_func = function()
                return self:celsius()
              end,
              keep_menu_open = true,
              callback = function()
                self.temp_scale = "C"
              end,
            },
            {
              text = gettext("Fahrenheit"),
              checked_func = function()
                return self:fahrenheit()
              end,
              keep_menu_open = true,
              callback = function(_menu)
                self.temp_scale = "F"
              end,
            },
          },
        },
        {
          text_func = function()
            return T(gettext("Clock style (%1)"), self.clock_style)
          end,
          sub_item_table = {
            {
              text = gettext("12 hour clock"),
              checked_func = function()
                return self:clock_12()
              end,
              keep_menu_open = true,
              callback = function()
                self.clock_style = "12"
              end,
            },
            {
              text = gettext("24 hour clock"),
              checked_func = function()
                return self:clock_24()
              end,
              keep_menu_open = true,
              callback = function(_menu)
                self.clock_style = "24"
              end,
            },
          },
        },
      },
    },
    {
      text_func = function()
        return T(gettext("Today's forecast for %1"), self.postal_code)
      end,
      keep_menu_open = true,
      callback = function()
        self:_fetchForecast(1, function(result)
          local day = result.forecast.forecastday[1]
          day.current = result.current
          day.location = result.location
          self.kv = nil
          self:forecastForDay(day)
        end)
      end,
    },
    {
      text_func = function()
        return T(gettext("Weekly forecast for %1"), self.postal_code)
      end,
      keep_menu_open = true,
      callback = function()
        self:_fetchForecast(7, function(result)
          self:weeklyForecast(result)
        end)
      end,
    },
  }
  return sub_item_table
end

function Weather:_fetchForecast(days, on_success)
  NetworkMgr:runWhenOnline(function()
    local result = WeatherApi:new({
      api_key = self.api_key,
    }):getForecast(days, self.postal_code)
    if result == false then
      return false
    end
    if result.error ~= nil then
      UIManager:show(InfoMessage:new({
        text = gettext("Error: " .. result.error.message),
        height = Screen:scaleBySize(400),
        show_icon = true,
      }))
    else
      on_success(result)
    end
  end)
end
--
--
--
function Weather:weeklyForecast(data)
  self.kv = {}
  local view_content = {}

  local vc_weekly = self.composer:createWeeklyForecast(data, function(day_data)
    self:forecastForDay(day_data)
  end)

  view_content = KeyValuePage.flattenArray(view_content, vc_weekly)

  self.kv = KeyValuePage:new({
    title = T(gettext("Weekly forecast for %1"), data.location.name),
    return_button = true,
    kv_pairs = view_content,
  })

  UIManager:show(self.kv)
end
--
--
--
function Weather:forecastForDay(data)
  local kv = self.kv
  if self.kv ~= nil then
    UIManager:close(self.kv)
  end

  local view_content = {}
  if data.current ~= nil then
    view_content = KeyValuePage.flattenArray(
      view_content,
      self.composer:createCurrentForecast(data.current)
    )
  end
  view_content = KeyValuePage.flattenArray(
    view_content,
    self.composer:createForecastFromDay(data)
  )

  -- Add an hourly forecast button to forecast
  table.insert(view_content, {
    gettext("Hourly forecast"),
    "Click to view",
    callback = function()
      self:hourlyForecast(data.hour)
    end,
  })
  -- Create the KV page
  self.kv = KeyValuePage:new({
    title = T(
      gettext("%1 forecast for %2"),
      os.date("%a", data.location.localtime_epoch),
      data.location.name
    ),
    return_button = true,
    kv_pairs = view_content,
    callback_return = kv ~= nil and function()
      UIManager:show(kv)
      self.kv = kv
    end or nil,
  })
  -- Show it
  UIManager:show(self.kv)
end

function Weather:hourlyForecast(data)
  local kv = self.kv
  UIManager:close(self.kv)

  local hourly_kv_pairs = self.composer:hourlyView(data, function(hour_data)
    self:createForecastForHour(hour_data)
  end)

  self.kv = KeyValuePage:new({
    title = gettext("Hourly forecast"),
    value_overflow_align = "right",
    kv_pairs = hourly_kv_pairs,
    callback_return = function()
      UIManager:show(kv)
      self.kv = kv
    end,
  })

  UIManager:show(self.kv)
end
--
--
--
function Weather:createForecastForHour(data)
  local kv = self.kv
  UIManager:close(self.kv)

  local forecast_kv_pairs = self.composer:forecastForHour(data)

  local date = os.date("*t", data.time_epoch)
  local hour

  if string.find(self.clock_style, "12") then
    local meridiem = (date.hour < 12) and "AM" or "PM"
    local hour_num = (date.hour % 12 == 0) and 12 or (date.hour % 12)
    hour = hour_num .. ":00 " .. meridiem
  else
    hour = date.hour
  end

  self.kv = KeyValuePage:new({
    title = T(gettext("Forecast for %1"), hour),
    value_overflow_align = "right",
    kv_pairs = forecast_kv_pairs,
    callback_return = function()
      UIManager:show(kv)
      self.kv = kv
    end,
  })

  UIManager:show(self.kv)
end

function Weather:onFlushSettings()
  if self.settings then
    self.settings:save("postal_code", self.postal_code)
    self.settings:save("api_key", self.api_key)
    self.settings:save("temp_scale", self.temp_scale)
    self.settings:save("clock_style", self.clock_style)
    self.settings:flush()
  end
end

return Weather
