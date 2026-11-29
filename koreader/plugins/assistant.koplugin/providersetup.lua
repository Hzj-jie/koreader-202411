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

local ProviderSetup = {}

function ProviderSetup.runProbe(req, wait_text, on_result)
  local cancelled = false
  local active_request
  local wait_dialog

  local function cancel()
    if cancelled then
      return
    end
    cancelled = true
    if active_request then
      local handle = active_request
      active_request = nil
      handle.cancel()
    end
    if wait_dialog then
      local dialog = wait_dialog
      wait_dialog = nil
      UIManager:close(dialog)
    end
  end

  wait_dialog = InfoMessage:new({
    text = wait_text,
    dismiss_callback = function()
      wait_dialog = nil
      cancel()
    end,
  })
  UIManager:show(wait_dialog)

  NetworkMgr:runWhenOnline(function()
    if cancelled then
      return
    end
    local done = false
    local handle = Request.send(req, function(code, body, err)
      done = true
      active_request = nil
      if cancelled then
        return
      end
      if wait_dialog then
        local dialog = wait_dialog
        wait_dialog = nil
        UIManager:close(dialog)
      end
      on_result(code, body, err)
    end)
    if not done and not cancelled then
      active_request = handle
    end
  end)

  return {
    cancel = cancel,
    wait_dialog = wait_dialog,
  }
end

function ProviderSetup.fetchModels(provider, on_select)
  local proto = protocols.get(provider.protocol)
  return ProviderSetup.runProbe(
    proto.buildModelsRequest(provider),
    gettext("Fetching models…"),
    function(code, body, err)
      if err then
        UIManager:show(InfoMessage:new({ text = err }))
        return
      end
      local models, parse_err = proto.parseModels(code, body)
      if not models then
        UIManager:show(InfoMessage:new({ text = parse_err }))
        return
      end
      local picker
      local items = {}
      for _, id in ipairs(models) do
        table.insert(items, {
          text = id,
          mandatory = id == provider.model and gettext("Current") or nil,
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

function ProviderSetup.testConnection(provider)
  local proto = protocols.get(provider.protocol)
  return ProviderSetup.runProbe(
    proto.buildTestRequest(provider),
    gettext("Testing connection…"),
    function(code, body, err)
      if err then
        UIManager:show(InfoMessage:new({
          text = T(gettext("Connection failed:\n%1"), err),
        }))
        return
      end
      local reply, parse_err = proto.parseReply(code, body)
      if not reply then
        UIManager:show(InfoMessage:new({
          text = T(gettext("Connection failed:\n%1"), parse_err),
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
  return {
    id = base_record and base_record.id or nil,
    name = fields[1],
    protocol = fields[2],
    base_url = fields[3],
    api_key = fields[4],
    model = fields[5],
    models_url = base_record and base_record.models_url or nil,
  }
end

function ProviderSetup.showEditor(assistant, base_record, on_saved)
  local settings = assistant:getSettings()
  local active_probe
  local dialog

  local function cancelProbe()
    if active_probe then
      local probe = active_probe
      active_probe = nil
      probe.cancel()
    end
  end

  local function validateCurrent(require_model)
    local rec = readFormRecord(dialog, base_record)
    if not require_model and (rec.model == nil or rec.model:match("^%s*$")) then
      rec.model = "placeholder"
    end
    local normalized, err = Settings.validateProvider(rec)
    if not normalized then
      UIManager:show(InfoMessage:new({ text = err }))
      return nil
    end
    if not require_model and rec.model == "placeholder" then
      normalized.model = ""
    end
    return normalized
  end

  dialog = MultiInputDialog:new({
    title = base_record and base_record.id and gettext("Edit provider")
      or gettext("Add provider"),
    fields = {
      {
        description = gettext("Name"),
        text = base_record and base_record.name or "",
      },
      {
        description = gettext("Protocol (openai, responses, anthropic, gemini)"),
        text = base_record and base_record.protocol or "openai",
      },
      {
        description = gettext("Base URL"),
        text = base_record and base_record.base_url or "https://",
      },
      {
        description = gettext("API key"),
        text = base_record and base_record.api_key or "",
      },
      {
        description = gettext("Model"),
        text = base_record and base_record.model or "",
      },
    },
    buttons = {
      {
        {
          text = gettext("Fetch models"),
          callback = function()
            local normalized = validateCurrent(false)
            if not normalized then
              return
            end
            cancelProbe()
            active_probe = ProviderSetup.fetchModels(normalized, function(model_id)
              active_probe = nil
              if dialog.input_fields and dialog.input_fields[5] then
                dialog.input_fields[5]:setText(model_id)
              end
            end)
          end,
        },
        {
          text = gettext("Test"),
          callback = function()
            local normalized = validateCurrent(true)
            if not normalized then
              return
            end
            cancelProbe()
            active_probe = ProviderSetup.testConnection(normalized)
          end,
        },
      },
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            cancelProbe()
            UIManager:close(dialog)
          end,
        },
        {
          text = gettext("Save"),
          is_enter_default = true,
          callback = function()
            local saved, err =
              settings:saveProvider(readFormRecord(dialog, base_record))
            if not saved then
              UIManager:show(InfoMessage:new({ text = err }))
              return
            end
            cancelProbe()
            assistant:onFlushSettings()
            UIManager:close(dialog)
            Notification:notify(T(gettext("Saved provider: %1"), saved.name))
            if on_saved then
              on_saved(saved)
            end
          end,
        },
      },
    },
  })

  local orig_on_close = dialog.onClose
  dialog.onClose = function(self_d)
    cancelProbe()
    if orig_on_close then
      return orig_on_close(self_d)
    end
  end

  UIManager:show(dialog)
  dialog:showKeyboard()
  return dialog
end

function ProviderSetup.showPresetMenu(assistant, on_saved)
  local menu
  local items = {}
  for _, preset in ipairs(Settings.PRESETS) do
    table.insert(items, {
      text = preset.name,
      mandatory = preset.protocol,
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
  local active_probe

  local function cancelProbe()
    if active_probe then
      local probe = active_probe
      active_probe = nil
      probe.cancel()
    end
  end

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
                cancelProbe()
                active_probe = ProviderSetup.fetchModels(provider, function(id)
                  active_probe = nil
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
                cancelProbe()
                active_probe = ProviderSetup.testConnection(provider)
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
  local orig_on_close = menu.onClose
  menu.onClose = function(self_m)
    cancelProbe()
    if orig_on_close then
      return orig_on_close(self_m)
    end
  end

  rebuild()
  UIManager:show(menu)
  return menu
end

return ProviderSetup
