describe("FileManagerHistory", function()
  local FileManagerHistory
  local mock_widget_container = {}
  local mock_menu = {}
  local mock_uimanager = {}
  local mock_gettext = {}
  local mock_readhistory = {}
  local mock_filemanagerutil = {}
  local mock_docsettings = {}
  local mock_readcollection = {}
  local mock_button_dialog = {}
  local mock_check_button = {}
  local mock_confirm_box = {}
  local mock_input_dialog = {}
  local mock_datastorage = {}
  local mock_info_message = {}
  local mock_multi_confirm_box = {}
  local mock_notification = {}
  local mock_utf8proc = {}
  local mock_settings
  local real_readhistory

  local function clear_table(t)
    for k in pairs(t) do
      t[k] = nil
    end
    setmetatable(t, nil)
  end

  setup(function()
    require("commonrequire")
    require("ui/widget/filechooser")
    real_readhistory = require("readhistory")
  end)

  before_each(function()
    print("!!! before_each, mock_uimanager:", mock_uimanager)
    -- Reset/setup mocks in persistent tables
    mock_settings = {
      history_filter = "all",
      history_freeze_finished_books = false,
    }
    _G.G_reader_settings = {
      read = spy.new(function(self, key)
        return mock_settings[key]
      end),
      readStr = spy.new(function(self, key, default)
        if type(mock_settings[key]) == "string" then
          return mock_settings[key]
        end
        return default
      end),
      nilOrTrue = spy.new(function(self, key)
        return mock_settings[key]
      end),
      save = spy.new(function(self, key, val)
        mock_settings[key] = val
      end),
    }

    clear_table(mock_widget_container)
    mock_widget_container.extend = function(self, obj)
      obj = obj or {}
      setmetatable(obj, { __index = self })
      return obj
    end
    mock_widget_container.new = function(self, obj)
      obj = obj or {}
      setmetatable(obj, { __index = self })
      if obj.init then
        obj:init()
      end
      return obj
    end
    local Widget = require("ui/widget/widget")
    mock_widget_container.showWidget = Widget.showWidget
    mock_widget_container.uimanagedCleanUp = Widget.uimanagedCleanUp
    package.loaded["ui/widget/container/widgetcontainer"] =
      mock_widget_container

    clear_table(mock_menu)
    mock_menu.new = function(self, args)
      args = args or {}
      setmetatable(args, { __index = self })
      return args
    end
    mock_menu.switchItemTable = spy.new(
      function(self, _nil, item_table, _minus_one, _nil2, subtitle)
        self.item_table = item_table
        self.subtitle = subtitle
      end
    )
    mock_menu.registerToMainMenu = spy.new(function(self, manager)
      self.registered_manager = manager
    end)
    mock_menu.updateItems = spy.new(function(self) end)
    package.loaded["ui/widget/menu"] = mock_menu

    clear_table(mock_uimanager)
    local shown_widgets = {}
    mock_uimanager.show = spy.new(function(self, widget)
      print("!!! Spy show called, self is:", self, "widget is:", widget)
      table.insert(shown_widgets, widget)
    end)
    print("!!! Created spy mock_uimanager.show:", mock_uimanager.show)
    mock_uimanager.close = spy.new(function(self, widget)
      for i, w in ipairs(shown_widgets) do
        if w == widget then
          table.remove(shown_widgets, i)
          break
        end
      end
    end)
    mock_uimanager.closeIfNotNil = spy.new(function(self, widget)
      if widget then
        self:close(widget)
      end
    end)
    mock_uimanager.runWith = spy.new(function(self, func, widget)
      assert(widget ~= nil)
      func()
    end)
    package.loaded["ui/uimanager"] = mock_uimanager

    clear_table(mock_gettext)
    mock_gettext.pgettext = function(_, text)
      return text
    end
    mock_gettext.ngettext = function(sing, plur, n)
      return n == 1 and sing or plur
    end
    mock_gettext.T_N = function(sing, plur, n, ...)
      return require("ffi/util").template(n == 1 and sing or plur, n, ...)
    end
    setmetatable(mock_gettext, {
      __call = function(_, text)
        return text
      end,
    })
    package.loaded["gettext"] = mock_gettext

    clear_table(mock_readhistory)
    mock_readhistory.hist = {
      { file = "/path/to/book1.epub", text = "Book 1", dim = false },
      { file = "/path/to/book2.epub", text = "Book 2", dim = false },
      { file = "/path/to/book3.epub", text = "Book 3", dim = true },
    }
    mock_readhistory.removeItem = spy.new(function(self, item, _index)
      for i, v in ipairs(self.hist) do
        if v.file == item.file then
          table.remove(self.hist, i)
          break
        end
      end
    end)
    mock_readhistory.clearMissing = spy.new(function(self)
      for i = #self.hist, 1, -1 do
        if self.hist[i].dim then
          table.remove(self.hist, i)
        end
      end
    end)
    mock_readhistory.flush = spy.new(function()
      return true
    end)
    mock_readhistory.reload = spy.new(function() end)
    mock_readhistory.ensureLastFile = spy.new(function() end)
    mock_readhistory.ignoreItem = spy.new(function()
      return false
    end)
    package.loaded["readhistory"] = mock_readhistory

    clear_table(mock_filemanagerutil)
    mock_filemanagerutil.genStatusButtonsRow = spy.new(
      function(_doc_settings, callback)
        return { type = "status_row", callback = callback }
      end
    )
    mock_filemanagerutil.genResetSettingsButton = spy.new(
      function(_doc_settings, callback, _is_currently_opened)
        return { type = "reset_button", callback = callback }
      end
    )
    mock_filemanagerutil.genShowFolderButton = spy.new(
      function(_file, callback, _dim)
        return { type = "show_folder", callback = callback }
      end
    )
    mock_filemanagerutil.genBookInformationButton = spy.new(
      function(_doc_settings, _book_props, callback, _dim)
        return { type = "book_info", callback = callback }
      end
    )
    mock_filemanagerutil.genBookCoverButton = spy.new(
      function(_file, _book_props, callback, _dim)
        return { type = "book_cover", callback = callback }
      end
    )
    mock_filemanagerutil.genBookDescriptionButton = spy.new(
      function(_file, _book_props, callback, _dim)
        return { type = "book_description", callback = callback }
      end
    )
    package.loaded["apps/filemanager/filemanagerutil"] = mock_filemanagerutil

    clear_table(mock_docsettings)
    mock_docsettings.getStatus = spy.new(function(file)
      if file == "/path/to/book1.epub" then
        return "reading"
      elseif file == "/path/to/book2.epub" then
        return "complete"
      end
      return "new"
    end)
    mock_docsettings.hasSidecarFile = spy.new(function(self, _file)
      return false
    end)
    mock_docsettings.open = spy.new(function(self, _file)
      return {
        read = function()
          return nil
        end,
        readTable = function()
          return nil
        end,
      }
    end)
    package.loaded["docsettings"] = mock_docsettings

    clear_table(mock_readcollection)
    mock_readcollection.isFileInCollections = spy.new(function(self, _file)
      return false
    end)
    mock_readcollection.isFileInCollection = spy.new(
      function(self, _file, _name)
        return false
      end
    )
    package.loaded["readcollection"] = mock_readcollection

    clear_table(mock_button_dialog)
    mock_button_dialog.new = spy.new(function(self, args)
      local dialog = {
        is_button_dialog = true,
        title = args.title,
        buttons = args.buttons,
      }
      print("!!! ButtonDialog:new called, returning:", dialog)
      return dialog
    end)
    package.loaded["ui/widget/buttondialog"] = mock_button_dialog

    clear_table(mock_check_button)
    mock_check_button.new = spy.new(function(self, args)
      return {
        is_check_button = true,
        text = args.text,
        checked = args.checked,
      }
    end)
    package.loaded["ui/widget/checkbutton"] = mock_check_button

    clear_table(mock_confirm_box)
    mock_confirm_box.new = spy.new(function(self, args)
      return {
        is_confirm_box = true,
        text = args.text,
        ok_text = args.ok_text,
        ok_callback = args.ok_callback,
      }
    end)
    package.loaded["ui/widget/confirmbox"] = mock_confirm_box

    clear_table(mock_input_dialog)
    mock_input_dialog.new = spy.new(function(self, args)
      return {
        is_input_dialog = true,
        title = args.title,
        input = args.input,
        buttons = args.buttons,
        addWidget = function() end,
        getInputText = function(s)
          return s.input_text or s.input or ""
        end,
      }
    end)
    package.loaded["ui/widget/inputdialog"] = mock_input_dialog

    clear_table(mock_datastorage)
    mock_datastorage.getDataDir = function()
      return "/tmp/fmh_spec_nonexistent"
    end
    mock_datastorage.getDocSettingsDir = function()
      return "/tmp/fmh_spec_nonexistent/docsettings"
    end
    package.loaded["datastorage"] = mock_datastorage

    clear_table(mock_info_message)
    mock_info_message.new = spy.new(function(self, args)
      return {
        is_info_message = true,
        text = args.text,
      }
    end)
    package.loaded["ui/widget/infomessage"] = mock_info_message

    clear_table(mock_multi_confirm_box)
    mock_multi_confirm_box.new = spy.new(function(self, args)
      return {
        is_multi_confirm_box = true,
        text = args.text,
        choice1_text = args.choice1_text,
        choice1_callback = args.choice1_callback,
        choice2_text = args.choice2_text,
        choice2_callback = args.choice2_callback,
      }
    end)
    package.loaded["ui/widget/multiconfirmbox"] = mock_multi_confirm_box

    clear_table(mock_notification)
    mock_notification.notify = spy.new(function() end)
    package.loaded["ui/widget/notification"] = mock_notification

    clear_table(mock_utf8proc)
    mock_utf8proc.lowercase = spy.new(function(str)
      return string.lower(str)
    end)
    package.loaded["ffi/utf8proc"] = mock_utf8proc

    package.loaded["ui/bidi"] = {
      filename = function(p)
        return p
      end,
    }

    FileManagerHistory = require("apps/filemanager/filemanagerhistory")
  end)

  after_each(function()
    package.loaded["apps/filemanager/filemanagerhistory"] = nil
    package.loaded["ui/widget/container/widgetcontainer"] = nil
    package.loaded["ui/widget/menu"] = nil
    package.loaded["ui/uimanager"] = nil
    package.loaded["gettext"] = nil
    package.loaded["readhistory"] = nil
    package.loaded["apps/filemanager/filemanagerutil"] = nil
    package.loaded["docsettings"] = nil
    package.loaded["readcollection"] = nil
    package.loaded["ui/widget/buttondialog"] = nil
    package.loaded["ui/widget/checkbutton"] = nil
    package.loaded["ui/widget/confirmbox"] = nil
    package.loaded["ui/widget/inputdialog"] = nil
    package.loaded["datastorage"] = nil
    package.loaded["ui/widget/infomessage"] = nil
    package.loaded["ui/widget/multiconfirmbox"] = nil
    package.loaded["ui/widget/notification"] = nil
    package.loaded["ffi/utf8proc"] = nil
    package.loaded["ui/bidi"] = nil
    _G.G_reader_settings = nil
  end)

  describe("init", function()
    it("registers to main menu on init", function()
      local ui_mock = { menu = mock_menu }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      assert.spy(mock_menu.registerToMainMenu).was_called(1)
      assert.is_equal(fmh, mock_menu.registered_manager)
    end)
  end)

  describe("addToMainMenu", function()
    it("adds history callback to menu_items", function()
      local ui_mock = { menu = mock_menu }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      local menu_items = {}
      fmh:addToMainMenu(menu_items)
      assert.is_not_nil(menu_items.history)
      assert.is_equal("History", menu_items.history.text)

      fmh.onShowHist = spy.new(function() end)
      menu_items.history.callback()

      assert.spy(mock_uimanager.runWith).was_called(1)
      assert.spy(fmh.onShowHist).was_called(1)
    end)
  end)

  describe("fetchStatuses", function()
    it("populates item.status and counts correctly", function()
      local ui_mock = {
        menu = mock_menu,
        document = { file = "/path/to/book1.epub" },
        doc_settings = {
          readTableRef = function(self, key)
            if key == "summary" then
              return { status = "reading" }
            end
            return {}
          end,
        },
      }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.count = {
        all = 3,
        reading = 0,
        abandoned = 0,
        complete = 0,
        deleted = 0,
        new = 0,
      }

      fmh:fetchStatuses(true)

      assert.is_true(fmh.statuses_fetched)

      -- mock_readhistory.hist has 3 books:
      -- 1: file="/path/to/book1.epub", dim=false (currently open, status="reading")
      -- 2: file="/path/to/book2.epub", dim=false (not open, DocSettings.getStatus returns "complete")
      -- 3: file="/path/to/book3.epub", dim=true  (dim=true, status="deleted")

      assert.is_equal("reading", mock_readhistory.hist[1].status)
      assert.is_equal("complete", mock_readhistory.hist[2].status)
      assert.is_equal("deleted", mock_readhistory.hist[3].status)

      assert.is_equal(1, fmh.count.reading)
      assert.is_equal(1, fmh.count.complete)
      assert.is_equal(1, fmh.count.deleted)
    end)
  end)

  describe("updateItemTable", function()
    local fmh
    local hist_menu

    before_each(function()
      hist_menu = mock_menu:new()
      local ui_mock = {
        menu = mock_menu,
        bookinfo = {
          getDocProps = spy.new(function(_file)
            return {}
          end),
          findInProps = spy.new(function()
            return false
          end),
        },
      }
      fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.hist_menu = hist_menu
      fmh.filter = "all"
    end)

    it("populates hist_menu with all items when no filters are set", function()
      fmh:fetchStatuses(false)
      fmh:updateItemTable()

      assert.spy(hist_menu.switchItemTable).was_called(1)
      local items = hist_menu.item_table
      assert.is_equal(3, #items)
      assert.is_equal("Book 1", items[1].text)
      assert.is_equal("Book 2", items[2].text)
      assert.is_equal("Book 3", items[3].text)
    end)

    it("filters by status", function()
      fmh.filter = "complete"
      fmh:fetchStatuses(false)
      fmh:updateItemTable()

      local items = hist_menu.item_table
      assert.is_equal(1, #items)
      assert.is_equal("Book 2", items[1].text)
    end)

    it("filters by search string matching filename", function()
      fmh.search_string = "book 1"
      fmh:fetchStatuses(false)
      fmh:updateItemTable()

      local items = hist_menu.item_table
      assert.is_equal(1, #items)
      assert.is_equal("Book 1", items[1].text)
    end)
  end)

  describe("onMenuChoice", function()
    it("switches document if a document is currently open", function()
      local ui_mock = {
        menu = mock_menu,
        document = { file = "/path/to/different_book.epub" },
        switchDocument = spy.new(function() end),
        openFile = spy.new(function() end),
      }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh:onMenuChoice({ file = "/path/to/book1.epub" })

      assert
        .spy(ui_mock.switchDocument)
        .was_called_with(ui_mock, "/path/to/book1.epub")
      assert.spy(ui_mock.openFile).was_not_called()
    end)

    it("opens file if no document is currently open", function()
      local ui_mock = {
        menu = mock_menu,
        switchDocument = spy.new(function() end),
        openFile = spy.new(function() end),
      }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh:onMenuChoice({ file = "/path/to/book1.epub" })

      assert.spy(ui_mock.switchDocument).was_not_called()
      assert
        .spy(ui_mock.openFile)
        .was_called_with(ui_mock, "/path/to/book1.epub")
    end)
  end)

  describe("onMenuHold", function()
    it("creates and shows a button dialog with actions", function()
      local mock_collections = {
        genAddToCollectionButton = spy.new(function()
          return { type = "add_to_coll" }
        end),
      }
      local ui_mock = {
        menu = mock_menu,
        collections = mock_collections,
        document = { file = "/path/to/different_book.epub" },
        broadcastEvent = function() end,
      }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.filter = "all"
      fmh.hist_menu = mock_menu

      -- Mock Menu context: self is menu, self._manager is fmh
      local menu_context = {
        _manager = fmh,
        ui = ui_mock,
        showWidget = function(self, widget, ...)
          mock_uimanager:show(widget, ...)
        end,
      }

      local item =
        { file = "/path/to/book1.epub", text = "Book 1", dim = false, idx = 2 }

      -- Call onMenuHold with menu_context as self
      local result = fmh.onMenuHold(menu_context, item)

      assert.is_true(result)
      assert.is_not_nil(menu_context.histfile_dialog)
      assert.spy(mock_button_dialog.new).was_called(1)
      assert
        .spy(mock_uimanager.show)
        .was_called_with(
          match.is_ref(mock_uimanager),
          match.is_ref(menu_context.histfile_dialog)
        )

      -- Let's verify some buttons are present in the dialog buttons structure
      local buttons = menu_context.histfile_dialog.buttons
      -- buttons is a 2D array: table of rows, where each row is a table of buttons
      assert.is_table(buttons)

      -- Row 1: status buttons row (from mock_filemanagerutil.genStatusButtonsRow)
      assert.is_equal("status_row", buttons[1].type)

      -- Row 2: separator (empty table)
      assert.is_table(buttons[2])
      assert.is_equal(0, #buttons[2])

      -- Row 3: genResetSettingsButton and genAddToCollectionButton
      assert.is_equal("reset_button", buttons[3][1].type)
      assert.is_equal("add_to_coll", buttons[3][2].type)

      -- Row 4: Delete and Remove from history
      assert.is_equal("Delete", buttons[4][1].text)
      assert.is_equal("Remove from history", buttons[4][2].text)

      -- Trigger "Remove from history" callback
      local remove_callback = buttons[4][2].callback
      remove_callback()

      assert.spy(mock_readhistory.removeItem).was_called(1)
      -- removeItem should be called with (item, index)
      -- Since fmh.filter is "all" and search_string/selected_collections are nil, index should be item.idx (2)
      assert
        .spy(mock_readhistory.removeItem)
        .was_called_with(match.is_ref(mock_readhistory), match.is_ref(item), 2)
    end)
  end)

  describe("showHistDialog", function()
    local fmh
    local ui_mock
    local mock_collections
    local shown_dialogs

    before_each(function()
      shown_dialogs = {}
      mock_uimanager.show = spy.new(function(self, widget)
        table.insert(shown_dialogs, widget)
      end)
      mock_uimanager.close = spy.new(function(self, widget)
        for i, w in ipairs(shown_dialogs) do
          if w == widget then
            table.remove(shown_dialogs, i)
            break
          end
        end
      end)

      mock_collections = {
        onShowCollList = spy.new(function(self, _selected, _callback, _flag)
          -- We can manually trigger callback in the test
        end),
      }

      ui_mock = {
        menu = mock_menu,
        collections = mock_collections,
      }
      fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.hist_menu = mock_menu
      fmh.filter = "all"
      fmh.count = {
        all = 3,
        reading = 0,
        abandoned = 0,
        complete = 0,
        deleted = 0,
        new = 0,
      }
    end)

    it("creates filter dialog with status filter buttons", function()
      -- Count.deleted is 1 since mock_readhistory.hist has 3 items and 1 is dim=true
      fmh:showHistDialog()

      assert.spy(mock_button_dialog.new).was_called(1)
      local hist_dialog = shown_dialogs[1]
      assert.is_not_nil(hist_dialog)
      assert.is_equal("Filter by book status", hist_dialog.title)

      local buttons = hist_dialog.buttons
      -- Row 1: all, new, deleted
      assert.is_equal("All (3)", buttons[1][1].text)
      assert.is_equal("New (0)", buttons[1][2].text)
      assert.is_equal("Deleted (1)", buttons[1][3].text)

      -- Row 2: reading, abandoned, complete
      assert.is_equal("Reading (1)", buttons[2][1].text)
      assert.is_equal("On hold (0)", buttons[2][2].text)
      assert.is_equal("Finished (1)", buttons[2][3].text)

      -- Row 3: Filter by collections
      assert.is_equal("Filter by collections", buttons[3][1].text)

      -- Row 4: Search
      assert.is_equal(
        "Search in filename and book metadata",
        buttons[4][1].text
      )

      -- Since count.deleted = 1 > 0, we have:
      -- Row 5: separator (empty table)
      -- Row 6: Retrieve reading history
      -- Row 7: separator (empty table)
      -- Row 8: Clear history of deleted files
      assert.is_table(buttons[5])
      assert.is_equal(0, #buttons[5])
      assert.is_equal(
        mock_gettext("Retrieve reading history"),
        buttons[6][1].text
      )
      assert.is_table(buttons[7])
      assert.is_equal(0, #buttons[7])
      assert.is_equal(
        mock_gettext("Clear history of deleted files"),
        buttons[8][1].text
      )

      -- Let's trigger Filter reading callback
      fmh.updateItemTable = spy.new(function() end)
      buttons[2][1].callback()

      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(hist_dialog))
      assert.is_equal("reading", fmh.filter)
      assert.spy(fmh.updateItemTable).was_called(1)
    end)

    it("resets other filters when All filter is selected", function()
      fmh.search_string = "test"
      fmh.selected_collections = { test = true }

      fmh:showHistDialog()
      local hist_dialog = shown_dialogs[1]
      local buttons = hist_dialog.buttons

      fmh.updateItemTable = spy.new(function() end)
      buttons[1][1].callback() -- callback for "All"

      assert.is_equal("all", fmh.filter)
      assert.is_nil(fmh.search_string)
      assert.is_nil(fmh.selected_collections)
      assert.spy(fmh.updateItemTable).was_called(1)
    end)

    it("handles Filter by collections callback", function()
      fmh:showHistDialog()
      local hist_dialog = shown_dialogs[1]
      local buttons = hist_dialog.buttons

      fmh.updateItemTable = spy.new(function() end)

      -- Override onShowCollList to execute caller_callback immediately
      mock_collections.onShowCollList = spy.new(
        function(self, _selected, callback, _flag)
          callback({ collection1 = true })
        end
      )

      buttons[3][1].callback()

      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(hist_dialog))
      assert.spy(mock_collections.onShowCollList).was_called(1)
      assert.is_same({ collection1 = true }, fmh.selected_collections)
      assert.spy(fmh.updateItemTable).was_called(1)
    end)

    it("handles Search in filename and book metadata callback", function()
      fmh.onSearchHistory = spy.new(function() end)

      fmh:showHistDialog()
      local hist_dialog = shown_dialogs[1]
      local buttons = hist_dialog.buttons

      buttons[4][1].callback()

      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(hist_dialog))
      assert.spy(fmh.onSearchHistory).was_called(1)
    end)

    it("handles Retrieve reading history callback", function()
      fmh.retrieveHistory = spy.new(function() end)

      fmh:showHistDialog()
      local hist_dialog = shown_dialogs[1]
      local buttons = hist_dialog.buttons

      buttons[6][1].callback()

      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(hist_dialog))
      assert.spy(fmh.retrieveHistory).was_called(1)
    end)

    it("handles Clear history of deleted files callback", function()
      fmh:showHistDialog()
      local hist_dialog = shown_dialogs[1]
      local buttons = hist_dialog.buttons

      fmh.updateItemTable = spy.new(function() end)

      -- Trigger Clear history callback
      buttons[8][1].callback()

      -- Should show a ConfirmBox
      assert.spy(mock_confirm_box.new).was_called(1)
      local confirmbox = shown_dialogs[2]
      assert.is_not_nil(confirmbox)
      assert.is_equal("Clear history of deleted files?", confirmbox.text)

      -- Trigger ok_callback
      confirmbox.ok_callback()

      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(hist_dialog))
      assert.spy(mock_readhistory.clearMissing).was_called(1)
      assert.spy(fmh.updateItemTable).was_called(1)
    end)
  end)

  describe("onSearchHistory", function()
    local fmh
    local ui_mock
    local shown_dialogs

    before_each(function()
      shown_dialogs = {}
      mock_uimanager.show = spy.new(function(self, widget)
        table.insert(shown_dialogs, widget)
      end)
      mock_uimanager.close = spy.new(function(self, widget)
        for i, w in ipairs(shown_dialogs) do
          if w == widget then
            table.remove(shown_dialogs, i)
            break
          end
        end
      end)

      ui_mock = {
        menu = mock_menu,
      }
      fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.search_string = "initial search"
      fmh.case_sensitive = true
    end)

    it(
      "creates and shows search input dialog and case-sensitive checkbutton",
      function()
        fmh:onSearchHistory()

        assert.spy(mock_input_dialog.new).was_called(1)
        assert.spy(mock_check_button.new).was_called(1)

        local search_dialog = shown_dialogs[1]
        assert.is_not_nil(search_dialog)
        assert.is_equal("Enter text to search history for", search_dialog.title)
        assert.is_equal("initial search", search_dialog.input)

        assert.spy(mock_check_button.new).was_called(1)
        local call = mock_check_button.new.calls[1]
        local args = call.refs[2]
        assert.is_equal("Case sensitive", args.text)
        assert.is_true(args.checked)
        assert.is_equal(search_dialog, args.parent)
        assert.is_function(args.callback)
      end
    )

    it("handles Cancel button callback", function()
      fmh:onSearchHistory()
      local search_dialog = shown_dialogs[1]

      -- Row 1, Col 1: Cancel button
      local cancel_btn = search_dialog.buttons[1][1]
      assert.is_equal("Cancel", cancel_btn.text)

      cancel_btn.callback()
      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(search_dialog))
    end)

    it(
      "handles Search button callback (case-sensitive, called from History)",
      function()
        fmh.hist_menu = mock_menu
        fmh.updateItemTable = spy.new(function() end)

        fmh:onSearchHistory()
        local search_dialog = shown_dialogs[1]

        -- Row 1, Col 2: Search button
        local search_btn = search_dialog.buttons[1][2]
        assert.is_equal("Search", search_btn.text)

        -- Set input text in mock
        search_dialog.input_text = "Test Query"
        search_btn.callback()

        assert
          .spy(mock_uimanager.close)
          .was_called_with(mock_uimanager, match.is_ref(search_dialog))
        assert.is_equal("Test Query", fmh.search_string)
        assert.spy(fmh.updateItemTable).was_called(1)
      end
    )

    it(
      "handles Search button callback (case-insensitive, called from History)",
      function()
        fmh.hist_menu = mock_menu
        fmh.case_sensitive = false
        fmh.updateItemTable = spy.new(function() end)

        fmh:onSearchHistory()
        local search_dialog = shown_dialogs[1]

        local search_btn = search_dialog.buttons[1][2]
        search_dialog.input_text = "Test Query"
        search_btn.callback()

        assert.is_equal("test query", fmh.search_string)
        assert.spy(fmh.updateItemTable).was_called(1)
      end
    )

    it("handles Search button callback (called from Dispatcher)", function()
      fmh.hist_menu = nil
      fmh.onShowHist = spy.new(function() end)

      fmh:onSearchHistory()
      local search_dialog = shown_dialogs[1]

      local search_btn = search_dialog.buttons[1][2]
      search_dialog.input_text = "Test Query"
      search_btn.callback()

      assert.spy(fmh.onShowHist).was_called_with(fmh, {
        search_string = "Test Query",
        case_sensitive = true,
      })
    end)

    it("handles Case sensitive checkbox callback", function()
      local captured_cb
      local check_widget
      mock_check_button.new = spy.new(function(self, args)
        captured_cb = args.callback
        check_widget = {
          is_check_button = true,
          text = args.text,
          checked = args.checked,
        }
        return check_widget
      end)

      fmh:onSearchHistory()

      assert.is_not_nil(captured_cb)

      check_widget.checked = false
      captured_cb()
      assert.is_false(fmh.case_sensitive)

      check_widget.checked = true
      captured_cb()
      assert.is_true(fmh.case_sensitive)
    end)
  end)

  describe("onBookMetadataChanged", function()
    it("updates history menu items if hist_menu is present", function()
      local ui_mock = { menu = mock_menu }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.hist_menu = mock_menu

      fmh:onBookMetadataChanged()

      assert.spy(mock_menu.updateItems).was_called(1)
    end)

    it("does nothing if hist_menu is nil", function()
      local ui_mock = { menu = mock_menu }
      local fmh = FileManagerHistory:new({ ui = ui_mock })
      fmh.hist_menu = nil

      assert.has_no_errors(function()
        fmh:onBookMetadataChanged()
      end)
    end)
  end)

  describe("uimanagedCleanUp", function()
    before_each(function()
      mock_uimanager.closeIfShown = spy.new(function(self, widget)
        self:close(widget)
      end)
      mock_uimanager.closeIfNotNil = spy.new(function(self, widget)
        if widget ~= nil then
          self:close(widget)
        end
      end)
    end)
    after_each(function()
      mock_uimanager.closeIfShown = nil
      mock_uimanager.closeIfNotNil = nil
    end)
    it("closes histfile_dialog and hist_menu automatically", function()
      local ui_mock = { menu = mock_menu }
      local fmh = FileManagerHistory:new({ ui = ui_mock })

      local dummy_dialog = { name = "dummy_dialog" }
      local dummy_menu = { name = "dummy_menu" }

      fmh:showWidget(dummy_dialog)
      fmh:showWidget(dummy_menu)

      fmh.histfile_dialog = dummy_dialog
      fmh.hist_menu = dummy_menu

      fmh:uimanagedCleanUp()

      assert.is_nil(fmh.histfile_dialog)
      assert.is_nil(fmh.hist_menu)

      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(dummy_dialog))
      assert
        .spy(mock_uimanager.close)
        .was_called_with(mock_uimanager, match.is_ref(dummy_menu))
    end)

    it(
      "makes hist_menu.close_callback idempotent when invoked twice",
      function()
        local ui_mock = { menu = mock_menu }
        local fmh = FileManagerHistory:new({ ui = ui_mock })

        fmh:onShowHist()
        local hist_menu = fmh.hist_menu
        assert.is_not_nil(hist_menu)

        hist_menu.close_callback()
        assert.is_nil(fmh.hist_menu)
        assert.spy(mock_uimanager.closeIfNotNil).was_called(1)
        assert
          .spy(mock_uimanager.closeIfNotNil)
          .was_called_with(mock_uimanager, match.is_ref(hist_menu))

        hist_menu.close_callback()
        assert.is_nil(fmh.hist_menu)
        assert.spy(mock_uimanager.closeIfNotNil).was_called(2)
        assert.spy(mock_uimanager.close).was_called(1)
      end
    )

    it(
      "allows uimanagedCleanUp before hist_menu.close_callback without error",
      function()
        local ui_mock = { menu = mock_menu }
        local fmh = FileManagerHistory:new({ ui = ui_mock })

        fmh:onShowHist()
        local hist_menu = fmh.hist_menu
        assert.is_not_nil(hist_menu)

        fmh:uimanagedCleanUp()
        assert.is_nil(fmh.hist_menu)

        hist_menu.close_callback()
        assert.is_nil(fmh.hist_menu)
        assert.spy(mock_uimanager.closeIfNotNil).was_called(1)
        assert
          .spy(mock_uimanager.closeIfNotNil)
          .was_called_with(mock_uimanager, nil)
      end
    )
  end)

  describe("retrieveHistory / buildHistory / restoreHistory", function()
    local ffiutil = require("ffi/util")
    local lfs = require("libs/libkoreader-lfs")
    local util = require("util")
    local orig_named_settings
    local popen_stub
    local rename_stub
    local home_dir
    local docsettings_dir
    local temp_dir
    local shown_dialogs
    local fmh

    local function write_dummy(path, content)
      util.makePath(ffiutil.dirname(path))
      local f = assert(io.open(path, "w"))
      f:write(content)
      f:close()
    end

    local function read_dummy(path)
      local f = assert(io.open(path, "r"))
      local c = f:read("*a")
      f:close()
      return c
    end

    local function write_metadata(rel_path, mtime, root_dir)
      local path = (root_dir or home_dir) .. "/" .. rel_path
      write_dummy(path, "")
      assert(lfs.touch(path, mtime, mtime))
    end

    before_each(function()
      temp_dir = os.tmpname()
      os.remove(temp_dir)
      assert(lfs.mkdir(temp_dir))
      home_dir = temp_dir .. "/books/with 'quote'"
      docsettings_dir = temp_dir .. "/docsettings"
      util.makePath(home_dir)
      util.makePath(docsettings_dir)

      shown_dialogs = {}
      mock_uimanager.show = spy.new(function(_, widget)
        table.insert(shown_dialogs, widget)
      end)

      package.loaded["apps/filemanager/filemanagerhistory"] = nil
      mock_datastorage.getDataDir = function()
        return temp_dir
      end
      mock_datastorage.getDocSettingsDir = function()
        return docsettings_dir
      end
      FileManagerHistory = require("apps/filemanager/filemanagerhistory")

      orig_named_settings = _G.G_named_settings
      _G.G_named_settings = {
        home_dir = function()
          return home_dir
        end,
      }

      fmh = FileManagerHistory:new({ ui = { menu = mock_menu } })
      fmh.hist_menu = mock_menu
      fmh.filter = "all"
      fmh.updateItemTable = spy.new(function() end)
    end)

    after_each(function()
      if popen_stub then
        popen_stub:revert()
        popen_stub = nil
      end
      if rename_stub then
        rename_stub:revert()
        rename_stub = nil
      end
      _G.G_named_settings = orig_named_settings
      ffiutil.purgeDir(temp_dir)
    end)

    it("shows MultiConfirmBox with Retrieve and Restore actions", function()
      fmh.buildHistory = spy.new(function() end)
      fmh.restoreHistory = spy.new(function() end)

      fmh:retrieveHistory()

      assert.spy(mock_multi_confirm_box.new).was_called(1)
      local box = shown_dialogs[1]
      assert.is_equal(mock_gettext("Retrieve"), box.choice1_text)
      assert.is_equal(mock_gettext("Restore"), box.choice2_text)

      box.choice1_callback()
      assert.spy(fmh.buildHistory).was_called(1)
      box.choice2_callback()
      assert.spy(fmh.restoreHistory).was_called(1)
    end)

    it("builds history immediately when no backup exists", function()
      fmh.doBuildHistory = spy.new(function() end)
      fmh:buildHistory()
      assert.spy(fmh.doBuildHistory).was_called(1)
      assert.spy(mock_confirm_box.new).was_not_called()
    end)

    it("prompts to overwrite when backup already exists", function()
      write_dummy(temp_dir .. "/history.lua.backup", "backup")
      fmh.doBuildHistory = spy.new(function() end)

      fmh:buildHistory()

      assert.spy(mock_confirm_box.new).was_called(1)
      local box = shown_dialogs[1]
      assert.is_equal(
        mock_gettext("A previous history backup already exists. Overwrite it?"),
        box.text
      )
      assert.is_equal(mock_gettext("Overwrite"), box.ok_text)
      box.ok_callback()
      assert.spy(fmh.doBuildHistory).was_called(1)
    end)

    it(
      "notifies and skips flush when backing up existing history.lua fails",
      function()
        write_dummy(temp_dir .. "/history.lua", "old_history")
        popen_stub = spy.on(io, "popen")
        rename_stub = stub(os, "rename", function()
          return nil, "permission denied"
        end)

        fmh:doBuildHistory()

        assert.spy(popen_stub).was_not_called()
        assert.spy(mock_notification.notify).was_called(1)
        assert.spy(mock_readhistory.flush).was_not_called()
        assert.is_equal("old_history", read_dummy(temp_dir .. "/history.lua"))
        assert.is_nil(lfs.attributes(temp_dir .. "/history.lua.backup", "mode"))
        assert.is_equal(0, #shown_dialogs)
      end
    )

    it("restores backup and preserves lastfile when flush fails", function()
      write_dummy(temp_dir .. "/history.lua", "old_history")
      write_metadata("My Book 1.sdr/metadata.epub.lua", 100)
      popen_stub = spy.on(io, "popen")
      mock_readhistory.flush = spy.new(function()
        return false
      end)

      fmh:doBuildHistory()

      assert.spy(popen_stub).was_not_called()
      assert.is_equal("old_history", read_dummy(temp_dir .. "/history.lua"))
      assert.is_nil(lfs.attributes(temp_dir .. "/history.lua.backup", "mode"))
      assert
        .spy(mock_readhistory.reload)
        .was_called_with(match.is_ref(mock_readhistory), true)
      assert.spy(mock_readhistory.ensureLastFile).was_called(1)
      assert.is_equal(0, #shown_dialogs)
    end)

    it(
      "preserves previous ReadHistory.hist when flush fails with no prior history.lua",
      function()
        local prev_hist = mock_readhistory.hist
        write_metadata("My Book 1.sdr/metadata.epub.lua", 100)
        popen_stub = spy.on(io, "popen")
        mock_readhistory.flush = spy.new(function()
          return false
        end)

        fmh:doBuildHistory()

        assert.spy(popen_stub).was_not_called()
        assert.is_nil(lfs.attributes(temp_dir .. "/history.lua", "mode"))
        assert.are.equal(prev_hist, mock_readhistory.hist)
        assert
          .spy(mock_readhistory.reload)
          .was_called_with(match.is_ref(mock_readhistory), true)
        assert.spy(mock_readhistory.ensureLastFile).was_called(1)
        assert.is_equal(0, #shown_dialogs)
      end
    )

    it(
      "scans metadata without io.popen, updates ReadHistory, and refreshes filtered hist_menu",
      function()
        write_dummy(temp_dir .. "/history.lua", "old_history")
        _G.G_named_settings.home_dir = function()
          return home_dir .. "/"
        end
        write_dummy(home_dir .. "/My Book 1.epub", "1")
        write_dummy(home_dir .. "/dir/My Book 2.pdf", "2")
        write_metadata("My Book 1.sdr/metadata.epub.lua", 100)
        write_metadata("dir/My Book 2.sdr/metadata.pdf.lua", 300)
        write_metadata("ignored/metadata.epub.lua", 200)
        popen_stub = spy.on(io, "popen")

        fmh.hist_menu = mock_menu
        fmh.filter = "reading"
        fmh.fetchStatuses = spy.new(function() end)
        fmh.updateItemTable = spy.new(function() end)

        fmh:doBuildHistory()

        assert.spy(mock_uimanager.runWith).was_called_with(
          mock_uimanager,
          match.is_function(),
          mock_gettext("Searching for reading records…")
        )
        assert.is_equal(
          "old_history",
          read_dummy(temp_dir .. "/history.lua.backup")
        )
        assert.spy(popen_stub).was_not_called()
        assert.is_same({
          { file = home_dir .. "/dir/My Book 2.pdf", time = 300 },
          { file = home_dir .. "/My Book 1.epub", time = 100 },
        }, mock_readhistory.hist)
        assert.spy(mock_readhistory.flush).was_called(1)
        assert
          .spy(mock_readhistory.reload)
          .was_called_with(match.is_ref(mock_readhistory), true)
        assert.spy(mock_readhistory.ensureLastFile).was_called(1)
        assert.spy(fmh.fetchStatuses).was_called_with(match.is_ref(fmh), false)
        assert.spy(fmh.updateItemTable).was_called(1)
        assert.is_equal(
          mock_gettext("History view has been updated."),
          shown_dialogs[1].text
        )
      end
    )

    it(
      "scans docsettings_dir, skips orphaned sidecars, and keeps newest mtime on duplicates",
      function()
        local doc_only = home_dir .. "/Doc Only.epub"
        local dir_only = home_dir .. "/sub/Dir Only.pdf"
        local dup_dir_newer = home_dir .. "/Dup Dir Newer.epub"
        local dup_doc_newer = home_dir .. "/Dup Doc Newer.epub"

        write_dummy(doc_only, "doc")
        write_dummy(dir_only, "dir")
        write_dummy(dup_dir_newer, "dup1")
        write_dummy(dup_doc_newer, "dup2")

        write_metadata("Doc Only.sdr/metadata.epub.lua", 100)
        write_metadata("Orphan Doc.sdr/metadata.epub.lua", 900)
        write_metadata(
          "sub/Dir Only.sdr/metadata.pdf.lua",
          250,
          docsettings_dir .. home_dir
        )
        write_metadata(
          "Orphan Dir.sdr/metadata.epub.lua",
          950,
          docsettings_dir .. home_dir
        )
        write_metadata("Dup Dir Newer.sdr/metadata.epub.lua", 150)
        write_metadata(
          "Dup Dir Newer.sdr/metadata.epub.lua",
          450,
          docsettings_dir .. home_dir
        )
        write_metadata("Dup Doc Newer.sdr/metadata.epub.lua", 500)
        write_metadata(
          "Dup Doc Newer.sdr/metadata.epub.lua",
          200,
          docsettings_dir .. home_dir
        )

        mock_datastorage.getDocSettingsDir = function()
          return docsettings_dir .. "/"
        end

        fmh:doBuildHistory()

        assert.is_same({
          { file = dup_doc_newer, time = 500 },
          { file = dup_dir_newer, time = 450 },
          { file = dir_only, time = 250 },
          { file = doc_only, time = 100 },
        }, mock_readhistory.hist)
      end
    )

    it(
      "deduplicates canonical book paths when home_dir is a symlink with both doc and dir sidecars",
      function()
        local real_home = temp_dir .. "/real_books"
        local link_home = temp_dir .. "/link_books"
        util.makePath(real_home)
        assert(lfs.link(real_home, link_home, true))

        local canonical_book = ffiutil.realpath(real_home)
          .. "/Symlink Book.epub"
        write_dummy(canonical_book, "book")
        write_metadata("Symlink Book.sdr/metadata.epub.lua", 150, real_home)
        write_metadata(
          "Symlink Book.sdr/metadata.epub.lua",
          400,
          docsettings_dir .. ffiutil.realpath(real_home)
        )

        _G.G_named_settings.home_dir = function()
          return link_home
        end

        fmh:doBuildHistory()

        assert.is_same({
          { file = canonical_book, time = 400 },
        }, mock_readhistory.hist)
      end
    )

    it("skips sidecars whose book path fails ffiutil.realpath", function()
      local valid_book = home_dir .. "/Valid Book.epub"
      local unresolvable_book = home_dir .. "/Unresolvable Book.epub"
      write_dummy(valid_book, "valid")
      write_dummy(unresolvable_book, "unresolvable")
      write_metadata("Valid Book.sdr/metadata.epub.lua", 200)
      write_metadata("Unresolvable Book.sdr/metadata.epub.lua", 500)

      local orig_realpath = ffiutil.realpath
      local realpath_stub = stub(ffiutil, "realpath", function(path)
        if path == unresolvable_book then
          return nil
        end
        return orig_realpath(path)
      end)
      finally(function()
        realpath_stub:revert()
      end)

      fmh:doBuildHistory()

      assert.is_same({
        { file = orig_realpath(valid_book), time = 200 },
      }, mock_readhistory.hist)
    end)

    it("skips files and folders ignored by ReadHistory:ignoreItem", function()
      mock_readhistory.ignoreItem = function(_self, file)
        return real_readhistory:ignoreItem(file)
      end

      local valid_book = home_dir .. "/Valid Book.epub"
      local quickstart = home_dir .. "/quickstart-en-v2024.11.html"
      local trashed_book = home_dir .. "/.Trash-1000/Trashed Book.epub"
      local excluded_file = home_dir .. "/BookReader.sqlite"
      local dir_trashed = home_dir .. "/.Trash-1000/Dir Trashed.epub"
      write_dummy(valid_book, "valid")
      write_dummy(quickstart, "quickstart")
      write_dummy(trashed_book, "trashed")
      write_dummy(excluded_file, "excluded")
      write_dummy(dir_trashed, "dir_trashed")

      write_metadata("Valid Book.sdr/metadata.epub.lua", 200)
      write_metadata("quickstart-en-v2024.11.sdr/metadata.html.lua", 300)
      write_metadata(".Trash-1000/Trashed Book.sdr/metadata.epub.lua", 400)
      write_metadata("BookReader.sdr/metadata.sqlite.lua", 450)
      write_metadata(
        ".Trash-1000/Dir Trashed.sdr/metadata.epub.lua",
        500,
        docsettings_dir .. ffiutil.realpath(home_dir)
      )

      fmh:doBuildHistory()

      assert.is_same({
        { file = ffiutil.realpath(valid_book), time = 200 },
      }, mock_readhistory.hist)
    end)

    it("restores backup history and refreshes open hist_menu", function()
      fmh:restoreHistory()
      assert.is_equal(
        mock_gettext("No history backup found."),
        shown_dialogs[1].text
      )

      shown_dialogs = {}
      write_dummy(temp_dir .. "/history.lua.backup", "saved_history")
      fmh.hist_menu = mock_menu
      fmh.filter = "all"
      fmh.statuses_fetched = true
      fmh.updateItemTable = spy.new(function() end)

      rename_stub = stub(os, "rename", function()
        return nil, "io error"
      end)
      fmh:restoreHistory()
      assert.spy(mock_notification.notify).was_called(1)
      assert.is_equal(0, #shown_dialogs)

      rename_stub:revert()
      rename_stub = nil
      fmh:restoreHistory()
      assert.is_equal("saved_history", read_dummy(temp_dir .. "/history.lua"))
      assert.is_nil(lfs.attributes(temp_dir .. "/history.lua.backup", "mode"))
      assert
        .spy(mock_readhistory.reload)
        .was_called_with(match.is_ref(mock_readhistory), true)
      assert.spy(mock_readhistory.ensureLastFile).was_called(1)
      assert.is_false(fmh.statuses_fetched)
      assert.spy(fmh.updateItemTable).was_called(1)
      assert.is_equal(
        mock_gettext("Last history view has been restored."),
        shown_dialogs[1].text
      )
    end)

    it("asserts hist_menu is open in refreshAfterHistoryUpdate", function()
      fmh.hist_menu = nil
      assert.has.errors(function()
        fmh:refreshAfterHistoryUpdate()
      end)
      assert.spy(fmh.updateItemTable).was_not_called()
    end)
  end)
end)
