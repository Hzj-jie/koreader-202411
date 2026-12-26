local Device = require("device")
if not Device:hasNetwork() then
  return { disabled = true }
end

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local gettext = require("gettext")

local Assistant = WidgetContainer:extend({
  name = "assistant",
  is_doc_only = false,
})

function Assistant:init()
  self.ui.menu:registerToMainMenu(self)
  if self.ui.highlight then
    self.ui.highlight:addToHighlightDialog("14_assistant", function(this, index)
      local provider = self:getSettings():getActiveProvider()
      return {
        text = provider
            and require("ffi/util").template(
              gettext("Ask %1"),
              provider.name
            )
          or "",
        show_in_highlight_dialog_func = function()
          return provider ~= nil
        end,
        callback = function()
          self:openHighlightViewer(this, index)
        end,
      }
    end)
  end
end

function Assistant:saveSummaryAnnotation(highlight, index, summary)
  local Notification = require("ui/widget/notification")
  local UIManager = require("ui/uimanager")
  local target_index = index or highlight:saveHighlight(true)
  assert(target_index ~= nil, "failed to resolve annotation index")
  local annotation = self.ui.annotation.annotations[target_index]
  assert(annotation ~= nil, "annotation index out of range")
  self.ui.bookmark:saveBookmarkNote(
    target_index,
    self.ui.bookmark.combineNote(annotation.note, summary)
  )
  if self.ui.view.highlight.note_mark then
    UIManager:setDirty(self.ui, "ui")
  end
  highlight:onExit()
  Notification:notify(gettext("Annotation saved."))
end

function Assistant:resolveActiveProvider()
  local provider = assert(
    self:getSettings():getActiveProvider(),
    "active provider required to open Assistant"
  )
  local resolved, err =
    require("plugins/assistant.koplugin/settings").resolveProvider(provider)
  if not resolved then
    require("ui/uimanager"):show(
      require("ui/widget/infomessage"):new({ text = err })
    )
    return nil
  end
  return provider
end

function Assistant:openHighlightViewer(highlight, index, on_annotated)
  local provider = self:resolveActiveProvider()
  if not provider then
    return nil
  end
  local Conversation = require("plugins/assistant.koplugin/conversation")
  local ResultViewer = require("plugins/assistant.koplugin/resultviewer")
  local UIManager = require("ui/uimanager")
  local util = require("util")
  local settings = self:getSettings()
  local viewer = ResultViewer:new({
    provider = provider,
    conversation = Conversation:new({
      mode = "highlight",
      system_prompt = settings:getSystemPrompt(),
      title = self.ui.doc_props.display_title,
      authors = self.ui.doc_props.authors,
      language = self.ui.doc_props.language,
      chapters = self.ui.toc:getFullTocTitleByPage(
        self.ui.paging and highlight.selected_text.pos0.page
          or highlight.selected_text.pos0
      ),
      highlighted_text = util.cleanupSelectedText(highlight.selected_text.text),
    }),
    quick_prompts = settings:getHighlightPrompts(),
    annotate_prompt = settings:getAnnotatePrompt(),
    on_annotate = function(summary)
      self:saveSummaryAnnotation(highlight, index, summary)
      if on_annotated then
        on_annotated()
      end
    end,
  })
  if index then
    self.ui.annotation:trackChangingWidget(viewer)
  end
  UIManager:show(viewer)
  return viewer
end

function Assistant:onDictButtonsReady(dict_popup, buttons)
  if not dict_popup.highlight then
    return
  end
  local provider = self:getSettings():getActiveProvider()
  if not provider then
    return
  end
  table.insert(buttons, {
    {
      id = "assistant",
      text = require("ffi/util").template(gettext("Ask %1"), provider.name),
      callback = function()
        self:openHighlightViewer(dict_popup.highlight, nil, function()
          dict_popup:onExit(true)
        end)
      end,
    },
  })
end

function Assistant:openBookViewer(file, book_props)
  local provider = self:resolveActiveProvider()
  if not provider then
    return nil
  end
  local Conversation = require("plugins/assistant.koplugin/conversation")
  local ResultViewer = require("plugins/assistant.koplugin/resultviewer")
  local UIManager = require("ui/uimanager")
  local settings = self:getSettings()
  local props, chapters
  if file then
    props = self.ui.bookinfo.getDocProps(file, book_props)
  else
    props = self.ui.doc_props
    chapters = self.ui.toc:getFullTocTitleByPage(self.ui:getCurrentPage())
  end
  local viewer = ResultViewer:new({
    provider = provider,
    conversation = Conversation:new({
      mode = "book",
      system_prompt = settings:getSystemPrompt(),
      title = props.display_title,
      authors = props.authors,
      language = props.language,
      chapters = chapters,
    }),
    quick_prompts = settings:getBookPrompts(),
  })
  UIManager:show(viewer)
  return viewer
end

function Assistant:openGeneralViewer()
  local provider = self:resolveActiveProvider()
  if not provider then
    return nil
  end
  local viewer = require("plugins/assistant.koplugin/resultviewer"):new({
    provider = provider,
    conversation = require("plugins/assistant.koplugin/conversation"):new({
      mode = "general",
      system_prompt = self:getSettings():getSystemPrompt(),
    }),
    quick_prompts = {},
  })
  require("ui/uimanager"):show(viewer)
  viewer:openAskDialog()
  return viewer
end

function Assistant:onFileDialogButtonsReady(
  buttons,
  file,
  _,
  book_props,
  close_dialog_callback
)
  if require("libs/libkoreader-lfs").attributes(file, "mode") ~= "file" then
    return
  end
  if not require("document/documentregistry"):hasProvider(file) then
    return
  end
  local provider = self:getSettings():getActiveProvider()
  if not provider then
    return
  end
  table.insert(buttons, {
    {
      text = require("ffi/util").template(gettext("Ask %1"), provider.name),
      callback = function()
        close_dialog_callback()
        self:openBookViewer(file, book_props)
      end,
    },
  })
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
end

function Assistant:editQuickPromptsMenu(title, getter, setter)
  local Menu = require("ui/widget/menu")
  local MultiInputDialog = require("ui/widget/multiinputdialog")
  local Notification = require("ui/widget/notification")
  local UIManager = require("ui/uimanager")
  local util = require("util")
  local menu
  local rebuild

  local function openPromptEditor(prompts, index)
    local entry = index and prompts[index] or nil
    local dialog
    local row = {
      {
        text = gettext("Cancel"),
        id = "close",
        callback = function()
          UIManager:close(dialog)
        end,
      },
    }
    if index then
      table.insert(row, {
        text = gettext("Delete"),
        callback = function()
          table.remove(prompts, index)
          setter(prompts)
          self:onFlushSettings()
          UIManager:close(dialog)
          rebuild()
        end,
      })
    end
    table.insert(row, {
      text = gettext("Save"),
      is_enter_default = true,
      callback = function()
        local fields = dialog:getFields()
        local label = util.trim(fields[1])
        local prompt = util.trim(fields[2])
        if label == "" or prompt == "" then
          Notification:notify(gettext("Label and prompt are required."))
          return
        end
        if index then
          prompts[index] = { text = label, prompt = prompt }
        else
          table.insert(prompts, { text = label, prompt = prompt })
        end
        setter(prompts)
        self:onFlushSettings()
        UIManager:close(dialog)
        rebuild()
      end,
    })

    dialog = MultiInputDialog:new({
      title = index and gettext("Edit quick prompt")
        or gettext("Add quick prompt"),
      fields = {
        {
          description = gettext("Label"),
          text = entry and entry.text or "",
        },
        {
          description = gettext("Prompt"),
          text = entry and entry.prompt or "",
        },
      },
      buttons = { row },
    })
    UIManager:show(dialog)
  end

  rebuild = function()
    local prompts = getter()
    local items = {}
    for i, entry in ipairs(prompts) do
      table.insert(items, {
        text = entry.text,
        keep_menu_open = true,
        callback = function()
          openPromptEditor(prompts, i)
        end,
      })
    end
    table.insert(items, {
      text = gettext("Add quick prompt"),
      keep_menu_open = true,
      callback = function()
        openPromptEditor(prompts, nil)
      end,
    })
    table.insert(items, {
      text = gettext("Reset to defaults"),
      keep_menu_open = true,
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
  local items = {
    {
      text = gettext("Providers"),
      keep_menu_open = true,
      callback = function()
        require("plugins/assistant.koplugin/providersetup").showMenu(self)
      end,
    },
    {
      text = gettext("System prompt"),
      keep_menu_open = true,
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
      keep_menu_open = true,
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
      keep_menu_open = true,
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
      keep_menu_open = true,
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
  return items
end

function Assistant:addToMainMenu(menu_items)
  if self.ui.document then
    menu_items.ai_assistant_ask_book = {
      text_func = function()
        local provider = self:getSettings():getActiveProvider()
        if provider then
          return require("ffi/util").template(
            gettext("Ask %1 about this book"),
            provider.name
          )
        end
        return gettext("Ask AI about this book")
      end,
      enabled_func = function()
        return self:getSettings():getActiveProvider() ~= nil
      end,
      callback = function()
        self:openBookViewer()
      end,
    }
  else
    menu_items.ai_assistant_ask = {
      text_func = function()
        local provider = self:getSettings():getActiveProvider()
        return require("ffi/util").template(
          gettext("Ask %1"),
          provider and provider.name or "AI"
        )
      end,
      enabled_func = function()
        return self:getSettings():getActiveProvider() ~= nil
      end,
      callback = function()
        self:openGeneralViewer()
      end,
    }
  end
  menu_items.ai_assistant = {
    text = gettext("AI Assistant settings"),
    sub_item_table_func = function()
      return self:buildMenuItems()
    end,
  }
end

return Assistant
