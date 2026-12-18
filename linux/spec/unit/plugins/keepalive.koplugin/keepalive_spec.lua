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
    if type(Device.toggleKeepAlive) == "table" and Device.toggleKeepAlive.revert then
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

  it("supports Kindle via CLI fallback when liblipclua is unavailable", function()
    local ffiUtil = require("ffi/util")
    local lfs = require("libs/libkoreader-lfs")
    local tmp_dir = "/tmp/test_keepalive_cli_" .. ffiUtil.getpid()
    local get_bin = tmp_dir .. "/lipc-get-prop"
    local set_bin = tmp_dir .. "/lipc-set-prop"
    local cmd_log = tmp_dir .. "/cmd_log"
    local usid_path = tmp_dir .. "/usid"
    assert(lfs.mkdir(tmp_dir))

    local orig_open = io.open
    local orig_liblipclua = package.loaded["liblipclua"]
    local orig_libopenlipclua = package.loaded["libopenlipclua"]
    local orig_liblipcs = package.loaded["liblipcs"]
    local orig_kindle_dev = package.loaded["device/kindle/device"]

    package.loaded["liblipclua"] = nil
    package.loaded["libopenlipclua"] = nil
    package.unload("liblipcs")
    package.loaded["device/kindle/device"] = nil

    local LibLipcs = require("liblipcs")
    local orig_get = LibLipcs.lipc_get_prop
    local orig_set = LibLipcs.lipc_set_prop
    finally(function()
      io.open = orig_open
      LibLipcs.lipc_get_prop = orig_get
      LibLipcs.lipc_set_prop = orig_set
      LibLipcs:resetLipcs()
      package.loaded["liblipclua"] = orig_liblipclua
      package.loaded["libopenlipclua"] = orig_libopenlipclua
      package.loaded["liblipcs"] = orig_liblipcs
      package.loaded["device/kindle/device"] = orig_kindle_dev
      os.remove(get_bin)
      os.remove(set_bin)
      os.remove(cmd_log)
      os.remove(usid_path)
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
      { path = usid_path, body = "B024123456789012\n" },
    }) do
      local f = assert(orig_open(pair.path, "w"))
      f:write(pair.body)
      f:close()
      assert.are.equal(0, os.execute(string.format("chmod +x %q", pair.path)))
    end

    LibLipcs.lipc_get_prop = get_bin
    LibLipcs.lipc_set_prop = set_bin
    LibLipcs:resetLipcs()

    io.open = function(path, mode)
      if path == "/proc/usid" then
        return orig_open(usid_path, mode)
      end
      return orig_open(path, mode)
    end
    local KindleDev = require("device/kindle/device")
    io.open = orig_open
    Device.toggleKeepAlive = KindleDev.toggleKeepAlive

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
