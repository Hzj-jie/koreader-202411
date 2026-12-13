describe("ReaderPageMap module", function()
  local ReaderPageMap, DocumentRegistry, ReaderUI, Screen, UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    ReaderPageMap = require("apps/reader/modules/readerpagemap")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
  end)

  it("should initialize pagemap module and handle layout reset", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    finally(function()
      readerui:onExit()
      readerui:onClose()
    end)

    local pagemap = readerui.pagemap
    assert.is_table(pagemap)

    pagemap:resetLayout()
    assert.are.equal(pagemap.container, pagemap[1])
  end)

  describe("Settings and Toggles", function()
    it(
      "should handle reading settings and check pagemap availability",
      function()
        local mock_ui = {
          document = {
            configurable = { h_page_margins = { 10, 10 } },
            hasPageMap = function()
              return false
            end,
            info = { has_pages = false },
          },
          menu = { registerToMainMenu = function() end },
          view = { registerViewModule = function() end },
          doc_settings = {
            has = function()
              return false
            end,
            isTrue = function()
              return false
            end,
            save = function() end,
          },
        }
        local pagemap = ReaderPageMap:new({ ui = mock_ui })
        pagemap:init()

        pagemap:onReadSettings(mock_ui.doc_settings)
        assert.is_boolean(pagemap.has_pagemap)

        local registered_mod
        local mock_ui_pagemap = {
          document = {
            configurable = { h_page_margins = { 10, 10 } },
            hasPageMap = function()
              return true
            end,
            info = { has_pages = false },
          },
          menu = { registerToMainMenu = function() end },
          view = {
            registerViewModule = function(self, name, mod)
              registered_mod = name
            end,
          },
          doc_settings = {
            has = function()
              return false
            end,
            isTrue = function()
              return false
            end,
            save = function() end,
          },
        }
        local pagemap2 = ReaderPageMap:new({ ui = mock_ui_pagemap })
        pagemap2:init()
        pagemap2:onReaderInited()
        assert.are.equal("pagemap", registered_mod)
        assert.is_true(pagemap2.has_pagemap)
      end
    )

    local function createReaderUI()
      local sample_epub = "spec/front/unit/data/leaves.epub"
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.pagemap.has_pagemap = true
      readerui.document.getPageMapCurrentPageLabel = function()
        return "Page 1", 1, 2
      end
      readerui.document.getPageMapFirstPageLabel = function()
        return "Page 1"
      end
      readerui.document.getPageMapLastPageLabel = function()
        return "Page 2"
      end
      readerui.document.getPageMapXPointerPageLabel = function()
        return "Page 1"
      end
      readerui.document.getPageMapSource = function()
        return "First Edition 1920"
      end
      readerui.document.getPageMap = function()
        return {
          { label = "Page 1", page = 1, xpointer = "/1" },
          { label = "Page 2", page = 2, xpointer = "/2" },
        }
      end
      readerui.document.getPageMapVisiblePageLabels = function()
        return {
          { label = "Page 1", screen_page = 1, screen_y = 50 },
          { label = "Page 2", screen_page = 1, screen_y = 60 },
        }
      end
      readerui.pagemap:resetLayout()
      return readerui
    end

    after_each(function()
      while #UIManager._window_stack > 0 do
        local top = UIManager._window_stack[#UIManager._window_stack]
        UIManager:close(top.widget)
      end
      UIManager._dirty = {}
    end)

    it("should clean page labels and verify page label preferences", function()
      local readerui = createReaderUI()
      finally(function()
        readerui:onExit()
        readerui:onClose()
      end)
      local pagemap = readerui.pagemap

      assert.is.same("123", pagemap:cleanPageLabel("Page 123"))
      assert.is.same("iv", pagemap:cleanPageLabel("page iv"))

      pagemap.use_page_labels = true
      assert.is_true(pagemap:wantsPageLabels())
    end)

    it(
      "should retrieve formatted and raw page labels from document pagemap",
      function()
        local readerui = createReaderUI()
        finally(function()
          readerui:onExit()
          readerui:onClose()
        end)
        local pagemap = readerui.pagemap

        readerui.document.getPageMapCurrentPageLabel = function()
          return "Page 1", 1, 2
        end
        readerui.document.getPageMapFirstPageLabel = function()
          return "Page 1"
        end
        readerui.document.getPageMapLastPageLabel = function()
          return "Page 2"
        end
        readerui.document.getPageMapXPointerPageLabel = function()
          return "Page 1"
        end
        readerui.document.getPageMapSource = function()
          return "First Edition 1920"
        end
        readerui.document.getPageMap = function()
          return {
            { label = "Page 1", page = 1, xpointer = "/1" },
            { label = "Page 2", page = 2, xpointer = "/2" },
          }
        end

        assert.is.same("1", pagemap:getCurrentPageLabel(true))
        assert.is.same("Page 1", pagemap:getCurrentPageLabel(false))
        assert.is.same("1", pagemap:getFirstPageLabel(true))
        assert.is.same("Page 1", pagemap:getFirstPageLabel(false))
        assert.is.same("2", pagemap:getLastPageLabel(true))
        assert.is.same("Page 2", pagemap:getLastPageLabel(false))
        assert.is.same("1", pagemap:getXPointerPageLabel("/1", true))
        assert.is.same("Page 1", pagemap:getXPointerPageLabel("/1", false))
        assert.is.same(1, pagemap:getRenderedPageNumber("1", true))
        assert.is.same(2, pagemap:getRenderedPageNumber("Page 2", false))
        assert.is_nil(pagemap:getRenderedPageNumber("999", true))
      end
    )

    it(
      "should update visible page labels and handle position updates",
      function()
        local readerui = createReaderUI()
        finally(function()
          readerui:onExit()
          readerui:onClose()
        end)
        local pagemap = readerui.pagemap

        pagemap:onSetPageMargins({ 15, 10, 15, 10 })
        assert.is_true(pagemap.max_left_label_width > 0)
        assert.is_true(pagemap.max_right_label_width > 0)

        pagemap.show_page_labels = true
        pagemap.initialized = true
        pagemap.has_pagemap = true
        pagemap:resetLayout()
        assert.is_table(pagemap.container)
        assert.are.equal(pagemap.container, pagemap[1])
        assert.is_true(pagemap.space_width > 0)
        assert.is_true(pagemap.number_width > 0)

        readerui.document.getPageMapVisiblePageLabels = function()
          return {
            { label = "Page 1", screen_page = 1, screen_y = 50 },
            { label = "Page 2", screen_page = 1, screen_y = 60 },
            { label = "Page 3", screen_page = 2, screen_y = 700 },
          }
        end
        readerui.document.getVisiblePageCount = function()
          return 2
        end
        readerui.view.footer_visible = true
        readerui.view.footer.settings.reclaim_height = false
        pagemap:updateVisibleLabels()
        assert.are.equal(3, #pagemap.container)

        pagemap:onPageUpdate()
        assert.are.equal(3, #pagemap.container)
        pagemap:onPosUpdate()
        assert.are.equal(3, #pagemap.container)
        pagemap:onChangeViewMode()
        assert.are.equal(3, #pagemap.container)
        pagemap:onSetStatusLine()
        assert.are.equal(3, #pagemap.container)
      end
    )

    it("should build main menu items and handle settings callbacks", function()
      local setting_keys = {
        "pagemap_label_font_size",
        "pagemap_show_page_labels",
        "pagemap_use_page_labels",
      }
      local orig_settings = {}
      for _, key in ipairs(setting_keys) do
        orig_settings[key] = G_reader_settings:read(key)
      end
      local readerui = createReaderUI()
      finally(function()
        while #UIManager._window_stack > 0 do
          local top = UIManager._window_stack[#UIManager._window_stack].widget
          if top and top ~= readerui then
            UIManager:close(top)
          else
            break
          end
        end
        for _, key in ipairs(setting_keys) do
          G_reader_settings:save(key, orig_settings[key])
        end
        readerui:onExit()
        readerui:onClose()
      end)
      local pagemap = readerui.pagemap

      local menu_items = {}
      pagemap:addToMainMenu(menu_items)
      assert.truthy(menu_items.page_map)
      local update_calls = 0
      local mock_menu = {
        updateItems = function()
          update_calls = update_calls + 1
        end,
      }
      local callbacks_run = 0
      local hold_callbacks_run = 0
      local dialogs_opened = 0
      for _, item in ipairs(menu_items.page_map.sub_item_table) do
        if item.text_func then
          local text = item:text_func()
          assert.is_string(text)
          assert.is_true(#text > 0)
        end
        if item.enabled_func then
          assert.is_boolean(item:enabled_func())
        end
        if item.checked_func then
          assert.is_boolean(item:checked_func())
        end
        if item.callback then
          callbacks_run = callbacks_run + 1
          item.callback(mock_menu)
          local top = UIManager:getTopmostVisibleWidget()
          if top and top ~= readerui then
            dialogs_opened = dialogs_opened + 1
            if top.ok_callback then
              top.ok_callback()
            end
            if top.callback then
              top.callback({ value = 12 })
            end
            UIManager:close(top)
          end
        end
        if item.hold_callback then
          hold_callbacks_run = hold_callbacks_run + 1
          item.hold_callback(mock_menu)
          local confirm = UIManager:getTopmostVisibleWidget()
          if confirm and confirm ~= readerui then
            dialogs_opened = dialogs_opened + 1
            if confirm.choice1_callback then
              confirm.choice1_callback()
            end
            if confirm.choice2_callback then
              confirm.choice2_callback()
            end
            UIManager:close(confirm)
          end
        end
      end
      assert.is_true(callbacks_run >= 4)
      assert.is_true(hold_callbacks_run >= 2)
      assert.is_true(dialogs_opened >= 3)
      assert.is_true(update_calls >= 1)
      assert.are.equal(12, pagemap.label_font_size)
      assert.are.equal(12, G_reader_settings:read("pagemap_label_font_size"))
    end)

    it("should handle page list dialog and selection", function()
      local readerui = createReaderUI()
      local goto_spy
      finally(function()
        if goto_spy then
          goto_spy:revert()
        end
        if readerui.pagemap.pagelist_menu then
          UIManager:close(readerui.pagemap.pagelist_menu)
        end
        readerui:onExit()
        readerui:onClose()
      end)
      local pagemap = readerui.pagemap

      assert.is_true(pagemap:onShowPageList())
      local list_container = pagemap.pagelist_menu
      assert.is_not_nil(list_container)
      local pl_menu = list_container[1]
      goto_spy = spy.on(readerui.rolling, "onGotoXPointer")
      pl_menu:onMenuChoice({ xpointer = "/1", page = 1 })
      assert.spy(goto_spy).was_called_with(match.ref(readerui.rolling), "/1")
      pagemap.refresh()
      pl_menu.close_callback()
      assert.are_not.equal(list_container, UIManager:getTopmostVisibleWidget())
    end)

    it(
      "should handle post-initialization with various document capabilities",
      function()
        local readerui = createReaderUI()
        finally(function()
          readerui:onExit()
          readerui:onClose()
        end)
        local pagemap = readerui.pagemap

        pagemap.initialized = false
        pagemap.has_pagemap = false
        readerui.document.info.has_pages = true
        pagemap:_postInit()
        assert.is_true(pagemap.initialized)
        assert.is_false(pagemap.has_pagemap)

        pagemap.initialized = false
        pagemap.has_pagemap = false
        readerui.document.info.has_pages = false
        readerui.document.hasPageMap = function()
          return false
        end
        pagemap:_postInit()
        assert.is_true(pagemap.initialized)
        assert.is_false(pagemap.has_pagemap)

        pagemap.initialized = false
        pagemap.has_pagemap = false
        readerui.document.hasPageMap = function()
          return true
        end
        pagemap:_postInit()
        assert.is_true(pagemap.initialized)
        assert.is_true(pagemap.has_pagemap)
      end
    )

    it(
      "uses dynamic ToC items_per_page and normalized font size in onShowPageList",
      function()
        local readerui = createReaderUI()
        local orig_w = Screen.getWidth
        local orig_h = Screen.getHeight
        local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
        local orig_toc_ipp = G_reader_settings:read("toc_items_per_page")
        local orig_toc_fs = G_reader_settings:read("toc_items_font_size")
        local orig_ipp = G_reader_settings:read("items_per_page")
        finally(function()
          Screen.getWidth = orig_w
          Screen.getHeight = orig_h
          Screen:setDPI(orig_dpi)
          G_reader_settings:save("toc_items_per_page", orig_toc_ipp)
          G_reader_settings:save("toc_items_font_size", orig_toc_fs)
          G_reader_settings:save("items_per_page", orig_ipp)
          if readerui.pagemap.pagelist_menu then
            UIManager:close(readerui.pagemap.pagelist_menu)
          end
          readerui:onExit()
          readerui:onClose()
        end)

        Screen:setDPI(160)
        Screen.getWidth = function()
          return 1200
        end
        Screen.getHeight = function()
          return 1600
        end
        G_reader_settings:delete("toc_items_per_page")
        G_reader_settings:delete("toc_items_font_size")
        G_reader_settings:delete("items_per_page")

        assert.is_true(readerui.pagemap:onShowPageList())
        local pl_menu = readerui.pagemap.pagelist_menu[1]
        assert.are.equal(28, pl_menu.perpage)
        assert.are.equal(19, pl_menu.font_size)

        UIManager:close(readerui.pagemap.pagelist_menu)
        readerui.pagemap.pagelist_menu = nil
        G_reader_settings:save("toc_items_per_page", 12)
        assert.is_true(readerui.pagemap:onShowPageList())
        assert.are.equal(12, readerui.pagemap.pagelist_menu[1].perpage)
      end
    )
  end)
end)
