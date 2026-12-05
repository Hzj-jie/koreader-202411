describe("AutoDim widget tests", function()
  local Device, PowerD, MockTime, class, AutoDim, UIManager, PluginShare, TrapWidget

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    MockTime = require("mock_time")
    MockTime:install()

    PluginShare = require("pluginshare")
    TrapWidget = require("ui/widget/trapwidget")

    PowerD = require("device/generic/powerd"):new({
      frontlight = 10,
    })
    PowerD.frontlightIntensityHW = function()
      return 10
    end
    PowerD.setIntensityHW = function(self, intensity)
      self.frontlight = intensity
    end
    PowerD.resetT1Timeout = function() end
  end)

  teardown(function()
    MockTime:uninstall()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  local mock_ui

  before_each(function()
    Device = require("device")
    stub(Device, "isKindle")
    Device.isKindle.returns(false)
    stub(Device, "hasEinkScreen")
    Device.hasEinkScreen.returns(false)

    Device.powerd = PowerD:new({
      device = Device,
    })
    Device.input.waitEvent = function() end

    G_reader_settings:save("autodim_starttime_minutes", 5)

    UIManager = require("ui/uimanager")
    UIManager:setRunForeverMode()

    UIManager:handleInput()
    UIManager:updateLastUserActionTime()
    UIManager:quit()

    requireBackgroundRunner()
    local Geom = require("ui/geometry")
    local WidgetContainer = require("ui/widget/container/widgetcontainer")
    mock_ui = WidgetContainer:new({
      dimen = Geom:new({ w = 600, h = 800 }),
      menu = {
        registerToMainMenu = function() end,
      },
    })
    class = dofile("plugins/autodim.koplugin/main.lua")
    AutoDim = class:new({ ui = mock_ui })
    table.insert(mock_ui, AutoDim)
    UIManager:show(mock_ui)
    notifyBackgroundJobsUpdated()

    MockTime:increase(2)
    UIManager:handleInput()
  end)

  after_each(function()
    UIManager:close(mock_ui)
    if AutoDim and AutoDim.trap_widget then
      UIManager:close(AutoDim.trap_widget)
      AutoDim.trap_widget = nil
    end
    UIManager.DeviceIdling = false
    AutoDim:onClose()
    MockTime:increase(2)
    UIManager:handleInput()
    AutoDim = nil
    mock_ui = nil
    stopBackgroundRunner()
    Device.isKindle:revert()
    Device.hasEinkScreen:revert()
    G_reader_settings:delete("autodim_starttime_minutes")
  end)

  it(
    "should not dim when idle time is less than configuration threshold",
    function()
      Device:getPowerDevice():setIntensity(10)

      MockTime:increase(240)
      UIManager:handleInput()

      assert.are.equal(10, Device:getPowerDevice():frontlightIntensity())
      assert.is_nil(AutoDim.trap_widget)
    end
  )

  it("should start dimming when idle time exceeds threshold", function()
    Device:getPowerDevice():setIntensity(10)

    MockTime:increase(301)
    UIManager:handleInput()

    assert.is_not_nil(AutoDim.trap_widget)

    for i = 1, 9 do
      MockTime:increase(0.15)
      UIManager:handleInput()
    end

    assert.are.equal(1, Device:getPowerDevice():frontlightIntensity())
  end)

  it("should restore frontlight level on resume", function()
    Device:getPowerDevice():setIntensity(10)

    MockTime:increase(301)
    UIManager:handleInput()

    for i = 1, 9 do
      MockTime:increase(0.15)
      UIManager:handleInput()
    end
    assert.are.equal(1, Device:getPowerDevice():frontlightIntensity())
    assert.is_not_nil(AutoDim.trap_widget)

    AutoDim:onResume()

    MockTime:increase(1)
    UIManager:handleInput()

    assert.are.equal(10, Device:getPowerDevice():frontlightIntensity())
    assert.is_nil(AutoDim.trap_widget)
  end)

  it("should handle frontlight turned off manually during dimming", function()
    Device:getPowerDevice():setIntensity(10)

    MockTime:increase(301)
    UIManager:handleInput()
    assert.is_not_nil(AutoDim.trap_widget)

    AutoDim:onFrontlightTurnedOff()

    assert.is_nil(AutoDim.trap_widget)
    assert.is_nil(AutoDim.origin_fl)
  end)

  it("onDeviceIdling does nothing when AutoDim is disabled", function()
    G_named_settings.set.autodim_starttime_minutes(nil)
    AutoDim:onDeviceIdling()
    assert.is_nil(AutoDim.trap_widget)
  end)

  it(
    "broadcasts DeviceBusy exactly once on user action while idle, and never when not idle",
    function()
      local events = {}
      local orig_broadcast = UIManager.broadcastEvent
      UIManager.broadcastEvent = function(self, ev)
        local name = type(ev) == "table"
            and (ev.handler and ev.handler:gsub("^on", "") or ev.action)
          or ev
        table.insert(events, name)
        return orig_broadcast(self, ev)
      end
      finally(function()
        UIManager.broadcastEvent = orig_broadcast
      end)

      -- 1. When not idle (UIManager.DeviceIdling is false)
      UIManager.DeviceIdling = false
      UIManager:updateLastUserActionTime()
      assert.are.equal(0, #events)

      -- 2. When idle (UIManager.DeviceIdling is true)
      UIManager.DeviceIdling = true
      UIManager:updateLastUserActionTime()
      assert.is_false(UIManager.DeviceIdling)
      assert.are.equal(1, #events)
      assert.are.equal("DeviceBusy", events[1])

      -- 3. Consecutive user action while already busy does not broadcast again
      UIManager:updateLastUserActionTime()
      assert.are.equal(1, #events)
    end
  )

  it(
    "_rampTask leaves trap_widget shown on user action until tap dismiss",
    function()
      Device:getPowerDevice():setIntensity(10)

      MockTime:increase(301)
      UIManager:handleInput()
      assert.is_not_nil(AutoDim.trap_widget)
      assert.is_true(UIManager.DeviceIdling)

      -- Touch-down bumps last user action time before tap dismiss
      UIManager:updateLastUserActionTime()
      assert.is_false(UIManager.DeviceIdling)

      local fl_after_busy = Device:getPowerDevice():frontlightIntensity()
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(
        fl_after_busy,
        Device:getPowerDevice():frontlightIntensity()
      )

      -- Tap dismiss restores intensity
      AutoDim.trap_widget:onTapDismiss()
      assert.is_nil(AutoDim.trap_widget)
      assert.are.equal(10, Device:getPowerDevice():frontlightIntensity())
    end
  )

  describe("Main menu and spin dialog configuration", function()
    it("should register menu item with text and checked functions", function()
      local menu_items = {}
      AutoDim:addToMainMenu(menu_items)
      assert.is_table(menu_items.autodim)
      local item = menu_items.autodim

      G_named_settings.set.autodim_starttime_minutes(5)
      assert.is_true(item.checked_func())
      assert.is_true(item.text_func():find("5") ~= nil)

      G_named_settings.set.autodim_starttime_minutes(nil)
      assert.is_false(item.checked_func())
      assert.is_true(item.text_func():find("disabled") ~= nil)
    end)

    it(
      "should open SpinWidget and update timeout or disable via callbacks",
      function()
        local menu_items = {}
        AutoDim:addToMainMenu(menu_items)
        local item = menu_items.autodim

        local shown_dialog = nil
        local orig_show = UIManager.show
        UIManager.show = function(_, w)
          shown_dialog = w
        end
        finally(function()
          UIManager.show = orig_show
        end)

        local menu_updated = false
        local mock_menu = {
          updateItems = function()
            menu_updated = true
          end,
        }

        item.callback(mock_menu)
        assert.is_table(shown_dialog)
        assert.are.equal("Automatic dimmer idle time", shown_dialog.title_text)

        -- SpinWidget save callback
        shown_dialog.callback({ value = 3.5 })
        assert.are.equal(3.5, G_named_settings.autodim_starttime_minutes())
        assert.is_true(G_named_settings.has.autodim_starttime_minutes())
        assert.is_true(menu_updated)

        -- SpinWidget extra_callback (disable)
        menu_updated = false
        shown_dialog.extra_callback()
        assert.is_false(G_named_settings.has.autodim_starttime_minutes())
        assert.is_true(menu_updated)
      end
    )
  end)

  describe("TrapWidget dismiss callback", function()
    it("should restore frontlight upon dismissal", function()
      Device:getPowerDevice():setIntensity(2)
      AutoDim.origin_fl = 10
      local dismissed = false
      AutoDim.trap_widget = TrapWidget:new({
        name = "AutoDim",
        dismiss_callback = function()
          AutoDim:_restoreFrontlight()
          AutoDim.trap_widget = nil
          dismissed = true
        end,
      })

      AutoDim.trap_widget.dismiss_callback()
      assert.is_true(dismissed)
      assert.is_nil(AutoDim.trap_widget)
      assert.are.equal(10, Device:getPowerDevice():frontlightIntensity())
    end)
  end)

  describe("onDeviceIdling guards", function()
    it(
      "should return early from onDeviceIdling when frontlight is already off or diff <= 0",
      function()
        -- Frontlight off
        local powerd = Device:getPowerDevice()
        stub(powerd, "isFrontlightOff")
        finally(function()
          if type(powerd.isFrontlightOff) == "table" then
            powerd.isFrontlightOff:revert()
          end
        end)
        powerd.isFrontlightOff.returns(true)
        AutoDim:onDeviceIdling()
        assert.is_nil(AutoDim.trap_widget)
        powerd.isFrontlightOff:revert()

        -- Frontlight intensity <= AUTODIM_END_FL (1)
        Device:getPowerDevice():setIntensity(1)
        AutoDim:onDeviceIdling()
        assert.is_nil(AutoDim.trap_widget)
        assert.is_nil(AutoDim.origin_fl)
      end
    )

    it("should return early from onDeviceIdling when already dimmed", function()
      AutoDim.trap_widget = TrapWidget:new({ name = "AutoDim" })
      AutoDim:onDeviceIdling()
      assert.are.equal("AutoDim", AutoDim.trap_widget.name)
      AutoDim.trap_widget = nil
    end)
  end)

  describe("onClose cleanup", function()
    it(
      "should clean up trap_widget and restore frontlight on onClose while dimmed",
      function()
        Device:getPowerDevice():setIntensity(3)
        AutoDim.origin_fl = 10
        AutoDim.trap_widget = TrapWidget:new({ name = "AutoDim" })

        AutoDim:onClose()

        assert.is_nil(AutoDim.trap_widget)
        assert.are.equal(10, Device:getPowerDevice():frontlightIntensity())
      end
    )
  end)

  it("returns disabled table when Device:hasFrontlight() is false", function()
    local orig_has_frontlight = Device.hasFrontlight
    local orig_loaded = package.loaded["plugins/autodim.koplugin/main"]
    finally(function()
      Device.hasFrontlight = orig_has_frontlight
      package.loaded["plugins/autodim.koplugin/main"] = orig_loaded
    end)

    Device.hasFrontlight = function()
      return false
    end
    package.loaded["plugins/autodim.koplugin/main"] = nil
    local mod = require("plugins/autodim.koplugin/main")
    assert.are.same({ disabled = true }, mod)
  end)
end)
