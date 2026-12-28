local BD = require("ui/bidi")
local ButtonDialog = require("ui/widget/buttondialog")
local CheckButton = require("ui/widget/checkbutton")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Menu = require("ui/widget/menu")
local MultiConfirmBox = require("ui/widget/multiconfirmbox")
local Notification = require("ui/widget/notification")
local ReadCollection = require("readcollection")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiutil = require("ffi/util")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local gettext = require("gettext")
local util = require("util")
local C_ = gettext.pgettext
local T = ffiutil.template

local history_file = ffiutil.joinPath(DataStorage:getDataDir(), "history.lua")
local history_backup_file =
  ffiutil.joinPath(DataStorage:getDataDir(), "history.lua.backup")

local FileManagerHistory = WidgetContainer:extend({
  hist_menu_title = gettext("History"),
})

local filter_text = {
  all = C_("Book status filter", "All"),
  reading = C_("Book status filter", "Reading"),
  abandoned = C_("Book status filter", "On hold"),
  complete = C_("Book status filter", "Finished"),
  deleted = C_("Book status filter", "Deleted"),
  new = C_("Book status filter", "New"),
}

function FileManagerHistory:init()
  self.ui.menu:registerToMainMenu(self)
end

function FileManagerHistory:addToMainMenu(menu_items)
  menu_items.history = {
    text = self.hist_menu_title,
    close_menu = true,
    callback = function()
      UIManager:runWith(function()
        self:onShowHist()
      end, gettext("Loading reading history…"))
    end,
  }
end

function FileManagerHistory:fetchStatuses(count)
  for _, v in ipairs(require("readhistory").hist) do
    local status
    if v.dim then -- deleted file
      status = "deleted"
    elseif v.file == (self.ui.document and self.ui.document.file) then -- currently opened file
      status = self.ui.doc_settings:readTableRef("summary").status
    else
      status = DocSettings.getStatus(v.file)
    end
    if not filter_text[status] then
      status = "reading"
    end
    if count then
      self.count[status] = self.count[status] + 1
    end
    v.status = status
  end
  self.statuses_fetched = true
end

function FileManagerHistory:updateItemTable()
  self.count = {
    all = #require("readhistory").hist,
    reading = 0,
    abandoned = 0,
    complete = 0,
    deleted = 0,
    new = 0,
  }
  local item_table = {}
  for _, v in ipairs(require("readhistory").hist) do
    if self:isItemMatch(v) then
      local item = util.tableDeepCopy(v)
      if
        item.select_enabled and ReadCollection:isFileInCollections(item.file)
      then
        item.mandatory = "☆ " .. item.mandatory
      end
      if self.is_frozen and item.status == "complete" then
        item.mandatory_dim = true
      end
      table.insert(item_table, item)
    end
    if self.statuses_fetched then
      self.count[v.status] = self.count[v.status] + 1
    end
  end
  local subtitle = ""
  if self.search_string then
    subtitle = T(gettext("Search results (%1)"), #item_table)
  elseif self.selected_collections then
    subtitle = T(gettext("Filtered by collections (%1)"), #item_table)
  elseif self.filter ~= "all" then
    subtitle = T(
      gettext("Status: %1 (%2)"),
      filter_text[self.filter]:lower(),
      #item_table
    )
  end
  self.hist_menu:switchItemTable(nil, item_table, -1, nil, subtitle)
end

function FileManagerHistory:isItemMatch(item)
  if self.search_string then
    local filename = self.case_sensitive and item.text
      or Utf8Proc.lowercase(util.fixUtf8(item.text, "?"))
    if not filename:find(self.search_string) then
      local book_props
      if self.ui.coverbrowser then
        book_props = self.ui.coverbrowser:getBookInfo(item.file)
      end
      if not book_props then
        book_props = self.ui.bookinfo.getDocProps(item.file, nil, true) -- do not open the document
      end
      if
        not self.ui.bookinfo:findInProps(
          book_props,
          self.search_string,
          self.case_sensitive
        )
      then
        return false
      end
    end
  end
  if self.selected_collections then
    for name in pairs(self.selected_collections) do
      if not ReadCollection:isFileInCollection(item.file, name) then
        return false
      end
    end
  end
  return self.filter == "all" or item.status == self.filter
end

function FileManagerHistory:onSetDimensions(dimen)
  self.dimen = dimen
end

function FileManagerHistory:onMenuChoice(item)
  if self.ui.document then
    if self.ui.document.file ~= item.file then
      self.ui:switchDocument(item.file)
    end
  else
    self.ui:openFile(item.file)
  end
end

function FileManagerHistory:onMenuHold(item)
  local file = item.file
  self.histfile_dialog = nil
  self.book_props = self.ui.coverbrowser
    and self.ui.coverbrowser:getBookInfo(file)

  local function close_dialog_callback()
    UIManager:close(self.histfile_dialog)
  end
  local function close_dialog_menu_callback()
    UIManager:close(self.histfile_dialog)
    self._manager.hist_menu.close_callback()
  end
  local function close_dialog_update_callback()
    UIManager:close(self.histfile_dialog)
    if self._manager.filter ~= "all" or self._manager.is_frozen then
      self._manager:fetchStatuses(false)
    else
      self._manager.statuses_fetched = false
    end
    self._manager:updateItemTable()
    self._manager.files_updated = true -- sidecar folder may be created/deleted
  end
  local function update_callback()
    self._manager:updateItemTable()
  end
  local is_currently_opened = file
    == (self.ui.document and self.ui.document.file)

  local buttons = {}
  local doc_settings_or_file
  if is_currently_opened then
    doc_settings_or_file = self.ui.doc_settings
    if not self.book_props then
      self.book_props = self.ui.doc_props
      self.book_props.has_cover = true
    end
  else
    if DocSettings:hasSidecarFile(file) then
      doc_settings_or_file = DocSettings:open(file)
      if not self.book_props then
        local props = doc_settings_or_file:readTable("doc_props")
        self.book_props = self.ui.bookinfo.extendProps(props, file)
        self.book_props.has_cover = true
      end
    else
      doc_settings_or_file = file
    end
  end
  if not item.dim then
    table.insert(
      buttons,
      filemanagerutil.genStatusButtonsRow(
        doc_settings_or_file,
        close_dialog_update_callback
      )
    )
    table.insert(buttons, {}) -- separator
  end
  table.insert(buttons, {
    filemanagerutil.genResetSettingsButton(
      doc_settings_or_file,
      close_dialog_update_callback,
      is_currently_opened
    ),
    self._manager.ui.collections:genAddToCollectionButton(
      file,
      close_dialog_callback,
      update_callback,
      item.dim
    ),
  })
  table.insert(buttons, {
    {
      text = gettext("Delete"),
      enabled = not (item.dim or is_currently_opened),
      callback = function()
        local FileManager = require("apps/filemanager/filemanager")
        FileManager:showDeleteFileDialog(file, close_dialog_update_callback)
      end,
    },
    {
      text = gettext("Remove from history"),
      callback = function()
        UIManager:close(self.histfile_dialog)
        -- The item's idx field is tied to the current *view*, so we can only pass it as-is when there's no filtering *at all* involved.
        local index = item.idx
        if
          self._manager.search_string
          or self._manager.selected_collections
          or self._manager.filter ~= "all"
        then
          index = nil
        end
        require("readhistory"):removeItem(item, index)
        self._manager:updateItemTable()
      end,
    },
  })
  table.insert(buttons, {
    filemanagerutil.genShowFolderButton(
      file,
      close_dialog_menu_callback,
      item.dim
    ),
    filemanagerutil.genBookInformationButton(
      doc_settings_or_file,
      self.book_props,
      close_dialog_callback,
      item.dim
    ),
  })
  table.insert(buttons, {
    filemanagerutil.genBookCoverButton(
      file,
      self.book_props,
      close_dialog_callback,
      item.dim
    ),
    filemanagerutil.genBookDescriptionButton(
      file,
      self.book_props,
      close_dialog_callback,
      item.dim
    ),
  })

  self.ui:broadcastEvent(
    Event:new(
      "FileDialogButtonsReady",
      buttons,
      file,
      true,
      self.book_props,
      close_dialog_callback
    )
  )

  self.histfile_dialog = ButtonDialog:new({
    title = BD.filename(item.text),
    title_align = "center",
    buttons = buttons,
  })
  self:showWidget(self.histfile_dialog)
  return true
end

function FileManagerHistory:onShowHist(search_info)
  self.hist_menu = Menu:new({
    ui = self.ui,
    is_borderless = true,
    is_popout = false,
    title = self.hist_menu_title,
    -- item and book cover thumbnail dimensions in Mosaic and Detailed list display modes
    -- must be equal in File manager, History and Collection windows to avoid image scaling
    title_bar_fm_style = true,
    title_bar_left_icon = "appbar.menu",
    onLeftButtonTap = function()
      self:showHistDialog()
    end,
    onMenuChoice = self.onMenuChoice,
    onMenuHold = self.onMenuHold,
    _manager = self,
    _recreate_func = function()
      self:onShowHist(search_info)
    end,
  })

  if search_info then
    self.search_string = search_info.search_string
    self.case_sensitive = search_info.case_sensitive
  else
    self.search_string = nil
    self.selected_collections = nil
  end
  self.filter = G_reader_settings:readStr("history_filter", "all")
  self.is_frozen = G_reader_settings:nilOrTrue("history_freeze_finished_books")
  if self.filter ~= "all" or self.is_frozen then
    self:fetchStatuses(false)
  end
  self:updateItemTable()
  self.hist_menu.close_callback = function()
    if self.files_updated then -- refresh Filemanager list of files
      if self.ui.file_chooser then
        self.ui.file_chooser:refreshPath()
      end
      self.files_updated = nil
    end
    self.statuses_fetched = nil
    -- Selecting a book in onMenuChoice closes ReaderUI/FileManager first,
    -- whose uimanagedCleanUp already closes and nils out self.hist_menu
    -- before Menu:onMenuSelect invokes close_callback.
    UIManager:closeIfNotNil(self.hist_menu)
    self.hist_menu = nil
    G_reader_settings:save("history_filter", self.filter, "all")
  end
  self:showWidget(self.hist_menu, "flashui")
  return true
end

function FileManagerHistory:showHistDialog()
  if not self.statuses_fetched then
    self:fetchStatuses(true)
  end

  local hist_dialog
  local buttons = {}
  local function genFilterButton(filter)
    return {
      text = T(gettext("%1 (%2)"), filter_text[filter], self.count[filter]),
      callback = function()
        UIManager:close(hist_dialog)
        self.filter = filter
        if filter == "all" then -- reset all filters
          self.search_string = nil
          self.selected_collections = nil
        end
        self:updateItemTable()
      end,
    }
  end
  table.insert(buttons, {
    genFilterButton("all"),
    genFilterButton("new"),
    genFilterButton("deleted"),
  })
  table.insert(buttons, {
    genFilterButton("reading"),
    genFilterButton("abandoned"),
    genFilterButton("complete"),
  })
  table.insert(buttons, {
    {
      text = gettext("Filter by collections"),
      callback = function()
        UIManager:close(hist_dialog)
        local caller_callback = function(selected_collections)
          self.selected_collections = selected_collections
          self:updateItemTable()
        end
        self.ui.collections:onShowCollList(
          self.selected_collections or {},
          caller_callback,
          true
        ) -- no dialog to apply
      end,
    },
  })
  table.insert(buttons, {
    {
      text = gettext("Search in filename and book metadata"),
      callback = function()
        UIManager:close(hist_dialog)
        self:onSearchHistory()
      end,
    },
  })
  table.insert(buttons, {}) -- separator
  table.insert(buttons, {
    {
      text = gettext("Retrieve reading history"),
      callback = function()
        UIManager:close(hist_dialog)
        self:retrieveHistory()
      end,
    },
  })
  if self.count.deleted > 0 then
    table.insert(buttons, {}) -- separator
    table.insert(buttons, {
      {
        text = gettext("Clear history of deleted files"),
        callback = function()
          local confirmbox = ConfirmBox:new({
            text = gettext("Clear history of deleted files?"),
            ok_text = gettext("Clear"),
            ok_callback = function()
              UIManager:close(hist_dialog)
              require("readhistory"):clearMissing()
              self:updateItemTable()
            end,
          })
          self:showWidget(confirmbox)
        end,
      },
    })
  end
  hist_dialog = ButtonDialog:new({
    title = gettext("Filter by book status"),
    title_align = "center",
    buttons = buttons,
  })
  self:showWidget(hist_dialog)
end

function FileManagerHistory:refreshAfterHistoryUpdate()
  assert(self.hist_menu ~= nil)
  if self.filter ~= "all" or self.is_frozen then
    self:fetchStatuses(false)
  else
    self.statuses_fetched = false
  end
  self:updateItemTable()
end

function FileManagerHistory:doBuildHistory()
  local updated = false
  UIManager:runWith(function()
    local ReadHistory = require("readhistory")
    local times_by_file = {}
    local function scanSidecars(root, prefix_len)
      util.findFiles(root, function(path, _, attr)
        local book_path, replaced =
          path:sub(prefix_len + 1):gsub("%.sdr/metadata(%.[^/%.]+)%.lua$", "%1")
        if replaced > 0 and book_path ~= "" then
          book_path = ffiutil.realpath(book_path)
          if
            book_path
            and util.fileExists(book_path)
            and not ReadHistory:ignoreItem(book_path)
            and (
              not times_by_file[book_path]
              or attr.modification > times_by_file[book_path]
            )
          then
            times_by_file[book_path] = attr.modification
          end
        end
      end)
    end
    scanSidecars(G_named_settings.home_dir():gsub("(.+)/+$", "%1"), 0)
    local docsettings_dir = DataStorage:getDocSettingsDir():gsub("/+$", "")
    scanSidecars(docsettings_dir, #docsettings_dir)
    local records = {}
    for file, mtime in pairs(times_by_file) do
      table.insert(records, {
        file = file,
        time = mtime,
      })
    end
    table.sort(records, function(l, r)
      return l.time > r.time
    end)
    local backed_up = false
    if util.fileExists(history_file) then
      local ok, err = os.rename(history_file, history_backup_file)
      if not ok then
        Notification:notify(
          T(gettext("Failed to back up reading history: %1"), err)
        )
        return
      end
      backed_up = true
    end
    local prev_hist = ReadHistory.hist
    ReadHistory.hist = records
    if not ReadHistory:flush() then
      ReadHistory.hist = prev_hist
      if backed_up then
        local ok, err = os.rename(history_backup_file, history_file)
        if not ok then
          Notification:notify(
            T(gettext("Failed to restore reading history: %1"), err)
          )
        end
      end
      ReadHistory:reload(true)
      ReadHistory:ensureLastFile()
      return
    end
    ReadHistory:reload(true)
    ReadHistory:ensureLastFile()
    self:refreshAfterHistoryUpdate()
    updated = true
  end, gettext("Searching for reading records…"))
  if updated then
    self:showWidget(InfoMessage:new({
      text = gettext("History view has been updated."),
    }))
  end
end

function FileManagerHistory:buildHistory()
  if util.fileExists(history_backup_file) then
    self:showWidget(ConfirmBox:new({
      text = gettext("A previous history backup already exists. Overwrite it?"),
      ok_text = gettext("Overwrite"),
      ok_callback = function()
        self:doBuildHistory()
      end,
    }))
  else
    self:doBuildHistory()
  end
end

function FileManagerHistory:restoreHistory()
  if util.fileExists(history_backup_file) then
    local ok, err = os.rename(history_backup_file, history_file)
    if not ok then
      Notification:notify(
        T(gettext("Failed to restore reading history: %1"), err)
      )
      return
    end
    local ReadHistory = require("readhistory")
    ReadHistory:reload(true)
    ReadHistory:ensureLastFile()
    self:refreshAfterHistoryUpdate()
    self:showWidget(InfoMessage:new({
      text = gettext("Last history view has been restored."),
    }))
  else
    self:showWidget(InfoMessage:new({
      text = gettext("No history backup found."),
    }))
  end
end

function FileManagerHistory:retrieveHistory()
  self:showWidget(MultiConfirmBox:new({
    text = gettext(
      "Reading history will be retrieved from metadata files of books."
    ),
    choice1_text = gettext("Retrieve"),
    choice1_callback = function()
      self:buildHistory()
    end,
    choice2_text = gettext("Restore"),
    choice2_callback = function()
      self:restoreHistory()
    end,
  }))
end

function FileManagerHistory:onSearchHistory()
  local search_dialog, check_button_case
  search_dialog = InputDialog:new({
    title = gettext("Enter text to search history for"),
    input = self.search_string,
    buttons = {
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            UIManager:close(search_dialog)
          end,
        },
        {
          text = gettext("Search"),
          is_enter_default = true,
          callback = function()
            local search_string = search_dialog:getInputText()
            if search_string ~= "" then
              UIManager:close(search_dialog)
              self.search_string = self.case_sensitive and search_string
                or search_string:lower()
              if self.hist_menu then -- called from History
                self:updateItemTable()
              else -- called by Dispatcher
                local search_info = {
                  search_string = self.search_string,
                  case_sensitive = self.case_sensitive,
                }
                self:onShowHist(search_info)
              end
            end
          end,
        },
      },
    },
  })
  check_button_case = CheckButton:new({
    text = gettext("Case sensitive"),
    checked = self.case_sensitive,
    parent = search_dialog,
    callback = function()
      self.case_sensitive = check_button_case.checked
    end,
  })
  search_dialog:addWidget(check_button_case)
  self:showWidget(search_dialog)
  return true
end

function FileManagerHistory:onBookMetadataChanged()
  if self.hist_menu then
    self.hist_menu:updateItems()
  end
end

return FileManagerHistory
