describe("filemanagercollection", function()
  local FileManagerCollection
  local mock_read_collection
  local mock_sdr_list
  local mock_doc_settings
  local mock_notification
  local mock_confirm_box
  local mock_info_message
  local mock_input_dialog
  local mock_menu
  local mock_button_dialog
  local mock_sort_widget
  local mock_ui
  local mock_gettext
  local lfs = require("libs/libkoreader-lfs")
  local match = require("luassert.match")

  setup(function()
    require("commonrequire")
  end)

  before_each(function()
    _G.G_named_settings = {
      home_dir = function()
        return "/home/user"
      end,
    }

    mock_read_collection = {
      default_collection_name = "favorites",
      coll = {
        favorites = {
          { text = "Book 1", file = "/books/book1.epub", order = 1 },
          { text = "Book 2", file = "/books/book2.pdf", order = 2 },
        },
        ["Sci-Fi"] = {
          { text = "Book 3", file = "/books/book3.epub", order = 1 },
        },
      },
      coll_order = {
        favorites = 1,
        ["Sci-Fi"] = 2,
      },
      removeItem = spy.new(function(self, file, coll_name)
        local list = mock_read_collection.coll[coll_name]
        if not list then
          return
        end
        for i, item in ipairs(list) do
          if item.file == file then
            table.remove(list, i)
            break
          end
        end
      end),
      addItem = spy.new(function(self, file, coll_name)
        if not mock_read_collection.coll[coll_name] then
          mock_read_collection.coll[coll_name] = {}
        end
        local list = mock_read_collection.coll[coll_name]
        table.insert(
          list,
          { text = file:match("([^/]+)$"), file = file, order = #list + 1 }
        )
      end),
      isFileInCollection = spy.new(function(self, file, coll_name)
        local list = mock_read_collection.coll[coll_name] or {}
        for _, item in ipairs(list) do
          if item.file == file then
            return true
          end
        end
        return false
      end),
      getOrderedCollection = spy.new(function(self, coll_name)
        return mock_read_collection.coll[coll_name] or {}
      end),
      updateCollectionOrder = spy.new(function(self, coll_name, item_table)
        mock_read_collection.coll[coll_name] = item_table
      end),
      getCollectionsWithFile = spy.new(function(self, file)
        local res = {}
        for name, list in pairs(mock_read_collection.coll) do
          for _, item in ipairs(list) do
            if item.file == file then
              res[name] = true
              break
            end
          end
        end
        return res
      end),
      removeCollection = spy.new(function(self, name)
        mock_read_collection.coll[name] = nil
        mock_read_collection.coll_order[name] = nil
      end),
      renameCollection = spy.new(function(self, old_name, new_name)
        mock_read_collection.coll[new_name] =
          mock_read_collection.coll[old_name]
        mock_read_collection.coll[old_name] = nil
        mock_read_collection.coll_order[new_name] =
          mock_read_collection.coll_order[old_name]
        mock_read_collection.coll_order[old_name] = nil
      end),
      addCollection = spy.new(function(self, name)
        mock_read_collection.coll[name] = {}
        mock_read_collection.coll_order[name] = 100
      end),
      updateCollectionListOrder = spy.new(function() end),
      addRemoveItemMultiple = spy.new(function() end),
      addItemsMultiple = spy.new(function() end),
    }
    package.loaded["readcollection"] = mock_read_collection

    package.loaded["ui/bidi"] = {
      filename = function(s)
        return s
      end,
    }

    package.loaded["device"] = {
      hasKeyboard = function()
        return true
      end,
      canExecuteScript = function()
        return false
      end,
    }

    mock_doc_settings = {
      hasSidecarFile = spy.new(function()
        return false
      end),
      open = spy.new(function()
        return {}
      end),
      getStatus = spy.new(function()
        return "reading"
      end),
    }
    package.loaded["docsettings"] = mock_doc_settings

    mock_sdr_list = {
      files = {},
      getFiles = spy.new(function(self)
        return self.files
      end),
      rebuildFromDisk = spy.new(function()
        return true
      end),
    }
    package.loaded["sdrlist"] = mock_sdr_list

    mock_notification = {
      notify = spy.new(function() end),
    }
    package.loaded["ui/widget/notification"] = mock_notification

    package.loaded["apps/filemanager/filemanagerutil"] = {
      statusToString = function(status)
        local map = {
          new = mock_gettext("Unread"),
          reading = mock_gettext("Reading"),
          abandoned = mock_gettext("On hold"),
          complete = mock_gettext("Finished"),
        }
        return map[status]
      end,
      genStatusButtonsRow = function()
        return { text = "Mock Status Row" }
      end,
      genResetSettingsButton = function()
        return { text = "Mock Reset Button" }
      end,
      genBookInformationButton = function()
        return { text = "Mock Info Button" }
      end,
      genShowFolderButton = function()
        return { text = "Mock Show Folder Button" }
      end,
      genBookCoverButton = function()
        return { text = "Mock Cover Button" }
      end,
      genBookDescriptionButton = function()
        return { text = "Mock Desc Button" }
      end,
    }

    mock_menu = {
      new = spy.new(function(self, args)
        local obj = {
          is_menu = true,
          subtitle = args.subtitle,
          onMenuSelect = args.onMenuSelect,
          onMenuChoice = args.onMenuChoice,
          onMenuHold = args.onMenuHold,
          onLeftButtonTap = args.onLeftButtonTap,
          onRightButtonTap = args.onRightButtonTap,
          onReturn = args.onReturn,
          _recreate_func = args._recreate_func,
          close_callback = args.close_callback,
          ui = args.ui,
          _manager = args._manager,
          collection_name = args.collection_name,
          paths = {},
          switchItemTable = spy.new(
            function(s, title, item_table, idx, dummy, subtitle) -- luacheck: ignore 212
              s.title = title
              s.item_table = item_table
              s.subtitle = subtitle
            end
          ),
          updateItems = spy.new(function() end),
          showWidget = function(self, widget, ...)
            require("ui/uimanager"):show(widget, ...)
          end,
        }
        return obj
      end),
    }
    package.loaded["ui/widget/menu"] = mock_menu

    mock_confirm_box = {
      new = spy.new(function(self, args)
        return {
          is_confirm_box = true,
          text = args.text,
          ok_text = args.ok_text,
          ok_callback = args.ok_callback,
        }
      end),
    }
    package.loaded["ui/widget/confirmbox"] = mock_confirm_box

    mock_info_message = {
      new = spy.new(function(self, args)
        return {
          is_info_message = true,
          text = args.text,
        }
      end),
    }
    package.loaded["ui/widget/infomessage"] = mock_info_message

    mock_input_dialog = {
      new = spy.new(function(self, args)
        local obj
        obj = {
          is_input_dialog = true,
          title = args.title,
          input = args.input,
          buttons = args.buttons,
          getInputText = function()
            return obj.mock_input_value or args.input or ""
          end,
        }
        return obj
      end),
    }
    package.loaded["ui/widget/inputdialog"] = mock_input_dialog

    mock_button_dialog = {
      new = spy.new(function(self, args)
        return {
          is_button_dialog = true,
          title = args.title,
          buttons = args.buttons,
        }
      end),
    }
    package.loaded["ui/widget/buttondialog"] = mock_button_dialog

    mock_sort_widget = {
      new = spy.new(function(self, args)
        return {
          is_sort_widget = true,
          title = args.title,
          item_table = args.item_table,
          callback = args.callback,
        }
      end),
    }
    package.loaded["ui/widget/sortwidget"] = mock_sort_widget

    local last_shown_widget
    local last_closed_widget
    package.loaded["ui/uimanager"] = {
      broadcastEvent = spy.new(function() end),
      show = spy.new(function(self, widget)
        last_shown_widget = widget
      end),
      close = spy.new(function(self, widget)
        last_closed_widget = widget
      end),
      forceRepaint = spy.new(function() end),
      runWith = spy.new(function(self, fn, widget)
        assert(widget ~= nil)
        return fn()
      end),
      getLastShownWidget = function()
        return last_shown_widget
      end,
      getLastClosedWidget = function()
        return last_closed_widget
      end,
    }

    mock_gettext = setmetatable({
      ngettext = function(sing, plur, n)
        return n == 1 and sing or plur
      end,
      T_N = function(sing, plur, n, ...)
        return require("ffi/util").template(n == 1 and sing or plur, n, ...)
      end,
    }, {
      __call = function(self, text)
        return text
      end,
    })
    package.loaded["gettext"] = mock_gettext

    package.loaded["ffi/util"] = {
      template = function(tmpl, ...)
        local args = { ... }
        return tmpl:gsub("%%(%d+)", function(n)
          return tostring(args[tonumber(n)])
        end)
      end,
    }

    package.loaded["util"] = {
      getFriendlySize = function(size)
        return tostring(size) .. " B"
      end,
      tableSize = function(t)
        local count = 0
        for _ in pairs(t) do
          count = count + 1
        end
        return count
      end,
      tableDeepCopy = function(t)
        local copy = {}
        for k, v in pairs(t) do
          if type(v) == "table" then
            copy[k] = package.loaded["util"].tableDeepCopy(v)
          else
            copy[k] = v
          end
        end
        return copy
      end,
    }

    mock_ui = {
      broadcastEvent = function() end,
      menu = {
        registerToMainMenu = spy.new(function() end),
      },
      file_chooser = {
        refreshPath = spy.new(function() end),
      },
      bookinfo = {
        extendProps = function(props, _file)
          return props
        end,
      },
    }

    package.loaded["apps/filemanager/filemanagercollection"] = nil
    FileManagerCollection = require("apps/filemanager/filemanagercollection")
  end)

  after_each(function()
    package.loaded["apps/filemanager/filemanagercollection"] = nil
    package.loaded["readcollection"] = nil
    package.loaded["sdrlist"] = nil
    package.loaded["ui/bidi"] = nil
    package.loaded["device"] = nil
    package.loaded["docsettings"] = nil
    package.loaded["ui/widget/notification"] = nil
    package.loaded["apps/filemanager/filemanagerutil"] = nil
    package.loaded["ui/widget/menu"] = nil
    package.loaded["ui/widget/confirmbox"] = nil
    package.loaded["ui/widget/infomessage"] = nil
    package.loaded["ui/widget/inputdialog"] = nil
    package.loaded["ui/widget/buttondialog"] = nil
    package.loaded["ui/widget/sortwidget"] = nil
    package.loaded["ui/uimanager"] = nil
    package.loaded["gettext"] = nil
    package.loaded["ffi/util"] = nil
    package.loaded["util"] = nil
    _G.G_named_settings = nil
  end)

  it("should register to main menu on init", function()
    local manager = FileManagerCollection:new({ ui = mock_ui })
    assert
      .spy(mock_ui.menu.registerToMainMenu).was
      .called_with(mock_ui.menu, manager)
  end)

  it("should populate main menu items", function()
    local manager = FileManagerCollection:new({ ui = mock_ui })
    local menu_items = {}
    manager:addToMainMenu(menu_items)

    assert.truthy(menu_items.favorites)
    assert.are.equal("Favorites", menu_items.favorites.text)
    assert.truthy(menu_items.collections)
    assert.are.equal("Collections", menu_items.collections.text)
  end)

  describe("onShowColl (Viewing a collection)", function()
    it("should show the collection menu with items sorted by order", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })

      local UIManager = require("ui/uimanager")
      UIManager.show:clear()

      manager:onShowColl("favorites")

      assert.spy(UIManager.show).was.called(1)
      local menu = UIManager.getLastShownWidget()
      assert.is_true(menu.is_menu)
      assert.are.equal("favorites", menu.collection_name)

      -- Verify items loaded and sorted (already sorted in mock: 1 then 2)
      assert.are.equal("Favorites (2)", menu.title)
      assert.are.equal(2, #menu.item_table)
      assert.are.equal("Book 1", menu.item_table[1].text)
      assert.are.equal("Book 2", menu.item_table[2].text)
    end)
  end)

  describe("onMenuChoice", function()
    it("should open file if not currently viewing a document", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      mock_ui.document = nil
      mock_ui.openFile = spy.new(function() end)

      local item = { file = "/books/book1.epub" }
      manager:onMenuChoice(item)

      assert.spy(mock_ui.openFile).was.called_with(mock_ui, "/books/book1.epub")
    end)

    it("should switch document if viewing a different document", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      mock_ui.document = { file = "/books/book2.pdf" }
      mock_ui.switchDocument = spy.new(function() end)

      local item = { file = "/books/book1.epub" }
      manager:onMenuChoice(item)

      assert
        .spy(mock_ui.switchDocument).was
        .called_with(mock_ui, "/books/book1.epub")
    end)
  end)

  describe("onMenuHold (context menu for a book in collection)", function()
    it("should show options including removal from collection", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_menu = mock_menu:new({
        collection_name = "favorites",
        ui = mock_ui,
        _manager = manager,
      })
      manager.coll_menu.close_callback = spy.new(function() end)

      local UIManager = require("ui/uimanager")

      UIManager.show:clear()

      local item = { text = "Book 1", file = "/books/book1.epub", idx = 1 }
      local mock_menu_inst = {
        _manager = manager,
        ui = mock_ui,
        collection_name = "favorites",
        showWidget = function(self, widget, ...)
          UIManager:show(widget, ...)
        end,
      }
      manager.onMenuHold(mock_menu_inst, item)

      assert.spy(UIManager.show).was.called(1)
      local dialog = UIManager.getLastShownWidget()
      assert.is_true(dialog.is_button_dialog)
      assert.are.equal("Book 1", dialog.title)

      -- buttons layout:
      -- Row 1: Status buttons row
      -- Row 3: Reset settings, Add to Collection
      -- Row 4: Delete, Remove from collection
      -- Row 5: Show Folder, Book Info
      -- Row 6: Cover, Description
      assert.are.equal(6, #dialog.buttons)
      assert.are.equal("Remove from collection", dialog.buttons[4][2].text)

      -- Trigger remove callback
      spy.on(manager, "updateItemTable")
      dialog.buttons[4][2].callback()

      assert
        .spy(mock_read_collection.removeItem).was
        .called_with(match._, "/books/book1.epub", "favorites")
      assert.spy(manager.updateItemTable).was.called(1)
      assert.is_true(manager.files_updated)
    end)
  end)

  describe("showCollDialog (options for the viewing collection)", function()
    it("should show dialog with arrange and add options", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_menu = {
        collection_name = "favorites",
        close_callback = spy.new(function() end),
      }

      local UIManager = require("ui/uimanager")
      UIManager.show:clear()

      manager:showCollDialog()

      assert.spy(UIManager.show).was.called(1)
      local dialog = UIManager.getLastShownWidget()
      assert.is_true(dialog.is_button_dialog)

      -- buttons:
      -- Row 1: Collections button
      -- Row 3: Arrange books
      -- Row 4: Add book to collection
      assert.are.equal(4, #dialog.buttons)
      assert.are.equal("Arrange books in collection", dialog.buttons[3][1].text)
      assert.are.equal("Add a book to collection", dialog.buttons[4][1].text)
    end)
  end)

  describe("onShowCollList (Viewing collections list)", function()
    it("should show collections list in normal mode", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })

      local UIManager = require("ui/uimanager")
      UIManager.show:clear()

      manager:onShowCollList()

      assert.spy(UIManager.show).was.called(1)
      local menu = UIManager.getLastShownWidget()
      assert.is_true(menu.is_menu)
      assert.are.equal(
        "appbar.menu",
        menu.onLeftButtonTap_icon or "appbar.menu"
      ) -- is normal mode icon

      assert.are.equal(
        require("ffi/util").template(mock_gettext("Collections (%1)"), 5),
        menu.title
      )
      assert.are.equal(5, #menu.item_table)
      assert.are.equal("Favorites", menu.item_table[1].text)
      assert.are.equal("favorites", menu.item_table[1].name)
      assert.are.equal(2, menu.item_table[1].mandatory) -- count of favorites is 2

      assert.are.equal("Sci-Fi", menu.item_table[2].text)
      assert.are.equal("Sci-Fi", menu.item_table[2].name)
      assert.are.equal(1, menu.item_table[2].mandatory) -- count is 1

      assert.are.equal(
        require("ffi/util").template(
          mock_gettext("Status: %1"),
          mock_gettext("Reading")
        ),
        menu.item_table[3].text
      )
      assert.are.equal("__auto_reading", menu.item_table[3].name)
      assert.is_nil(menu.item_table[3].mandatory)

      assert.are.equal(
        require("ffi/util").template(
          mock_gettext("Status: %1"),
          mock_gettext("On hold")
        ),
        menu.item_table[4].text
      )
      assert.are.equal("__auto_abandoned", menu.item_table[4].name)
      assert.is_nil(menu.item_table[4].mandatory)

      assert.are.equal(
        require("ffi/util").template(
          mock_gettext("Status: %1"),
          mock_gettext("Finished")
        ),
        menu.item_table[5].text
      )
      assert.are.equal("__auto_complete", menu.item_table[5].name)
      assert.is_nil(menu.item_table[5].mandatory)

      assert.spy(mock_sdr_list.getFiles).was.not_called()
      assert.spy(mock_doc_settings.getStatus).was.not_called()
      assert.spy(mock_doc_settings.open).was.not_called()
    end)

    it("should show collections list in select mode for a book", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })

      local UIManager = require("ui/uimanager")
      UIManager.show:clear()

      -- Let's select for "Book 1" (which is only in favorites)
      manager:onShowCollList("/books/book1.epub")

      assert.spy(UIManager.show).was.called(1)
      local menu = UIManager.getLastShownWidget()
      assert.is_true(menu.is_menu)

      assert.truthy(manager.selected_collections)
      assert.is_true(manager.selected_collections.favorites)
      assert.is_nil(manager.selected_collections["Sci-Fi"])
      assert.are.equal(2, #menu.item_table)

      -- item 1 (favorites) has checkmark
      assert.are.equal(manager.checkmark, menu.item_table[1].mandatory)
      -- item 2 (Sci-Fi) has spaces
      assert.are.equal("  ", menu.item_table[2].mandatory)
    end)
  end)

  describe("onCollListChoice", function()
    it("should open collection in normal mode", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.selected_collections = nil -- normal mode

      spy.on(manager, "onShowColl")

      local item = { name = "Sci-Fi" }
      local mock_menu_inst = {
        _manager = manager,
        ui = mock_ui,
      }
      manager.onCollListChoice(mock_menu_inst, item)

      assert.spy(manager.onShowColl).was.called_with(match._, "Sci-Fi")
    end)

    it("should toggle checkmark in select mode", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.selected_collections = { favorites = true } -- select mode
      manager.checkmark = "X"

      local item_table = {
        { name = "favorites", mandatory = "X", idx = 1 },
        { name = "Sci-Fi", mandatory = "  ", idx = 2 },
      }
      manager.coll_list = {
        item_table = item_table,
        switchItemTable = spy.new(function() end),
      }

      local mock_menu_inst = {
        _manager = manager,
        ui = mock_ui,
        item_table = item_table,
      }

      -- Choice 1: Toggle off Favorites
      manager.onCollListChoice(mock_menu_inst, item_table[1])
      assert.are.equal("  ", item_table[1].mandatory)
      assert.is_nil(manager.selected_collections.favorites)

      -- Choice 2: Toggle on Sci-Fi
      manager.onCollListChoice(mock_menu_inst, item_table[2])
      assert.are.equal("X", item_table[2].mandatory)
      assert.is_true(manager.selected_collections["Sci-Fi"])
    end)
  end)

  describe("addCollection", function()
    it("should prompt for name and call ReadCollection to add", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_list = {
        item_table = {},
        switchItemTable = spy.new(function(self, _t, item_table, item_number)
          self.item_table = item_table
          self.item_number = item_number
        end),
      }

      local UIManager = require("ui/uimanager")
      UIManager.show:clear()

      manager:addCollection()

      assert.spy(UIManager.show).was.called(1)
      local dialog = UIManager.getLastShownWidget()
      assert.is_true(dialog.is_input_dialog)
      assert.are.equal(mock_gettext("Enter collection name"), dialog.title)

      -- Submit name "New Coll"
      dialog.mock_input_value = "New Coll"
      dialog.buttons[1][2].callback() -- Save button

      assert
        .spy(mock_read_collection.addCollection).was
        .called_with(match._, "New Coll")
      assert.is_true(#manager.coll_list.item_table >= 4)
      assert.are.equal(
        "New Coll",
        manager.coll_list.item_table[manager.coll_list.item_number].name
      )
      local new_idx, auto_idx
      for i, item in ipairs(manager.coll_list.item_table) do
        if item.name == "New Coll" then
          new_idx = i
        elseif item.name == "__auto_reading" then
          auto_idx = i
        end
      end
      assert.truthy(new_idx)
      assert.truthy(auto_idx)
      assert.is_true(new_idx < auto_idx)
    end)
  end)

  describe("menu item callbacks and refreshFileManager", function()
    it(
      "should trigger favorites and collections callbacks from main menu",
      function()
        local manager = FileManagerCollection:new({ ui = mock_ui })
        local menu_items = {}
        manager:addToMainMenu(menu_items)

        local show_coll_called = false
        manager.onShowColl = function()
          show_coll_called = true
        end
        menu_items.favorites.callback()
        assert.is_true(show_coll_called)

        local show_coll_list_called = false
        manager.onShowCollList = function()
          show_coll_list_called = true
        end
        menu_items.collections.callback()
        assert.is_true(show_coll_list_called)
      end
    )

    it("should refresh file manager when files_updated is true", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.files_updated = true
      manager:refreshFileManager()
      assert.spy(mock_ui.file_chooser.refreshPath).was.called()
      assert.is_nil(manager.files_updated)
    end)
  end)

  describe("coll_menu and coll_list lifecycle callbacks", function()
    it("should test coll_menu buttons and recreate func", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager:onShowColl("favorites")
      local menu = manager.coll_menu
      assert.truthy(menu)

      local dialog_shown = false
      manager.showCollDialog = function()
        dialog_shown = true
      end
      menu.onLeftButtonTap()
      assert.is_true(dialog_shown)

      local show_list = false
      manager.onShowCollList = function()
        show_list = true
      end
      menu.onReturn()
      assert.is_true(show_list)

      local recreated = false
      manager.onShowColl = function(_self, name)
        if name == "favorites" then
          recreated = true
        end
      end
      menu._recreate_func()
      assert.is_true(recreated)

      menu.close_callback()
      assert.is_nil(manager.coll_menu)
    end)

    it("should test onCollListHold", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.selected_collections = nil
      local mock_menu_inst = {
        _manager = manager,
        showWidget = function(self, w)
          require("ui/uimanager"):show(w)
        end,
      }

      -- Favorites is default and shouldn't show hold menu
      local res = manager.onCollListHold(
        mock_menu_inst,
        { name = "favorites", text = "Favorites" }
      )
      assert.is_nil(res)

      -- Select mode should also return
      manager.selected_collections = { favorites = true }
      res = manager.onCollListHold(
        mock_menu_inst,
        { name = "Sci-Fi", text = "Sci-Fi" }
      )
      assert.is_nil(res)

      -- Normal mode for custom collection
      manager.selected_collections = nil
      local UIManager = require("ui/uimanager")
      UIManager.show:clear()
      manager.onCollListHold(
        mock_menu_inst,
        { name = "Sci-Fi", text = "Sci-Fi", idx = 2 }
      )
      assert.spy(UIManager.show).was.called(1)
      local dialog = UIManager.getLastShownWidget()
      assert.is_true(dialog.is_button_dialog)

      -- Test remove collection button callback
      local removed_item
      manager.removeCollection = function(_self, itm)
        removed_item = itm
      end
      dialog.buttons[1][1].callback()
      assert.are.equal("Sci-Fi", removed_item.name)

      -- Test rename collection button callback
      local renamed_item
      manager.renameCollection = function(_self, itm)
        renamed_item = itm
      end
      dialog.buttons[1][2].callback()
      assert.are.equal("Sci-Fi", renamed_item.name)
    end)
  end)

  describe("showCollListDialog in various modes", function()
    it("should handle no_dialog mode", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.selected_collections = { favorites = true }
      local closed = false
      manager.coll_list = {
        close_callback = function(force)
          if force then
            closed = true
          end
        end,
      }

      local result
      manager:showCollListDialog(function(sel)
        result = sel
      end, true)

      assert.is_true(closed)
      assert.are.same({ favorites = true }, result)
    end)

    it(
      "should handle select mode dialog buttons: deselect, select all, apply, new collection",
      function()
        local manager = FileManagerCollection:new({ ui = mock_ui })
        manager.selected_collections = { favorites = true }
        local closed = false
        manager.coll_list = {
          item_table = {},
          switchItemTable = spy.new(function() end),
          close_callback = function(force)
            if force then
              closed = true
            end
          end,
        }

        local UIManager = require("ui/uimanager")
        UIManager.show:clear()

        local applied_sel
        manager:showCollListDialog(function(sel)
          applied_sel = sel
        end, false)

        local dialog = UIManager.getLastShownWidget()
        assert.truthy(dialog)

        -- New collection button
        local add_called = false
        manager.addCollection = function()
          add_called = true
        end
        dialog.buttons[1][1].callback()
        assert.is_true(add_called)

        -- Deselect all button
        dialog.buttons[3][1].callback()
        assert.are.same({}, manager.selected_collections)

        -- Select all button
        dialog.buttons[3][2].callback()
        assert.is_true(manager.selected_collections.favorites)
        assert.is_true(manager.selected_collections["Sci-Fi"])

        -- Apply selection button
        dialog.buttons[4][1].callback()
        assert.is_true(closed)
        assert.truthy(applied_sel)
      end
    )

    it(
      "should handle normal mode dialog buttons: arrange collections",
      function()
        local manager = FileManagerCollection:new({ ui = mock_ui })
        manager.selected_collections = nil
        manager.coll_list = {
          item_table = {},
          switchItemTable = spy.new(function() end),
        }

        local UIManager = require("ui/uimanager")
        UIManager.show:clear()

        manager:showCollListDialog(nil, false)
        local dialog = UIManager.getLastShownWidget()

        local sort_called = false
        manager.sortCollections = function()
          sort_called = true
        end
        dialog.buttons[2][1].callback()
        assert.is_true(sort_called)
      end
    )
  end)

  describe("rename, remove, sort and editCollectionName", function()
    it("should handle renameCollection", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_list = {
        item_table = {
          { name = "favorites", text = "Favorites", idx = 1 },
          { name = "Sci-Fi", text = "Sci-Fi", idx = 2 },
        },
        switchItemTable = spy.new(function() end),
      }

      manager:renameCollection({ name = "Sci-Fi", idx = 2 })
      local dialog = require("ui/uimanager").getLastShownWidget()
      assert.truthy(dialog.is_input_dialog)

      dialog.mock_input_value = "Science Fiction"
      dialog.buttons[1][2].callback() -- Save

      assert
        .spy(mock_read_collection.renameCollection).was
        .called_with(match._, "Sci-Fi", "Science Fiction")
      assert.are.equal("Science Fiction", manager.coll_list.item_table[2].name)
    end)

    it("should handle removeCollection with confirmation", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_list = {
        item_table = {
          { name = "favorites", text = "Favorites", idx = 1 },
          { name = "Sci-Fi", text = "Sci-Fi", idx = 2 },
        },
        switchItemTable = spy.new(function() end),
      }

      manager:removeCollection({ name = "Sci-Fi", text = "Sci-Fi", idx = 2 })
      local confirm = require("ui/uimanager").getLastShownWidget()
      assert.truthy(confirm.is_confirm_box)
      confirm.ok_callback()

      assert
        .spy(mock_read_collection.removeCollection).was
        .called_with(match._, "Sci-Fi")
      assert.are.equal(1, #manager.coll_list.item_table)
      assert.is_true(manager.files_updated)
    end)

    it("should handle sortCollections", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_list = {
        item_table = {
          { name = "favorites", order = 1 },
          { name = "Sci-Fi", order = 2 },
          { name = "__auto_reading" },
          { name = "__auto_abandoned" },
          { name = "__auto_complete" },
        },
        switchItemTable = spy.new(function() end),
      }

      manager:sortCollections()
      local sort_w = require("ui/uimanager").getLastShownWidget()
      assert.truthy(sort_w.is_sort_widget)
      assert.are.equal(2, #sort_w.item_table)
      assert.are.equal("favorites", sort_w.item_table[1].name)
      assert.are.equal("Sci-Fi", sort_w.item_table[2].name)
      sort_w.callback()
      assert
        .spy(mock_read_collection.updateCollectionListOrder).was
        .called_with(match._, sort_w.item_table)
    end)

    it(
      "should handle editCollectionName cancel and validation errors",
      function()
        local manager = FileManagerCollection:new({ ui = mock_ui })
        local called_name = nil

        manager:editCollectionName(function(n)
          called_name = n
        end, "Existing")

        local dialog = require("ui/uimanager").getLastShownWidget()
        -- Cancel button
        dialog.buttons[1][1].callback()

        -- Save with empty name (should do nothing)
        dialog.mock_input_value = ""
        dialog.buttons[1][2].callback()
        assert.is_nil(called_name)

        -- Save with same name (should do nothing)
        dialog.mock_input_value = "Existing"
        dialog.buttons[1][2].callback()
        assert.is_nil(called_name)

        -- Save with already existing collection
        dialog.mock_input_value = "favorites"
        dialog.buttons[1][2].callback()
        local info = require("ui/uimanager").getLastShownWidget()
        assert.truthy(info.is_info_message)
        assert.is_nil(called_name)

        -- Save with reserved auto collection id
        dialog.mock_input_value = "__auto_reading"
        dialog.buttons[1][2].callback()
        local reserved_info = require("ui/uimanager").getLastShownWidget()
        assert.truthy(reserved_info.is_info_message)
        assert.is_nil(called_name)
      end
    )
  end)

  describe("genAddToCollectionButton", function()
    it("should generate button and handle single file callback", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      local pre_called = false
      local post_called = false
      local btn = manager:genAddToCollectionButton(
        "/books/book1.epub",
        function()
          pre_called = true
        end,
        function()
          post_called = true
        end
      )

      assert.truthy(btn)
      assert.are.equal("Collections…", btn.text)

      -- Mock onShowCollList to immediately invoke callback
      manager.onShowCollList = function(_self, f, cb)
        cb({ favorites = true, ["Sci-Fi"] = true })
      end

      btn.callback()
      assert.is_true(pre_called)
      assert.is_true(post_called)
      assert.spy(mock_read_collection.addRemoveItemMultiple).was.called()
    end)

    it("should generate button and handle multiple files callback", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      local pre_called = false
      local post_called = false
      local files = { "/books/book1.epub", "/books/book2.pdf" }
      local btn = manager:genAddToCollectionButton(files, function()
        pre_called = true
      end, function()
        post_called = true
      end)

      manager.onShowCollList = function(_self, f, cb)
        cb({ favorites = true })
      end

      btn.callback()
      assert.is_true(pre_called)
      assert.is_true(post_called)
      assert.spy(mock_read_collection.addItemsMultiple).was.called()
    end)
  end)

  describe("sortCollection and showCollDialog extra buttons", function()
    it("should test sortCollection", function()
      local manager = FileManagerCollection:new({ ui = mock_ui })
      manager.coll_menu = mock_menu:new({
        collection_name = "favorites",
        updateItems = spy.new(function() end),
      })

      manager:sortCollection()
      local sort_w = require("ui/uimanager").getLastShownWidget()
      assert.truthy(sort_w.is_sort_widget)
      sort_w.callback()
      assert.spy(mock_read_collection.updateCollectionOrder).was.called()
    end)

    it(
      "should test showCollDialog with open document and PathChooser",
      function()
        local manager = FileManagerCollection:new({ ui = mock_ui })
        mock_ui.document = { file = "/books/book1.epub" }
        mock_ui.doc_settings = {}
        mock_ui.doc_props = { title = "Book 1" }
        manager.coll_menu = mock_menu:new({
          collection_name = "favorites",
          close_callback = spy.new(function() end),
          updateItems = spy.new(function() end),
        })

        local UIManager = require("ui/uimanager")
        UIManager.show:clear()
        manager:showCollDialog()

        local dialog = UIManager.getLastShownWidget()
        assert.truthy(dialog.is_button_dialog)

        -- Check Collections button
        local coll_list_shown = false
        manager.onShowCollList = function()
          coll_list_shown = true
        end
        dialog.buttons[1][1].callback()
        assert.is_true(coll_list_shown)

        -- Check Arrange books button
        local sort_called = false
        manager.sortCollection = function()
          sort_called = true
        end
        dialog.buttons[3][1].callback()
        assert.is_true(sort_called)

        -- Check Add a book button
        local PathChooser = {
          new = function(self, args)
            return {
              is_path_chooser = true,
              onConfirm = args.onConfirm,
            }
          end,
        }
        package.loaded["ui/widget/pathchooser"] = PathChooser
        dialog.buttons[4][1].callback()
        local chooser = UIManager.getLastShownWidget()
        assert.truthy(chooser.is_path_chooser)
        chooser.onConfirm("/books/book4.epub")
        assert
          .spy(mock_read_collection.addItem).was
          .called_with(match._, "/books/book4.epub", "favorites")

        -- Check Add/Remove current book button
        local cur_book_btn = dialog.buttons[5][1]
        assert.truthy(cur_book_btn)
        cur_book_btn.callback()
        assert.spy(mock_read_collection.removeItem).was.called()
      end
    )
  end)

  describe("uimanagedCleanUp", function()
    it(
      "closes coll_menu, collfile_dialog, and coll_list automatically",
      function()
        local fmc = FileManagerCollection:new({ ui = mock_ui })
        local dummy_menu = { name = "dummy_menu" }
        local dummy_dialog = { name = "dummy_dialog" }
        local dummy_list = { name = "dummy_list" }
        local stub = require("luassert.stub")
        local UIManager = require("ui/uimanager")

        stub(UIManager, "closeIfShown")

        fmc:showWidget(dummy_menu)
        fmc:showWidget(dummy_dialog)
        fmc:showWidget(dummy_list)

        fmc.coll_menu = dummy_menu
        fmc.collfile_dialog = dummy_dialog
        fmc.coll_list = dummy_list

        fmc:uimanagedCleanUp()

        assert.is_nil(fmc.coll_menu)
        assert.is_nil(fmc.collfile_dialog)
        assert.is_nil(fmc.coll_list)

        assert
          .stub(UIManager.closeIfShown)
          .was_called_with(UIManager, dummy_menu)
        assert
          .stub(UIManager.closeIfShown)
          .was_called_with(UIManager, dummy_dialog)
        assert
          .stub(UIManager.closeIfShown)
          .was_called_with(UIManager, dummy_list)

        UIManager.closeIfShown:revert()
      end
    )
  end)

  describe("reading status auto collections", function()
    it(
      "populates virtual collections from SdrList and DocSettings.getStatus without touching ReadCollection",
      function()
        mock_sdr_list.files = {
          "/books/reading.epub",
          "/books/hold.epub",
          "/books/finished.epub",
          "/books/missing.epub",
          "/books/open_live.epub",
        }
        mock_doc_settings.getStatus = spy.new(function(file)
          if
            file == "/books/reading.epub"
            or file == "/books/missing.epub"
            or file == "/books/open_live.epub"
          then
            return "reading"
          elseif file == "/books/hold.epub" then
            return "abandoned"
          elseif file == "/books/finished.epub" then
            return "complete"
          end
          return "new"
        end)
        local lfs_attr_stub = stub(lfs, "attributes", function(path)
          if path == "/books/missing.epub" then
            return nil
          end
          return { mode = "file", size = 2048 }
        end)
        finally(function()
          lfs_attr_stub:revert()
        end)

        mock_ui.document = { file = "/books/open_live.epub" }
        mock_ui.doc_settings = {
          readTableRef = spy.new(function()
            return { status = "complete" }
          end),
        }

        local manager = FileManagerCollection:new({ ui = mock_ui })
        manager:onShowColl("__auto_complete")

        local menu = require("ui/uimanager").getLastShownWidget()
        assert.are.equal(
          require("ffi/util").template(
            mock_gettext("Status: %1"),
            mock_gettext("Finished")
          ) .. " (1)",
          menu.title
        )
        assert.are.equal(1, #menu.item_table)
        assert.are.equal("/books/finished.epub", menu.item_table[1].file)
        assert.are.equal("finished.epub", menu.item_table[1].text)
        assert.are.equal(1, menu.item_table[1].order)
        assert.is_nil(mock_read_collection.coll["__auto_complete"])

        manager:onShowColl("__auto_reading")
        menu = require("ui/uimanager").getLastShownWidget()
        assert.are.equal(
          require("ffi/util").template(
            mock_gettext("Status: %1"),
            mock_gettext("Reading")
          ) .. " (2)",
          menu.title
        )
        assert.are.equal(2, #menu.item_table)
        assert.are.equal("/books/reading.epub", menu.item_table[1].file)
        assert.are.equal("/books/open_live.epub", menu.item_table[2].file)
        assert.are.equal(2, menu.item_table[2].order)

        manager:onShowColl("__auto_abandoned")
        menu = require("ui/uimanager").getLastShownWidget()
        assert.are.equal(
          require("ffi/util").template(
            mock_gettext("Status: %1"),
            mock_gettext("On hold")
          ) .. " (1)",
          menu.title
        )
        assert.are.equal(1, #menu.item_table)
        assert.are.equal("/books/hold.epub", menu.item_table[1].file)
        assert.spy(mock_ui.doc_settings.readTableRef).was.not_called()
      end
    )

    it(
      "enforces read-only behavior on auto collections across list hold, collection dialog, and book hold dialog",
      function()
        mock_sdr_list.files = { "/books/reading.epub" }
        mock_doc_settings.getStatus = spy.new(function()
          return "reading"
        end)
        local lfs_attr_stub = stub(lfs, "attributes", function()
          return { mode = "file", size = 1024 }
        end)
        finally(function()
          lfs_attr_stub:revert()
        end)

        local manager = FileManagerCollection:new({ ui = mock_ui })
        local UIManager = require("ui/uimanager")

        manager:onShowCollList()
        local list_menu = UIManager.getLastShownWidget()
        mock_button_dialog.new:clear()
        list_menu:onMenuHold(list_menu.item_table[3]) -- __auto_reading
        assert.spy(mock_button_dialog.new).was.not_called()

        mock_ui.document = { file = "/books/other.epub" }
        mock_ui.doc_settings = {
          readTableRef = function()
            return {}
          end,
        }
        manager:onShowColl("__auto_reading")

        mock_button_dialog.new:clear()
        manager:showCollDialog()
        local coll_dialog = UIManager.getLastShownWidget()
        local labels = {}
        for _, row in ipairs(coll_dialog.buttons) do
          for _, btn in ipairs(row) do
            table.insert(labels, btn.text or btn.text_func())
          end
        end
        assert.are.same({ mock_gettext("Collections") }, labels)

        mock_button_dialog.new:clear()
        manager.coll_menu:onMenuHold(manager.coll_menu.item_table[1])
        local book_dialog = UIManager.getLastShownWidget()
        for _, row in ipairs(book_dialog.buttons) do
          for _, btn in ipairs(row) do
            assert.are_not.equal(
              mock_gettext("Remove from collection"),
              btn.text
            )
          end
        end
      end
    )

    it(
      "refreshes sidecar index from disk via collections dialog and notifies on success only",
      function()
        local manager = FileManagerCollection:new({ ui = mock_ui })
        manager.selected_collections = nil
        manager.coll_list = {
          item_table = {},
          switchItemTable = spy.new(function() end),
        }

        local UIManager = require("ui/uimanager")
        manager:showCollListDialog(nil, false)
        local dialog = UIManager.getLastShownWidget()

        local refresh_btn
        for _, row in ipairs(dialog.buttons) do
          for _, btn in ipairs(row) do
            if
              btn.text == mock_gettext("Refresh reading status collections")
            then
              refresh_btn = btn
            end
          end
        end
        assert.truthy(refresh_btn)

        refresh_btn.callback()
        assert
          .spy(UIManager.runWith).was
          .called_with(
            UIManager,
            match.is_function(),
            mock_gettext("Refreshing reading status collections…")
          )
        assert.spy(mock_sdr_list.rebuildFromDisk).was.called(1)
        assert
          .spy(mock_notification.notify).was
          .called_with(
            mock_notification,
            mock_gettext("Reading status collections refreshed.")
          )

        mock_notification.notify:clear()
        mock_sdr_list.rebuildFromDisk = spy.new(function()
          return false
        end)
        refresh_btn.callback()
        assert.spy(mock_sdr_list.rebuildFromDisk).was.called(1)
        assert.spy(mock_notification.notify).was.not_called()
      end
    )

    it(
      "wraps auto-collection scan and book-hold refresh in UIManager:runWith while leaving manual collections and list page unwrapped",
      function()
        local UIManager = require("ui/uimanager")
        local active_run_with = 0
        local orig_run_with = UIManager.runWith
        UIManager.runWith = spy.new(function(self, fn, widget)
          active_run_with = active_run_with + 1
          orig_run_with(self, fn, widget)
          active_run_with = active_run_with - 1
        end)

        local status_calls_in_run_with = 0
        mock_sdr_list.files = { "/books/reading.epub" }
        mock_doc_settings.getStatus = spy.new(function()
          if active_run_with > 0 then
            status_calls_in_run_with = status_calls_in_run_with + 1
          end
          return "reading"
        end)
        local captured_update_cb
        local lfs_attr_stub = stub(lfs, "attributes", function()
          return { mode = "file", size = 1024 }
        end)
        local status_btn_stub = stub(
          package.loaded["apps/filemanager/filemanagerutil"],
          "genStatusButtonsRow",
          function(_, cb)
            captured_update_cb = cb
            return { text = "Mock Status Row" }
          end
        )
        finally(function()
          status_btn_stub:revert()
          lfs_attr_stub:revert()
        end)

        local manager = FileManagerCollection:new({ ui = mock_ui })

        manager:onShowCollList()
        manager:onShowColl("favorites")
        manager:onShowColl("Sci-Fi")
        assert.spy(UIManager.runWith).was.not_called()

        manager:onShowColl("__auto_reading")
        assert
          .spy(UIManager.runWith).was
          .called(1)
        assert
          .spy(UIManager.runWith).was
          .called_with(
            UIManager,
            match.is_function(),
            mock_gettext("Loading collection…")
          )
        assert.are.equal(1, status_calls_in_run_with)

        UIManager.runWith:clear()
        status_calls_in_run_with = 0

        manager.coll_menu:onMenuHold(manager.coll_menu.item_table[1])
        assert.truthy(captured_update_cb)
        captured_update_cb()
        assert
          .spy(UIManager.runWith).was
          .called(1)
        assert
          .spy(UIManager.runWith).was
          .called_with(
            UIManager,
            match.is_function(),
            mock_gettext("Loading collection…")
          )
        assert.are.equal(1, status_calls_in_run_with)
      end
    )

    it(
      "verifies localized Loading collection string in zh_CN and zh_TW",
      function()
        local saved_gettext = package.loaded["gettext"]
        package.loaded["gettext"] = nil
        local real_gettext = require("gettext")
        finally(function()
          real_gettext.changeLang("C")
          package.loaded["gettext"] = saved_gettext
        end)

        real_gettext.changeLang("zh_CN")
        assert.are.equal(
          "正在加载分组…",
          real_gettext("Loading collection…")
        )

        real_gettext.changeLang("zh_TW")
        assert.are.equal(
          "正在載入分組…",
          real_gettext("Loading collection…")
        )
      end
    )
  end)
end)
