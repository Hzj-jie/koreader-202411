local stub = require("luassert.stub")

describe("common_exit_menu_table", function()
  setup(function()
    require("commonrequire")
  end)

  it("should provide exit callbacks and respect device capabilities", function()
    local Device = require("device")
    local UIManager = require("ui/uimanager")

    local broadcast_events = {}
    local orig_broadcast = UIManager.broadcastEvent
    UIManager.broadcastEvent = function(self, ev)
      table.insert(broadcast_events, ev)
    end

    local orig_suspend = UIManager.suspend
    local suspended = false
    UIManager.suspend = function()
      suspended = true
    end

    local reboot_asked = false
    local orig_askForReboot = UIManager.askForReboot
    UIManager.askForReboot = function()
      reboot_asked = true
    end

    local poweroff_asked = false
    local orig_askForPowerOff = UIManager.askForPowerOff
    UIManager.askForPowerOff = function()
      poweroff_asked = true
    end

    -- Test default loading
    package.loaded["ui/elements/common_exit_menu_table"] = nil
    local exit_settings = require("ui/elements/common_exit_menu_table")

    if exit_settings.exit_menu and exit_settings.exit_menu.hold_callback then
      exit_settings.exit_menu.hold_callback()
      assert.is_true(#broadcast_events > 0)
    end

    if exit_settings.exit and exit_settings.exit.callback then
      exit_settings.exit.callback()
    end

    if
      exit_settings.restart_koreader and exit_settings.restart_koreader.callback
    then
      exit_settings.restart_koreader.callback()
    end

    if exit_settings.sleep and exit_settings.sleep.callback then
      exit_settings.sleep.callback()
      assert.is_true(suspended)
    end

    if exit_settings.reboot and exit_settings.reboot.callback then
      exit_settings.reboot.callback()
      assert.is_true(reboot_asked)
    end

    if exit_settings.poweroff and exit_settings.poweroff.callback then
      exit_settings.poweroff.callback()
      assert.is_true(poweroff_asked)
    end

    -- Test when canRestart is false
    local can_restart_stub = stub(Device, "canRestart", function()
      return false
    end)
    local LuaDefaults = require("luadefaults")
    local do_not_exit_stub = stub(LuaDefaults, "isTrue", function(self, key)
      if key == "DO_NOT_EXIT" then
        return false
      end
      return false
    end)
    package.loaded["ui/elements/common_exit_menu_table"] = nil
    local exit_no_restart = require("ui/elements/common_exit_menu_table")
    assert.is_not_nil(exit_no_restart.exit_menu)
    can_restart_stub:revert()
    do_not_exit_stub:revert()

    -- Clean up
    UIManager.broadcastEvent = orig_broadcast
    UIManager.suspend = orig_suspend
    UIManager.askForReboot = orig_askForReboot
    UIManager.askForPowerOff = orig_askForPowerOff
  end)

  it(
    "provides switch_lua menu item with correct runtime toggle text and restart event",
    function()
      local Device = require("device")
      local UIManager = require("ui/uimanager")
      local Version = require("version")
      local LuaDefaults = require("luadefaults")

      local orig_arg = _G.arg
      local orig_ffi = package.loaded.ffi

      finally(function()
        package.loaded.ffi = orig_ffi
        _G.arg = orig_arg
        package.loaded["ui/elements/common_exit_menu_table"] = nil
      end)

      package.loaded.ffi = { arch = "x64" }

      local broadcast_events = {}
      local orig_broadcast = UIManager.broadcastEvent
      UIManager.broadcastEvent = function(self, ev)
        table.insert(broadcast_events, ev)
      end

      -- 1. Test when running on standard Lua: switch text is "Switch to LuaJIT"
      _G.arg = { [-1] = "./lua", [0] = "reader.lua" }
      assert.is_false(Version:isLuaJIT())
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_settings = require("ui/elements/common_exit_menu_table")
      assert.is_not_nil(exit_settings.switch_lua)
      assert.is_true(exit_settings.switch_lua.close_menu)
      assert.are.equal("Switch to LuaJIT", exit_settings.switch_lua.text)

      -- 2. Test when running on LuaJIT with absolute path: switch text is "Switch to Lua"
      _G.arg = { [-1] = "/mnt/us/koreader/luajit", [0] = "reader.lua" }
      assert.is_true(Version:isLuaJIT())
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      exit_settings = require("ui/elements/common_exit_menu_table")
      assert.is_not_nil(exit_settings.switch_lua)
      assert.are.equal("Switch to Lua", exit_settings.switch_lua.text)

      -- 3. Test when running on LuaJIT with flags (e.g. -O3): switch text is "Switch to Lua"
      _G.arg = { [-2] = "./luajit", [-1] = "-O3", [0] = "./reader.lua" }
      assert.is_true(Version:isLuaJIT())
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      exit_settings = require("ui/elements/common_exit_menu_table")
      assert.is_not_nil(exit_settings.switch_lua)
      assert.are.equal("Switch to Lua", exit_settings.switch_lua.text)

      -- 4. Verify callback broadcasts Event:new("Restart", 89)
      broadcast_events = {}
      exit_settings.switch_lua.callback()
      assert.are.equal(1, #broadcast_events)
      assert.are.equal("onRestart", broadcast_events[1].handler)
      assert.are.equal(89, broadcast_events[1].args[1])

      -- 5. Verify switch_lua is nil when Device:canRestart() is false
      local can_restart_stub = stub(Device, "canRestart", function()
        return false
      end)
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_no_restart = require("ui/elements/common_exit_menu_table")
      assert.is_nil(exit_no_restart.switch_lua)
      can_restart_stub:revert()

      -- 6. Verify switch_lua remains non-nil when DO_NOT_EXIT is true and canRestart() is true
      local do_not_exit_stub = stub(LuaDefaults, "isTrue", function(self, key)
        if key == "DO_NOT_EXIT" then
          return true
        end
        return false
      end)
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_do_not_exit = require("ui/elements/common_exit_menu_table")
      assert.is_not_nil(exit_do_not_exit.switch_lua)
      do_not_exit_stub:revert()

      -- 7. Verify switch_lua is nil on riscv64
      package.loaded.ffi = { arch = "riscv64" }
      _G.arg = { [-1] = "./lua", [0] = "reader.lua" }
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_no_luajit = require("ui/elements/common_exit_menu_table")
      assert.is_nil(exit_no_luajit.switch_lua)

      -- Clean up
      UIManager.broadcastEvent = orig_broadcast
    end
  )

  it(
    "sets close_menu and hold_close_menu flags across exit menu variants",
    function()
      local Device = require("device")
      local LuaDefaults = require("luadefaults")

      local orig_can_suspend = Device.canSuspend
      local orig_can_reboot = Device.canReboot
      local orig_can_power_off = Device.canPowerOff
      local orig_can_restart = Device.canRestart
      local orig_is_true = LuaDefaults.isTrue
      finally(function()
        Device.canSuspend = orig_can_suspend
        Device.canReboot = orig_can_reboot
        Device.canPowerOff = orig_can_power_off
        Device.canRestart = orig_can_restart
        LuaDefaults.isTrue = orig_is_true
        package.loaded["ui/elements/common_exit_menu_table"] = nil
      end)

      local do_not_exit = false
      local can_restart = true
      Device.canSuspend = function()
        return true
      end
      Device.canReboot = function()
        return true
      end
      Device.canPowerOff = function()
        return true
      end
      Device.canRestart = function()
        return can_restart
      end
      LuaDefaults.isTrue = function(self, key)
        if key == "DO_NOT_EXIT" then
          return do_not_exit
        end
        return orig_is_true(self, key)
      end

      -- Default: canRestart = true, DO_NOT_EXIT = false
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_default = require("ui/elements/common_exit_menu_table")
      assert.is_true(exit_default.exit_menu.hold_close_menu)
      assert.is_true(exit_default.exit.close_menu)
      assert.is_true(exit_default.restart_koreader.close_menu)
      assert.is_true(exit_default.sleep.close_menu)
      assert.is_table(exit_default.reboot)
      assert.is_nil(exit_default.reboot.close_menu)
      assert.is_table(exit_default.poweroff)
      assert.is_nil(exit_default.poweroff.close_menu)

      -- DO_NOT_EXIT = true, canRestart = true
      do_not_exit = true
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_dne_restart = require("ui/elements/common_exit_menu_table")
      assert.is_table(exit_dne_restart.exit_menu)
      assert.is_nil(exit_dne_restart.exit_menu.hold_close_menu)

      -- DO_NOT_EXIT = true, canRestart = false
      can_restart = false
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_dne_no_restart = require("ui/elements/common_exit_menu_table")
      assert.is_nil(exit_dne_no_restart.exit_menu)

      -- DO_NOT_EXIT = false, canRestart = false
      do_not_exit = false
      package.loaded["ui/elements/common_exit_menu_table"] = nil
      local exit_no_restart = require("ui/elements/common_exit_menu_table")
      assert.is_true(exit_no_restart.exit_menu.close_menu)
    end
  )
end)
