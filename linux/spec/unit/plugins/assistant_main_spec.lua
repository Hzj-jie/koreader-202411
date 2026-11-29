describe("assistant.koplugin main and registration", function()
  local PluginLoader, filemanager_menu_order, reader_menu_order, ffiUtil, gettext

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    PluginLoader = require("pluginloader")
    filemanager_menu_order = require("ui/elements/filemanager_menu_order")
    reader_menu_order = require("ui/elements/reader_menu_order")
    ffiUtil = require("ffi/util")
    gettext = require("gettext")
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  it(
    "loads main.lua lazily without pulling settings, sockets, or spawning subprocesses",
    function()
      package.loaded["plugins/assistant.koplugin/main"] = nil
      package.loaded["plugins/assistant.koplugin/settings"] = nil
      package.loaded["plugins/assistant.koplugin/request"] = nil
      package.loaded["plugins/assistant.koplugin/providersetup"] = nil
      package.loaded["socket.http"] = nil
      package.loaded["ssl.https"] = nil
      package.loaded["rapidjson"] = nil

      local before_procs = 0
      for _ in pairs(ffiUtil.subprocesses) do
        before_procs = before_procs + 1
      end

      local Assistant = require("plugins/assistant.koplugin/main")
      assert.is_table(Assistant)
      assert.is_nil(package.loaded["plugins/assistant.koplugin/settings"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/request"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/providersetup"])
      assert.is_nil(package.loaded["socket.http"])
      assert.is_nil(package.loaded["ssl.https"])
      assert.is_nil(package.loaded["rapidjson"])

      local after_procs = 0
      for _ in pairs(ffiUtil.subprocesses) do
        after_procs = after_procs + 1
      end
      assert.are.equal(before_procs, after_procs)
    end
  )

  it("is disabled by default in PluginLoader and ordered in Tools menu", function()
    PluginLoader.enabled_plugins = nil
    PluginLoader.disabled_plugins = nil
    PluginLoader.plugins_disabled = nil

    local enabled, disabled = PluginLoader:loadPlugins()
    local in_enabled, in_disabled = false, false
    for _, p in ipairs(enabled) do
      if p.code_name == "assistant" then
        in_enabled = true
      end
    end
    for _, p in ipairs(disabled) do
      if p.code_name == "assistant" then
        in_disabled = true
      end
    end
    assert.is_false(in_enabled)
    assert.is_true(in_disabled)

    local function has_entry(list, target)
      for _, id in ipairs(list) do
        if id == target then
          return true
        end
      end
      return false
    end
    assert.is_true(has_entry(reader_menu_order.tools, "ai_assistant"))
    assert.is_true(has_entry(filemanager_menu_order.tools, "ai_assistant"))
  end)

  it(
    "registers AI Assistant menu lazily and exposes prompt configuration entries",
    function()
      package.loaded["plugins/assistant.koplugin/settings"] = nil
      local Assistant = require("plugins/assistant.koplugin/main")
      local registered
      local plugin = Assistant:new({
        ui = {
          menu = {
            registerToMainMenu = function(_, mod)
              registered = mod
            end,
          },
        },
      })
      assert.are.equal(plugin, registered)

      local menu_items = {}
      plugin:addToMainMenu(menu_items)
      assert.is_table(menu_items.ai_assistant)
      assert.are.equal(gettext("AI Assistant"), menu_items.ai_assistant.text)
      assert.is_nil(package.loaded["plugins/assistant.koplugin/settings"])

      local sub = menu_items.ai_assistant.sub_item_table_func()
      assert.is_not_nil(package.loaded["plugins/assistant.koplugin/settings"])
      assert.is_nil(package.loaded["plugins/assistant.koplugin/providersetup"])
      assert.are.equal(gettext("Providers"), sub[1].text)
      assert.are.equal(gettext("System prompt"), sub[2].text)
      assert.are.equal(gettext("Annotation summary prompt"), sub[3].text)
      assert.are.equal(gettext("Highlight quick prompts"), sub[4].text)
      assert.are.equal(gettext("Book quick prompts"), sub[5].text)
    end
  )
end)
