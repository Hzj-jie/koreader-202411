local spy = require("luassert.spy")

describe("systemstat plugin", function()
  local SystemStatWidget
  local SystemStat
  local orig_uimanager_show
  local shown_widgets

  setup(function()
    require("commonrequire")

    shown_widgets = {}
    local Device = require("device")
    Device.model = "TestEreader"

    local UIManager = require("ui/uimanager")
    orig_uimanager_show = UIManager.show
    UIManager.show = function(self, widget)
      table.insert(shown_widgets, widget)
    end

    SystemStatWidget = dofile("plugins/systemstat.koplugin/main.lua")
    -- Access internal SystemStat singleton through widget execution or environment
    local dummy_menu = { registerToMainMenu = function() end }
    local w = SystemStatWidget:new({ ui = { menu = dummy_menu } })
    w:onShowSysStatistics()
    -- KeyValuePage was shown; find SystemStat from package/dofile
    -- SystemStat is a local in main.lua, but methods on SystemStatWidget call it
  end)

  teardown(function()
    local UIManager = require("ui/uimanager")
    UIManager.show = orig_uimanager_show
  end)

  before_each(function()
    shown_widgets = {}
  end)

  describe("SystemStatWidget lifecycle and actions", function()
    it("registers dispatcher action on init", function()
      local Dispatcher = require("dispatcher")
      local registered_actions = {}
      local orig_registerAction = Dispatcher.registerAction
      Dispatcher.registerAction = function(self, name, action)
        registered_actions[name] = action
      end
      finally(function()
        Dispatcher.registerAction = orig_registerAction
      end)

      local registered_menu = false
      local mock_menu = {
        registerToMainMenu = function(self, widget)
          registered_menu = true
        end,
      }
      local widget = SystemStatWidget:new({
        ui = { menu = mock_menu },
      })
      widget:init()

      assert.is_true(registered_menu)
      assert.is_not_nil(registered_actions["system_statistics"])
      assert.are.equal(
        "ShowSysStatistics",
        registered_actions["system_statistics"].event
      )
      assert.are.equal(
        "System statistics",
        registered_actions["system_statistics"].title
      )
    end)

    it("adds system_statistics item to main menu", function()
      local menu_items = {}
      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:addToMainMenu(menu_items)

      assert.is_not_nil(menu_items.system_statistics)
      assert.are.equal("System statistics", menu_items.system_statistics.text)
      assert.is_nil(menu_items.system_statistics.keep_menu_open)
      assert.is_nil(menu_items.system_statistics.close_menu)
      assert.is_function(menu_items.system_statistics.callback)

      menu_items.system_statistics.callback()
      assert.are.equal(1, #shown_widgets)
      assert.are.equal("System statistics", shown_widgets[1].title)
    end)

    it("handles onResume and onNotCharging events", function()
      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })

      widget:onResume()
      widget:onNotCharging()

      widget:onShowSysStatistics()
      assert.are.equal(1, #shown_widgets)
      local page = shown_widgets[1]
      local found_wakeups = false
      local found_discharge = false
      for _, pair in ipairs(page.kv_pairs) do
        if pair[1] and pair[1]:find("Wake%-ups") then
          found_wakeups = true
          assert.is_true(tonumber(pair[2]) >= 1)
        elseif pair[1] and pair[1]:find("Discharge cycles") then
          found_discharge = true
          assert.is_true(tonumber(pair[2]) >= 1)
        end
      end
      assert.is_true(found_wakeups)
      assert.is_true(found_discharge)
    end)
  end)

  describe("pending network tasks callback", function()
    it("shows countsOfPendingJobs in kv_pairs", function()
      local gettext = require("gettext")
      local networklistener = require("ui/network/networklistener")
      local orig_counts = networklistener.countsOfPendingJobs
      networklistener.countsOfPendingJobs = function()
        return 7
      end
      finally(function()
        networklistener.countsOfPendingJobs = orig_counts
      end)

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()

      local page = shown_widgets[1]
      local pending_item
      for _, pair in ipairs(page.kv_pairs) do
        if pair[1] == "  " .. gettext("Pending network tasks") then
          pending_item = pair
          break
        end
      end
      assert.is_not_nil(pending_item)
      assert.are.equal(7, pending_item[2])
    end)

    it("displays InfoMessage with pending job keys when jobs exist", function()
      local gettext = require("gettext")
      local networklistener = require("ui/network/networklistener")
      local orig_pendingJobKeys = networklistener.pendingJobKeys
      networklistener.pendingJobKeys = function()
        return { "kosync_push_progress" }, { "weather_fetch_forecast" }
      end
      finally(function()
        networklistener.pendingJobKeys = orig_pendingJobKeys
      end)

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()

      local page = shown_widgets[1]
      local pending_item
      for _, pair in ipairs(page.kv_pairs) do
        if pair[1] == "  " .. gettext("Pending network tasks") then
          pending_item = pair
          break
        end
      end
      assert.is_not_nil(pending_item)
      assert.is_function(pending_item.callback)

      shown_widgets = {}
      pending_item.callback()

      assert.are.equal(1, #shown_widgets)
      local info = shown_widgets[1]
      assert.is_not_nil(info)
      assert.is_not_nil(info.text)
      assert.is_true(
        info.text:find(gettext("Waiting for network connection"), 1, true)
          ~= nil
      )
      assert.is_true(
        info.text:find(gettext("Waiting for internet access"), 1, true) ~= nil
      )
      assert.is_true(info.text:find("kosync_push_progress", 1, true) ~= nil)
      assert.is_true(info.text:find("weather_fetch_forecast", 1, true) ~= nil)
    end)

    it("closes /proc/uptime and popen handles in systemInfo", function()
      local uptime_opened = false
      local uptime_closed = false
      local popen_handles = {}

      local orig_io_open = io.open
      io.open = function(path, mode)
        if path == "/proc/uptime" then
          uptime_opened = true
          local real_h = orig_io_open(path, mode)
          return {
            read = function(self, fmt)
              return real_h:read(fmt)
            end,
            lines = function(self)
              return real_h:lines()
            end,
            close = function(self)
              uptime_closed = true
              return real_h:close()
            end,
          }
        end
        return orig_io_open(path, mode)
      end

      local orig_io_popen = io.popen
      io.popen = function(cmd, mode)
        local real_h = orig_io_popen(cmd, mode)
        local closed = false
        local wrapped = {
          read = function(self, fmt)
            return real_h and real_h:read(fmt)
          end,
          lines = function(self)
            return real_h and real_h:lines()
          end,
          close = function(self)
            closed = true
            return real_h and real_h:close()
          end,
        }
        table.insert(popen_handles, {
          cmd = cmd,
          is_closed = function()
            return closed
          end,
        })
        return wrapped
      end

      finally(function()
        io.open = orig_io_open
        io.popen = orig_io_popen
      end)

      local widget = SystemStatWidget:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      widget:onShowSysStatistics()

      assert.is_true(uptime_opened)
      assert.is_true(uptime_closed)
      assert.is_true(#popen_handles > 0)
      for _, h in ipairs(popen_handles) do
        assert.is_true(h.is_closed())
      end
    end)
  end)
end)
