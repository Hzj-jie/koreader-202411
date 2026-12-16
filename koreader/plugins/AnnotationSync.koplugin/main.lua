local Device = require("device")
if not Device:hasNetwork() then
  return { disabled = true }
end

local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Schema = require("schema")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local docsettings = require("docsettings")
local T = require("ffi/util").template
local gettext = require("gettext")
local json = require("rapidjson")
local logger = require("logger")

local ReaderAnnotation = require("apps/reader/modules/readerannotation")
local SettingsSelection =
  require("plugins/AnnotationSync.koplugin/settings_selection")
local SyncManager = require("plugins/AnnotationSync.koplugin/manager")
local annotations = require("plugins/AnnotationSync.koplugin/annotations")
local menus = require("plugins/AnnotationSync.koplugin/menus")
local utils = require("plugins/AnnotationSync.koplugin/utils")

local SyncService = require("apps/cloudstorage/syncservice")

local manual_sync_description =
  gettext("Sync annotations and bookmarks of the current book.")
local sync_all_description =
  gettext("Sync annotations and bookmarks of all pending books.")

local AnnotationSyncPlugin = WidgetContainer:extend({
  -- see also: _meta.lua
  is_doc_only = false,

  settings = nil,
  manager = nil,
})

AnnotationSyncPlugin.default_settings = {
  last_sync = "Never",
  use_filename = false,
  network_auto_sync = false,
  device_name = "",
  selected_settings = {},
}

local SETTINGS_SCHEMA = {
  sync_server = Schema.opt(Schema.table()),
}
for k, v in pairs(AnnotationSyncPlugin.default_settings) do
  SETTINGS_SCHEMA[k] = v
end

local CLOUD_SERVER_SCHEMA = Schema.union(
  Schema.record({
    url = Schema.str({ nonempty = true }),
    type = Schema.opt(Schema.str()),
  }, { allow_unknown = true }),
  Schema.record({
    address = Schema.str({ nonempty = true }),
    url = Schema.opt(Schema.str()),
    type = Schema.opt(Schema.str()),
  }, { allow_unknown = true })
)

function AnnotationSyncPlugin:init()
  self.ui.menu:registerToMainMenu(self)

  self:onDispatcherRegisterActions()

  self.settings = G_reader_settings:readTableRefAndCheck(
    self.plugin_id,
    SETTINGS_SCHEMA
  )

  -- Fallback/migration for legacy cloud_server_object
  if not self.settings.sync_server then
    local server_json = G_reader_settings:readStr("cloud_server_object")
    if server_json and server_json ~= "" then
      local server, err = Schema.decodeJson(server_json, CLOUD_SERVER_SCHEMA)
      if server then
        self.settings.sync_server = server
        self:saveSettings()
      else
        logger.warn(
          "AnnotationSync: Ignoring invalid legacy cloud_server_object:",
          err
        )
      end
    end
  end

  self.manager = SyncManager
  self.manager:setPlugin(self)
  self.manager:cleanOrphanSyncFiles()

  -- Migrate old annotation_sync_use_filename setting
  if G_reader_settings:has("annotation_sync_use_filename") then
    self.settings.use_filename =
      G_reader_settings:isTrue("annotation_sync_use_filename")
    G_reader_settings:delete("annotation_sync_use_filename")
  end
end

function AnnotationSyncPlugin:saveSettings()
  G_reader_settings:save(self.plugin_id, self.settings, self.default_settings)
end

function AnnotationSyncPlugin:addToMainMenu(menu_items)
  menu_items.annotation_sync_plugin = {
    text = gettext("Annotation Sync"),
    sub_item_table = {
      {
        text = gettext("Settings"),
        sub_item_table = {
          {
            text = gettext("Cloud settings"),
            callback = function()
              local sync_service = SyncService:new({})
              sync_service.onConfirm = function(server)
                self:onSyncServiceConfirm(server)
              end
              UIManager:show(sync_service)
            end,
          },
          {
            text = gettext("Use filename instead of hash"),
            checked_func = function()
              return self.settings.use_filename
            end,
            callback = function()
              self.settings.use_filename = not self.settings.use_filename
              self:saveSettings()
            end,
          },
          {
            text = gettext("Sync pending books automatically"),
            checked_func = function()
              return self.settings.network_auto_sync
            end,
            callback = function()
              self.settings.network_auto_sync =
                not self.settings.network_auto_sync
              self:saveSettings()
            end,
          },

          {
            text_func = function()
              local dev_name = self.settings.device_name
              if not dev_name or dev_name == "" then
                dev_name = require("device").model or "unknown"
              end
              return T(gettext("Device name: %1"), dev_name)
            end,
            enabled_func = function()
              return true
            end,
            callback = function()
              local default_dev_name = require("device").model or "unknown"
              local current_val = self.settings.device_name
              if not current_val or current_val == "" then
                current_val = default_dev_name
              end
              local input
              input = InputDialog:new({
                title = gettext("Set device name"),
                description = gettext(
                  "Leave empty to use the default device name."
                ),
                input = current_val,
                save_callback = function(val)
                  local dev_name = val:gsub("^%s*(.-)%s*$", "%1")
                  if dev_name == default_dev_name then
                    dev_name = ""
                  end
                  self.settings.device_name = dev_name
                  self:saveSettings()
                  return true
                end,
              })
              UIManager:show(input)
            end,
          },
          {
            text = gettext("Show changed settings"),
            callback = function()
              self:showChangedSettings()
            end,
          },
          {
            enabled = false,
            text_func = function()
              local server = self.settings.sync_server
              local cloud_desc = (server and server.url) or gettext("None")
              return T(gettext("Current cloud: %1"), cloud_desc)
            end,
          },
        },
        separator = true,
      },
      {
        text = gettext("Push settings to cloud"),
        enabled_func = function()
          return self.settings.sync_server ~= nil
        end,
        callback = function()
          self.manager:pushSettings()
        end,
      },
      {
        text = gettext("Pull settings from cloud"),
        enabled_func = function()
          return self.settings.sync_server ~= nil
        end,
        callback = function()
          self.manager:pullSettings()
        end,
      },
      {
        text_func = function()
          if
            self.ui.document
            and self.ui.document.file == self.manager.running
          then
            return gettext("Current book is being synchronized")
          end
          return gettext("Sync current book now")
        end,
        enabled_func = function()
          return self.settings.sync_server ~= nil
            and self.ui.document ~= nil
            and self.ui.document.file ~= self.manager.running
        end,
        hold_callback = function()
          utils.show_msg(manual_sync_description)
        end,
        callback = function()
          self:manualSync()
        end,
      },
      {
        text = gettext("Sync all pending books"),
        enabled_func = function()
          return true
        end,
        hold_callback = function()
          utils.show_msg(sync_all_description)
        end,
        callback = function()
          self.manager:syncAllChangedDocuments()
        end,
        separator = true,
      },
      {
        text = gettext("Add books from reading history"),
        enabled_func = function()
          return true
        end,
        callback = function()
          utils.show_msg(
            gettext(
              "Adding books from reading history…\nThis may take a while if the history is long."
            )
          )
          UIManager:scheduleIn(0.1, function()
            local count = self.manager:scanLibraryForUnsyncedDocuments()
            utils.show_msg(
              gettext.T_N(
                "1 book from reading history is pending.\nSyncing it may take a while and slow KOReader down.",
                "%1 books from reading history are pending.\nSyncing them may take a while and slow KOReader down.",
                count
              )
            )
          end)
        end,
      },
      {
        text = gettext("Show pending books"),
        enabled_func = function()
          return true
        end,
        callback = function()
          menus.show_pending_documents(self)
        end,
      },
      {
        text = gettext("Show deleted annotations"),
        enabled_func = function()
          return self.ui.document ~= nil
        end,
        callback = function()
          self:showDeletedAnnotations()
        end,
        separator = true,
      },
      {
        enabled = false,
        text_func = function()
          return T(
            gettext("Last sync: %1"),
            self.settings.last_sync == "Never" and gettext("Never")
              or self.settings.last_sync
          )
        end,
      },
      {
        text = T(gettext("Plugin version: %1"), self.version),
        keep_menu_open = true,
        callback = function()
          UIManager:show(InfoMessage:new({
            text = T(
              gettext("%1 (%4)\nVersion: %2\n\n%3"),
              self.fullname,
              self.version,
              self.description,
              self.plugin_id
            ),
          }))
        end,
      },
    },
  }
end

function AnnotationSyncPlugin:onTimesChange_1M()
  if self.manager:dispatchNextSync() then
    logger.dbg("AnnotationSync: onTimesChange_1M triggered background sync")
  end
end

function AnnotationSyncPlugin:applySyncedAnnotations(document, merged_list)
  assert(not self.is_applying_sync)
  self.is_applying_sync = true
  annotations.normalize(merged_list)

  if self.ui.document == document then
    local existing = self.ui.annotation.annotations
    local matched = {}
    for _, new_item in ipairs(merged_list) do
      for _, old_item in ipairs(existing) do
        if
          not matched[old_item]
          and ReaderAnnotation.doesMatch(old_item, new_item)
        then
          matched[old_item] = true
          break
        end
      end
    end

    -- 1. Sort using core's comparator
    self.ui.annotation:sortItems(merged_list)

    -- 2. Update active widget state and doc_settings
    self.ui.annotation.annotations = merged_list
    self.ui.doc_settings:save("annotations", merged_list)
    self.ui.doc_settings:flush()
    self.ui.annotation:updatePageNumbers(true)

    -- 3. Notify system
    local modified_items = {}
    for _, item in ipairs(merged_list) do
      table.insert(modified_items, item)
    end
    for _, old_item in ipairs(existing) do
      if not matched[old_item] then
        table.insert(modified_items, old_item)
      end
    end
    UIManager:broadcastEvent(Event:new("AnnotationsModified", modified_items))

    -- 4. Repaint the UI to show synced highlights (drawn from self.ui.annotation.annotations)
    self.ui:setDirty()
  else
    -- Update sidecar directly for inactive document
    local annotation_sidecar = docsettings:open(document.file)
    ReaderAnnotation.loadFromSettings(annotation_sidecar)
    annotation_sidecar:save("annotations", merged_list)
    annotation_sidecar:save("annotations_externally_modified", true)
    annotation_sidecar:flush()
  end
  assert(self.is_applying_sync)
  self.is_applying_sync = false
end

function AnnotationSyncPlugin:onAnnotationSyncSyncAll()
  self.manager:syncAllChangedDocuments()
  return true
end

function AnnotationSyncPlugin:onAnnotationSyncManualSync()
  self:manualSync()
  return true
end

function AnnotationSyncPlugin:onAnnotationSyncPushSettings()
  self.manager:pushSettings()
  return true
end

function AnnotationSyncPlugin:onAnnotationSyncPullSettings()
  self.manager:pullSettings()
  return true
end

function AnnotationSyncPlugin:onDispatcherRegisterActions()
  Dispatcher:registerAction("annotation_sync_manual_sync", {
    category = "none",
    event = "AnnotationSyncManualSync",
    title = gettext("AnnotationSync: Sync current book now"),
    text = manual_sync_description,
    separator = true,
    reader = true,
  })
  Dispatcher:registerAction("annotation_sync_push_settings", {
    category = "none",
    event = "AnnotationSyncPushSettings",
    title = gettext("AnnotationSync: Push settings to cloud"),
    text = gettext("Push the selected settings to the cloud."),
    separator = true,
    general = true,
  })
  Dispatcher:registerAction("annotation_sync_pull_settings", {
    category = "none",
    event = "AnnotationSyncPullSettings",
    title = gettext("AnnotationSync: Pull settings from cloud"),
    text = gettext("Pull the selected settings from the cloud."),
    separator = true,
    general = true,
  })
  Dispatcher:registerAction("annotation_sync_sync_all", {
    category = "none",
    event = "AnnotationSyncSyncAll",
    title = gettext("AnnotationSync: Sync all pending books"),
    text = sync_all_description,
    separator = true,
    general = true,
  })
end

function AnnotationSyncPlugin:onSyncServiceConfirm(server)
  self.settings.sync_server = server
  self:saveSettings()

  -- Keep G_reader_settings updated for legacy compatibility and menu enablement
  G_reader_settings:save("cloud_server_object", json.encode(server))
  G_reader_settings:save("cloud_download_dir", server.url)
  if server.type then
    G_reader_settings:save("cloud_provider_type", server.type)
  end

  UIManager:show(InfoMessage:new({
    text = T(
      gettext("Cloud destination set to:\n%1\nProvider: %2"),
      server.url,
      server.type or "unknown"
    ),
    timeout = 4,
  }))
end

function AnnotationSyncPlugin:manualSync()
  assert(self.ui.document and self.ui.document.file)
  self.manager:syncNow(self.ui.document.file)
end

function AnnotationSyncPlugin:showDeletedAnnotations()
  menus.show_deleted_annotations(self, self.ui.document)
end

function AnnotationSyncPlugin:restoreAnnotations(anns, silent)
  local document = self.ui.document

  ReaderAnnotation.willChangeAnnotations(document.file, function()
    local now = os.date("%Y-%m-%d %H:%M:%S")
    local current = self.manager:getAnnotationsForDocument(document)

    for __, ann in ipairs(anns) do
      -- 1. Mark as not deleted and update timestamp
      ann.deleted = false
      ann.datetime_updated = now

      -- 2. Add back to current list
      table.insert(current, ann)
    end

    -- 3. Apply changes once (saves to sidecar and refreshes UI)
    self:applySyncedAnnotations(document, current)
    -- A restore is a user edit, but applySyncedAnnotations suppresses
    -- onAnnotationsModified (is_applying_sync), so mark the book pending here.
    self.manager:addToChangedDocumentsFile(document.file)

    if not silent then
      utils.show_msg(gettext("Annotation restored."))
    end
  end)
end

function AnnotationSyncPlugin:restoreAnnotation(ann, silent)
  self:restoreAnnotations({ ann }, silent)
end

function AnnotationSyncPlugin:onAnnotationsModified(_)
  if self.is_applying_sync then
    return
  end

  assert(self.ui.document and self.ui.document.file)
  logger.dbg(
    "AnnotationSync: Document annotations modified:",
    self.ui.document.file
  )
  self.manager:addToChangedDocumentsFile(self.ui.document.file)
end

function AnnotationSyncPlugin:showChangedSettings()
  SettingsSelection.show(self)
end

return AnnotationSyncPlugin
