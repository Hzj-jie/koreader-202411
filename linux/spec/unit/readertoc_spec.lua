describe("Readertoc module", function()
  local DocumentRegistry, ReaderUI, Screen, DEBUG
  local readerui, toc, toc_max_depth, title

  setup(function()
    require("commonrequire")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    DEBUG = require("dbg")

    local DataStorage = require("datastorage")
    local sample_epub = DataStorage:getDataDir() .. "/readertoc_juliet.epub"
    require("ffi/util").copyFile(
      "spec/front/unit/data/juliet.epub",
      sample_epub
    )

    -- Clear settings from previous tests
    local DocSettings = require("docsettings")
    local doc_settings = DocSettings:open(sample_epub)
    doc_settings:close()
    doc_settings:purge()

    readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    -- reset book to first page
    readerui.rolling:onGotoPage(0)
    toc = readerui.toc
  end)

  teardown(function()
    if readerui then
      readerui:onExit()
    end
    local sample_epub = require("datastorage"):getDataDir()
      .. "/readertoc_juliet.epub"
    require("docsettings"):open(sample_epub):purge()
    os.remove(sample_epub)
  end)

  it("should get max toc depth", function()
    toc_max_depth = toc:getMaxDepth()
    assert.are.same(2, toc_max_depth)
  end)
  it("should get toc title from page", function()
    title = toc:getTocTitleByPage(60)
    DEBUG("toc", toc.toc)
    assert.is.equal("SCENE V. A hall in Capulet's house.", title)
    title = toc:getTocTitleByPage(187)
    assert.is.equal("SCENE I. Friar Laurence's cell.", title)
  end)
  describe("getTocTicks API", function()
    local ticks_level_1 = nil
    it("should get ticks of level 1", function()
      ticks_level_1 = toc:getTocTicks(1)
      assert.are.same(7, #ticks_level_1)
    end)
    local ticks_level_2 = nil
    it("should get ticks of level 2", function()
      ticks_level_2 = toc:getTocTicks(2)
      assert.are.same(26, #ticks_level_2)
    end)
    local ticks_level_m1 = nil
    it("should get ticks of level -1", function()
      ticks_level_m1 = toc:getTocTicks(-1)
      assert.are.same(26, #ticks_level_m1)
    end)
    it("should get the same ticks of level -1 and level 2", function()
      if toc_max_depth == 2 then
        assert.are.same(ticks_level_2, ticks_level_m1)
      end
    end)
    local ticks_level_flat = nil
    it("should get all ticks (flattened)", function()
      ticks_level_flat = toc:getTocTicksFlattened()
      assert.are.same(28, #ticks_level_flat)
    end)
  end)
  it("should get page of next chapter", function()
    assert.truthy(toc:getNextChapter(10) > 10)
    assert.truthy(toc:getNextChapter(100) > 100)
    assert.are.same(nil, toc:getNextChapter(290))
  end)
  it("should get page of previous chapter", function()
    assert.truthy(toc:getPreviousChapter(10) < 10)
    assert.truthy(toc:getPreviousChapter(100) < 100)
    assert.truthy(toc:getPreviousChapter(200) < 200)
  end)
  it("should get page left of chapter", function()
    assert.truthy(toc:getChapterPagesLeft(10) > 10)
    assert.truthy(toc:getChapterPagesLeft(95) > 10)
    -- assert.are.same(nil, toc:getChapterPagesLeft(290))
    -- Previous line somehow fails, but not if written this way:
    local pagesleft = toc:getChapterPagesLeft(290)
    assert.are.same(nil, pagesleft)
  end)
  it("should get page done of chapter", function()
    assert.truthy(toc:getChapterPagesDone(11) < 5)
    assert.truthy(toc:getChapterPagesDone(88) < 5)
    assert.truthy(toc:getChapterPagesDone(290) > 10)
  end)
  describe("collasible TOC", function()
    it("should collapse the secondary toc nodes by default", function()
      toc:onShowToc()
      assert.are.same(7, #toc.collapsed_toc)
    end)
    it("should not expand toc nodes that have no child nodes", function()
      toc:expandToc(2)
      assert.are.same(7, #toc.collapsed_toc)
    end)
    it("should expand toc nodes that have child nodes", function()
      toc:expandToc(3)
      assert.are.same(13, #toc.collapsed_toc)
      toc:expandToc(18)
      assert.are.same(18, #toc.collapsed_toc)
    end)
    it("should collapse toc nodes that have been expanded", function()
      toc:collapseToc(3)
      assert.are.same(12, #toc.collapsed_toc)
      toc:collapseToc(18)
      assert.are.same(7, #toc.collapsed_toc)

      --- @note: Delay the teardown 'til the last test, because of course the tests rely on incremental state changes across tests...
      readerui:onExit()
      readerui:onClose()
    end)
  end)

  describe("safe nil TOC behavior", function()
    it("should safely handle document returning nil TOC", function()
      local ReaderToc = require("apps/reader/modules/readertoc")
      local sample_epub = "spec/front/unit/data/leaves.epub"

      -- Open standard document
      local doc = DocumentRegistry:openDocument(sample_epub)
      -- Mock getToc to return nil explicitly
      doc.getToc = function()
        return nil
      end

      -- Instantiate a safe mock of ReaderUI context
      local mock_readerui = {
        dialog = {},
        view = {},
        document = doc,
        doc_settings = require("docsettings"):open(sample_epub),
        menu = {
          registerToMainMenu = function() end,
        },
        registerModule = function() end,
      }

      -- Instantiate ReaderToc with our mock context
      local readertoc = ReaderToc:new({
        dialog = mock_readerui.dialog,
        view = mock_readerui.view,
        ui = mock_readerui,
      })

      -- Trigger full fillToc load path
      readertoc:fillToc()

      -- Verify toc is initialized as a safe empty table instead of remaining nil
      assert.is_table(readertoc.toc)
      assert.are.equal(#readertoc.toc, 0)

      -- Verify downstream methods do not crash on empty TOC
      local depth = readertoc:getMaxDepth()
      assert.are.equal(depth, 0)

      local index = readertoc:getTocIndexByPage(1)
      assert.is_nil(index)

      local safe_title = readertoc:getTocTitleByPage(1)
      assert.are.equal(safe_title, "")
      local menu_items = {}
      readertoc:addToMainMenu(menu_items)
      assert.is_nil(menu_items.table_of_contents)

      -- Cleanup
      doc:close()
    end)

    it(
      "should dynamically register table_of_contents menu if a manual/handmade TOC is added",
      function()
        local ReaderToc = require("apps/reader/modules/readertoc")
        local sample_epub = "spec/front/unit/data/leaves.epub"

        local doc = DocumentRegistry:openDocument(sample_epub)
        -- Mock getToc to return nil initially (simulating no native TOC)
        local current_toc = nil
        doc.getToc = function()
          return current_toc
        end

        local mock_readerui = {
          dialog = {},
          view = {},
          document = doc,
          doc_settings = require("docsettings"):open(sample_epub),
          menu = {
            registerToMainMenu = function() end,
          },
          registerModule = function() end,
        }

        local readertoc = ReaderToc:new({
          dialog = mock_readerui.dialog,
          view = mock_readerui.view,
          ui = mock_readerui,
        })

        -- 1. Verify table_of_contents is nil initially
        local menu_items = {}
        readertoc:addToMainMenu(menu_items)
        assert.is_nil(menu_items.table_of_contents)

        -- 2. Simulate user adding a handmade TOC
        readertoc:resetToc()
        current_toc = {
          { title = "Custom Chapter 1", page = 5, depth = 1 },
        }

        -- Re-add to menu
        menu_items = {}
        readertoc:addToMainMenu(menu_items)
        assert.is_not_nil(menu_items.table_of_contents)

        -- 3. Simulate user clearing handmade TOC
        readertoc:resetToc()
        current_toc = {}
        menu_items = {}
        readertoc:addToMainMenu(menu_items)
        assert.is_nil(menu_items.table_of_contents)

        doc:close()
      end
    )
  end)

  describe("cleanUpTocTitle", function()
    it(
      "should strip carriage returns and replace empty titles when requested",
      function()
        assert.are.equal(
          "Chapter 1",
          toc:cleanUpTocTitle("Chapter 1\13", false)
        )
        assert.are.equal("\u{2013}", toc:cleanUpTocTitle("   \13", true))
        assert.are.equal("   ", toc:cleanUpTocTitle("   ", false))
      end
    )
  end)

  describe("getFullTocTitleByPage", function()
    it(
      "should return ancestor headings for page-based TOCs with later shallower entries on the same page",
      function()
        local ReaderToc = require("apps/reader/modules/readertoc")
        local doc =
          DocumentRegistry:openDocument("spec/front/unit/data/djvu3spec.djvu")
        local djvu_toc = ReaderToc:new({
          ui = {
            document = doc,
            doc_settings = require("docsettings"):open(
              "spec/front/unit/data/djvu3spec.djvu"
            ),
            menu = { registerToMainMenu = function() end },
          },
        })
        assert.are.same({
          "3 Overview",
          "3.2 DjVu Documents",
          "3.2.2 Indirect multi-page documents",
        }, djvu_toc:getFullTocTitleByPage(3))
        doc:close()
      end
    )

    it(
      "should respect ignored intermediate TOC levels without leaking earlier siblings",
      function()
        local ReaderToc = require("apps/reader/modules/readertoc")
        local sample_toc = {
          { title = "Part 1", page = 2, depth = 1 },
          { title = "Section 1.1", page = 3, depth = 2 },
          { title = "Sub 1.1.1", page = 3, depth = 3 },
          { title = "Section 1.2", page = 4, depth = 2 },
          { title = "Sub 1.2.1", page = 5, depth = 3 },
          { title = "Section 1.3", page = 7, depth = 2 },
          { title = "Deep 1.3.x", page = 8, depth = 4 },
        }
        local test_toc = ReaderToc:new({
          ui = {
            document = {
              canHaveAlternativeToc = function()
                return false
              end,
              getToc = function()
                return sample_toc
              end,
              getPageCount = function()
                return 10
              end,
            },
            menu = { registerToMainMenu = function() end },
          },
        })
        test_toc.toc_chapter_title_bind_to_ticks = true
        test_toc.toc_ticks_ignored_levels = { [2] = true }

        assert.are.same(
          { "Part 1", "Sub 1.2.1" },
          test_toc:getFullTocTitleByPage(5)
        )
        assert.are.same(
          { "Part 1", "Deep 1.3.x" },
          test_toc:getFullTocTitleByPage(8)
        )
        assert.are.same(
          { "Part 1", "Sub 1.1.1" },
          test_toc:getFullTocTitleByPage(4)
        )
        assert.are.same({ [2] = true }, test_toc.toc_ticks_ignored_levels)
        assert.is_true(test_toc.toc_chapter_title_bind_to_ticks)

        test_toc.toc_chapter_title_bind_to_ticks = false
        assert.are.same(
          { "Part 1", "Section 1.2", "Sub 1.2.1" },
          test_toc:getFullTocTitleByPage(5)
        )

        test_toc.toc_chapter_title_bind_to_ticks = true
        test_toc.toc_ticks_ignored_levels = { [3] = true }
        assert.are.same(
          { "Part 1", "Section 1.2" },
          test_toc:getFullTocTitleByPage(5)
        )
        assert.are.same({}, test_toc:getFullTocTitleByPage(1))
      end
    )
  end)

  describe("getTitle", function()
    it(
      "should return standard and formatted titles depending on TOC state",
      function()
        local ReaderToc = require("apps/reader/modules/readertoc")
        local mock_ui = {
          handmade = {
            isHandmadeTocEnabled = function()
              return false
            end,
            custom_toc_symbol = "[H]",
          },
          document = {
            isTocAlternativeToc = function()
              return false
            end,
          },
          menu = { registerToMainMenu = function() end },
        }
        local test_toc = ReaderToc:new({ ui = mock_ui })
        assert.are.equal("Table of contents", test_toc:getTitle())

        mock_ui.handmade.isHandmadeTocEnabled = function()
          return true
        end
        assert.is_not_nil(test_toc:getTitle():find("[H]", 1, true))

        mock_ui.handmade.isHandmadeTocEnabled = function()
          return false
        end
        mock_ui.document.isTocAlternativeToc = function()
          return true
        end
        assert.is_not_nil(
          test_toc:getTitle():find(test_toc.alt_toc_symbol, 1, true)
        )
      end
    )
  end)

  describe("settings management", function()
    it("should read and save TOC settings", function()
      local LuaSettings = require("luasettings")
      local mock_config = LuaSettings:extend({
        data = {
          toc_ticks_ignored_levels = { [2] = true },
          toc_chapter_navigation_bind_to_ticks = true,
          toc_chapter_title_bind_to_ticks = false,
        },
      })
      toc:onReadSettings(mock_config)
      assert.is_true(toc.toc_ticks_ignored_levels[2])
      assert.is_true(toc.toc_chapter_navigation_bind_to_ticks)
      assert.is_false(toc.toc_chapter_title_bind_to_ticks)

      local saved = {}
      local orig_save = toc.ui.doc_settings.save
      finally(function()
        toc.ui.doc_settings.save = orig_save
      end)
      toc.ui.doc_settings.save = function(self, key, val)
        saved[key] = val
      end
      toc:onSaveSettings()
      assert.is_true(saved.toc_chapter_navigation_bind_to_ticks)
      assert.is_false(saved.toc_chapter_title_bind_to_ticks)

      toc:onReadSettings(LuaSettings:extend({
        data = {
          toc_chapter_navigation_bind_to_ticks = "bad",
          toc_chapter_title_bind_to_ticks = 123,
        },
      }))
      assert.is_nil(toc.toc_chapter_navigation_bind_to_ticks)
      assert.is_nil(toc.toc_chapter_title_bind_to_ticks)
    end)
  end)

  describe("validateAndFixToc", function()
    it("should fix bogus TOC items with out-of-order page numbers", function()
      local ReaderToc = require("apps/reader/modules/readertoc")
      local mock_doc = {
        getToc = function()
          return {
            { title = "Sec 1", page = 10, depth = 1 },
            { title = "Sec 2", page = 5, depth = 1 },
            { title = "Sec 3", page = 15, depth = 1 },
          }
        end,
        getPageFlow = function()
          return 0
        end,
        canHaveAlternativeToc = function()
          return false
        end,
      }
      local LuaSettings = require("luasettings")
      local mock_ui = {
        document = mock_doc,
        doc_settings = LuaSettings:extend({ data = {} }),
        menu = { registerToMainMenu = function() end },
      }
      local test_toc = ReaderToc:new({ ui = mock_ui })
      test_toc:fillToc()
      assert.are.equal(1, test_toc.toc[1].page)
      assert.are.equal(10, test_toc.toc[1].orig_page)
      assert.are.equal(5, test_toc.toc[2].page)
    end)
  end)

  describe("completeTocWithChapterLengths", function()
    it("should calculate chapter lengths based on page differences", function()
      local ReaderToc = require("apps/reader/modules/readertoc")
      local mock_doc = {
        getToc = function()
          return {
            { title = "Ch 1", page = 1, depth = 1 },
            { title = "Ch 2", page = 10, depth = 1 },
          }
        end,
        getPageCount = function()
          return 25
        end,
        getPageFlow = function()
          return 0
        end,
        canHaveAlternativeToc = function()
          return false
        end,
      }
      local LuaSettings = require("luasettings")
      local mock_ui = {
        document = mock_doc,
        doc_settings = LuaSettings:extend({ data = {} }),
        menu = { registerToMainMenu = function() end },
      }
      local test_toc = ReaderToc:new({ ui = mock_ui })
      test_toc:fillToc()
      test_toc:completeTocWithChapterLengths()
      assert.are.equal(9, test_toc.toc[1].chapter_length)
      assert.are.equal(15, test_toc.toc[2].chapter_length)
    end)
  end)

  describe("chapter title and navigation helpers", function()
    local helper_readerui, helper_toc
    local sample_epub = "spec/front/unit/data/juliet.epub"

    before_each(function()
      helper_readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      helper_toc = helper_readerui.toc
    end)

    after_each(function()
      if helper_readerui then
        helper_readerui:onExit()
        helper_readerui:onClose()
      end
    end)

    it("should get full chapter title hierarchy and helper statuses", function()
      local titles = helper_toc:getFullTocTitleByPage(60)
      assert.is_table(titles)
      assert.is_true(#titles > 0)

      helper_toc:onPageUpdate(60)
      assert.are.equal(60, helper_toc.pageno)
      assert.is_string(helper_toc:getTocTitleOfCurrentPage())

      helper_toc:onPosUpdate(nil, 65)
      assert.are.equal(65, helper_toc.pageno)

      assert.is_boolean(helper_toc:isChapterStart(10))
      assert.is_boolean(helper_toc:isChapterEnd(10))

      assert.is_number(helper_toc:getChapterPageCount(10))

      assert.is_true(helper_toc:onUpdateToc())
      assert.is_table(helper_toc.toc)
    end)

    it("should exercise all main menu TOC items and submenus", function()
      local UIManager = require("ui/uimanager")
      local menu_items = {}
      helper_toc:addToMainMenu(menu_items)

      assert.is_table(menu_items.table_of_contents)
      assert.is_string(menu_items.table_of_contents.text_func())

      -- Alternative TOC item
      if menu_items.toc_alt_toc then
        local alt = menu_items.toc_alt_toc
        if alt.help_text_func then
          alt.help_text_func()
        end
        if alt.enabled_func then
          alt.enabled_func()
        end
        if alt.checked_func then
          alt.checked_func()
        end
        if alt.callback then
          local dummy_menu = { closeMenu = function() end }
          -- Toggle on
          alt.callback(dummy_menu)
          local top = UIManager._window_stack[#UIManager._window_stack]
          if top and top.widget and top.widget ~= helper_readerui then
            if top.widget.ok_callback then
              top.widget.ok_callback()
            end
            UIManager:close(top.widget)
          end
          -- Toggle off
          alt.callback(dummy_menu)
          top = UIManager._window_stack[#UIManager._window_stack]
          if top and top.widget and top.widget ~= helper_readerui then
            if top.widget.ok_callback then
              top.widget.ok_callback()
            end
            UIManager:close(top.widget)
          end
        end
      end

      -- TOC ticks level ignore
      if menu_items.toc_ticks_level_ignore then
        local ti = menu_items.toc_ticks_level_ignore
        if ti.text_func then
          ti.text_func()
        end
        if ti.enabled_func then
          ti.enabled_func()
        end
        if ti.sub_item_table_func then
          local sub_items = ti.sub_item_table_func()
          assert.is_table(sub_items)
          for _, item in ipairs(sub_items) do
            if item.text_func then
              item.text_func()
            end
            if item.checked_func then
              item.checked_func()
            end
            if item.enabled_func then
              item.enabled_func()
            end
            if item.callback then
              item.callback()
            end
          end
        end
      end

      -- Spin widgets (entries per page, font size)
      if
        menu_items.toc_items_per_page and menu_items.toc_items_per_page.callback
      then
        menu_items.toc_items_per_page.callback()
        local top = UIManager._window_stack[#UIManager._window_stack]
        if top and top.widget and top.widget ~= helper_readerui then
          if top.widget.callback then
            top.widget.callback({ value = 16 })
          end
          UIManager:close(top.widget)
        end
      end

      if
        menu_items.toc_items_font_size
        and menu_items.toc_items_font_size.callback
      then
        menu_items.toc_items_font_size.callback()
        local top = UIManager._window_stack[#UIManager._window_stack]
        if top and top.widget and top.widget ~= helper_readerui then
          if top.widget.callback then
            top.widget.callback({ value = 22 })
          end
          UIManager:close(top.widget)
        end
      end

      -- Options toggles
      if menu_items.toc_items_show_chapter_length then
        if menu_items.toc_items_show_chapter_length.checked_func then
          menu_items.toc_items_show_chapter_length.checked_func()
        end
        if menu_items.toc_items_show_chapter_length.callback then
          menu_items.toc_items_show_chapter_length.callback()
        end
      end

      if menu_items.toc_items_with_dots then
        if menu_items.toc_items_with_dots.checked_func then
          menu_items.toc_items_with_dots.checked_func()
        end
        if menu_items.toc_items_with_dots.callback then
          menu_items.toc_items_with_dots.callback()
        end
      end
    end)

    it("should exercise onShowToc item selection and hold actions", function()
      local UIManager = require("ui/uimanager")
      helper_toc:onShowToc()
      local menu = helper_toc.toc_menu
      assert.is_not_nil(menu)

      -- Exercise onMenuSelect state toggle
      if menu and menu.item_table and #menu.item_table > 0 then
        local first_item = menu.item_table[1]
        -- Tap on left side to toggle expand/collapse state if state exists
        if first_item.state then
          menu:onMenuSelect(first_item, { x = 0.1, y = 0.5 })
        end
        -- Tap to navigate
        menu:onMenuSelect(first_item, { x = 0.5, y = 0.5 })

        -- Exercise onMenuHold
        menu:onMenuHold(first_item)
        local top = UIManager._window_stack[#UIManager._window_stack]
        if
          top
          and top.widget
          and top.widget ~= helper_readerui
          and top.widget ~= menu
        then
          UIManager:close(top.widget)
        end
      end

      -- Close TOC menu
      if menu and menu.close_callback then
        menu.close_callback()
      end
    end)

    it(
      "keeps toc_items_per_page unset on init, scales dynamically, and clears back to nil on reset",
      function()
        local Menu = require("ui/widget/menu")
        local ReaderToc = require("apps/reader/modules/readertoc")
        local UIManager = require("ui/uimanager")
        local orig_w = Screen.getWidth
        local orig_h = Screen.getHeight
        local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
        local orig_ipp = G_reader_settings:read("items_per_page")
        local orig_ifs = G_reader_settings:read("items_font_size")
        local orig_toc_ipp = G_reader_settings:read("toc_items_per_page")
        local orig_toc_fs = G_reader_settings:read("toc_items_font_size")
        local orig_show = UIManager.show
        local shown_spin
        finally(function()
          if shown_spin and UIManager:isWindowWidget(shown_spin) then
            UIManager:close(shown_spin)
          end
          UIManager.show = orig_show
          Screen.getWidth = orig_w
          Screen.getHeight = orig_h
          Screen:setDPI(orig_dpi)
          G_reader_settings:save("items_per_page", orig_ipp)
          G_reader_settings:save("items_font_size", orig_ifs)
          G_reader_settings:save("toc_items_per_page", orig_toc_ipp)
          G_reader_settings:save("toc_items_font_size", orig_toc_fs)
          if
            helper_toc.toc_menu
            and UIManager:isWindowWidget(helper_toc.toc_menu)
          then
            UIManager:close(helper_toc.toc_menu)
          end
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
        G_reader_settings:delete("toc_items_per_page")
        G_reader_settings:delete("toc_items_font_size")

        ReaderToc:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        assert.is_false(G_reader_settings:has("toc_items_per_page"))
        assert.is_false(G_reader_settings:has("toc_items_font_size"))
        assert.are.equal(28, ReaderToc.getItemsPerPage())
        assert.are.equal(19, ReaderToc.getItemFontSize())

        -- Inherits user items_per_page override without persisting toc_items_per_page
        G_reader_settings:save("items_per_page", 20)
        assert.are.equal(20, ReaderToc.getItemsPerPage())
        assert.is_false(G_reader_settings:has("toc_items_per_page"))

        G_reader_settings:delete("items_per_page")
        UIManager.show = function(self_u, w)
          shown_spin = w
          return orig_show(self_u, w)
        end
        local menu_items = {}
        helper_toc:addToMainMenu(menu_items)

        menu_items.toc_items_per_page.callback()
        assert.are.equal(#Menu.ITEM_SHORTCUTS, shown_spin.value_max)
        assert.are.equal(28, shown_spin.default_value)
        assert.are.equal(28, shown_spin.value)
        shown_spin.callback({ value = 25 })
        assert.are.equal(25, G_reader_settings:readInt("toc_items_per_page"))
        shown_spin.callback({ value = 28 })
        assert.is_false(G_reader_settings:has("toc_items_per_page"))
        UIManager:close(shown_spin)

        menu_items.toc_items_font_size.callback()
        assert.are.equal(19, shown_spin.default_value)
        shown_spin.callback({ value = 22 })
        assert.are.equal(22, G_reader_settings:readInt("toc_items_font_size"))
        shown_spin.callback({ value = 19 })
        assert.is_false(G_reader_settings:has("toc_items_font_size"))
        UIManager:close(shown_spin)

        -- Inherits user items_font_size fallback as SpinWidget default and clears to nil
        G_reader_settings:save("items_font_size", 22)
        assert.are.equal(22, ReaderToc.getItemFontSize())
        assert.is_false(G_reader_settings:has("toc_items_font_size"))

        menu_items.toc_items_font_size.callback()
        assert.are.equal(22, shown_spin.default_value)
        assert.are.equal(22, shown_spin.value)
        shown_spin.callback({ value = 25 })
        assert.are.equal(25, G_reader_settings:readInt("toc_items_font_size"))
        shown_spin.callback({ value = 22 })
        assert.is_false(G_reader_settings:has("toc_items_font_size"))
        UIManager:close(shown_spin)
      end
    )
  end)
end)
