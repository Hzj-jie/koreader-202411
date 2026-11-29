local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local Request = require("plugins/assistant.koplugin/request")
local Settings = require("plugins/assistant.koplugin/settings")
local T = require("ffi/util").template
local UIManager = require("ui/uimanager")
local gettext = require("gettext")
local protocols = require("plugins/assistant.koplugin/protocols/common")
local util = require("util")

local ProviderSetup = {}

function ProviderSetup.runProbe(req, wait_text, on_result)
  local closed = false
  local request
  local wait_dialog

  wait_dialog = InfoMessage:new({
    text = wait_text,
    dismiss_callback = function()
      closed = true
      if request then
        local handle = request
        request = nil
        handle.cancel()
      end
    end,
  })
  UIManager:show(wait_dialog)

  NetworkMgr:runWhenOnline(function()
    if closed then
      return
    end
    request = Request.send(req, function(code, body)
      request = nil
      assert(not closed, "probe callback fired after wait dialog closed")
      UIManager:close(wait_dialog)
      on_result(code, body)
    end)
  end)
end

local function resolveProviderForRequest(provider, override_key)
  local key, err = Settings.resolveApiKey(provider, override_key)
  if not key then
    UIManager:show(InfoMessage:new({ text = err }))
    return nil
  end
  return Settings.withResolvedKey(provider, key)
end

function ProviderSetup.fetchModels(provider, on_select, override_key)
  local req_provider = resolveProviderForRequest(provider, override_key)
  if not req_provider then
    return
  end
  local proto = protocols.get(req_provider.protocol)
  ProviderSetup.runProbe(
    proto.buildModelsRequest(req_provider),
    gettext("Fetching models…"),
    function(code, body)
      local models, err = proto.parseModels(code, body)
      if not models then
        UIManager:show(InfoMessage:new({ text = err }))
        return
      end
      local picker
      local items = {}
      for _, id in ipairs(models) do
        table.insert(items, {
          text = id,
          mandatory = id == req_provider.model and gettext("Current") or nil,
          keep_menu_open = true,
          callback = function()
            UIManager:close(picker)
            on_select(id)
          end,
        })
      end
      picker = Menu:new({
        title = gettext("Select model"),
        item_table = items,
      })
      UIManager:show(picker)
    end
  )
end

function ProviderSetup.testConnection(provider, override_key)
  local req_provider = resolveProviderForRequest(provider, override_key)
  if not req_provider then
    return
  end
  local proto = protocols.get(req_provider.protocol)
  ProviderSetup.runProbe(
    proto.buildRequest(req_provider, {
      { role = "user", content = "Reply with exactly one word: OK" },
    }),
    gettext("Testing connection…"),
    function(code, body)
      local reply, err = proto.parseReply(code, body)
      if not reply then
        UIManager:show(InfoMessage:new({
          text = T(gettext("Connection failed:\n%1"), err),
        }))
        return
      end
      UIManager:show(InfoMessage:new({
        text = T(gettext("Connection succeeded:\n%1"), reply),
      }))
    end
  )
end

local function readFormRecord(dialog, base_record)
  local fields = dialog:getFields()
  local models_url
  if util.trim(fields[3]):gsub("/+$", "") == base_record.base_url then
    models_url = base_record.models_url
  end
  return {
    id = base_record.id,
    name = fields[1],
    protocol = fields[2],
    base_url = fields[3],
    model = fields[5],
    models_url = models_url,
  },
    util.trim(fields[4])
end

function ProviderSetup.showEditor(assistant, base_record, on_saved)
  local settings = assistant:getSettings()
  local dialog

  local function validateCurrent(require_model)
    local rec, typed_key = readFormRecord(dialog, base_record)
    local normalized, err =
      Settings.validateProvider(rec, { require_model = require_model })
    if not normalized then
      UIManager:show(InfoMessage:new({ text = err }))
      return nil
    end
    return normalized, typed_key
  end

  local key_rel_path = Settings.getKeyFileRelativePath(base_record.name)

  dialog = MultiInputDialog:new({
    title = base_record.id and gettext("Edit provider")
      or gettext("Add provider"),
    fields = {
      {
        description = gettext("Name"),
        text = base_record.name,
      },
      {
        description = gettext("Protocol (openai, responses, anthropic, gemini)"),
        text = base_record.protocol,
      },
      {
        description = gettext("Base URL"),
        text = base_record.base_url,
      },
      {
        description = Settings.hasKeyFile(base_record.name)
            and T(
              gettext("API key (%1 — found; leave blank to keep)"),
              key_rel_path
            )
          or T(gettext("API key (%1 — missing)"), key_rel_path),
        text = "",
      },
      {
        description = gettext("Model"),
        text = base_record.model,
      },
    },
    buttons = {
      {
        {
          text = gettext("Fetch models"),
          callback = function()
            local normalized, typed_key = validateCurrent(false)
            if not normalized then
              return
            end
            ProviderSetup.fetchModels(normalized, function(model_id)
              dialog.input_fields[5]:setText(model_id)
            end, typed_key)
          end,
        },
        {
          text = gettext("Test"),
          callback = function()
            local normalized, typed_key = validateCurrent(true)
            if not normalized then
              return
            end
            ProviderSetup.testConnection(normalized, typed_key)
          end,
        },
      },
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            UIManager:close(dialog)
          end,
        },
        {
          text = gettext("Save"),
          is_enter_default = true,
          callback = function()
            local rec, typed_key = readFormRecord(dialog, base_record)
            local normalized, err = Settings.validateProvider(rec)
            if not normalized then
              UIManager:show(InfoMessage:new({ text = err }))
              return
            end
            local ok_unique, conflict_err =
              settings:checkKeyFileConflict(normalized)
            if not ok_unique then
              UIManager:show(InfoMessage:new({ text = conflict_err }))
              return
            end
            if typed_key ~= "" then
              local key, key_err = Settings.resolveApiKey(normalized, typed_key)
              if not key then
                UIManager:show(InfoMessage:new({ text = key_err }))
                return
              end
              local wrote, write_err =
                Settings.writeKeyFile(normalized.name, key)
              if not wrote then
                Notification:notify(
                  T(
                    gettext("Failed to write API key file: %1"),
                    write_err or gettext("I/O error")
                  )
                )
                return
              end
            end

            local saved = assert(settings:saveProvider(normalized))
            assistant:onFlushSettings()
            UIManager:close(dialog)
            on_saved(saved)
            local _, key_err = Settings.resolveApiKey(saved)
            if key_err then
              UIManager:show(InfoMessage:new({ text = key_err }))
            else
              Notification:notify(T(gettext("Saved provider: %1"), saved.name))
            end
          end,
        },
      },
    },
  })

  UIManager:show(dialog)
  return dialog
end

function ProviderSetup.showPresetMenu(assistant, on_saved)
  local menu
  local items = {}
  for _, preset in ipairs(Settings.PRESETS) do
    table.insert(items, {
      text = preset.name,
      mandatory = preset.protocol,
      keep_menu_open = true,
      callback = function()
        UIManager:close(menu)
        ProviderSetup.showEditor(assistant, preset, on_saved)
      end,
    })
  end
  menu = Menu:new({
    title = gettext("Add provider"),
    item_table = items,
  })
  UIManager:show(menu)
  return menu
end

function ProviderSetup.showMenu(assistant)
  local settings = assistant:getSettings()
  local menu

  local function rebuild()
    local providers = settings:getProviders()
    local active_id = settings:getActiveProviderId()
    local list = {}
    for _, p in pairs(providers) do
      table.insert(list, p)
    end
    table.sort(list, function(a, b)
      if a.name ~= b.name then
        return a.name < b.name
      end
      return a.id < b.id
    end)

    local items = {}
    for _, provider in ipairs(list) do
      local is_active = provider.id == active_id
      table.insert(items, {
        text = string.format("%s (%s)", provider.name, provider.model),
        mandatory = is_active and gettext("Active") or provider.protocol,
        keep_menu_open = true,
        callback = function()
          local actions_dialog
          local rows = {}
          if not is_active then
            table.insert(rows, {
              {
                text = gettext("Set active"),
                callback = function()
                  UIManager:close(actions_dialog)
                  settings:setActiveProvider(provider.id)
                  assistant:onFlushSettings()
                  Notification:notify(
                    T(gettext("Active provider: %1"), provider.name)
                  )
                  rebuild()
                end,
              },
            })
          end
          table.insert(rows, {
            {
              text = gettext("Edit"),
              callback = function()
                UIManager:close(actions_dialog)
                ProviderSetup.showEditor(assistant, provider, rebuild)
              end,
            },
            {
              text = gettext("Fetch models"),
              callback = function()
                UIManager:close(actions_dialog)
                ProviderSetup.fetchModels(provider, function(id)
                  provider.model = id
                  assert(settings:saveProvider(provider))
                  assistant:onFlushSettings()
                  Notification:notify(T(gettext("Model: %1"), id))
                  rebuild()
                end)
              end,
            },
          })
          table.insert(rows, {
            {
              text = gettext("Test connection"),
              callback = function()
                UIManager:close(actions_dialog)
                ProviderSetup.testConnection(provider)
              end,
            },
            {
              text = gettext("Delete"),
              callback = function()
                UIManager:close(actions_dialog)
                UIManager:show(ConfirmBox:new({
                  text = T(gettext("Delete provider %1?"), provider.name),
                  ok_text = gettext("Delete"),
                  ok_callback = function()
                    settings:deleteProvider(provider.id)
                    assistant:onFlushSettings()
                    rebuild()
                  end,
                }))
              end,
            },
          })
          actions_dialog = ButtonDialog:new({
            title = provider.name,
            buttons = rows,
          })
          UIManager:show(actions_dialog)
        end,
      })
    end

    table.insert(items, {
      text = gettext("Add provider"),
      keep_menu_open = true,
      callback = function()
        ProviderSetup.showPresetMenu(assistant, rebuild)
      end,
    })

    menu:switchItemTable(gettext("Providers"), items)
  end

  menu = Menu:new({
    title = gettext("Providers"),
    item_table = {},
  })
  rebuild()
  UIManager:show(menu)
  return menu
end

return ProviderSetup
