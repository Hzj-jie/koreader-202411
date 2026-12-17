describe("KeepAlive plugin tests", function()
  local Device, KeepAlive, UIManager, PluginShare

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    Device = require("device")
    UIManager = require("ui/uimanager")
    PluginShare = require("pluginshare")

    stub(Device, "isCervantes")
    stub(Device, "isKobo")
    stub(Device, "isKindle")
    stub(Device, "isSDL")

    stub(UIManager, "show")
  end)

  after_each(function()
    Device.isCervantes:revert()
    Device.isKobo:revert()
    Device.isKindle:revert()
    Device.isSDL:revert()
    UIManager.show:revert()

    package.unload("plugins/keepalive.koplugin/main")
    PluginShare.keepalive = nil
    PluginShare.pause_auto_suspend = nil
  end)

  it("supports Cervantes and toggles pause_auto_suspend", function()
    Device.isCervantes.returns(true)

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    assert.is_nil(KeepAliveClass.disabled)

    local mock_ui = {
      menu = {
        registerToMainMenu = spy.new(function() end),
      },
    }
    local keepalive = KeepAliveClass:new({ ui = mock_ui })
    keepalive:init()

    assert
      .spy(mock_ui.menu.registerToMainMenu)
      .was_called_with(mock_ui.menu, keepalive)

    local menu_items = {}
    keepalive:addToMainMenu(menu_items)
    local menuItem = menu_items.keep_alive
    assert.is_table(menuItem)

    -- Initially disabled
    assert.is_falsy(menuItem.checked_func())

    -- Trigger callback to enable
    local mock_touchmenu = {
      updateItems = spy.new(function() end),
    }
    menuItem.callback(mock_touchmenu)

    -- Should set pause_auto_suspend to true
    assert.is_true(PluginShare.pause_auto_suspend)
    -- Should show ConfirmBox
    assert.stub(UIManager.show).was_called()
    local confirm_box = UIManager.show.calls[1].refs[2]
    assert.are.equal("Close", confirm_box.cancel_text)
    assert.are.equal("Stay alive", confirm_box.ok_text)

    -- Simulate clicking "Stay alive" (ok_callback)
    confirm_box.ok_callback()
    assert.is_true(PluginShare.keepalive)
    assert.spy(mock_touchmenu.updateItems).was_called()

    -- Now trigger callback again to disable
    menuItem.callback(mock_touchmenu)
    -- Should set pause_auto_suspend to false
    assert.is_false(PluginShare.pause_auto_suspend)
    assert.is_false(PluginShare.keepalive)
  end)

  it("supports Kobo and toggles pause_auto_suspend", function()
    Device.isKobo.returns(true)

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    assert.is_nil(KeepAliveClass.disabled)

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local keepalive = KeepAliveClass:new({ ui = mock_ui })
    keepalive:init()

    local menu_items = {}
    keepalive:addToMainMenu(menu_items)
    local menuItem = menu_items.keep_alive

    -- Trigger callback to enable
    local mock_touchmenu = {
      updateItems = function() end,
    }
    menuItem.callback(mock_touchmenu)

    -- Should set pause_auto_suspend to true
    assert.is_true(PluginShare.pause_auto_suspend)
  end)

  it("supports Kindle and calls LIPC preventScreenSaver", function()
    Device.isKindle.returns(true)

    -- Mock liblipclua
    local mock_handle = {
      set_int_property = spy.new(function() end),
      close = function() end,
    }
    local mock_lipc = {
      init = function()
        return mock_handle
      end,
    }
    package.loaded["liblipclua"] = mock_lipc
    package.loaded["libopenlipclua"] = mock_lipc

    -- We must unload liblipcs if it was loaded, to force it to re-evaluate haslipc
    package.unload("liblipcs")

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    assert.is_nil(KeepAliveClass.disabled)

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local keepalive = KeepAliveClass:new({ ui = mock_ui })
    keepalive:init()

    local menu_items = {}
    keepalive:addToMainMenu(menu_items)
    local menuItem = menu_items.keep_alive

    -- Trigger callback to enable
    local mock_touchmenu = {
      updateItems = function() end,
    }
    menuItem.callback(mock_touchmenu)

    -- Should call LIPC set_int_property with 1
    assert
      .spy(mock_handle.set_int_property)
      .was_called_with(mock_handle, "com.lab126.powerd", "preventScreenSaver", 1)

    -- Should show ConfirmBox
    assert.stub(UIManager.show).was_called()
    local confirm_box = UIManager.show.calls[1].refs[2]

    -- Confirm "Stay alive"
    confirm_box.ok_callback()
    assert.is_true(PluginShare.keepalive)

    -- Trigger callback again to disable
    menuItem.callback(mock_touchmenu)

    -- Should call LIPC set_int_property with 0
    assert
      .spy(mock_handle.set_int_property)
      .was_called_with(mock_handle, "com.lab126.powerd", "preventScreenSaver", 0)
    assert.is_false(PluginShare.keepalive)

    -- Cleanup package.loaded
    package.loaded["liblipclua"] = nil
    package.loaded["libopenlipclua"] = nil
    package.unload("liblipcs")
  end)

  it("supports Kindle via CLI fallback when liblipclua is unavailable", function()
    local ffiUtil = require("ffi/util")
    local lfs = require("libs/libkoreader-lfs")
    local tmp_dir = "/tmp/test_keepalive_cli_" .. ffiUtil.getpid()
    local get_bin = tmp_dir .. "/lipc-get-prop"
    local set_bin = tmp_dir .. "/lipc-set-prop"
    local cmd_log = tmp_dir .. "/cmd_log"
    lfs.mkdir(tmp_dir)

    Device.isKindle.returns(true)
    package.loaded["liblipclua"] = nil
    package.loaded["libopenlipclua"] = nil
    package.unload("liblipcs")

    local LibLipcs = require("liblipcs")
    local orig_get = LibLipcs.lipc_get_prop
    local orig_set = LibLipcs.lipc_set_prop
    finally(function()
      LibLipcs.lipc_get_prop = orig_get
      LibLipcs.lipc_set_prop = orig_set
      LibLipcs:resetLipcs()
      package.unload("liblipcs")
      os.remove(get_bin)
      os.remove(set_bin)
      os.remove(cmd_log)
      lfs.rmdir(tmp_dir)
    end)

    for _, pair in ipairs({
      { path = get_bin, body = "#!/bin/sh\nexit 0\n" },
      {
        path = set_bin,
        body = string.format(
          "#!/bin/sh\nprintf '%%s|%%s|%%s|%%s\\n' \"$1\" \"$2\" \"$3\" \"$4\" >> %q\n",
          cmd_log
        ),
      },
    }) do
      local f = assert(io.open(pair.path, "w"))
      f:write(pair.body)
      f:close()
      assert.are.equal(0, os.execute(string.format("chmod +x %q", pair.path)))
    end

    LibLipcs.lipc_get_prop = get_bin
    LibLipcs.lipc_set_prop = set_bin
    LibLipcs:resetLipcs()

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    local keepalive = KeepAliveClass:new({
      ui = { menu = { registerToMainMenu = function() end } },
    })
    keepalive:init()

    local menu_items = {}
    keepalive:addToMainMenu(menu_items)
    local menuItem = menu_items.keep_alive

    local mock_touchmenu = { updateItems = function() end }
    menuItem.callback(mock_touchmenu)
    UIManager.show.calls[1].refs[2].ok_callback()
    menuItem.callback(mock_touchmenu)

    local lf = assert(io.open(cmd_log, "r"))
    local logged = lf:read("*a")
    lf:close()
    assert.are.equal(
      "-i|com.lab126.powerd|preventScreenSaver|1\n"
        .. "-i|com.lab126.powerd|preventScreenSaver|0\n",
      logged
    )
    assert.is_false(PluginShare.keepalive)
  end)

  it("supports SDL and shows InfoMessage", function()
    Device.isSDL.returns(true)

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    assert.is_nil(KeepAliveClass.disabled)

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local keepalive = KeepAliveClass:new({ ui = mock_ui })
    keepalive:init()

    local menu_items = {}
    keepalive:addToMainMenu(menu_items)
    local menuItem = menu_items.keep_alive

    -- Trigger callback to enable
    local mock_touchmenu = {
      updateItems = function() end,
    }
    menuItem.callback(mock_touchmenu)

    -- Should show InfoMessage then ConfirmBox
    assert.are.equal(2, #UIManager.show.calls)
    local info_msg = UIManager.show.calls[1].refs[2]
    assert.are.equal(
      "This is a dummy implementation of 'enable' function.",
      info_msg.text
    )

    local confirm_box = UIManager.show.calls[2].refs[2]
    assert.are.equal("Close", confirm_box.cancel_text)

    -- Simulate clicking "Stay alive" to set PluginShare.keepalive = true
    confirm_box.ok_callback()

    -- Trigger disable
    UIManager.show:clear()
    menuItem.callback(mock_touchmenu)

    assert.are.equal(1, #UIManager.show.calls)
    local disable_msg = UIManager.show.calls[1].refs[2]
    assert.are.equal(
      "This is a dummy implementation of 'disable' function.",
      disable_msg.text
    )
  end)

  it("is disabled on unsupported devices", function()
    Device.isCervantes.returns(false)
    Device.isKobo.returns(false)
    Device.isKindle.returns(false)
    Device.isSDL.returns(false)

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    assert.is_table(KeepAliveClass)
    assert.is_true(KeepAliveClass.disabled)
  end)

  it("restores pause_auto_suspend when ConfirmBox is cancelled", function()
    Device.isKobo.returns(true)
    PluginShare.pause_auto_suspend = false
    PluginShare.keepalive = false

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    local mock_ui = {
      menu = { registerToMainMenu = function() end },
    }
    local keepalive = KeepAliveClass:new({ ui = mock_ui })
    keepalive:init()

    local menu_items = {}
    keepalive:addToMainMenu(menu_items)
    local menuItem = menu_items.keep_alive

    local mock_touchmenu = { updateItems = function() end }
    -- User taps "Keep alive" menu item:
    menuItem.callback(mock_touchmenu)

    -- The plugin immediately enables pause_auto_suspend and displays the ConfirmBox:
    assert.is_true(PluginShare.pause_auto_suspend)
    local confirm_box = UIManager.show.calls[#UIManager.show.calls].refs[2]
    assert.is_table(confirm_box)

    -- User dismisses the dialog via the "Close" button (cancel_callback):
    confirm_box.cancel_callback()

    assert.is_false(PluginShare.pause_auto_suspend)
  end)
end)
