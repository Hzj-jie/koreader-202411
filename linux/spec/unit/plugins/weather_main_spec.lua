describe("Weather main plugin module", function()
  local Weather
  local UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Weather = require("plugins/weather.koplugin/main")
    UIManager = require("ui/uimanager")
  end)

  describe("initialization and settings", function()
    it("should initialize Weather plugin and register to main menu", function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }

      local inst = Weather:new({ ui = mock_ui })
      inst:init()

      local menu_items = {}
      inst:addToMainMenu(menu_items)
      assert.is_table(menu_items.weather)
      assert.is_function(menu_items.weather.sub_item_table_func)

      local sub_items = menu_items.weather.sub_item_table_func()
      assert.is_table(sub_items)
      assert.is_true(#sub_items >= 2)
    end)

    it(
      "should load settings and verify temperature/clock helper methods",
      function()
        local mock_ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        }

        local tmp_file = os.tmpname()
        local inst = Weather:new({ ui = mock_ui, settings_file = tmp_file })
        inst:loadSettings()

        assert.is_true(inst:celsius())
        assert.is_false(inst:fahrenheit())
        assert.is_true(inst:clock_12())
        assert.is_false(inst:clock_24())

        inst.temp_scale = "F"
        inst.clock_style = "24"

        assert.is_false(inst:celsius())
        assert.is_true(inst:fahrenheit())
        assert.is_false(inst:clock_12())
        assert.is_true(inst:clock_24())

        inst:onFlushSettings()

        local LuaSettings = require("luasettings")
        local saved = LuaSettings:open(tmp_file)
        assert.are.equal("F", saved:read("temp_scale"))
        assert.are.equal("24", saved:read("clock_style"))

        os.remove(tmp_file)
      end
    )

    it(
      "validates and repairs corrupted weather settings via LuaSettings.checkSchema",
      function()
        local util = require("util")
        local tmp_file = os.tmpname()
        finally(function()
          os.remove(tmp_file)
        end)

        util.writeToFile(
          [[return {
  ["postal_code"] = 12345,
  ["api_key"] = {},
  ["temp_scale"] = 99,
  ["clock_style"] = 24,
  ["extra_key"] = "keep",
}
]],
          tmp_file
        )

        local inst = Weather:new({
          ui = { menu = { registerToMainMenu = function() end } },
          settings_file = tmp_file,
        })
        inst:loadSettings()

        assert.are.equal(inst.default_postal_code, inst.postal_code)
        assert.are.equal(inst.default_api_key, inst.api_key)
        assert.are.equal(inst.default_temp_scale, inst.temp_scale)
        assert.are.equal(inst.default_clock_style, inst.clock_style)
        assert.are.equal(inst.default_postal_code, inst.settings:read("postal_code"))
        assert.are.equal("keep", inst.settings:read("extra_key"))
      end
    )
  end)

  describe("menu item callbacks and settings submenus", function()
    it(
      "toggles clock and temperature scale options via menu callbacks",
      function()
        local mock_ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        }

        local tmp_file = os.tmpname()
        local inst = Weather:new({ ui = mock_ui, settings_file = tmp_file })
        inst:loadSettings()

        local menu_items = {}
        inst:addToMainMenu(menu_items)
        local sub_items = menu_items.weather.sub_item_table_func()

        -- Settings submenu is item 1
        local settings_menu = sub_items[1].sub_item_table
        assert.is_table(settings_menu)

        -- Clock style item is index 4 in settings submenu
        local clock_item = settings_menu[4]
        assert.is_table(clock_item.sub_item_table)
        local clock_24_item = clock_item.sub_item_table[2]
        clock_24_item.callback()
        assert.are.equal("24", inst.clock_style)
        assert.is_true(inst:clock_24())

        local clock_12_item = clock_item.sub_item_table[1]
        clock_12_item.callback()
        assert.are.equal("12", inst.clock_style)
        assert.is_true(inst:clock_12())

        os.remove(tmp_file)
      end
    )

    it("opens postal code dialog without an empty description", function()
      local tmp_file = os.tmpname()
      local inst = Weather:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
        settings_file = tmp_file,
      })
      inst:loadSettings()

      local menu_items = {}
      inst:addToMainMenu(menu_items)

      local captured_dialog
      local old_show = UIManager.show
      finally(function()
        UIManager.show = old_show
        os.remove(tmp_file)
      end)
      UIManager.show = function(first, second)
        captured_dialog = second or first
      end

      menu_items.weather.sub_item_table_func()[1].sub_item_table[1].callback({})
      assert.is_table(captured_dialog)
      assert.is_nil(captured_dialog.description)
    end)

    it("translates postal code format hint", function()
      local tmp_file = os.tmpname()
      local inst = Weather:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
        settings_file = tmp_file,
      })
      inst:loadSettings()

      local menu_items = {}
      inst:addToMainMenu(menu_items)

      local captured_dialog
      local old_show = UIManager.show
      local gettext = require("gettext")
      gettext.changeLang("zh_CN")
      finally(function()
        gettext.changeLang("C")
        UIManager.show = old_show
        os.remove(tmp_file)
      end)
      UIManager.show = function(first, second)
        captured_dialog = second or first
      end

      menu_items.weather.sub_item_table_func()[1].sub_item_table[1].callback({})
      assert.is_table(captured_dialog)
      assert.are.equal(
        gettext("Format: ") .. inst.default_postal_code,
        captured_dialog.input_hint
      )
    end)
  end)

  describe("edge cases and display updates", function()
    it(
      "formats 12h clock noon and midnight properly in hourly forecast",
      function()
        local mock_ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        }

        local inst = Weather:new({ ui = mock_ui })
        inst:loadSettings()
        inst.clock_style = "12"

        -- Stub forecastForHour to isolate hour title formatting
        inst.composer.forecastForHour = function()
          return {}
        end

        local old_show = UIManager.show
        local old_close = UIManager.close
        UIManager.show = function() end
        UIManager.close = function() end

        -- Epoch for 2026-06-15 12:00:00 (noon):
        local noon_epoch = os.time({
          year = 2026,
          month = 6,
          day = 15,
          hour = 12,
          min = 0,
          sec = 0,
        })

        local hour_data = {
          time_epoch = noon_epoch,
        }

        inst:createForecastForHour(hour_data)
        assert.is_table(inst.kv)
        assert.is_truthy(
          inst.kv.title:find("12:00 PM"),
          "noon should be formatted as 12:00 PM, got: "
            .. tostring(inst.kv.title)
        )

        -- Epoch for 2026-06-15 00:00:00 (midnight):
        local midnight_epoch = os.time({
          year = 2026,
          month = 6,
          day = 15,
          hour = 0,
          min = 0,
          sec = 0,
        })
        inst:createForecastForHour({ time_epoch = midnight_epoch })
        assert.is_table(inst.kv)
        assert.is_truthy(
          inst.kv.title:find("12:00 AM"),
          "midnight should be formatted as 12:00 AM, got: "
            .. tostring(inst.kv.title)
        )

        UIManager.show = old_show
        UIManager.close = old_close
      end
    )

    it("closes previous KeyValuePage before opening forecastForDay", function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local inst = Weather:new({ ui = mock_ui })
      inst:loadSettings()

      -- Stub composer methods to isolate KV closing logic
      inst.composer.createForecastFromDay = function()
        return {}
      end
      inst.composer.createCurrentForecast = function()
        return {}
      end

      local old_kv = {
        title = "Active Weekly Forecast View",
      }
      inst.kv = old_kv

      local closed_widget
      local old_close = UIManager.close
      local old_show = UIManager.show
      UIManager.close = function(_, widget)
        closed_widget = widget
      end
      UIManager.show = function() end

      local day_data = {
        location = { name = "City", localtime_epoch = 1715774400 },
        current = { temp_c = 20, condition = { text = "Sunny" } },
      }

      inst:forecastForDay(day_data)

      UIManager.close = old_close
      UIManager.show = old_show

      assert.are.equal(old_kv, closed_widget)
    end)

    it("returns disabled table when Device:hasNetwork() is false", function()
      local Device = require("device")
      local orig_has_network = Device.hasNetwork
      local orig_loaded = package.loaded["plugins/weather.koplugin/main"]
      finally(function()
        Device.hasNetwork = orig_has_network
        package.loaded["plugins/weather.koplugin/main"] = orig_loaded
      end)

      Device.hasNetwork = function()
        return false
      end
      package.loaded["plugins/weather.koplugin/main"] = nil
      local mod = require("plugins/weather.koplugin/main")
      assert.are.same({ disabled = true }, mod)
    end)

    it(
      "builds single-day forecast KeyValuePage with current section, daily forecast, and hourly button",
      function()
        local FFIUtil = require("ffi/util")
        local gettext = require("gettext")
        local inst = Weather:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        inst:loadSettings()

        local old_create_from_day = inst.composer.createForecastFromDay
        local old_create_current = inst.composer.createCurrentForecast
        local old_close = UIManager.close
        local old_show = UIManager.show
        finally(function()
          inst.composer.createForecastFromDay = old_create_from_day
          inst.composer.createCurrentForecast = old_create_current
          UIManager.close = old_close
          UIManager.show = old_show
        end)

        inst.composer.createCurrentForecast = function()
          return { { "Currently", "20 °C" } }
        end
        inst.composer.createForecastFromDay = function()
          return { { "High of", "25 °C" } }
        end
        local shown_widget
        UIManager.close = function() end
        UIManager.show = function(_, widget)
          shown_widget = widget
        end

        local epoch = 1715774400
        inst:forecastForDay({
          location = { name = "City", localtime_epoch = epoch },
          current = { temp_c = 20 },
          hour = {},
        })

        assert.are.equal(inst.kv, shown_widget)
        assert.are.equal(
          FFIUtil.template(
            gettext("%1 forecast for %2"),
            os.date("%a", epoch),
            "City"
          ),
          shown_widget.title
        )
        assert.are.equal(3, #shown_widget.kv_pairs)
        assert.are.equal("Currently", shown_widget.kv_pairs[1][1])
        assert.are.equal("High of", shown_widget.kv_pairs[2][1])
        assert.are.equal(
          gettext("Hourly forecast"),
          shown_widget.kv_pairs[3][1]
        )
      end
    )

    local function makeForecastResponse()
      return {
        location = { name = "City", localtime_epoch = 1715774400 },
        current = {
          feelslike_c = 19,
          feelslike_f = 66,
          condition = { text = "Clear" },
        },
        forecast = {
          forecastday = {
            {
              date = "2024-05-15",
              day = {
                avgtemp_c = 20,
                maxtemp_c = 25,
                mintemp_c = 15,
                avgtemp_f = 68,
                maxtemp_f = 77,
                mintemp_f = 59,
                condition = { text = "Sunny" },
              },
              astro = {
                moon_phase = "Waxing",
                moon_illumination = "50",
                moonrise = "10:00",
                moonset = "22:00",
                sunrise = "06:00",
                sunset = "20:00",
              },
              hour = {},
            },
          },
        },
      }
    end

    it(
      "shows today's forecast from menu immediately before weekly forecast without back return",
      function()
        local FFIUtil = require("ffi/util")
        local KeyValuePage = require("ui/widget/keyvaluepage")
        local NetworkMgr = require("ui/network/manager")
        local WeatherApi = require("plugins/weather.koplugin/weatherapi")
        local gettext = require("gettext")
        local tmp_file = os.tmpname()
        local inst = Weather:new({
          ui = { menu = { registerToMainMenu = function() end } },
          settings_file = tmp_file,
        })
        inst:loadSettings()

        local old_run_online = NetworkMgr.runWhenOnline
        local old_get_forecast = WeatherApi.getForecast
        local old_show = UIManager.show
        local old_close = UIManager.close
        finally(function()
          NetworkMgr.runWhenOnline = old_run_online
          WeatherApi.getForecast = old_get_forecast
          UIManager.show = old_show
          UIManager.close = old_close
          os.remove(tmp_file)
        end)

        local menu_items = {}
        inst:addToMainMenu(menu_items)
        local sub_items = menu_items.weather.sub_item_table_func()
        local today_idx, weekly_idx
        for idx, item in ipairs(sub_items) do
          if item.text == gettext("Today's weather forecast") then
            today_idx = idx
          elseif item.text == gettext("Weekly weather forecast") then
            weekly_idx = idx
          end
        end
        assert.is_number(today_idx)
        assert.are.equal(today_idx + 1, weekly_idx)
        assert.is_nil(sub_items[today_idx].keep_menu_open)
        assert.is_nil(sub_items[today_idx].close_menu)
        assert.is_nil(sub_items[weekly_idx].keep_menu_open)
        assert.is_nil(sub_items[weekly_idx].close_menu)

        local stale_kv = { title = "Stale Forecast" }
        inst.kv = stale_kv
        local closed_widgets = {}
        local shown_widgets = {}
        local fetched_api_key, fetched_days, fetched_postal
        NetworkMgr.runWhenOnline = function(_, cb)
          return cb()
        end
        WeatherApi.getForecast = function(api, days, postal_code)
          fetched_api_key = api.api_key
          fetched_days = days
          fetched_postal = postal_code
          return makeForecastResponse()
        end
        UIManager.close = function(_, widget)
          table.insert(closed_widgets, widget)
        end
        UIManager.show = function(_, widget)
          table.insert(shown_widgets, widget)
        end

        sub_items[today_idx].callback()

        assert.are.equal(inst.default_api_key, fetched_api_key)
        assert.are.equal(1, fetched_days)
        assert.are.equal(inst.default_postal_code, fetched_postal)
        assert.are.same({}, closed_widgets)
        assert.are.equal(1, #shown_widgets)
        assert.are.equal(KeyValuePage, getmetatable(shown_widgets[1]))
        assert.are.equal(inst.kv, shown_widgets[1])
        assert.is_nil(shown_widgets[1].callback_return)
        assert.are.equal(
          FFIUtil.template(
            gettext("%1 forecast for %2"),
            os.date("%a", 1715774400),
            "City"
          ),
          shown_widgets[1].title
        )
        assert.are.equal(
          gettext("Currently feels like"),
          shown_widgets[1].kv_pairs[1][1]
        )
        assert.are.equal(gettext("High of"), shown_widgets[1].kv_pairs[3][1])
        assert.are.equal(
          gettext("Hourly forecast"),
          shown_widgets[1].kv_pairs[#shown_widgets[1].kv_pairs][1]
        )
        assert.are.equal(
          gettext("Click to view"),
          shown_widgets[1].kv_pairs[#shown_widgets[1].kv_pairs][2]
        )
      end
    )

    it(
      "keeps weekly forecast on 7-day fetch, handles error/false payloads, and restores active kv on drill-down return",
      function()
        local FFIUtil = require("ffi/util")
        local InfoMessage = require("ui/widget/infomessage")
        local KeyValuePage = require("ui/widget/keyvaluepage")
        local NetworkMgr = require("ui/network/manager")
        local WeatherApi = require("plugins/weather.koplugin/weatherapi")
        local gettext = require("gettext")
        local tmp_file = os.tmpname()
        local inst = Weather:new({
          ui = { menu = { registerToMainMenu = function() end } },
          settings_file = tmp_file,
        })
        inst:loadSettings()

        local old_run_online = NetworkMgr.runWhenOnline
        local old_get_forecast = WeatherApi.getForecast
        local old_show = UIManager.show
        local old_close = UIManager.close
        finally(function()
          NetworkMgr.runWhenOnline = old_run_online
          WeatherApi.getForecast = old_get_forecast
          UIManager.show = old_show
          UIManager.close = old_close
          os.remove(tmp_file)
        end)

        local menu_items = {}
        inst:addToMainMenu(menu_items)
        local sub_items = menu_items.weather.sub_item_table_func()
        local today_item, weekly_item
        for _, item in ipairs(sub_items) do
          if item.text == gettext("Today's weather forecast") then
            today_item = item
          elseif item.text == gettext("Weekly weather forecast") then
            weekly_item = item
          end
        end
        assert.is_table(today_item)
        assert.is_table(weekly_item)

        local fetched_days
        local mock_response = makeForecastResponse()
        local shown_widgets = {}
        NetworkMgr.runWhenOnline = function(_, cb)
          return cb()
        end
        WeatherApi.getForecast = function(_, days)
          fetched_days = days
          return mock_response
        end
        UIManager.show = function(_, widget)
          table.insert(shown_widgets, widget)
        end
        UIManager.close = function() end

        weekly_item.callback()
        assert.are.equal(7, fetched_days)
        assert.are.equal(1, #shown_widgets)
        local weekly_kv = shown_widgets[1]
        assert.are.equal(KeyValuePage, getmetatable(weekly_kv))
        assert.are.equal(inst.kv, weekly_kv)
        assert.are.equal(
          FFIUtil.template(gettext("Weekly forecast for %1"), "City"),
          weekly_kv.title
        )

        -- Drill-down from weekly forecast closes weekly_kv and restores it on callback_return.
        weekly_kv.kv_pairs[4].callback()
        assert.are.equal(2, #shown_widgets)
        local day_kv = shown_widgets[2]
        assert.are.equal(KeyValuePage, getmetatable(day_kv))
        assert.are.equal(
          FFIUtil.template(
            gettext("%1 forecast for %2"),
            os.date("%a", 1715774400),
            "City"
          ),
          day_kv.title
        )
        assert.is_function(day_kv.callback_return)
        day_kv.callback_return()
        assert.are.equal(weekly_kv, shown_widgets[3])
        assert.are.equal(weekly_kv, inst.kv)

        -- Error payload shows InfoMessage without replacing inst.kv on either menu item.
        mock_response = { error = { message = "API quota exceeded" } }
        today_item.callback()
        assert.are.equal(1, fetched_days)
        assert.are.equal(4, #shown_widgets)
        assert.are.equal(InfoMessage, getmetatable(shown_widgets[4]))
        assert.are.equal(
          FFIUtil.template(gettext("Error: %1"), "API quota exceeded"),
          shown_widgets[4].text
        )
        assert.are.equal(weekly_kv, inst.kv)

        weekly_item.callback()
        assert.are.equal(7, fetched_days)
        assert.are.equal(5, #shown_widgets)
        assert.are.equal(InfoMessage, getmetatable(shown_widgets[5]))
        assert.are.equal(
          FFIUtil.template(gettext("Error: %1"), "API quota exceeded"),
          shown_widgets[5].text
        )
        assert.are.equal(weekly_kv, inst.kv)

        -- Failed request returning false opens neither InfoMessage nor forecast page.
        mock_response = false
        today_item.callback()
        assert.are.equal(1, fetched_days)
        assert.are.equal(5, #shown_widgets)
        assert.are.equal(weekly_kv, inst.kv)
      end
    )

    it(
      "translates error messages and hourly link dynamically via gettext",
      function()
        local FFIUtil = require("ffi/util")
        local InfoMessage = require("ui/widget/infomessage")
        local KeyValuePage = require("ui/widget/keyvaluepage")
        local NetworkMgr = require("ui/network/manager")
        local WeatherApi = require("plugins/weather.koplugin/weatherapi")
        local gettext = require("gettext")
        local tmp_file = os.tmpname()
        local inst = Weather:new({
          ui = { menu = { registerToMainMenu = function() end } },
          settings_file = tmp_file,
        })
        inst:loadSettings()

        local orig_translation = gettext.translation
        local old_run_online = NetworkMgr.runWhenOnline
        local old_get_forecast = WeatherApi.getForecast
        local old_show = UIManager.show
        local old_close = UIManager.close
        finally(function()
          gettext.translation = orig_translation
          NetworkMgr.runWhenOnline = old_run_online
          WeatherApi.getForecast = old_get_forecast
          UIManager.show = old_show
          UIManager.close = old_close
          os.remove(tmp_file)
        end)

        gettext.translation = {
          ["Error: %1"] = "错误：%1",
          ["Click to view"] = "点击查看",
        }

        local menu_items = {}
        inst:addToMainMenu(menu_items)
        local sub_items = menu_items.weather.sub_item_table_func()

        local shown_widgets = {}
        local mock_response = { error = { message = "API quota exceeded" } }
        NetworkMgr.runWhenOnline = function(_, cb)
          return cb()
        end
        WeatherApi.getForecast = function()
          return mock_response
        end
        UIManager.show = function(_, widget)
          table.insert(shown_widgets, widget)
        end
        UIManager.close = function() end

        sub_items[2].callback()
        assert.are.equal(1, #shown_widgets)
        assert.are.equal(InfoMessage, getmetatable(shown_widgets[1]))
        assert.are.equal(
          FFIUtil.template(gettext("Error: %1"), "API quota exceeded"),
          shown_widgets[1].text
        )
        assert.are.equal("错误：API quota exceeded", shown_widgets[1].text)

        mock_response = makeForecastResponse()
        sub_items[2].callback()
        assert.are.equal(2, #shown_widgets)
        assert.are.equal(KeyValuePage, getmetatable(shown_widgets[2]))
        local last_pair =
          shown_widgets[2].kv_pairs[#shown_widgets[2].kv_pairs]
        assert.are.equal(gettext("Click to view"), last_pair[2])
        assert.are.equal("点击查看", last_pair[2])
      end
    )
  end)
end)
