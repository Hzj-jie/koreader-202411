describe("AutoSuspend main plugin module", function()
  local AutoSuspend, Device

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Device = require("device")
    local old_canSuspend = Device.canSuspend
    Device.canSuspend = function()
      return true
    end

    AutoSuspend = require("plugins/autosuspend.koplugin/main")
    Device.canSuspend = old_canSuspend
  end)

  it("should initialize AutoSuspend plugin and check enabled flags", function()
    local inst
    finally(function()
      if inst then
        inst:onClose()
      end
    end)

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }

    inst = AutoSuspend:new({ ui = mock_ui })
    assert.is_table(inst)
    assert.is_true(inst:_enabled())
  end)

  it(
    "should add AutoSuspend configuration items to main menu and trigger callbacks",
    function()
      local UIManager = require("ui/uimanager")
      local orig_show = UIManager.show
      local orig_timeout = G_reader_settings:read("auto_suspend_timeout_seconds")
      local shown_widgets = {}
      local inst
      finally(function()
        UIManager.show = orig_show
        if inst then
          inst:onClose()
        end
        if orig_timeout == nil then
          G_reader_settings:delete("auto_suspend_timeout_seconds")
        else
          G_reader_settings:save("auto_suspend_timeout_seconds", orig_timeout)
        end
      end)

      UIManager.show = function(self_uim, widget)
        table.insert(shown_widgets, widget)
      end

      local mock_menu = { updateItems = function() end }
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }

      inst = AutoSuspend:new({ ui = mock_ui })
      local menu_items = {}
      inst:addToMainMenu(menu_items)

      assert.is_table(menu_items.autosuspend)
      assert.is_string(menu_items.autosuspend.text_func())
      menu_items.autosuspend.callback(mock_menu)
      local autosuspend_spinner = shown_widgets[#shown_widgets]
      assert.is_table(autosuspend_spinner)
      autosuspend_spinner.callback({ hour = 1, min = 30 })
      assert.are.equal(5400, inst.auto_suspend_timeout_seconds)
      autosuspend_spinner.default_callback()
      assert.are.equal(0, autosuspend_spinner.hour_widget:getValue())
      assert.are.equal(15, autosuspend_spinner.min_widget:getValue())
      autosuspend_spinner.extra_callback({ onExit = function() end })
      assert.are.equal(-1, inst.auto_suspend_timeout_seconds)
    end
  )

  it(
    "should schedule suspend tasks and handle lifecycle events safely",
    function()
      local UIManager = require("ui/uimanager")
      local PowerD = Device:getPowerDevice()
      local orig_timeout = G_reader_settings:read("auto_suspend_timeout_seconds")
      local schedule_stub = stub(UIManager, "scheduleIn")
      local unschedule_stub = stub(UIManager, "unschedule")
      local idle_stub = stub(UIManager, "timeSinceLastUserAction", 0)
      local charging_stub = stub(PowerD, "isCharging", false)
      local inst
      finally(function()
        if inst then
          inst:onClose()
        end
        schedule_stub:revert()
        unschedule_stub:revert()
        idle_stub:revert()
        charging_stub:revert()
        if orig_timeout == nil then
          G_reader_settings:delete("auto_suspend_timeout_seconds")
        else
          G_reader_settings:save("auto_suspend_timeout_seconds", orig_timeout)
        end
      end)

      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }

      inst = AutoSuspend:new({ ui = mock_ui })
      local task = inst.task
      assert.is_function(task)
      assert.stub(schedule_stub).was_called_with(UIManager, 900, task)

      schedule_stub:clear()
      unschedule_stub:clear()
      inst:_schedule()
      assert.stub(schedule_stub).was_called_with(UIManager, 900, task)

      inst:_unschedule()
      assert.stub(unschedule_stub).was_called_with(UIManager, task)

      unschedule_stub:clear()
      inst:onSuspend()
      assert.stub(unschedule_stub).was_called_with(UIManager, task)

      schedule_stub:clear()
      unschedule_stub:clear()
      inst:onResume()
      assert.stub(unschedule_stub).was_called_with(UIManager, task)
      assert.stub(schedule_stub).was_called_with(UIManager, 900, task)

      unschedule_stub:clear()
      inst:onClose()
      assert.stub(unschedule_stub).was_called_with(UIManager, task)
      assert.is_nil(inst.task)
      inst = nil
    end
  )
end)
