local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local DEFAULT_PLUGIN_PATH = "plugins"

-- plugin names that were removed and are no longer available.
local OBSOLETE_PLUGINS = {
  calibrecompanion = true,
  evernote = true,
  goodreads = true,
  kobolight = true,
  send2ebook = true,
  storagestat = true,
  zsync = true,
}

local INVISIBLE_PLUGINS = {
  backgroundrunner = true,
  gestures = true,
}

local DEFAULT_DISABLED_PLUGINS = {
  AnnotationSync = true,
  assistant = true,
  checkers = true,
  game2048 = true,
  mathpuzzle = true,
  nonogram = true,
  slidepuzzle = true,
  sokoban = true,
  solitaire = true,
  sudoku = true,
}

local PluginLoader = {
  enabled_plugins = nil,
  disabled_plugins = nil,
  all_plugins = nil,
  plugins_disabled = nil,
}

function PluginLoader:pluginsDisabled()
  if not self.plugins_disabled then
    self.plugins_disabled = G_reader_settings:readTableRef("plugins_disabled")
  end
  return self.plugins_disabled
end

function PluginLoader:loadPlugins()
  if self.enabled_plugins then
    return self.enabled_plugins, self.disabled_plugins
  end

  self.enabled_plugins = {}
  self.disabled_plugins = {}
  local lookup_path_list = { DEFAULT_PLUGIN_PATH }
  local data_dir = require("datastorage"):getDataDir()
  if data_dir ~= "." then
    local p = data_dir .. "/plugins"
    if not util.arrayContains(lookup_path_list, p) then
      table.insert(lookup_path_list, p)
    end
  end
  local extra_paths = G_reader_settings:read("extra_plugin_paths")
  if extra_paths then
    if type(extra_paths) == "string" then
      extra_paths = { extra_paths }
    end
    if type(extra_paths) == "table" then
      for _, extra_path in ipairs(extra_paths) do
        if not util.arrayContains(lookup_path_list, extra_path) then
          table.insert(lookup_path_list, extra_path)
        end
      end
    else
      logger.err("extra_plugin_paths config only accepts string or table value")
    end
  end

  for entry in pairs(INVISIBLE_PLUGINS) do
    self:pluginsDisabled()[entry] = false
  end
  local seen_plugins = {}
  for _, lookup_path in ipairs(lookup_path_list) do
    local clean_lookup_path = lookup_path:gsub("(.)/+$", "%1")
    local is_default_path = clean_lookup_path == DEFAULT_PLUGIN_PATH
    logger.info("Loading plugins from directory:", lookup_path)
    local iter, dir_obj, err = lfs.dir(lookup_path)
    if not iter then
      logger.warn("Failed to open plugin directory:", lookup_path, err)
    else
      if not is_default_path then
        local path_entry = clean_lookup_path .. "/?.lua"
        if
          not (";" .. package.path .. ";"):find(
            ";" .. path_entry .. ";",
            1,
            true
          )
        then
          package.path = (package.path == "" or package.path:sub(-1) == ";")
              and (package.path .. path_entry)
            or (package.path .. ";" .. path_entry)
        end
      end
      for entry in iter, dir_obj do
        local plugin_root = clean_lookup_path .. "/" .. entry
        local plugin_code_name = entry:sub(1, -10)
        -- valid koreader plugin directory
        if
          lfs.attributes(plugin_root, "mode") == "directory"
          and entry:find(".+%.koplugin$")
          and not OBSOLETE_PLUGINS[plugin_code_name]
        then
          local module_prefix = is_default_path and plugin_root or entry
          if
            lfs.attributes(plugin_root .. "/_meta.lua", "mode") == "file"
            and lfs.attributes(plugin_root .. "/main.lua", "mode") == "file"
          then
            if seen_plugins[plugin_code_name] then
              logger.warn(
                "Duplicate plugin",
                entry,
                "in",
                clean_lookup_path .. ", skipping."
              )
            else
              seen_plugins[plugin_code_name] = true
              if self:pluginsDisabled()[plugin_code_name] == nil then
                if DEFAULT_DISABLED_PLUGINS[plugin_code_name] then
                  self:pluginsDisabled()[plugin_code_name] = true
                end
              end
              local plugin_module = require(module_prefix .. "/main")
              assert(plugin_module ~= nil)
              assert(
                plugin_module.disabled == nil
                  or type(plugin_module.disabled) == "boolean"
              )
              if not plugin_module.disabled then
                plugin_module.path = plugin_root
                -- code_name: unique identifier matching the folder name (used for settings storage keys)
                -- name: internally-used Lua class/module name of the plugin instance
                plugin_module.code_name = plugin_code_name
                plugin_module.name = plugin_module.name or plugin_code_name

                local plugin_metamodule = require(module_prefix .. "/_meta")
                assert(plugin_metamodule)
                for k, v in pairs(plugin_metamodule) do
                  plugin_module[k] = v
                end

                if self:pluginsDisabled()[plugin_code_name] then
                  table.insert(self.disabled_plugins, plugin_module)
                else
                  table.insert(self.enabled_plugins, plugin_module)
                end
              else
                logger.dbg("Plugin", entry, "has been disabled.")
              end
            end
          else
            logger.warn(
              "Plugin directory",
              entry,
              "is missing required files (main.lua or _meta.lua), skipping."
            )
          end
        end
      end
    end
  end

  table.sort(self.enabled_plugins, function(v1, v2)
    return v1.path < v2.path
  end)

  return self.enabled_plugins, self.disabled_plugins
end

function PluginLoader:_addPluginsToMenu(plugins, enable)
  for _, plugin in ipairs(plugins) do
    table.insert(self.all_plugins, {
      name = plugin.name,
      fullname = plugin.fullname or plugin.name,
      description = plugin.description,
      enable = enable,
      code_name = plugin.code_name,
    })
  end
end

function PluginLoader:genPluginManagerMenu()
  if not self.all_plugins then
    local enabled_plugins, disabled_plugins = self:loadPlugins()
    self.all_plugins = {}

    self:_addPluginsToMenu(enabled_plugins, true)
    self:_addPluginsToMenu(disabled_plugins, false)

    table.sort(self.all_plugins, function(v1, v2)
      return v1.fullname < v2.fullname
    end)
  end

  local has_changes = false
  local onMenuSwitched = function()
    if not has_changes then
      return
    end
    has_changes = false

    require("ui/uimanager"):askForRestart()
  end

  local plugin_table = {}
  for _, plugin in ipairs(self.all_plugins) do
    if not INVISIBLE_PLUGINS[plugin.name] then
      table.insert(plugin_table, {
        text = plugin.fullname,
        checked_func = function()
          return plugin.enable
        end,
        callback = function()
          plugin.enable = not plugin.enable
          local is_default_disabled = DEFAULT_DISABLED_PLUGINS[plugin.code_name]
          if plugin.enable then
            if is_default_disabled then
              self:pluginsDisabled()[plugin.code_name] = false
            else
              self:pluginsDisabled()[plugin.code_name] = nil
            end
          else
            if is_default_disabled then
              self:pluginsDisabled()[plugin.code_name] = nil
            else
              self:pluginsDisabled()[plugin.code_name] = true
            end
          end
          has_changes = true
        end,
        help_text = plugin.description,
        onMenuSwitched = onMenuSwitched,
      })
    end
  end

  return {
    text = gettext("Plugin management"),
    sub_item_table = plugin_table,
    onMenuSwitched = onMenuSwitched,
  }
end

return PluginLoader
