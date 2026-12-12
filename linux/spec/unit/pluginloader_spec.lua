describe("PluginLoader module", function()
  local PluginLoader
  local lfs
  local orig_dir, orig_attributes, orig_dofile, orig_require
  local orig_read, orig_readTableRef, orig_package_path
  local mock_disabled_plugins = {}
  local mock_extra_paths = nil

  setup(function()
    require("commonrequire")
    PluginLoader = require("pluginloader")
    lfs = require("libs/libkoreader-lfs")

    orig_dir = lfs.dir
    orig_attributes = lfs.attributes
    orig_dofile = _G.dofile
    orig_read = G_reader_settings.read
    orig_readTableRef = G_reader_settings.readTableRef

    -- Mock lfs.dir
    lfs.dir = function(path)
      if path == "plugins" then
        local list =
          { "checkers.koplugin", "mock2.koplugin", "zsync.koplugin", ".", ".." }
        local i = 0
        return function()
          i = i + 1
          return list[i]
        end
      elseif path == "/extra/plugins" then
        local list = { "extra1.koplugin", ".", ".." }
        local i = 0
        return function()
          i = i + 1
          return list[i]
        end
      end
      return orig_dir(path)
    end

    -- Mock lfs.attributes
    lfs.attributes = function(path, request)
      local path_str = tostring(path)
      if
        string.find(path_str, "checkers.koplugin")
        or string.find(path_str, "mock2.koplugin")
        or string.find(path_str, "zsync.koplugin")
        or string.find(path_str, "extra1.koplugin")
      then
        if request == "mode" or not request then
          if
            string.match(path_str, "%.koplugin$")
            or path_str == "/extra/plugins"
          then
            return "directory"
          else
            return "file"
          end
        end
      elseif path_str == "/extra/plugins" then
        if request == "mode" or not request then
          return "directory"
        end
      end
      return orig_attributes(path, request)
    end

    orig_require = _G.require

    -- Mock require
    _G.require = function(path)
      local path_str = tostring(path)
      if string.find(path_str, "checkers.koplugin") then
        if string.find(path_str, "main") then
          return {
            name = "checkers",
            disabled = false,
            new = function(self, o)
              o = o or {}
              setmetatable(o, self)
              self.__index = self
              return o
            end,
          }
        elseif string.find(path_str, "_meta") then
          return {
            fullname = "Checkers Game",
            description = "Classic checkers board game",
          }
        end
      elseif string.find(path_str, "mock2.koplugin") then
        -- mock2 might be loaded as meta if disabled
        if string.find(path_str, "main") or string.find(path_str, "_meta") then
          if
            mock_disabled_plugins["mock2"]
            and string.find(path_str, "_meta")
          then
            return {
              fullname = "Mock 2 Plugin (Disabled)",
              description = "Description for Mock 2 (Disabled)",
            }
          end
          return {
            name = "Mock2",
            disabled = false,
            new = function(self, o)
              o = o or {}
              setmetatable(o, self)
              self.__index = self
              return o
            end,
          }
        end
      elseif string.find(path_str, "extra1.koplugin") then
        if string.find(path_str, "main") then
          return {
            name = "Extra1",
            disabled = false,
          }
        elseif string.find(path_str, "_meta") then
          return {
            fullname = "Extra 1 Plugin",
            description = "Description for Extra 1",
          }
        end
      end
      return orig_require(path)
    end

    -- We can keep a dummy dofile mock just in case anything else calls it from our legacy behavior
    _G.dofile = _G.require

    -- Mock G_reader_settings
    G_reader_settings.read = function(self, key)
      if key == "extra_plugin_paths" then
        return mock_extra_paths
      end
      return orig_read(self, key)
    end

    G_reader_settings.readTableRef = function(self, key)
      if key == "plugins_disabled" then
        return mock_disabled_plugins
      end
      return orig_readTableRef(self, key)
    end
  end)

  teardown(function()
    lfs.dir = orig_dir
    lfs.attributes = orig_attributes
    _G.require = orig_require
    _G.dofile = orig_dofile
    G_reader_settings.read = orig_read
    G_reader_settings.readTableRef = orig_readTableRef
  end)

  before_each(function()
    -- Reset PluginLoader state
    orig_package_path = package.path
    PluginLoader.enabled_plugins = nil
    PluginLoader.disabled_plugins = nil
    PluginLoader.all_plugins = nil
    PluginLoader.plugin_enabled = false
    PluginLoader.plugin_disabled = false
    PluginLoader.plugins_disabled = nil
    mock_disabled_plugins = {}
    mock_extra_paths = nil
  end)

  after_each(function()
    package.path = orig_package_path
  end)

  describe("loadPlugins", function()
    it("should load enabled plugins and ignore obsolete ones", function()
      mock_disabled_plugins["checkers"] = false
      local enabled, disabled = PluginLoader:loadPlugins()
      assert.truthy(enabled)
      assert.truthy(disabled)

      -- Should load checkers and mock2 (both enabled by default/settings)
      -- Obsolete should be ignored
      assert.are.equal(2, #enabled)
      assert.are.equal(0, #disabled)

      local names = {}
      for _, p in ipairs(enabled) do
        names[p.name] = p
      end
      assert.truthy(names["checkers"])
      assert.truthy(names["Mock2"])
      assert.are.equal("Checkers Game", names["checkers"].fullname)
    end)

    it("should handle disabled plugins", function()
      mock_disabled_plugins["checkers"] = false
      mock_disabled_plugins["mock2"] = true

      local enabled, disabled = PluginLoader:loadPlugins()
      assert.are.equal(1, #enabled)
      assert.are.equal(1, #disabled)

      assert.are.equal("checkers", enabled[1].name)
      -- Disabled plugin module is the meta module in our mock
      assert.are.equal("Mock 2 Plugin (Disabled)", disabled[1].fullname)
    end)

    it("should load plugins from extra_plugin_paths", function()
      mock_disabled_plugins["checkers"] = false
      mock_extra_paths = "/extra/plugins"

      local enabled = PluginLoader:loadPlugins()
      -- checkers, mock2, and extra1
      assert.are.equal(3, #enabled)

      local found_extra = false
      for _, p in ipairs(enabled) do
        if p.name == "Extra1" then
          found_extra = true
          assert.are.equal("Extra 1 Plugin", p.fullname)
        end
      end
      assert.is_true(found_extra)
    end)

    it(
      "should warn and continue when extra_plugin_paths entry cannot be opened",
      function()
        local logger = require("logger")
        local orig_warn = logger.warn
        local warned_path, warned_err
        logger.warn = function(msg, path, err)
          warned_path = path
          warned_err = err
        end
        finally(function()
          logger.warn = orig_warn
          mock_extra_paths = nil
        end)

        mock_disabled_plugins["checkers"] = false
        mock_extra_paths = { "/nonexistent/extra/plugins", "/extra/plugins" }

        local enabled = PluginLoader:loadPlugins()
        assert.is_not_nil(warned_path)
        assert.are.equal("/nonexistent/extra/plugins", warned_path)
        assert.is_not_nil(warned_err)
        assert.is_nil(
          package.path:find("/nonexistent/extra/plugins/?.lua", 1, true)
        )
        assert.is_not_nil(package.path:find("/extra/plugins/?.lua", 1, true))

        local found_extra = false
        for _, p in ipairs(enabled) do
          if p.name == "Extra1" then
            found_extra = true
          end
        end
        assert.is_true(found_extra)
      end
    )
  end)

  describe("genPluginManagerMenu", function()
    it("should generate menu items for plugins", function()
      mock_disabled_plugins["checkers"] = false
      mock_disabled_plugins["mock2"] = true
      local menu_item = PluginLoader:genPluginManagerMenu()
      assert.truthy(menu_item)
      assert.are.equal("Plugin management", menu_item.text)
      assert.is_function(menu_item.onMenuSwitched)
      local menu = menu_item.sub_item_table
      assert.truthy(menu)
      -- checkers and mock2 should be in the menu
      assert.are.equal(2, #menu)

      -- They should be sorted by fullname
      -- "Checkers Game" vs "Mock 2 Plugin (Disabled)"
      assert.are.equal("Checkers Game", menu[1].text)
      assert.are.equal("Mock 2 Plugin (Disabled)", menu[2].text)

      assert.is_true(menu[1].checked_func())
      assert.is_false(menu[2].checked_func())
    end)
  end)

  describe("default-disable via list", function()
    it(
      "should dynamically disable plugin by default when present in default disabled list on first start",
      function()
        local enabled, disabled = PluginLoader:loadPlugins()
        assert.are.equal(1, #enabled)
        assert.are.equal(1, #disabled)
        assert.are.equal("Mock2", enabled[1].name)
        assert.are.equal("checkers", disabled[1].name)
      end
    )

    it(
      "should preserve enabled status when toggled to true/enabled by user",
      function()
        -- 1. Initial start: plugin is disabled by default
        local _, disabled = PluginLoader:loadPlugins()
        assert.are.equal(1, #disabled)
        assert.are.equal("checkers", disabled[1].name)

        -- 2. Simulate User toggles it to enable in the Plugin Manager
        local menu = PluginLoader:genPluginManagerMenu().sub_item_table
        -- menu[1] is checkers (since it is sorted: "Checkers Game" vs "Mock2")
        assert.are.equal("Checkers Game", menu[1].text)
        assert.is_false(menu[1].checked_func()) -- Currently disabled

        -- Trigger the toggle callback
        menu[1].callback()

        -- The toggle should set it to false (meaning not disabled) in G_reader_settings
        assert.is_false(mock_disabled_plugins["checkers"])

        -- 3. Reset loader state for next startup simulation
        PluginLoader.enabled_plugins = nil
        PluginLoader.disabled_plugins = nil
        PluginLoader.all_plugins = nil

        -- 4. Next start: should load as enabled because state is false (not nil)
        local new_enabled, new_disabled = PluginLoader:loadPlugins()
        assert.are.equal(2, #new_enabled)
        assert.are.equal(0, #new_disabled)

        local names = {}
        for _, p in ipairs(new_enabled) do
          names[p.name] = true
        end
        assert.is_true(names["checkers"])
        assert.is_true(names["Mock2"])
      end
    )
  end)

  describe("Settings Storage and Defaults", function()
    local orig_ask
    local UIManager

    setup(function()
      UIManager = require("ui/uimanager")
      orig_ask = UIManager.askForRestart
      UIManager.askForRestart = function() end
    end)

    teardown(function()
      UIManager.askForRestart = orig_ask
    end)

    it(
      "should respect DEFAULT_DISABLED_PLUGINS and store nil if value matches default",
      function()
        -- Reset all_plugins cache first
        PluginLoader.all_plugins = nil
        PluginLoader.enabled_plugins = nil
        PluginLoader.disabled_plugins = nil

        -- 1. Initialize enabled mock2, disabled checkers
        mock_disabled_plugins["checkers"] = true
        mock_disabled_plugins["mock2"] = nil -- nil means default (enabled)

        local menu_items = PluginLoader:genPluginManagerMenu().sub_item_table
        local checkers_item, mock2_item
        for _, item in ipairs(menu_items) do
          if item.text == "Checkers Game" then
            checkers_item = item
          elseif item.text == "Mock 2 Plugin" then
            mock2_item = item
          elseif item.text == "Mock2" then
            mock2_item = item
          end
        end
        assert.truthy(checkers_item)
        assert.truthy(mock2_item)

        -- Toggle mock2 to disabled (custom disable) -> should store true
        mock2_item.callback()
        assert.is_true(mock_disabled_plugins["mock2"])

        -- Toggle mock2 back to enabled (default state) -> should store nil
        mock2_item.callback()
        assert.is_nil(mock_disabled_plugins["mock2"])

        -- Toggle checkers to enabled (custom enable) -> should store false
        checkers_item.callback()
        assert.is_false(mock_disabled_plugins["checkers"])

        -- Toggle checkers back to disabled (default state) -> should store nil
        checkers_item.callback()
        assert.is_nil(mock_disabled_plugins["checkers"])
      end
    )
  end)

  describe("onMenuSwitched and deferred reload prompt", function()
    local orig_ask_reload, orig_ask_restart
    local reload_prompt_msg = nil
    local reload_called = false
    local restart_called = false

    setup(function()
      local UIManager = require("ui/uimanager")
      orig_ask_reload = UIManager.askForRestartOrReload
      orig_ask_restart = UIManager.askForRestart

      UIManager.askForRestartOrReload = function(self, msg)
        reload_called = true
        reload_prompt_msg = msg
      end

      UIManager.askForRestart = function(self, msg)
        restart_called = true
      end
    end)

    teardown(function()
      local UIManager = require("ui/uimanager")
      UIManager.askForRestartOrReload = orig_ask_reload
      UIManager.askForRestart = orig_ask_restart
    end)

    before_each(function()
      reload_called = false
      restart_called = false
      reload_prompt_msg = nil
    end)

    it(
      "does not prompt immediately on item toggle, and prompts on onMenuSwitched",
      function()
        local menu_item = PluginLoader:genPluginManagerMenu()
        assert.is_not_nil(menu_item)
        assert.is_function(menu_item.onMenuSwitched)
        assert.are.equal("Plugin management", menu_item.text)
        local plugin_table = menu_item.sub_item_table
        assert.is_not_nil(plugin_table)

        -- Prior to toggle, onMenuSwitched should not prompt
        menu_item:onMenuSwitched()
        assert.is_false(reload_called)

        -- Toggle first item
        plugin_table[1].callback()

        -- Immediately after toggle, NO prompt should have been shown,
        -- and plugin caches should remain intact until restart
        assert.is_false(reload_called)
        assert.is_false(restart_called)
        assert.is_not_nil(PluginLoader.enabled_plugins)
        assert.is_not_nil(PluginLoader.disabled_plugins)

        -- Toggle second item as well
        plugin_table[2].callback()
        assert.is_false(reload_called)
        assert.is_false(restart_called)

        -- Now trigger onMenuSwitched on the parent menu item
        menu_item:onMenuSwitched()

        -- Should prompt now!
        assert.is_true(restart_called)
        assert.is_false(reload_called)

        -- Calling onMenuSwitched again without further changes should NOT prompt again
        restart_called = false
        menu_item:onMenuSwitched()
        assert.is_false(restart_called)
      end
    )

    it(
      "prompts for restart when returning from plugin submenu via TouchMenu backToUpperMenu",
      function()
        local TouchMenu = require("ui/widget/touchmenu")
        local plugin_menu_item = PluginLoader:genPluginManagerMenu()
        local root_tab = {
          text = "Tools",
          icon = "dummy",
          plugin_menu_item,
        }
        local touch_menu = TouchMenu:new({
          tab_item_table = { root_tab },
        })

        -- Select parent item to enter submenu
        touch_menu:onMenuSelect(plugin_menu_item)
        assert.are.equal(plugin_menu_item.sub_item_table, touch_menu.item_table)
        assert.is_false(restart_called)

        -- Select first plugin row to toggle (checked_func keeps menu in submenu)
        touch_menu:onMenuSelect(touch_menu.item_table[1])
        assert.is_false(restart_called)

        -- Navigate back to upper menu (triggers onMenuSwitched on child row before popping stack)
        touch_menu:backToUpperMenu()
        assert.is_true(restart_called)
        assert.is_false(reload_called)
      end
    )
  end)

  describe("network capability gating", function()
    it(
      "disables httpinspector when Device:hasNetwork() is false while keeping exporter and statistics enabled",
      function()
        local Device = require("device")
        local orig_has_network = Device.hasNetwork
        local orig_http = package.loaded["plugins/httpinspector.koplugin/main"]
        local orig_exporter = package.loaded["plugins/exporter.koplugin/main"]
        local orig_statistics =
          package.loaded["plugins/statistics.koplugin/main"]
        finally(function()
          Device.hasNetwork = orig_has_network
          package.loaded["plugins/httpinspector.koplugin/main"] = orig_http
          package.loaded["plugins/exporter.koplugin/main"] = orig_exporter
          package.loaded["plugins/statistics.koplugin/main"] = orig_statistics
        end)

        Device.hasNetwork = function()
          return false
        end
        package.loaded["plugins/httpinspector.koplugin/main"] = nil
        package.loaded["plugins/exporter.koplugin/main"] = nil
        package.loaded["plugins/statistics.koplugin/main"] = nil

        local http_mod = require("plugins/httpinspector.koplugin/main")
        local exporter_mod = require("plugins/exporter.koplugin/main")
        local stats_mod = require("plugins/statistics.koplugin/main")

        assert.are.same({ disabled = true }, http_mod)
        assert.is_falsy(exporter_mod.disabled)
        assert.is_function(exporter_mod.addToMainMenu)
        assert.is_falsy(stats_mod.disabled)
        assert.is_function(stats_mod.addToMainMenu)
      end
    )
  end)

  describe("invisible plugins", function()
    it(
      "keeps backgroundrunner and gestures enabled even if disabled in settings and hides them from Plugin management",
      function()
        local prev_dir = lfs.dir
        local prev_attr = lfs.attributes
        local prev_req = _G.require
        local prev_dofile = _G.dofile
        finally(function()
          lfs.dir = prev_dir
          lfs.attributes = prev_attr
          _G.require = prev_req
          _G.dofile = prev_dofile
        end)

        lfs.dir = function(path)
          if path == "plugins" then
            local list = {
              "checkers.koplugin",
              "backgroundrunner.koplugin",
              "gestures.koplugin",
              ".",
              "..",
            }
            local i = 0
            return function()
              i = i + 1
              return list[i]
            end
          end
          return prev_dir(path)
        end

        lfs.attributes = function(path, request)
          local path_str = tostring(path)
          if
            path_str:find("backgroundrunner.koplugin", 1, true)
            or path_str:find("gestures.koplugin", 1, true)
          then
            if request == "mode" or not request then
              return path_str:match("%.koplugin$") and "directory" or "file"
            end
          end
          return prev_attr(path, request)
        end

        _G.require = function(path)
          local path_str = tostring(path)
          if path_str:find("backgroundrunner.koplugin", 1, true) then
            if path_str:find("main", 1, true) then
              return { name = "backgroundrunner" }
            elseif path_str:find("_meta", 1, true) then
              return {
                name = "backgroundrunner",
                fullname = "Background runner",
              }
            end
          elseif path_str:find("gestures.koplugin", 1, true) then
            if path_str:find("main", 1, true) then
              return { name = "gestures" }
            end
          end
          return prev_req(path)
        end
        _G.dofile = _G.require

        mock_disabled_plugins["checkers"] = false
        mock_disabled_plugins["backgroundrunner"] = true
        mock_disabled_plugins["gestures"] = true

        local enabled, disabled = PluginLoader:loadPlugins()
        assert.is_false(mock_disabled_plugins["backgroundrunner"])
        assert.is_false(mock_disabled_plugins["gestures"])
        assert.are.equal(3, #enabled)
        assert.are.equal(0, #disabled)

        local enabled_names = {}
        for _, p in ipairs(enabled) do
          enabled_names[p.name] = true
        end
        assert.is_true(enabled_names["checkers"])
        assert.is_true(enabled_names["backgroundrunner"])
        assert.is_true(enabled_names["gestures"])

        local menu = PluginLoader:genPluginManagerMenu().sub_item_table
        assert.are.equal(1, #menu)
        assert.are.equal("Checkers Game", menu[1].text)
      end
    )
  end)
end)

describe("PluginLoader real require & ffi/loadlib integration", function()
  local PluginLoader, DataStorage, lfs, util
  local cleanup_paths

  local function write_file(path, content)
    local f = assert(io.open(path, "w"))
    f:write(content)
    f:close()
  end

  local function rm_rf(dir)
    if lfs.attributes(dir, "mode") ~= "directory" then
      os.remove(dir)
      return
    end
    for entry in lfs.dir(dir) do
      if entry ~= "." and entry ~= ".." then
        local child = dir .. "/" .. entry
        if lfs.attributes(child, "mode") == "directory" then
          rm_rf(child)
        else
          os.remove(child)
        end
      end
    end
    lfs.rmdir(dir)
  end

  setup(function()
    require("commonrequire")
    PluginLoader = require("pluginloader")
    DataStorage = require("datastorage")
    lfs = require("libs/libkoreader-lfs")
    util = require("util")
    cleanup_paths = {}
  end)

  after_each(function()
    for i = #cleanup_paths, 1, -1 do
      rm_rf(cleanup_paths[i])
      cleanup_paths[i] = nil
    end
  end)

  it(
    "loads plugins from data_dir/plugins and absolute/relative extra_plugin_paths with lazy submodule requires and deduplicated package.path",
    function()
      local cwd = lfs.currentdir()
      assert.are.equal("/", cwd:sub(1, 1))
      local tmp_data = cwd .. "/test_ext_plugins_data"
      local tmp_abs = cwd .. "/test_ext_plugins_abs"
      local tmp_rel = "test_ext_plugins_rel"
      table.insert(cleanup_paths, tmp_data)
      table.insert(cleanup_paths, tmp_abs)
      table.insert(cleanup_paths, tmp_rel)

      local data_plug = tmp_data .. "/plugins/ext_data_test.koplugin"
      local abs_plug = tmp_abs .. "/ext_abs_test.koplugin"
      local rel_plug = tmp_rel .. "/ext_rel_test.koplugin"
      util.makePath(tmp_data .. "/cache")
      util.makePath(tmp_data .. "/settings")
      util.makePath(data_plug)
      util.makePath(abs_plug)
      util.makePath(rel_plug)
      write_file(
        data_plug .. "/_meta.lua",
        'return { fullname = "Data Dir Test Plugin", description = "data" }\n'
      )
      write_file(
        data_plug .. "/main.lua",
        'return { name = "ext_data_test" }\n'
      )
      write_file(
        abs_plug .. "/_meta.lua",
        'return { fullname = "Abs Test Plugin", description = "abs" }\n'
      )
      write_file(abs_plug .. "/sub.lua", 'return { value = "sub_ok" }\n')
      write_file(abs_plug .. "/lazy_sub.lua", 'return { value = "lazy_ok" }\n')
      write_file(
        abs_plug .. "/main.lua",
        'local sub = require("ext_abs_test.koplugin/sub")\n'
          .. 'local M = { name = "ext_abs_test", sub_value = sub.value }\n'
          .. "function M:loadLazy()\n"
          .. '  return require("ext_abs_test.koplugin/lazy_sub").value\n'
          .. "end\n"
          .. "return M\n"
      )
      write_file(
        rel_plug .. "/_meta.lua",
        'return { fullname = "Rel Test Plugin", description = "rel" }\n'
      )
      write_file(rel_plug .. "/main.lua", 'return { name = "ext_rel_test" }\n')

      local orig_package_path = package.path
      local orig_getDataDir = DataStorage.getDataDir
      local orig_enabled = PluginLoader.enabled_plugins
      local orig_disabled = PluginLoader.disabled_plugins
      local orig_all = PluginLoader.all_plugins
      local orig_plugins_disabled = PluginLoader.plugins_disabled
      local orig_extra = G_reader_settings:read("extra_plugin_paths")
      local loaded_keys = {
        "ext_data_test.koplugin/main",
        "ext_data_test.koplugin/_meta",
        "ext_abs_test.koplugin/main",
        "ext_abs_test.koplugin/_meta",
        "ext_abs_test.koplugin/sub",
        "ext_abs_test.koplugin/lazy_sub",
        "ext_rel_test.koplugin/main",
        "ext_rel_test.koplugin/_meta",
      }
      finally(function()
        package.path = orig_package_path
        DataStorage.getDataDir = orig_getDataDir
        PluginLoader.enabled_plugins = orig_enabled
        PluginLoader.disabled_plugins = orig_disabled
        PluginLoader.all_plugins = orig_all
        PluginLoader.plugins_disabled = orig_plugins_disabled
        G_reader_settings:save("extra_plugin_paths", orig_extra)
        for _, key in ipairs(loaded_keys) do
          package.loaded[key] = nil
        end
      end)

      package.path = "common/?.lua;frontend/?.lua;./?.lua"
      DataStorage.getDataDir = function()
        return tmp_data
      end
      PluginLoader.enabled_plugins = nil
      PluginLoader.disabled_plugins = nil
      PluginLoader.all_plugins = nil
      PluginLoader.plugins_disabled = nil
      G_reader_settings:save(
        "extra_plugin_paths",
        { tmp_abs .. "/", tmp_rel .. "/", tmp_abs .. "//" }
      )

      local enabled = PluginLoader:loadPlugins()
      local by_name = {}
      for _, p in ipairs(enabled) do
        by_name[p.name] = p
      end

      assert.is_table(by_name["ext_data_test"])
      assert.are.equal(
        "Data Dir Test Plugin",
        by_name["ext_data_test"].fullname
      )
      assert.are.equal(
        tmp_data .. "/plugins/ext_data_test.koplugin",
        by_name["ext_data_test"].path
      )
      assert.is_nil(by_name["ext_data_test"].path:find("//", 1, true))

      assert.is_table(by_name["ext_abs_test"])
      assert.are.equal("Abs Test Plugin", by_name["ext_abs_test"].fullname)
      assert.are.equal("sub_ok", by_name["ext_abs_test"].sub_value)
      assert.are.equal("lazy_ok", by_name["ext_abs_test"]:loadLazy())
      assert.are.equal(
        tmp_abs .. "/ext_abs_test.koplugin",
        by_name["ext_abs_test"].path
      )
      assert.is_nil(by_name["ext_abs_test"].path:find("//", 1, true))

      assert.is_table(by_name["ext_rel_test"])
      assert.are.equal("Rel Test Plugin", by_name["ext_rel_test"].fullname)
      assert.are.equal(
        tmp_rel .. "/ext_rel_test.koplugin",
        by_name["ext_rel_test"].path
      )
      assert.is_nil(by_name["ext_rel_test"].path:find("//", 1, true))

      -- Repeated loadPlugins() and trailing-slash aliases must not duplicate package.path entries.
      local path_after_first = package.path
      PluginLoader.enabled_plugins = nil
      PluginLoader.disabled_plugins = nil
      PluginLoader:loadPlugins()
      assert.are.equal(path_after_first, package.path)

      local function count_exact_template(tmpl)
        local padded = ";" .. package.path .. ";"
        local needle = ";" .. tmpl .. ";"
        local count, pos = 0, 1
        while true do
          local s, e = padded:find(needle, pos, true)
          if not s then
            break
          end
          count = count + 1
          pos = e
        end
        return count
      end

      assert.are.equal(1, count_exact_template(tmp_data .. "/plugins/?.lua"))
      assert.are.equal(1, count_exact_template(tmp_abs .. "/?.lua"))
      assert.are.equal(1, count_exact_template(tmp_rel .. "/?.lua"))
    end
  )

  it(
    "skips duplicate plugin_code_name across lookup paths while keeping the first instance",
    function()
      local cwd = lfs.currentdir()
      local dir_first = cwd .. "/test_dup_plugins_1"
      local dir_second = cwd .. "/test_dup_plugins_2"
      table.insert(cleanup_paths, dir_first)
      table.insert(cleanup_paths, dir_second)

      local plug_first = dir_first .. "/dup_test.koplugin"
      local plug_second = dir_second .. "/dup_test.koplugin"
      util.makePath(plug_first)
      util.makePath(plug_second)
      write_file(
        plug_first .. "/_meta.lua",
        'return { fullname = "First Dup", description = "first" }\n'
      )
      write_file(plug_first .. "/sub.lua", 'return { src = "first" }\n')
      write_file(
        plug_first .. "/main.lua",
        'return { name = "dup_test", origin = "first" }\n'
      )
      write_file(
        plug_second .. "/_meta.lua",
        'return { fullname = "Second Dup", description = "second" }\n'
      )
      write_file(plug_second .. "/sub.lua", 'return { src = "second" }\n')
      write_file(
        plug_second .. "/main.lua",
        '_G.__dup_second_loads = (_G.__dup_second_loads or 0) + 1\nreturn { name = "dup_test", origin = "second" }\n'
      )

      local orig_package_path = package.path
      local orig_enabled = PluginLoader.enabled_plugins
      local orig_disabled = PluginLoader.disabled_plugins
      local orig_all = PluginLoader.all_plugins
      local orig_plugins_disabled = PluginLoader.plugins_disabled
      local orig_extra = G_reader_settings:read("extra_plugin_paths")
      local logger = require("logger")
      local warn_spy = spy.on(logger, "warn")
      finally(function()
        warn_spy:revert()
        package.path = orig_package_path
        PluginLoader.enabled_plugins = orig_enabled
        PluginLoader.disabled_plugins = orig_disabled
        PluginLoader.all_plugins = orig_all
        PluginLoader.plugins_disabled = orig_plugins_disabled
        G_reader_settings:save("extra_plugin_paths", orig_extra)
        package.loaded["dup_test.koplugin/main"] = nil
        package.loaded["dup_test.koplugin/_meta"] = nil
        package.loaded["dup_test.koplugin/sub"] = nil
        _G.__dup_second_loads = nil
      end)

      package.path = "common/?.lua;frontend/?.lua;./?.lua"
      PluginLoader.enabled_plugins = nil
      PluginLoader.disabled_plugins = nil
      PluginLoader.all_plugins = nil
      PluginLoader.plugins_disabled = nil
      G_reader_settings:save("extra_plugin_paths", { dir_first, dir_second })

      local enabled, disabled = PluginLoader:loadPlugins()
      local dup_entries = {}
      for _, p in ipairs(enabled) do
        if p.code_name == "dup_test" then
          table.insert(dup_entries, p)
        end
      end
      for _, p in ipairs(disabled) do
        if p.code_name == "dup_test" then
          table.insert(dup_entries, p)
        end
      end

      assert.are.equal(1, #dup_entries)
      assert.are.equal("First Dup", dup_entries[1].fullname)
      assert.are.equal("first", dup_entries[1].origin)
      assert.are.equal(plug_first, dup_entries[1].path)
      assert.is_nil(_G.__dup_second_loads)
      assert.are.equal("first", require("dup_test.koplugin/sub").src)
      assert.spy(warn_spy).was.called_with(
        "Duplicate plugin",
        "dup_test.koplugin",
        "in",
        dir_second .. ", skipping."
      )
    end
  )

  it(
    "handles package.preload, nil module returns, syntax errors, and missing dotted/plain modules in require()",
    function()
      local cwd = lfs.currentdir()
      assert.are.equal("/", cwd:sub(1, 1))
      local tmp_dir = cwd .. "/test_loadlib_dir"
      table.insert(cleanup_paths, tmp_dir)
      local plug_dir = tmp_dir .. "/edge.koplugin"
      util.makePath(plug_dir)

      local nil_mod = "edge.koplugin/nil_ret"
      local preload_mod = "edge.koplugin/from_preload"
      local preload_nil_mod = "edge.koplugin/from_preload_nil"

      write_file(
        plug_dir .. "/nil_ret.lua",
        "_G.__edge_nil_loads = (_G.__edge_nil_loads or 0) + 1\n"
      )
      write_file(plug_dir .. "/bad_syntax.lua", "return function(\n")

      local orig_package_path = package.path
      finally(function()
        package.path = orig_package_path
        package.preload[preload_mod] = nil
        package.preload[preload_nil_mod] = nil
        package.loaded[preload_mod] = nil
        package.loaded[preload_nil_mod] = nil
        package.loaded[nil_mod] = nil
        _G.__edge_nil_loads = nil
      end)

      package.path = "common/?.lua;frontend/?.lua;" .. tmp_dir .. "/?.lua"
      package.preload[preload_mod] = function()
        return { preloaded = true }
      end
      package.preload[preload_nil_mod] = function() end
      assert.are.same({ preloaded = true }, require(preload_mod))
      assert.is_true(require(preload_nil_mod))

      assert.is_true(require(nil_mod))
      assert.is_true(require(nil_mod))
      assert.are.equal(1, _G.__edge_nil_loads)

      local ok_syntax, err_syntax = pcall(require, "edge.koplugin/bad_syntax")
      assert.is_false(ok_syntax)
      assert.is_nil(tostring(err_syntax):find("not found", 1, true))
      assert.is_not_nil(tostring(err_syntax):find("bad_syntax.lua", 1, true))

      local ok_dot, err_dot = pcall(require, "edge.koplugin/does_not_exist")
      assert.is_false(ok_dot)
      assert.is_not_nil(tostring(err_dot):find("not found", 1, true))

      local ok_plain, err_plain =
        pcall(require, "missing_plain_module_without_dot")
      assert.is_false(ok_plain)
      assert.is_not_nil(tostring(err_plain):find("not found", 1, true))
      local lua_no_file_count = 0
      for _ in tostring(err_plain):gmatch("no file '[^']*%.lua'") do
        lua_no_file_count = lua_no_file_count + 1
      end
      assert.are.equal(3, lua_no_file_count)
    end
  )
end)
