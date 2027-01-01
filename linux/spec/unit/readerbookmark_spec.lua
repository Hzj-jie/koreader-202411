describe("ReaderBookmark module", function()
  local DataStorage, DocumentRegistry, ReaderUI, UIManager, Screen, Geom, DocSettings, Util
  local sample_epub, sample_pdf

  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    DocSettings = require("docsettings")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    UIManager = require("ui/uimanager")
    Screen = require("device").screen
    Geom = require("ui/geometry")
    Util = require("ffi/util")

    sample_epub = DataStorage:getDataDir() .. "/readerbookmark.epub"
    sample_pdf = DataStorage:getDataDir() .. "/readerbookmark.pdf"

    Util.copyFile("spec/front/unit/data/juliet.epub", sample_epub)
    Util.copyFile("spec/front/unit/data/sample.pdf", sample_pdf)
  end)

  teardown(function()
    if sample_epub then
      DocSettings:open(sample_epub):purge()
      os.remove(sample_epub)
    end
    if sample_pdf then
      DocSettings:open(sample_pdf):purge()
      os.remove(sample_pdf)
    end
  end)

  local function highlight_text(readerui, pos0, pos1)
    readerui.highlight:onHold(nil, { pos = pos0 })
    readerui.highlight:onHoldPan(nil, { pos = pos1 })
    readerui.highlight:onHoldRelease()
    assert.truthy(readerui.highlight.highlight_dialog)
    readerui.highlight:saveHighlight()
    UIManager:nextTick(function()
      UIManager:close(readerui.highlight.highlight_dialog)
      UIManager:close(readerui)
      -- We haven't torn it down yet
      ReaderUI.instance = readerui
    end)
    UIManager:run()
  end
  local function toggler_dogear(readerui)
    readerui.bookmark:onToggleBookmark()
    UIManager:nextTick(function()
      UIManager:close(readerui)
      -- We haven't torn it down yet
      ReaderUI.instance = readerui
    end)
    UIManager:run()
  end
  local function show_bookmark_menu(readerui)
    UIManager:nextTick(function()
      UIManager:close(readerui.bookmark.bookmark_menu)
      UIManager:close(readerui)
      -- We haven't torn it down yet
      ReaderUI.instance = readerui
    end)
    UIManager:run()
  end

  describe("EPUB document", function()
    local readerui
    setup(function()
      DocSettings:open(sample_epub):purge()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.status.enabled = false
    end)
    teardown(function()
      readerui:onExit()
      readerui:onClose()
    end)
    before_each(function()
      UIManager:quit()
      UIManager:show(readerui)
      readerui.rolling:onGotoPage(10)
    end)
    it("should show dogear after toggling non-bookmarked page", function()
      assert.falsy(readerui.view.dogear_visible)
      toggler_dogear(readerui)
      Screen:shot("screenshots/reader_bookmark_dogear_epub.png")
      assert.truthy(readerui.view.dogear_visible)
    end)
    it("should not show dogear after toggling bookmarked page", function()
      assert.truthy(readerui.view.dogear_visible)
      toggler_dogear(readerui)
      Screen:shot("screenshots/reader_bookmark_nodogear_epub.png")
      assert.falsy(readerui.view.dogear_visible)
    end)
    it("should sort bookmarks with ascending page numbers", function()
      local pages = { 1, 20, 5, 30, 10, 40, 15, 25, 35, 45 }
      for _, page in ipairs(pages) do
        readerui.rolling:onGotoPage(page)
        toggler_dogear(readerui)
      end
      readerui.bookmark:onShowBookmark()
      show_bookmark_menu(readerui)
      Screen:shot("screenshots/reader_bookmark_10marks_epub.png")
      assert.are.same(10, #readerui.annotation.annotations)
      assert.are.same(
        15,
        readerui.document:getPageFromXPointer(
          readerui.annotation.annotations[4].page
        )
      )
    end)
    it(
      "should keep descending page numbers after removing bookmarks",
      function()
        local pages = { 1, 30, 10, 40, 20 }
        for _, page in ipairs(pages) do
          readerui.rolling:onGotoPage(page)
          toggler_dogear(readerui)
        end
        readerui.bookmark:onShowBookmark()
        show_bookmark_menu(readerui)
        Screen:shot("screenshots/reader_bookmark_5marks_epub.png")
        assert.are.same(5, #readerui.annotation.annotations)
      end
    )
    it("should add bookmark by highlighting", function()
      highlight_text(
        readerui,
        Geom:new({ x = 260, y = 60 }),
        Geom:new({ x = 260, y = 90 })
      )
      readerui.bookmark:onShowBookmark()
      show_bookmark_menu(readerui)
      Screen:shot("screenshots/reader_bookmark_6marks_epub.png")
      assert.are.same(6, #readerui.annotation.annotations)
    end)
    it("should get previous bookmark for certain page", function()
      local xpointer = readerui.document:getXPointer()
      local bm_xpointer = readerui.bookmark:getPreviousBookmarkedPage(xpointer)
      assert.are.same(6, #readerui.annotation.annotations)
      assert.are.same(5, readerui.document:getPageFromXPointer(bm_xpointer))
    end)
    it("should get next bookmark for certain page", function()
      local xpointer = readerui.document:getXPointer()
      local bm_xpointer = readerui.bookmark:getNextBookmarkedPage(xpointer)
      assert.are.same(15, readerui.document:getPageFromXPointer(bm_xpointer))
    end)
    it("should correctly order bookmarks with isBookmarkInPageOrder", function()
      local bookmark_mod = readerui.bookmark
      local bm_page5 = { page = readerui.document:getPageXPointer(5) }
      local bm_page10 = { page = readerui.document:getPageXPointer(10) }

      assert.truthy(bookmark_mod:isBookmarkInPageOrder(bm_page5, bm_page10))
      assert.falsy(bookmark_mod:isBookmarkInPageOrder(bm_page10, bm_page5))

      local page_bm = { page = readerui.document:getPageXPointer(5) }
      local highlight_bm =
        { page = readerui.document:getPageXPointer(5), drawer = true }

      assert.truthy(bookmark_mod:isBookmarkInPageOrder(page_bm, highlight_bm))
      assert.falsy(bookmark_mod:isBookmarkInPageOrder(highlight_bm, page_bm))
    end)
    it("should get correct bookmark type", function()
      local bookmark_mod = readerui.bookmark

      local bm = { page = 5 }
      assert.are.same("bookmark", bookmark_mod.getBookmarkType(bm))

      local hl = { page = 5, drawer = true }
      assert.are.same("highlight", bookmark_mod.getBookmarkType(hl))

      local note = { page = 5, drawer = true, note = "some note" }
      assert.are.same("note", bookmark_mod.getBookmarkType(note))
    end)
    it(
      "should correctly match bookmarks with doesBookmarkMatchTable",
      function()
        local bookmark_mod = readerui.bookmark

        bookmark_mod.match_table = {
          search_str = "test",
          bookmark = true,
          highlight = true,
          note = true,
          case_sensitive = false,
        }

        local bm_match =
          { type = "bookmark", text_orig = "This is a Test page" }
        local bm_no_match = { type = "bookmark", text_orig = "Other text" }

        assert.truthy(bookmark_mod:doesBookmarkMatchTable(bm_match))
        assert.falsy(bookmark_mod:doesBookmarkMatchTable(bm_no_match))

        bookmark_mod.match_table.case_sensitive = true
        assert.falsy(bookmark_mod:doesBookmarkMatchTable(bm_match))

        bookmark_mod.match_table.search_str = "Test"
        assert.truthy(bookmark_mod:doesBookmarkMatchTable(bm_match))

        local note_match = {
          type = "note",
          text_orig = "Highlight",
          note = "My special test note",
        }
        bookmark_mod.match_table.case_sensitive = false
        bookmark_mod.match_table.search_str = "test"
        assert.truthy(bookmark_mod:doesBookmarkMatchTable(note_match))

        bookmark_mod.match_table = nil
      end
    )
    it("should return the latest bookmark based on datetime", function()
      local bookmark_mod = readerui.bookmark
      local orig_annotations = bookmark_mod.ui.annotation.annotations

      bookmark_mod.ui.annotation.annotations = {
        { page = 1, datetime = "2026-05-18 10:00:00", text = "first" },
        { page = 2, datetime = "2026-05-18 12:00:00", text = "latest" },
        { page = 3, datetime = "2026-05-18 11:00:00", text = "second" },
      }

      local latest, latest_idx = bookmark_mod:getLatestBookmark()
      assert.are.same("latest", latest.text)
      assert.are.same(2, latest_idx)

      bookmark_mod.ui.annotation.annotations = orig_annotations
    end)
    it("should return a list of bookmarked pages and their types", function()
      local bookmark_mod = readerui.bookmark
      local orig_annotations = bookmark_mod.ui.annotation.annotations

      local xp5 = readerui.document:getPageXPointer(5)
      local xp10 = readerui.document:getPageXPointer(10)
      bookmark_mod.ui.annotation.annotations = {
        { page = xp5, drawer = nil },
        { page = xp5, drawer = true },
        { page = xp10, drawer = true, note = "note" },
      }

      local pages = bookmark_mod:getBookmarkedPages()

      assert.truthy(pages[5])
      assert.truthy(pages[5]["bookmark"])
      assert.truthy(pages[5]["highlight"])
      assert.falsy(pages[5]["note"])

      assert.truthy(pages[10])
      assert.truthy(pages[10]["note"])
      assert.falsy(pages[10]["bookmark"])
      assert.falsy(pages[10]["highlight"])

      bookmark_mod.ui.annotation.annotations = orig_annotations
    end)

    it("should close bookmark menu when uimanagedCleanUp is called", function()
      local Widget = require("ui/widget/widget")
      local dummy_menu = Widget:new({ dimen = Geom:new({ w = 10, h = 10 }) })
      readerui.bookmark:showWidget(dummy_menu)
      readerui.bookmark.bookmark_menu = dummy_menu

      assert.truthy(readerui.bookmark.bookmark_menu)
      assert.truthy(UIManager:isWindowWidget(dummy_menu))

      readerui.bookmark:uimanagedCleanUp()

      assert.falsy(readerui.bookmark.bookmark_menu)
      assert.falsy(UIManager:isWindowWidget(dummy_menu))
    end)

    it("should check if bookmark text is auto generated", function()
      local gettext = require("gettext")
      local bookmark_mod = readerui.bookmark
      local xp5 = readerui.document:getPageXPointer(5)

      local bm1 = {
        page = xp5,
        text = "",
        notes = "note",
        datetime = "2026-01-01 00:00:00",
      }
      assert.truthy(bookmark_mod:isBookmarkAutoText(bm1))

      local bm2 = {
        page = xp5,
        text = "note",
        notes = "note",
        datetime = "2026-01-01 00:00:00",
      }
      assert.truthy(bookmark_mod:isBookmarkAutoText(bm2))

      local page_str = bookmark_mod:getBookmarkPageString(xp5)
      local auto_text = Util.template(
        gettext("Page %1 %2 @ %3"),
        page_str,
        "my note",
        "2026-01-01 00:00:00"
      )
      local bm3 = {
        page = xp5,
        text = auto_text,
        notes = "my note",
        datetime = "2026-01-01 00:00:00",
      }
      assert.truthy(bookmark_mod:isBookmarkAutoText(bm3))

      local bm4 = {
        page = xp5,
        text = "Custom Title",
        notes = "my note",
        datetime = "2026-01-01 00:00:00",
      }
      assert.falsy(bookmark_mod:isBookmarkAutoText(bm4))
    end)

    it("should get first and last bookmarked pages", function()
      local bookmark_mod = readerui.bookmark
      local orig_annotations = bookmark_mod.ui.annotation.annotations

      local xp5 = readerui.document:getPageXPointer(5)
      local xp10 = readerui.document:getPageXPointer(10)
      local xp20 = readerui.document:getPageXPointer(20)

      bookmark_mod.ui.annotation.annotations = {
        { page = xp5 },
        { page = xp10 },
        { page = xp20 },
      }

      assert.are.same(xp5, bookmark_mod:getFirstBookmarkedPage(xp10))
      assert.is_nil(bookmark_mod:getFirstBookmarkedPage(xp5))

      assert.are.same(xp20, bookmark_mod:getLastBookmarkedPage(xp10))
      assert.is_nil(bookmark_mod:getLastBookmarkedPage(xp20))

      bookmark_mod.ui.annotation.annotations = orig_annotations
    end)

    it("should delete item note", function()
      local bookmark_mod = readerui.bookmark
      local orig_annotations = bookmark_mod.ui.annotation.annotations

      local item = {
        page = readerui.document:getPageXPointer(5),
        drawer = true,
        note = "test note",
      }
      bookmark_mod.ui.annotation.annotations = { item }

      bookmark_mod:deleteItemNote(item)
      assert.is_nil(bookmark_mod.ui.annotation.annotations[1].note)

      bookmark_mod.ui.annotation.annotations = orig_annotations
    end)

    it("should generate menu items for show_in_items and sort_by", function()
      local bookmark_mod = readerui.bookmark

      assert.is.string(bookmark_mod:genShowInItemsMenuItems())

      local item_note = bookmark_mod:genShowInItemsMenuItems("note")
      assert.truthy(item_note.checked_func)
      assert.truthy(item_note.callback)
      item_note.callback()
      assert.are.same("note", bookmark_mod.items_text)

      assert.is.string(bookmark_mod:genSortByMenuItems())

      local sort_date = bookmark_mod:genSortByMenuItems("date")
      assert.truthy(sort_date.checked_func)
      assert.truthy(sort_date.callback)
      sort_date.callback()
      assert.are.same("date", G_reader_settings:read("bookmarks_items_sorting"))

      -- restore sort to page
      local sort_page = bookmark_mod:genSortByMenuItems("page")
      sort_page.callback()
    end)

    it("should add bookmark items to main menu", function()
      local bookmark_mod = readerui.bookmark
      local menu_items = {}
      bookmark_mod:addToMainMenu(menu_items)

      assert.truthy(menu_items.bookmarks)
      assert.truthy(menu_items.bookmarks_settings)
      assert.truthy(menu_items.bookmark_search)
    end)

    it("should format bookmark item text correctly", function()
      local bookmark_mod = readerui.bookmark
      local item = {
        type = "note",
        text_orig = "original text",
        note = "my note",
        datetime = "2026-01-01 12:00:00",
      }

      bookmark_mod.items_text = "text"
      bookmark_mod.sorting_mode = "page"
      local text1 = bookmark_mod:getBookmarkItemText(item)
      assert.truthy(text1:find("original text", 1, true))

      bookmark_mod.items_text = "note"
      local text2 = bookmark_mod:getBookmarkItemText(item)
      assert.truthy(text2:find("my note", 1, true))

      bookmark_mod.sorting_mode = "date"
      local text3 = bookmark_mod:getBookmarkItemText(item)
      assert.truthy(text3:find("2026-01-01 12:00:00", 1, true))

      bookmark_mod.items_text = "note"
      bookmark_mod.sorting_mode = "page"
    end)

    it(
      "should navigate to first, last, next, and previous bookmarks",
      function()
        local bookmark_mod = readerui.bookmark
        local orig_annotations = bookmark_mod.ui.annotation.annotations

        local xp5 = readerui.document:getPageXPointer(5)
        local xp10 = readerui.document:getPageXPointer(10)
        local xp20 = readerui.document:getPageXPointer(20)

        bookmark_mod.ui.annotation.annotations = {
          { page = xp5 },
          { page = xp10 },
          { page = xp20 },
        }

        readerui.rolling:onGotoPage(10)

        assert.truthy(bookmark_mod:onGotoFirstBookmark(false))
        assert.truthy(bookmark_mod:onGotoLastBookmark(false))
        assert.truthy(bookmark_mod:onGotoPreviousBookmarkFromPage(false))
        assert.truthy(bookmark_mod:onGotoNextBookmarkFromPage(false))

        bookmark_mod.ui.annotation.annotations = orig_annotations
      end
    )

    it("should filter menu items by edited text", function()
      local bookmark_mod = readerui.bookmark

      local item1 = { text_edited = true, text = "edited" }
      local item2 = { text_edited = nil, text = "not edited" }
      local dummy_menu = {
        item_table = { item1, item2 },
        switchItemTable = function() end,
      }
      bookmark_mod.bookmark_menu = { dummy_menu }

      bookmark_mod:filterByEditedText()

      assert.truthy(bookmark_mod.show_edited_only)
      assert.are.same(1, #dummy_menu.item_table)
      assert.are.same("edited", dummy_menu.item_table[1].text)

      bookmark_mod.bookmark_menu = nil
      bookmark_mod.show_edited_only = nil
    end)
  end)

  describe("PDF document", function()
    local readerui
    setup(function()
      DocSettings:open(sample_pdf):purge()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      readerui.status.enabled = false
    end)
    teardown(function()
      readerui:onExit()
      readerui:onClose()
    end)
    before_each(function()
      UIManager:quit()
      UIManager:show(readerui)
      readerui.paging:onGotoPage(10)
    end)
    it("should show dogear after toggling non-bookmarked page", function()
      toggler_dogear(readerui)
      Screen:shot("screenshots/reader_bookmark_dogear_pdf.png")
      assert.truthy(readerui.view.dogear_visible)
    end)
    it("should not show dogear after toggling bookmarked page", function()
      toggler_dogear(readerui)
      Screen:shot("screenshots/reader_bookmark_nodogear_pdf.png")
      assert.truthy(not readerui.view.dogear_visible)
    end)
    it("should sort bookmarks with ascending page numbers", function()
      local pages = { 1, 20, 5, 30, 10, 40, 15, 25, 35, 45 }
      for _, page in ipairs(pages) do
        if not UIManager:isWindowWidget(readerui) then
          UIManager:show(readerui)
        end
        readerui.paging:onGotoPage(page)
        toggler_dogear(readerui)
      end
      readerui.bookmark:onShowBookmark()
      show_bookmark_menu(readerui)
      Screen:shot("screenshots/reader_bookmark_10marks_pdf.png")
      assert.are.same(10, #readerui.annotation.annotations)
      assert.are.same(15, readerui.annotation.annotations[4].page)
    end)
    it(
      "should keep descending page numbers after removing bookmarks",
      function()
        local pages = { 1, 30, 10, 40, 20 }
        for _, page in ipairs(pages) do
          if not UIManager:isWindowWidget(readerui) then
            UIManager:show(readerui)
          end
          readerui.paging:onGotoPage(page)
          toggler_dogear(readerui)
        end
        readerui.bookmark:onShowBookmark()
        show_bookmark_menu(readerui)
        Screen:shot("screenshots/reader_bookmark_5marks_pdf.png")
        assert.are.same(5, #readerui.annotation.annotations)
      end
    )
    it("should add bookmark by highlighting", function()
      highlight_text(
        readerui,
        Geom:new({ x = 260, y = 70 }),
        Geom:new({ x = 260, y = 150 })
      )
      readerui.bookmark:onShowBookmark()
      show_bookmark_menu(readerui)
      Screen:shot("screenshots/reader_bookmark_6marks_pdf.png")
      assert.are.same(6, #readerui.annotation.annotations)
    end)
    it("should get previous bookmark for certain page", function()
      assert.are.same(5, readerui.bookmark:getPreviousBookmarkedPage(10))
    end)
    it("should get next bookmark for certain page", function()
      assert.are.same(15, readerui.bookmark:getNextBookmarkedPage(10))
    end)
    it("should return nil for boundary bookmark lookups", function()
      assert.is_nil(readerui.bookmark:getPreviousBookmarkedPage(1))
      assert.is_nil(readerui.bookmark:getNextBookmarkedPage(50))
    end)

    it("should get first and last bookmarked pages in PDF", function()
      local bookmark_mod = readerui.bookmark
      local orig_annotations = bookmark_mod.ui.annotation.annotations

      bookmark_mod.ui.annotation.annotations = {
        { page = 5 },
        { page = 10 },
        { page = 20 },
      }

      assert.are.same(5, bookmark_mod:getFirstBookmarkedPage(10))
      assert.is_nil(bookmark_mod:getFirstBookmarkedPage(5))

      assert.are.same(20, bookmark_mod:getLastBookmarkedPage(10))
      assert.is_nil(bookmark_mod:getLastBookmarkedPage(20))

      bookmark_mod.ui.annotation.annotations = orig_annotations
    end)

    it("should format bookmark page string for PDF", function()
      local bookmark_mod = readerui.bookmark
      assert.are.same("15", bookmark_mod:getBookmarkPageString(15))
    end)

    it("should handle bookmark removal, notes, and text extraction", function()
      local bookmark_mod = readerui.bookmark
      local test_item = {
        page = 12,
        type = "bookmark",
        text = "Test Bookmark Text",
        text_orig = "Test Bookmark Text",
        note = "Sample Note",
        datetime = "2026-08-24 10:00:00",
      }
      table.insert(bookmark_mod.ui.annotation.annotations, test_item)

      local item_text = bookmark_mod:getBookmarkItemText(test_item)
      assert.is_string(item_text)

      bookmark_mod:deleteItemNote(test_item)
      assert.is_nil(test_item.note)

      test_item.note = "New note content"
      assert.are.equal("New note content", test_item.note)

      local is_auto = bookmark_mod:isBookmarkAutoText(test_item)
      assert.is_boolean(is_auto)

      local in_order = bookmark_mod:isBookmarkInPageOrder(
        { page = 5 },
        { page = 10 }
      )
      assert.is_boolean(in_order)

      bookmark_mod.match_table = { bookmark = true }
      local match = bookmark_mod:doesBookmarkMatchTable(test_item)
      assert.is_truthy(match)

      local initial_count = #bookmark_mod.ui.annotation.annotations
      bookmark_mod:removeItem(test_item)
      assert.are.equal(
        initial_count - 1,
        #bookmark_mod.ui.annotation.annotations
      )
    end)

    it("should handle bookmark navigation and menu generation", function()
      local bookmark_mod = readerui.bookmark
      local pages = bookmark_mod:getBookmarkedPages()
      assert.is_table(pages)

      local latest = bookmark_mod:getLatestBookmark()
      assert.is_not_nil(latest)

      bookmark_mod:onGotoFirstBookmark()
      bookmark_mod:onGotoLastBookmark()

      local show_items = bookmark_mod:genShowInItemsMenuItems("notes")
      assert.is_table(show_items)

      local sort_items = bookmark_mod:genSortByMenuItems("page", "separator")
      assert.is_table(sort_items)
    end)
  end)

  describe("Additional ReaderBookmark operations", function()
    local readerui, bookmark_mod
    setup(function()
      DocSettings:open(sample_epub):purge()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.status.enabled = false
      bookmark_mod = readerui.bookmark
    end)

    teardown(function()
      while #UIManager._window_stack > 1 do
        local top_w = UIManager._window_stack[#UIManager._window_stack].widget
        if top_w ~= readerui then
          UIManager:close(top_w)
        else
          break
        end
      end
      readerui:onExit()
      readerui:onClose()
    end)

    it(
      "should exercise main menu items, settings sub-menus, and callbacks",
      function()
        local fake_menu = {}
        bookmark_mod:addToMainMenu(fake_menu)

        local function closeAboveReaderUI()
          while #UIManager._window_stack > 0 do
            local w = UIManager._window_stack[#UIManager._window_stack].widget
            if w == readerui then
              break
            end
            UIManager:close(w)
          end
        end

        local function walk_menu(tbl)
          for _, item in ipairs(tbl) do
            if item.text_func then
              assert.is_string(item.text_func())
            end
            if item.checked_func then
              item.checked_func()
            end
            if item.enabled_func then
              item.enabled_func()
            end
            if item.callback then
              item.callback({
                updateItems = function() end,
                closeMenu = function() end,
              })
              local top = UIManager._window_stack[#UIManager._window_stack]
              if top and top.widget and top.widget ~= readerui then
                if top.widget.ok_callback then
                  top.widget.ok_callback()
                end
                if top.widget.callback then
                  top.widget.callback(top.widget)
                end
                if top.widget.extra_callback then
                  top.widget.extra_callback()
                end
                closeAboveReaderUI()
              end
            end
            if item.sub_item_table then
              walk_menu(item.sub_item_table)
            end
          end
        end

        if
          fake_menu.bookmarks_settings
          and fake_menu.bookmarks_settings.sub_item_table
        then
          walk_menu(fake_menu.bookmarks_settings.sub_item_table)
        end

        if fake_menu.bookmarks and fake_menu.bookmarks.callback then
          fake_menu.bookmarks.callback()
          if bookmark_mod.bookmark_menu then
            UIManager:close(bookmark_mod.bookmark_menu)
            bookmark_mod.bookmark_menu = nil
          end
        end

        if fake_menu.toggle_bookmark and fake_menu.toggle_bookmark.callback then
          assert.is_string(fake_menu.toggle_bookmark.text_func())
          fake_menu.toggle_bookmark.callback()
        end

        if fake_menu.bookmark_browsing_mode then
          if fake_menu.bookmark_browsing_mode.checked_func then
            fake_menu.bookmark_browsing_mode.checked_func()
          end
          if fake_menu.bookmark_browsing_mode.callback then
            fake_menu.bookmark_browsing_mode.callback({
              closeMenu = function() end,
            })
          end
        end

        if fake_menu.bookmark_search then
          if fake_menu.bookmark_search.enabled_func then
            fake_menu.bookmark_search.enabled_func()
          end
          if fake_menu.bookmark_search.callback then
            fake_menu.bookmark_search.callback()
            closeAboveReaderUI()
          end
        end
      end
    )

    it(
      "should exercise bookmark list dialog, selection mode, and batch operations",
      function()
        local gettext = require("gettext")
        local function closeAbove(target)
          while #UIManager._window_stack > 0 do
            local w = UIManager._window_stack[#UIManager._window_stack].widget
            if w == readerui or w == target then
              break
            end
            UIManager:close(w)
          end
        end
        local function findButtonByText(buttons, label)
          for _, row in ipairs(buttons) do
            for _, btn in ipairs(row) do
              if btn.text == label then
                return btn
              end
            end
          end
          return nil
        end

        -- Create real bookmarks in EPUB
        readerui.rolling:onGotoPage(2)
        bookmark_mod:toggleBookmark()
        readerui.rolling:onGotoPage(5)
        bookmark_mod:toggleBookmark()
        readerui.rolling:onGotoPage(8)
        bookmark_mod:toggleBookmark()

        bookmark_mod:onShowBookmark()
        assert.is_not_nil(bookmark_mod.bookmark_menu)
        local bm_menu = bookmark_mod.bookmark_menu[1]

        -- Test toggle select mode and hold
        bm_menu:onLeftButtonHold()
        assert.is_not_nil(bm_menu.select_count)

        -- Select item in select mode
        local item = bm_menu.item_table[1]
        bm_menu:onMenuSelect(item)
        assert.is_true(item.dim)
        bm_menu:onMenuSelect(item)
        assert.is_nil(item.dim)

        -- Exercise select-mode left-button actions cleanly, reopening the menu for each
        bm_menu.select_count = 1
        bm_menu.item_table[1].dim = true
        for _, label in ipairs({
          gettext("Select all"),
          gettext("Deselect all"),
          gettext("Select page"),
        }) do
          bm_menu:onLeftButtonTap()
          local dlg = UIManager:getTopmostVisibleWidget()
          local btn = findButtonByText(dlg.buttons, label)
          assert.is_table(btn)
          assert.is_true(btn.enabled ~= false)
          btn.callback()
          assert.is_false(UIManager:isWindowWidget(dlg))
        end

        -- Exercise Delete note confirmation
        bm_menu:onLeftButtonTap()
        local dlg = UIManager:getTopmostVisibleWidget()
        local del_note_btn =
          findButtonByText(dlg.buttons, gettext("Delete note"))
        assert.is_table(del_note_btn)
        del_note_btn.callback()
        local confirm = UIManager:getTopmostVisibleWidget()
        assert.is_function(confirm.ok_callback)
        confirm.ok_callback()
        UIManager:closeIfShown(confirm)
        bm_menu = bookmark_mod.bookmark_menu[1]

        -- Re-enter select mode and exercise Remove confirmation on one item
        local count_before = #bm_menu.item_table
        bm_menu:onLeftButtonHold()
        bm_menu:onMenuSelect(bm_menu.item_table[1])
        bm_menu:onLeftButtonTap()
        dlg = UIManager:getTopmostVisibleWidget()
        local remove_btn = findButtonByText(dlg.buttons, gettext("Remove"))
        assert.is_table(remove_btn)
        remove_btn.callback()
        confirm = UIManager:getTopmostVisibleWidget()
        assert.is_function(confirm.ok_callback)
        confirm.ok_callback()
        UIManager:closeIfShown(confirm)
        assert.are.equal(count_before - 1, #bm_menu.item_table)

        -- Exercise normal-mode left-button actions cleanly
        for _, label in ipairs({
          gettext("All (reset filters)"),
          gettext("Filter by edited highlighted text"),
          gettext("Filter by highlight style"),
        }) do
          bm_menu = bookmark_mod.bookmark_menu[1]
          bm_menu:onLeftButtonTap()
          dlg = UIManager:getTopmostVisibleWidget()
          local btn = findButtonByText(dlg.buttons, label)
          assert.is_table(btn)
          btn.callback()
          closeAbove(bookmark_mod.bookmark_menu)
        end

        -- Close bookmark menu
        closeAbove(readerui)
      end
    )

    it(
      "should exercise bookmark details, text editing, notes, and pagination",
      function()
        local gettext = require("gettext")
        local function closeAbove(target)
          while #UIManager._window_stack > 0 do
            local w = UIManager._window_stack[#UIManager._window_stack].widget
            if w == readerui or w == target then
              break
            end
            UIManager:close(w)
          end
        end
        local function findButtonByText(buttons_table, label)
          for _, row in ipairs(buttons_table) do
            for _, btn in ipairs(row) do
              if btn.text == label then
                return btn
              end
            end
          end
          return nil
        end

        -- Ensure we have at least two annotations for pagination and removal
        readerui.rolling:onGotoPage(3)
        bookmark_mod:toggleBookmark()
        readerui.rolling:onGotoPage(6)
        bookmark_mod:toggleBookmark()

        bookmark_mod:onShowBookmark()
        local bm_menu = bookmark_mod.bookmark_menu[1]
        local initial_count = #bm_menu.item_table
        assert.is_true(initial_count >= 2)
        bm_menu:onMenuHold(bm_menu.item_table[1])

        local details_widget = UIManager:getTopmostVisibleWidget()
        assert.is_table(details_widget)
        assert.is_table(details_widget.buttons_table)

        -- Exercise Add note button and close the note editor cleanly
        local add_note_btn =
          findButtonByText(details_widget.buttons_table, gettext("Add note"))
        assert.is_table(add_note_btn)
        add_note_btn.callback()
        closeAbove(details_widget)

        -- Exercise forward pagination button (replaces details_widget)
        local next_btn = findButtonByText(details_widget.buttons_table, "▷")
        assert.is_table(next_btn)
        assert.is_true(next_btn.enabled)
        next_btn.callback()
        details_widget = UIManager:getTopmostVisibleWidget()
        assert.is_table(details_widget)

        -- Exercise Remove bookmark button last and confirm deletion
        local remove_btn = findButtonByText(
          details_widget.buttons_table,
          gettext("Remove bookmark")
        )
        assert.is_table(remove_btn)
        remove_btn.callback()
        local confirm = UIManager:getTopmostVisibleWidget()
        assert.is_function(confirm.ok_callback)
        confirm.ok_callback()
        UIManager:closeIfShown(confirm)
        assert.are.equal(initial_count - 1, #bm_menu.item_table)

        closeAbove(readerui)
      end
    )

    it("should exercise search bookmark dialog and filter options", function()
      local gettext = require("gettext")
      bookmark_mod:onSearchBookmark()
      local dlg
      for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w and w.buttons and w ~= readerui then
          dlg = w
          break
        end
      end
      assert.is_table(dlg)
      if dlg.input_widget and dlg.input_widget.setText then
        dlg.input_widget:setText("chapter")
      end
      for _, row in ipairs(dlg.buttons) do
        for _, btn in ipairs(row) do
          if btn.text == gettext("Search") and btn.callback then
            btn.callback()
          end
        end
      end
      while #UIManager._window_stack > 0 do
        local w = UIManager._window_stack[#UIManager._window_stack].widget
        if w == readerui then
          break
        end
        UIManager:close(w)
      end

      -- Open bookmark menu to test filterByEditedText and filterByHighlightStyle
      bookmark_mod:onShowBookmark()
      if bookmark_mod.bookmark_menu then
        bookmark_mod:filterByEditedText()
        bookmark_mod:filterByHighlightStyle()
        local top = UIManager._window_stack[#UIManager._window_stack]
        if
          top
          and top.widget
          and top.widget ~= readerui
          and top.widget ~= bookmark_mod.bookmark_menu
        then
          UIManager:close(top.widget)
        end
        UIManager:close(bookmark_mod.bookmark_menu)
        bookmark_mod.bookmark_menu = nil
      end
    end)

    it(
      "should exercise misc helpers, key events, and event handlers",
      function()
        local xp = readerui.document:getXPointer()
        bookmark_mod:onPhysicalKeyboardConnected()
        bookmark_mod:registerKeyEvents()
        bookmark_mod:onPageUpdate()
        bookmark_mod:onPosUpdate()
        bookmark_mod:setDogearVisibility(xp)
        bookmark_mod:onGotoPreviousBookmarkFromPage(true)
        bookmark_mod:onGotoNextBookmarkFromPage(false)
        bookmark_mod:onGotoPreviousBookmark(xp)
        bookmark_mod:onGotoNextBookmark(xp)

        if #bookmark_mod.ui.annotation.annotations > 0 then
          local first_item = bookmark_mod.ui.annotation.annotations[1]
          local idx = bookmark_mod:getBookmarkItemIndex(first_item)
          assert.is_number(idx)
        end
      end
    )

    it(
      "should handle onToggleBookmark refresh region and setBookmarkNote note_mark dirty refresh",
      function()
        local dirty_called, dirty_func
        local orig_setDirty = UIManager.setDirty
        finally(function()
          UIManager.setDirty = orig_setDirty
        end)
        UIManager.setDirty = function(self, target, mode_or_func)
          dirty_called = true
          if type(mode_or_func) == "function" then
            dirty_func = mode_or_func
          end
          return orig_setDirty(self, target, mode_or_func)
        end

        -- onToggleBookmark dirty func execution
        bookmark_mod:onToggleBookmark()
        assert.is_true(dirty_called)
        if dirty_func then
          local mode, _ = dirty_func()
          assert.are.equal("ui", mode)
        end

        -- showBookmarkDetails with details_updated and note_mark without bm_menu
        readerui.view.highlight.note_mark = "asterisk"
        bookmark_mod.details_updated = true
        bookmark_mod:showBookmarkDetails(1)
        while #UIManager._window_stack > 1 do
          local top_w = UIManager._window_stack[#UIManager._window_stack].widget
          if top_w ~= readerui then
            if top_w.dismiss_callback then
              top_w.dismiss_callback()
            end
            UIManager:close(top_w)
          else
            break
          end
        end
      end
    )

    it(
      "should stamp datetime_updated on note, text edits and broadcast AnnotationsModified",
      function()
        local gettext = require("gettext")
        local annotation = {
          datetime = "2026-09-29 10:00:00",
          notes = "Sample text",
          note = "Old note",
          page = "/1/4/2/1:0",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:10",
        }
        readerui.annotation.annotations = { annotation }

        local broadcast_events = {}
        local orig_broadcast = UIManager.broadcastEvent
        local orig_show = UIManager.show
        local dlg
        finally(function()
          UIManager.broadcastEvent = orig_broadcast
          UIManager.show = orig_show
          if dlg then
            UIManager:closeIfShown(dlg)
          end
        end)
        UIManager.broadcastEvent = function(self, event, ...)
          table.insert(broadcast_events, event)
          return orig_broadcast(self, event, ...)
        end

        -- 1. setBookmarkNote: edit existing note text
        UIManager.show = function(self, w, ...)
          if type(w) == "table" and w.title == gettext("Edit note") then
            dlg = w
          end
          return orig_show(self, w, ...)
        end

        local called = false
        bookmark_mod:setBookmarkNote(1, false, nil, function()
          called = true
        end)
        assert.is_not_nil(dlg)
        dlg.getInputText = function()
          return "Edited note"
        end
        for _, row in ipairs(dlg.buttons) do
          for _, b in ipairs(row) do
            if b.text == gettext("Save") then
              b.callback()
            end
          end
        end
        assert.is_true(called)
        assert.are.equal("Edited note", annotation.note)
        assert.is_not_nil(annotation.datetime_updated)

        local found_broadcast = false
        for _, ev in ipairs(broadcast_events) do
          if type(ev) == "table" and ev.handler == "onAnnotationsModified" then
            found_broadcast = true
            break
          end
        end
        assert.is_true(found_broadcast)

        -- Re-saving the same note should not bump datetime_updated or broadcast
        local note_ts_before = annotation.datetime_updated
        broadcast_events = {}
        dlg.getInputText = function()
          return "Edited note"
        end
        for _, row in ipairs(dlg.buttons) do
          for _, b in ipairs(row) do
            if b.text == gettext("Save") then
              b.callback()
            end
          end
        end
        assert.are.equal(note_ts_before, annotation.datetime_updated)
        assert.are.equal(0, #broadcast_events)

        -- 2. deleteItemNote
        broadcast_events = {}
        local item = {
          datetime = annotation.datetime,
          page = annotation.page,
          pos0 = annotation.pos0,
          pos1 = annotation.pos1,
        }
        bookmark_mod:deleteItemNote(item)
        assert.is_nil(annotation.note)
        assert.is_not_nil(annotation.datetime_updated)

        -- Deleting note on item without note should not bump datetime_updated or broadcast
        local del_ts_before = annotation.datetime_updated
        broadcast_events = {}
        bookmark_mod:deleteItemNote(item)
        assert.are.equal(del_ts_before, annotation.datetime_updated)
        assert.are.equal(0, #broadcast_events)

        -- 3. setHighlightedText
        broadcast_events = {}
        bookmark_mod:setHighlightedText(
          1,
          "Updated highlight text",
          function() end
        )
        assert.are.equal("Updated highlight text", annotation.text)
        assert.is_true(annotation.text_edited)
        assert.is_not_nil(annotation.datetime_updated)
        found_broadcast = false
        for _, ev in ipairs(broadcast_events) do
          if type(ev) == "table" and ev.handler == "onAnnotationsModified" then
            found_broadcast = true
            break
          end
        end
        assert.is_true(found_broadcast)

        -- Re-setting the same highlight text should not bump datetime_updated or broadcast
        local text_ts_before = annotation.datetime_updated
        broadcast_events = {}
        bookmark_mod:setHighlightedText(
          1,
          "Updated highlight text",
          function() end
        )
        assert.are.equal(text_ts_before, annotation.datetime_updated)
        assert.are.equal(0, #broadcast_events)
      end
    )

    it(
      "should handle onShowBookmark filter and action dialogs via onLeftButtonTap",
      function()
        local orig_annotations = bookmark_mod.ui.annotation.annotations
        local orig_showWidget = bookmark_mod.showWidget
        local orig_style_dialog =
          bookmark_mod.ui.highlight.showHighlightStyleDialog

        bookmark_mod.match_table = nil
        bookmark_mod.show_edited_only = nil
        bookmark_mod.show_drawer_only = nil

        local ann_bookmark = {
          datetime = "2026-10-01 10:00:00",
          page = "/1/4/2/1:0",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:0",
          text = "Bookmark item",
          text_orig = "Bookmark item",
        }
        local ann_highlight1 = {
          datetime = "2026-10-01 10:01:00",
          page = "/1/4/2/1:10",
          pos0 = "/1/4/2/1:10",
          pos1 = "/1/4/2/1:20",
          text = "Highlight lighten",
          text_orig = "Highlight lighten",
          drawer = "lighten",
        }
        local ann_highlight2 = {
          datetime = "2026-10-01 10:02:00",
          page = "/1/4/2/1:20",
          pos0 = "/1/4/2/1:20",
          pos1 = "/1/4/2/1:30",
          text = "Highlight underscore",
          text_orig = "Highlight underscore",
          drawer = "underscore",
        }
        local ann_note = {
          datetime = "2026-10-01 10:03:00",
          page = "/1/4/2/1:30",
          pos0 = "/1/4/2/1:30",
          pos1 = "/1/4/2/1:40",
          text = "Note item",
          text_orig = "Note item",
          drawer = "lighten",
          note = "My note",
        }
        bookmark_mod.ui.annotation.annotations = {
          ann_bookmark,
          ann_highlight1,
          ann_highlight2,
          ann_note,
        }

        local captured_widgets = {}
        finally(function()
          bookmark_mod.ui.annotation.annotations = orig_annotations
          bookmark_mod.showWidget = orig_showWidget
          bookmark_mod.ui.highlight.showHighlightStyleDialog = orig_style_dialog
          if bookmark_mod.bookmark_menu then
            UIManager:close(bookmark_mod.bookmark_menu)
            bookmark_mod.bookmark_menu = nil
          end
          bookmark_mod.match_table = nil
          bookmark_mod.show_edited_only = nil
          bookmark_mod.show_drawer_only = nil
          while #UIManager._window_stack > 1 do
            local top_w =
              UIManager._window_stack[#UIManager._window_stack].widget
            if top_w ~= readerui then
              UIManager:close(top_w)
            else
              break
            end
          end
        end)

        bookmark_mod.showWidget = function(self, w, ...)
          table.insert(captured_widgets, w)
          return orig_showWidget(self, w, ...)
        end

        bookmark_mod:onShowBookmark()
        local bm_menu = bookmark_mod.bookmark_menu[1]
        bm_menu.showWidget = function(self, w, ...)
          table.insert(captured_widgets, w)
          return UIManager:show(w, ...)
        end

        bm_menu:onLeftButtonTap()

        local gettext = require("gettext")
        local bm_dialog = captured_widgets[#captured_widgets]
        assert.is_not_nil(bm_dialog)
        assert.are.equal(gettext("Filter by bookmark type"), bm_dialog.title)

        local found_hl, found_bm, found_note
        local btn_filter_style, btn_curr_page, btn_latest_bm, btn_select_bms
        for _, row in ipairs(bm_dialog.buttons) do
          for _, btn in ipairs(row) do
            if
              btn.text
              == bookmark_mod.display_prefix.highlight
                .. Util.template(gettext("%1 (%2)"), gettext("highlights"), 2)
            then
              found_hl = true
            elseif
              btn.text
              == bookmark_mod.display_prefix.bookmark
                .. Util.template(
                  gettext("%1 (%2)"),
                  gettext("page bookmarks"),
                  1
                )
            then
              found_bm = true
            elseif
              btn.text
              == bookmark_mod.display_prefix.note
                .. Util.template(gettext("%1 (%2)"), gettext("notes"), 1)
            then
              found_note = true
            elseif btn.text == gettext("Filter by highlight style") then
              btn_filter_style = btn
            elseif btn.text == gettext("Current page") then
              btn_curr_page = btn
            elseif btn.text == gettext("Latest bookmark") then
              btn_latest_bm = btn
            elseif btn.text == gettext("Select bookmarks") then
              btn_select_bms = btn
            end
          end
        end

        assert.is_true(found_hl)
        assert.is_true(found_bm)
        assert.is_true(found_note)
        assert.is_not_nil(btn_filter_style)
        assert.is_not_nil(btn_curr_page)
        assert.is_not_nil(btn_latest_bm)
        assert.is_not_nil(btn_select_bms)

        -- Current page
        btn_curr_page.callback()

        -- Latest bookmark -> opens TextViewer
        btn_latest_bm.callback()
        local textviewer_found = false
        for _, w in ipairs(captured_widgets) do
          if
            w.text_type == "bookmark"
            or w.title == Util.template(gettext("Bookmark details (%1/%2)"), 4, 4)
          then
            textviewer_found = true
            UIManager:close(w)
            break
          end
        end
        assert.is_true(textviewer_found)

        -- Select bookmarks -> select_count becomes 0
        btn_select_bms.callback()
        assert.are.equal(0, bm_menu.select_count)
        bm_menu:toggleSelectMode()
        assert.is_nil(bm_menu.select_count)

        -- Filter by highlight style
        bookmark_mod.ui.highlight.showHighlightStyleDialog = function(_, cb)
          cb("underscore")
        end
        btn_filter_style.callback()
        assert.are.equal("underscore", bookmark_mod.show_drawer_only)
        assert.are.equal(1, #bm_menu.item_table)
        assert.are.equal("underscore", bm_menu.item_table[1].drawer)
        local bm_subtitle = bm_menu.title_bar.subtitle_widget
            and bm_menu.title_bar.subtitle_widget.text
          or bm_menu.subtitle
        assert.are.equal(
          gettext("Highlight style:") .. " " .. gettext("Underline"):lower(),
          bm_subtitle
        )
      end
    )

    it(
      "should handle onSearchBookmark from open bookmark list and main menu",
      function()
        local orig_annotations = bookmark_mod.ui.annotation.annotations
        local orig_showWidget = bookmark_mod.showWidget
        local captured_widgets = {}

        local ann_bookmark = {
          datetime = "2026-10-01 10:00:00",
          page = "/1/4/2/1:0",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:0",
          text = "Bookmark item",
          text_orig = "Bookmark item",
        }
        local ann_highlight = {
          datetime = "2026-10-01 10:01:00",
          page = "/1/4/2/1:10",
          pos0 = "/1/4/2/1:10",
          pos1 = "/1/4/2/1:20",
          text = "Highlight item",
          text_orig = "Highlight item",
          drawer = "lighten",
        }
        local ann_note = {
          datetime = "2026-10-01 10:02:00",
          page = "/1/4/2/1:20",
          pos0 = "/1/4/2/1:20",
          pos1 = "/1/4/2/1:30",
          text = "Note item",
          text_orig = "Note item",
          drawer = "lighten",
          note = "My note",
        }
        bookmark_mod.ui.annotation.annotations = {
          ann_bookmark,
          ann_highlight,
          ann_note,
        }

        finally(function()
          bookmark_mod.ui.annotation.annotations = orig_annotations
          bookmark_mod.showWidget = orig_showWidget
          if bookmark_mod.bookmark_menu then
            UIManager:close(bookmark_mod.bookmark_menu)
            bookmark_mod.bookmark_menu = nil
          end
          bookmark_mod.match_table = nil
          bookmark_mod.show_edited_only = nil
          bookmark_mod.show_drawer_only = nil
          while #UIManager._window_stack > 1 do
            local top_w =
              UIManager._window_stack[#UIManager._window_stack].widget
            if top_w ~= readerui then
              UIManager:close(top_w)
            else
              break
            end
          end
        end)

        bookmark_mod.showWidget = function(self, w, ...)
          table.insert(captured_widgets, w)
          return orig_showWidget(self, w, ...)
        end

        local gettext = require("gettext")
        -- Case A: when bookmark_mod.bookmark_menu is open
        bookmark_mod:onShowBookmark()
        assert.is_not_nil(bookmark_mod.bookmark_menu)

        bookmark_mod:onSearchBookmark()
        local input_dialog = captured_widgets[#captured_widgets]
        assert.is_not_nil(input_dialog)

        local check_button_case
        for _, wrap in ipairs(input_dialog._added_widgets or {}) do
          local w = wrap[1] or wrap
          if w.text == " " .. gettext("Case sensitive") then
            check_button_case = w
            break
          end
        end
        assert.is_not_nil(check_button_case)
        assert.is_false(check_button_case.checked)

        input_dialog.getInputText = function()
          return "NOTE"
        end

        local search_btn
        for _, row in ipairs(input_dialog.buttons) do
          for _, b in ipairs(row) do
            if b.text == gettext("Search") then
              search_btn = b
              break
            end
          end
        end
        assert.is_not_nil(search_btn)
        search_btn.callback()

        assert.are.equal("note", bookmark_mod.match_table.search_str)
        local bm_subtitle = bookmark_mod.bookmark_menu[1].title_bar.subtitle_widget
            and bookmark_mod.bookmark_menu[1].title_bar.subtitle_widget.text
          or bookmark_mod.bookmark_menu[1].subtitle
        assert.are.equal(Util.template(gettext("Query: %1"), "note"), bm_subtitle)
        assert.are.equal(1, #bookmark_mod.bookmark_menu[1].item_table)
        assert.are.equal(
          "note",
          bookmark_mod.bookmark_menu[1].item_table[1].type
        )
        assert.are.equal(
          "My note",
          bookmark_mod.bookmark_menu[1].item_table[1].note
        )

        -- Case B: when bookmark_mod.bookmark_menu == nil
        UIManager:close(bookmark_mod.bookmark_menu)
        bookmark_mod.bookmark_menu = nil
        bookmark_mod.match_table = nil

        bookmark_mod:onSearchBookmark()
        local input_dialog_b = captured_widgets[#captured_widgets]
        assert.is_not_nil(input_dialog_b)

        local check_button_case_b
        for _, wrap in ipairs(input_dialog_b._added_widgets or {}) do
          local w = wrap[1] or wrap
          if w.text == " " .. gettext("Case sensitive") then
            check_button_case_b = w
            break
          end
        end
        assert.is_not_nil(check_button_case_b)
        check_button_case_b.checked = true

        input_dialog_b.getInputText = function()
          return "Note"
        end

        local search_btn_b
        for _, row in ipairs(input_dialog_b.buttons) do
          for _, b in ipairs(row) do
            if b.text == gettext("Search") then
              search_btn_b = b
              break
            end
          end
        end
        assert.is_not_nil(search_btn_b)
        search_btn_b.callback()

        assert.is_not_nil(bookmark_mod.bookmark_menu)
        assert.are.equal("Note", bookmark_mod.match_table.search_str)
        assert.is_true(bookmark_mod.match_table.case_sensitive)
        local bm_subtitle_b = bookmark_mod.bookmark_menu[1].title_bar.subtitle_widget
            and bookmark_mod.bookmark_menu[1].title_bar.subtitle_widget.text
          or bookmark_mod.bookmark_menu[1].subtitle
        assert.are.equal(
          Util.template(gettext("Query: %1"), "Note"),
          bm_subtitle_b
        )
      end
    )

    it(
      "should edit notes and highlighted text from bookmark_menu and update items",
      function()
        local orig_annotations = bookmark_mod.ui.annotation.annotations
        local orig_showWidget = bookmark_mod.showWidget
        local orig_broadcast = UIManager.broadcastEvent
        local orig_getTextFromXPointers = readerui.document.getTextFromXPointers

        local ann = {
          datetime = "2026-10-01 10:00:00",
          page = "/1/4/2/1:0",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:10",
          text = "Initial highlight text",
          drawer = "lighten",
        }
        bookmark_mod.ui.annotation.annotations = { ann }

        local broadcast_events = {}
        local last_dialog

        finally(function()
          bookmark_mod.ui.annotation.annotations = orig_annotations
          bookmark_mod.showWidget = orig_showWidget
          UIManager.broadcastEvent = orig_broadcast
          readerui.document.getTextFromXPointers = orig_getTextFromXPointers
          if bookmark_mod.bookmark_menu then
            UIManager:close(bookmark_mod.bookmark_menu)
            bookmark_mod.bookmark_menu = nil
          end
          bookmark_mod.match_table = nil
          bookmark_mod.show_edited_only = nil
          bookmark_mod.show_drawer_only = nil
          while #UIManager._window_stack > 1 do
            local top_w =
              UIManager._window_stack[#UIManager._window_stack].widget
            if top_w ~= readerui then
              UIManager:close(top_w)
            else
              break
            end
          end
        end)

        UIManager.broadcastEvent = function(self, event, ...)
          table.insert(broadcast_events, event)
          return orig_broadcast(self, event, ...)
        end

        bookmark_mod.showWidget = function(self, w, ...)
          last_dialog = w
          return orig_showWidget(self, w, ...)
        end

        bookmark_mod:onShowBookmark()
        assert.is_not_nil(bookmark_mod.bookmark_menu)
        local item = bookmark_mod.bookmark_menu[1].item_table[1]
        assert.are.equal("highlight", item.type)

        local gettext = require("gettext")
        -- 1. setBookmarkNote saving "Added note"
        broadcast_events = {}
        local cb_called = false
        bookmark_mod:setBookmarkNote(item, false, nil, function()
          cb_called = true
        end)
        assert.is_not_nil(last_dialog)
        last_dialog.getInputText = function()
          return "Added note"
        end
        local save_btn
        for _, row in ipairs(last_dialog.buttons) do
          for _, b in ipairs(row) do
            if b.text == gettext("Save") then
              save_btn = b
              break
            end
          end
        end
        assert.is_not_nil(save_btn)
        save_btn.callback()

        assert.is_true(cb_called)
        assert.are.equal("note", item.type)
        assert.are.equal("Added note", item.note)
        assert.is_not_nil(item.datetime_updated)
        assert.are.equal(item.datetime_updated, ann.datetime_updated)

        local found_broadcast = false
        for _, ev in ipairs(broadcast_events) do
          if
            type(ev) == "table"
            and ev.handler == "onAnnotationsModified"
            and ev.args
            and ev.args[1]
          then
            local arg = ev.args[1]
            if arg.nb_highlights_added == -1 and arg.nb_notes_added == 1 then
              found_broadcast = true
              break
            end
          end
        end
        assert.is_true(found_broadcast)

        -- 2. editHighlightedText saving "Custom text"
        last_dialog = nil
        cb_called = false
        bookmark_mod:editHighlightedText(item, function()
          cb_called = true
        end)
        assert.is_not_nil(last_dialog)
        last_dialog.getInputText = function()
          return "Custom text"
        end
        save_btn = nil
        for _, row in ipairs(last_dialog.buttons) do
          for _, b in ipairs(row) do
            if b.text == gettext("Save") then
              save_btn = b
              break
            end
          end
        end
        assert.is_not_nil(save_btn)
        save_btn.callback()

        assert.is_true(cb_called)
        assert.are.equal("Custom text", item.text_orig)
        assert.is_true(item.text_edited)
        assert.are.equal("Custom text", ann.text)
        assert.is_true(ann.text_edited)

        -- 3. setHighlightedText resetting text to document:getTextFromXPointers
        readerui.document.getTextFromXPointers = function(self, p0, p1)
          assert.are.equal(ann.pos0, p0)
          assert.are.equal(ann.pos1, p1)
          return "Reset text from document"
        end

        cb_called = false
        bookmark_mod:setHighlightedText(item, nil, function()
          cb_called = true
        end)
        assert.is_true(cb_called)
        assert.is_nil(item.text_edited)
        assert.are.equal("Reset text from document", item.text_orig)
        assert.is_nil(ann.text_edited)
        assert.are.equal("Reset text from document", ann.text)
      end
    )

    it(
      "asserts index is not nil in removeItemByIndex and preserves annotations",
      function()
        local bookmark_mod = readerui.bookmark
        local orig_annotations = bookmark_mod.ui.annotation.annotations
        local item1 = { text = "First", page = 1 }
        local item2 = { text = "Second", page = 2 }
        bookmark_mod.ui.annotation.annotations = { item1, item2 }

        assert.has_error(function()
          bookmark_mod:removeItemByIndex(nil)
        end)
        assert.are.equal(2, #bookmark_mod.ui.annotation.annotations)
        assert.are.equal(
          "First",
          bookmark_mod.ui.annotation.annotations[1].text
        )
        assert.are.equal(
          "Second",
          bookmark_mod.ui.annotation.annotations[2].text
        )

        bookmark_mod.ui.annotation.annotations = orig_annotations
      end
    )

    it(
      "saves bookmark notes directly via saveBookmarkNote with AnnotationsModified counters",
      function()
        local bookmark_mod = readerui.bookmark
        local orig_annotations = bookmark_mod.ui.annotation.annotations
        local orig_broadcast = UIManager.broadcastEvent

        local ann = {
          page = readerui.document:getPageXPointer(5),
          text = "Passage",
          drawer = "lighten",
          datetime = "2026-11-28 10:00:00",
        }
        local item = {
          text = "Passage",
          text_orig = "Passage",
          type = "highlight",
          page = ann.page,
          datetime = ann.datetime,
        }
        bookmark_mod.ui.annotation.annotations = { ann }

        local mod_events = {}
        UIManager.broadcastEvent = function(self_u, ev)
          if
            type(ev) == "table"
            and ev.handler == "onAnnotationsModified"
            and ev.args
          then
            table.insert(mod_events, ev.args[1])
          end
          return orig_broadcast(self_u, ev)
        end

        local ok, err = pcall(function()
          -- 1. highlight -> note
          assert.is_true(bookmark_mod:saveBookmarkNote(1, "First note", item))
          assert.are.equal("First note", ann.note)
          assert.is_not_nil(ann.datetime_updated)
          assert.are.equal("First note", item.note)
          assert.are.equal("note", item.type)
          assert.are.equal(ann.datetime_updated, item.datetime_updated)
          assert.are.equal(1, #mod_events)
          assert.are.equal(-1, mod_events[1].nb_highlights_added)
          assert.are.equal(1, mod_events[1].nb_notes_added)

          -- 2. no-op save
          assert.is_false(bookmark_mod:saveBookmarkNote(1, "First note"))
          assert.are.equal(1, #mod_events)

          -- 3. note -> note
          assert.is_true(bookmark_mod:saveBookmarkNote(1, "Updated note"))
          assert.are.equal("Updated note", ann.note)
          assert.are.equal(2, #mod_events)
          assert.is_nil(mod_events[2].nb_highlights_added)
          assert.is_nil(mod_events[2].nb_notes_added)

          -- 4. note -> highlight via empty string
          assert.is_true(bookmark_mod:saveBookmarkNote(1, ""))
          assert.is_nil(ann.note)
          assert.are.equal(3, #mod_events)
          assert.are.equal(1, mod_events[3].nb_highlights_added)
          assert.are.equal(-1, mod_events[3].nb_notes_added)

          -- 5. out-of-range index asserts
          assert.has_error(function()
            bookmark_mod:saveBookmarkNote(99, "bad")
          end)

          -- 6. combineNote formatting rule
          assert.are.equal(
            "New note",
            bookmark_mod.combineNote(nil, "New note")
          )
          assert.are.equal("New note", bookmark_mod.combineNote("", "New note"))
          assert.are.equal(
            "Old note\n\nNew note",
            bookmark_mod.combineNote("Old note", "New note")
          )
        end)

        UIManager.broadcastEvent = orig_broadcast
        bookmark_mod.ui.annotation.annotations = orig_annotations
        assert.is_true(ok, err)
      end
    )

    it(
      "removes annotation before broadcasting AnnotationsModified and emits it for plain bookmarks",
      function()
        local bookmark_mod = readerui.bookmark
        local orig_annotations = bookmark_mod.ui.annotation.annotations
        local orig_broadcast = UIManager.broadcastEvent
        finally(function()
          UIManager.broadcastEvent = orig_broadcast
          bookmark_mod.ui.annotation.annotations = orig_annotations
        end)

        local bookmark = { page = 1 }
        local highlight = { page = 2, drawer = "lighten" }
        local note = { page = 3, drawer = "lighten", note = "Note" }
        bookmark_mod.ui.annotation.annotations = { bookmark, highlight, note }

        local seen = {}
        UIManager.broadcastEvent = function(self_u, ev)
          if type(ev) == "table" and ev.handler == "onAnnotationsModified" then
            table.insert(seen, {
              count = bookmark_mod.ui.annotation:getNumberOfAnnotations(),
              payload = ev.args[1],
            })
          end
          return orig_broadcast(self_u, ev)
        end

        bookmark_mod:removeItemByIndex(3)
        bookmark_mod:removeItemByIndex(2)
        bookmark_mod:removeItemByIndex(1)

        assert.are.equal(0, bookmark_mod.ui.annotation:getNumberOfAnnotations())
        assert.are.same({
          { count = 2, payload = { note, nb_notes_added = -1 } },
          { count = 1, payload = { highlight, nb_highlights_added = -1 } },
          { count = 0, payload = { bookmark } },
        }, seen)
      end
    )

    it(
      "scales default bookmarks_items_per_page dynamically and clears back to nil on reset",
      function()
        local Menu = require("ui/widget/menu")
        local bookmark_mod = readerui.bookmark
        local orig_w = Screen.getWidth
        local orig_h = Screen.getHeight
        local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
        local orig_showWidget = bookmark_mod.showWidget
        local orig_ipp = G_reader_settings:read("items_per_page")
        local orig_ifs = G_reader_settings:read("items_font_size")
        local orig_bm_ipp = G_reader_settings:read("bookmarks_items_per_page")
        local orig_bm_fs = G_reader_settings:read("bookmarks_items_font_size")
        local shown_widget
        finally(function()
          bookmark_mod.showWidget = orig_showWidget
          Screen.getWidth = orig_w
          Screen.getHeight = orig_h
          Screen:setDPI(orig_dpi)
          G_reader_settings:save("items_per_page", orig_ipp)
          G_reader_settings:save("items_font_size", orig_ifs)
          G_reader_settings:save("bookmarks_items_per_page", orig_bm_ipp)
          G_reader_settings:save("bookmarks_items_font_size", orig_bm_fs)
        end)

        Screen:setDPI(160)
        Screen.getWidth = function()
          return 1200
        end
        Screen.getHeight = function()
          return 1600
        end
        G_reader_settings:delete("items_per_page")
        G_reader_settings:delete("items_font_size")
        G_reader_settings:delete("bookmarks_items_per_page")
        G_reader_settings:delete("bookmarks_items_font_size")

        local menu_items = {}
        bookmark_mod:addToMainMenu(menu_items)
        local bm_sub = menu_items.bookmarks_settings.sub_item_table
        local dummy_menu = { updateItems = function() end }
        bookmark_mod.showWidget = function(_self, w)
          shown_widget = w
        end

        bm_sub[2].callback(dummy_menu)
        assert.is_table(shown_widget)
        assert.are.equal(#Menu.ITEM_SHORTCUTS, shown_widget.value_max)
        assert.are.equal(28, shown_widget.default_value)
        assert.are.equal(28, shown_widget.value)

        shown_widget.callback({ value = 25 })
        assert.are.equal(
          25,
          G_reader_settings:readInt("bookmarks_items_per_page")
        )
        shown_widget.callback({ value = 28 })
        assert.is_false(G_reader_settings:has("bookmarks_items_per_page"))

        -- Preserves items_per_page fallback as SpinWidget default and clears to nil
        G_reader_settings:save("items_per_page", 20)
        bm_sub[2].callback(dummy_menu)
        assert.are.equal(20, shown_widget.default_value)
        assert.are.equal(20, shown_widget.value)
        shown_widget.callback({ value = 25 })
        assert.are.equal(
          25,
          G_reader_settings:readInt("bookmarks_items_per_page")
        )
        shown_widget.callback({ value = 20 })
        assert.is_false(G_reader_settings:has("bookmarks_items_per_page"))

        -- Font size default stays normalized on tall screens and shares items_font_size fallback
        G_reader_settings:delete("items_per_page")
        bm_sub[3].callback(dummy_menu)
        assert.are.equal(19, shown_widget.default_value)

        G_reader_settings:save("items_font_size", 22)
        bm_sub[3].callback(dummy_menu)
        assert.are.equal(22, shown_widget.default_value)
        assert.are.equal(22, shown_widget.value)
        shown_widget.callback({ value = 25 })
        assert.are.equal(
          25,
          G_reader_settings:readInt("bookmarks_items_font_size")
        )
        shown_widget.callback({ value = 22 })
        assert.is_false(G_reader_settings:has("bookmarks_items_font_size"))
      end
    )
  end)
end)
