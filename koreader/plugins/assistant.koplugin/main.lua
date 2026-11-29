local WidgetContainer = require("ui/widget/container/widgetcontainer")
local gettext = require("gettext")

local Assistant = WidgetContainer:extend({
  name = "assistant",
  is_doc_only = false,
})

function Assistant:init()
  self.ui.menu:registerToMainMenu(self)
end

function Assistant:getSettings()
  if not self._settings then
    local Settings = require("plugins/assistant.koplugin/settings")
    self._settings = Settings:new()
  end
  return self._settings
end

function Assistant:onFlushSettings()
  if self._settings then
    self._settings:flush()
  end
end

function Assistant:editPromptDialog(title, current, on_save, on_reset)
  local InputDialog = require("ui/widget/inputdialog")
  local UIManager = require("ui/uimanager")
  local dialog
  dialog = InputDialog:new({
    title = title,
    input = current,
    input_multiline = true,
    allow_newline = true,
    use_available_height = true,
    buttons = {
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            UIManager:close(dialog)
          end,
        },
        {
          text = gettext("Reset"),
          callback = function()
            on_reset()
            self:onFlushSettings()
            UIManager:close(dialog)
          end,
        },
        {
          text = gettext("Save"),
          is_enter_default = true,
          callback = function()
            on_save(dialog:getInputText())
            self:onFlushSettings()
            UIManager:close(dialog)
          end,
        },
      },
    },
  })
  UIManager:show(dialog)
  dialog:onShowKeyboard()
end

function Assistant:editQuickPromptsMenu(title, getter, setter)
  local Menu = require("ui/widget/menu")
  local MultiInputDialog = require("ui/widget/multiinputdialog")
  local UIManager = require("ui/uimanager")
  local menu

  local function rebuild()
    local prompts = getter()
    local items = {}
    for i, entry in ipairs(prompts) do
      table.insert(items, {
        text = entry.text,
        callback = function()
          local dialog
          dialog = MultiInputDialog:new({
            title = gettext("Edit quick prompt"),
            fields = {
              {
                description = gettext("Label"),
                text = entry.text,
              },
              {
                description = gettext("Prompt"),
                text = entry.prompt,
              },
            },
            buttons = {
              {
                {
                  text = gettext("Cancel"),
                  id = "close",
                  callback = function()
                    UIManager:close(dialog)
                  end,
                },
                {
                  text = gettext("Delete"),
                  callback = function()
                    table.remove(prompts, i)
                    setter(prompts)
                    self:onFlushSettings()
                    UIManager:close(dialog)
                    rebuild()
                  end,
                },
                {
                  text = gettext("Save"),
                  is_enter_default = true,
                  callback = function()
                    local fields = dialog:getFields()
                    prompts[i] = { text = fields[1], prompt = fields[2] }
                    setter(prompts)
                    self:onFlushSettings()
                    UIManager:close(dialog)
                    rebuild()
                  end,
                },
              },
            },
          })
          UIManager:show(dialog)
          dialog:onShowKeyboard()
        end,
      })
    end
    table.insert(items, {
      text = gettext("Add quick prompt"),
      callback = function()
        local dialog
        dialog = MultiInputDialog:new({
          title = gettext("Add quick prompt"),
          fields = {
            { description = gettext("Label"), text = "" },
            { description = gettext("Prompt"), text = "" },
          },
          buttons = {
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
                  local fields = dialog:getFields()
                  table.insert(
                    prompts,
                    { text = fields[1], prompt = fields[2] }
                  )
                  setter(prompts)
                  self:onFlushSettings()
                  UIManager:close(dialog)
                  rebuild()
                end,
              },
            },
          },
        })
        UIManager:show(dialog)
        dialog:onShowKeyboard()
      end,
    })
    table.insert(items, {
      text = gettext("Reset to defaults"),
      callback = function()
        setter(nil)
        self:onFlushSettings()
        rebuild()
      end,
    })
    menu:switchItemTable(title, items)
  end

  menu = Menu:new({
    title = title,
    item_table = {},
  })
  rebuild()
  UIManager:show(menu)
end

function Assistant:buildMenuItems()
  local settings = self:getSettings()
  return {
    {
      text = gettext("Providers"),
      callback = function()
        require("plugins/assistant.koplugin/providersetup").showMenu(self)
      end,
    },
    {
      text = gettext("System prompt"),
      callback = function()
        self:editPromptDialog(
          gettext("System prompt"),
          settings:getSystemPrompt(),
          function(text)
            settings:setSystemPrompt(text)
          end,
          function()
            settings:setSystemPrompt(nil)
          end
        )
      end,
    },
    {
      text = gettext("Annotation summary prompt"),
      callback = function()
        self:editPromptDialog(
          gettext("Annotation summary prompt"),
          settings:getAnnotatePrompt(),
          function(text)
            settings:setAnnotatePrompt(text)
          end,
          function()
            settings:setAnnotatePrompt(nil)
          end
        )
      end,
    },
    {
      text = gettext("Highlight quick prompts"),
      callback = function()
        self:editQuickPromptsMenu(
          gettext("Highlight quick prompts"),
          function()
            return settings:getHighlightPrompts()
          end,
          function(list)
            settings:setHighlightPrompts(list)
          end
        )
      end,
    },
    {
      text = gettext("Book quick prompts"),
      callback = function()
        self:editQuickPromptsMenu(
          gettext("Book quick prompts"),
          function()
            return settings:getBookPrompts()
          end,
          function(list)
            settings:setBookPrompts(list)
          end
        )
      end,
    },
  }
end

function Assistant:addToMainMenu(menu_items)
  menu_items.ai_assistant = {
    text = gettext("AI Assistant"),
    sub_item_table_func = function()
      return self:buildMenuItems()
    end,
  }
end

return Assistant
