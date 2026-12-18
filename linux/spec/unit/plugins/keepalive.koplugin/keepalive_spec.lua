describe("KeepAlive plugin tests", function()
  local Device, KeepAlive, UIManager, PluginShare, orig_toggle_keep_alive

  local gettext

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    gettext = require("gettext")
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    Device = require("device")
    UIManager = require("ui/uimanager")
    PluginShare = require("pluginshare")

    orig_toggle_keep_alive = Device.toggleKeepAlive
    Device.toggleKeepAlive = nil
    stub(Device, "isSDL")

    stub(UIManager, "show")
  end)

  after_each(function()
    if Device.toggleKeepAlive and Device.toggleKeepAlive.revert then
      Device.toggleKeepAlive:revert()
    end
    Device.toggleKeepAlive = orig_toggle_keep_alive
    Device.isSDL:revert()
    UIManager.show:revert()

    package.unload("plugins/keepalive.koplugin/main")
    PluginShare.keepalive = nil
    PluginShare.pause_auto_suspend = nil
  end)

  it(
    "delegates enable and disable to Device:toggleKeepAlive when toggleKeepAlive exists",
    function()
      stub(Device, "toggleKeepAlive")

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
      assert.is_falsy(menuItem.checked_func())

      local mock_touchmenu = {
        updateItems = spy.new(function() end),
      }
      menuItem.callback(mock_touchmenu)

      assert.stub(Device.toggleKeepAlive).was_called_with(Device, true)
      assert.stub(UIManager.show).was_called()
      local confirm_box = UIManager.show.calls[1].refs[2]
      assert.are.equal(gettext("Close"), confirm_box.cancel_text)
      assert.are.equal(gettext("Stay alive"), confirm_box.ok_text)

      confirm_box.ok_callback()
      assert.is_true(PluginShare.keepalive)
      assert.spy(mock_touchmenu.updateItems).was_called()

      menuItem.callback(mock_touchmenu)
      assert.stub(Device.toggleKeepAlive).was_called_with(Device, false)
      assert.is_false(PluginShare.keepalive)
    end
  )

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

    local mock_touchmenu = {
      updateItems = function() end,
    }
    menuItem.callback(mock_touchmenu)

    assert.are.equal(2, #UIManager.show.calls)
    local info_msg = UIManager.show.calls[1].refs[2]
    assert.are.equal(
      gettext("This is a dummy implementation of 'enable' function."),
      info_msg.text
    )

    local confirm_box = UIManager.show.calls[2].refs[2]
    assert.are.equal(gettext("Close"), confirm_box.cancel_text)

    confirm_box.ok_callback()

    UIManager.show:clear()
    menuItem.callback(mock_touchmenu)

    assert.are.equal(1, #UIManager.show.calls)
    local disable_msg = UIManager.show.calls[1].refs[2]
    assert.are.equal(
      gettext("This is a dummy implementation of 'disable' function."),
      disable_msg.text
    )
  end)

  it("is disabled on unsupported devices", function()
    Device.isSDL.returns(false)

    local KeepAliveClass = dofile("plugins/keepalive.koplugin/main.lua")
    assert.is_table(KeepAliveClass)
    assert.is_true(KeepAliveClass.disabled)
  end)

  it("calls toggleKeepAlive(false) when ConfirmBox is cancelled", function()
    stub(Device, "toggleKeepAlive")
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
    menuItem.callback(mock_touchmenu)

    assert.stub(Device.toggleKeepAlive).was_called_with(Device, true)
    local confirm_box = UIManager.show.calls[#UIManager.show.calls].refs[2]
    assert.is_table(confirm_box)

    confirm_box.cancel_callback()

    assert.stub(Device.toggleKeepAlive).was_called_with(Device, false)
    assert.is_false(PluginShare.keepalive)
  end)
end)
