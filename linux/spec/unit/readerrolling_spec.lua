describe("Readerrolling module", function()
  local DocumentRegistry, UIManager, ReaderUI, Event, Screen
  local readerui, rolling
  local orig_plugins_disabled_statistics

  setup(function()
    require("commonrequire")
    local plugins_disabled = G_reader_settings:readTableRef("plugins_disabled")
      or {}
    orig_plugins_disabled_statistics = plugins_disabled.statistics
    plugins_disabled.statistics = true
    G_reader_settings:save("plugins_disabled", plugins_disabled)
    local PluginLoader = require("pluginloader")
    PluginLoader.enabled_plugins = nil
    PluginLoader.disabled_plugins = nil
    UIManager = require("ui/uimanager")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Event = require("ui/event")
    Screen = require("device").screen

    local sample_epub = "spec/front/unit/data/juliet.epub"
    readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    rolling = readerui.rolling
    for i = #UIManager._window_stack, 1, -1 do
      local w = UIManager._window_stack[i].widget
      if w ~= readerui then
        UIManager:close(w)
      end
    end
  end)

  teardown(function()
    local plugins_disabled = G_reader_settings:readTableRef("plugins_disabled")
    if plugins_disabled then
      plugins_disabled.statistics = orig_plugins_disabled_statistics
      if next(plugins_disabled) == nil then
        G_reader_settings:delete("plugins_disabled")
      else
        G_reader_settings:save("plugins_disabled", plugins_disabled)
      end
    end
    local PluginLoader = require("pluginloader")
    PluginLoader.enabled_plugins = nil
    PluginLoader.disabled_plugins = nil
  end)

  describe("test in portrait screen mode", function()
    it("should goto portrait screen mode", function()
      readerui:handleEvent(
        Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
      )
      assert.are.equal("portrait", Screen:getScreenMode())
    end)

    it("should goto certain page", function()
      for i = 1, 10, 5 do
        rolling:onGotoPage(i)
        assert.are.same(i, rolling.current_page)
      end
    end)

    it("should return last percent progress", function()
      rolling:onGotoPage(5)
      assert.is_number(rolling:getLastPercent())
    end)

    it("should goto relative page", function()
      for i = 20, 40, 5 do
        rolling:onGotoPage(i)
        rolling:onGotoViewRel(1)
        assert.are.same(i + 1, rolling.current_page)
        rolling:onGotoViewRel(-1)
        assert.are.same(i, rolling.current_page)
      end
    end)

    it("should goto next chapter", function()
      local toc = readerui.toc
      for i = 30, 50, 5 do
        rolling:onGotoPage(i)
        rolling:onGotoNextChapter()
        assert.are.same(toc:getNextChapter(i, 0), rolling.current_page)
      end
    end)

    it("should goto previous chapter", function()
      local toc = readerui.toc
      for i = 60, 80, 5 do
        rolling:onGotoPage(i)
        rolling:onGotoPrevChapter()
        assert.are.same(toc:getPreviousChapter(i, 0), rolling.current_page)
      end
    end)

    it("should emit EndOfBook event at the end of sample epub", function()
      for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w.toast then
          UIManager:close(w)
        end
      end
      local called = false
      readerui.onEndOfBook = function()
        called = true
      end
      -- check beginning of the book
      rolling:onGotoPage(1)
      assert.is.falsy(called)
      rolling:onGotoViewRel(-1)
      rolling:onGotoViewRel(-1)
      assert.is.falsy(called)
      -- check end of the book
      rolling:onGotoPage(readerui.document:getPageCount())
      assert.is.falsy(called)

      rolling:onGotoViewRel(1)
      assert.is.truthy(called)
      rolling:onGotoViewRel(1)
      assert.is.truthy(called)
      local dialog = UIManager._window_stack[#UIManager._window_stack].widget
      if dialog.name == "end_document" then
        UIManager:close(dialog)
      end
      readerui.onEndOfBook = nil
    end)

    it("should emit EndOfBook event at the end sample txt", function()
      local sample_txt = "spec/front/unit/data/sample.txt"
      local orig_instance = ReaderUI.instance
      local txt_readerui
      finally(function()
        while #UIManager._window_stack > 0 do
          local top = UIManager._window_stack[#UIManager._window_stack].widget
          if top and top.name == "end_document" then
            UIManager:close(top)
          else
            break
          end
        end
        if txt_readerui then
          txt_readerui:onExit()
          txt_readerui:onClose()
        end
        ReaderUI.instance = orig_instance
      end)
      -- Unsafe second // ReaderUI instance!
      ReaderUI.instance = nil
      txt_readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_txt),
      })
      local called = false
      txt_readerui.onEndOfBook = function()
        called = true
      end
      local txt_rolling = txt_readerui.rolling
      -- check beginning of the book
      txt_rolling:onGotoPage(1)
      assert.is.falsy(called)
      txt_rolling:onGotoViewRel(-1)
      txt_rolling:onGotoViewRel(-1)
      assert.is.falsy(called)
      -- not at the end of the book
      txt_rolling:onGotoPage(3)
      assert.is.falsy(called)
      txt_rolling:onGotoViewRel(1)
      assert.is.falsy(called)
      -- at the end of the book
      txt_rolling:onGotoPage(txt_readerui.document:getPageCount())
      assert.is.falsy(called)
      txt_rolling:onGotoViewRel(1)
      assert.is.truthy(called)
    end)
  end)

  describe("test in landscape screen mode", function()
    it("should go to landscape screen mode", function()
      readerui:handleEvent(
        Event:new("SetRotationMode", Screen.DEVICE_ROTATED_CLOCKWISE)
      )
      assert.are.equal("landscape", Screen:getScreenMode())
    end)
    it("should goto certain page", function()
      for i = 1, 10, 5 do
        rolling:onGotoPage(i)
        assert.are.same(i, rolling.current_page)
      end
    end)
    it("should goto relative page", function()
      for i = 20, 40, 5 do
        rolling:onGotoPage(i)
        rolling:onGotoViewRel(1)
        assert.are.same(i + 1, rolling.current_page)
        rolling:onGotoViewRel(-1)
        assert.are.same(i, rolling.current_page)
      end
    end)
    it("should goto next chapter", function()
      local toc = readerui.toc
      for i = 30, 50, 5 do
        rolling:onGotoPage(i)
        rolling:onGotoNextChapter()
        assert.are.same(toc:getNextChapter(i, 0), rolling.current_page)
      end
    end)
    it("should goto previous chapter", function()
      local toc = readerui.toc
      for i = 60, 80, 5 do
        rolling:onGotoPage(i)
        rolling:onGotoPrevChapter()
        assert.are.same(toc:getPreviousChapter(i, 0), rolling.current_page)
      end
    end)
    it("should emit EndOfBook event at the end", function()
      for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w.toast then
          UIManager:close(w)
        end
      end
      rolling:onGotoPage(readerui.document:getPageCount())
      local called = false
      readerui.onEndOfBook = function()
        called = true
      end

      rolling:onGotoViewRel(1)
      rolling:onGotoViewRel(1)
      assert.is.truthy(called)
      local dialog = UIManager._window_stack[#UIManager._window_stack].widget
      if dialog.name == "end_document" then
        UIManager:close(dialog)
      end
      readerui.onEndOfBook = nil
    end)
  end)

  describe(
    "switching screen mode should not change current page number",
    function()
      teardown(function()
        readerui:handleEvent(
          Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
        )
      end)
      it("for portrait-landscape-portrait switching", function()
        for i = 80, 100, 10 do
          readerui:handleEvent(
            Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
          )
          rolling:onGotoPage(i)
          assert.are.same(i, rolling.current_page)
          readerui:handleEvent(
            Event:new("SetRotationMode", Screen.DEVICE_ROTATED_CLOCKWISE)
          )
          assert.are_not.same(i, rolling.current_page)
          readerui:handleEvent(
            Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
          )
          assert.are.same(i, rolling.current_page)
        end
      end)
      it("for landscape-portrait-landscape switching", function()
        for i = 110, 130, 10 do
          readerui:handleEvent(
            Event:new("SetRotationMode", Screen.DEVICE_ROTATED_CLOCKWISE)
          )
          rolling:onGotoPage(i)
          assert.are.same(i, rolling.current_page)
          readerui:handleEvent(
            Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
          )
          assert.are_not.same(i, rolling.current_page)
          readerui:handleEvent(
            Event:new("SetRotationMode", Screen.DEVICE_ROTATED_CLOCKWISE)
          )
          assert.are.same(i, rolling.current_page)
        end
      end)
    end
  )

  describe("test changing word gap - space condensing", function()
    it("should show pages for different word gap", function()
      readerui:handleEvent(Event:new("SetWordSpacing", { 100, 90 }))
      assert.are.same(252, readerui.document:getPageCount())
      readerui:handleEvent(Event:new("SetWordSpacing", { 95, 75 }))
      assert.are.same(241, readerui.document:getPageCount())
      readerui:handleEvent(Event:new("SetWordSpacing", { 75, 50 }))
      assert.are.same(231, readerui.document:getPageCount())
    end)
  end)

  describe("test goto percent and relative page navigation", function()
    it("should jump to percent position", function()
      rolling:onGotoPercent(25)
      assert.is_number(rolling:getLastPercent())
      assert.is_not_nil(rolling.xpointer)
    end)

    it("should jump to relative page", function()
      rolling:onGotoPage(10)
      rolling:onGotoRelativePage(5)
      assert.are.same(15, rolling.current_page)
      rolling:onGotoRelativePage(-3)
      assert.are.same(12, rolling.current_page)
    end)

    it("should save and restore book location", function()
      rolling:onGotoPage(15)
      local loc = { xpointer = rolling:getBookLocation() }
      assert.is_not_nil(loc.xpointer)
      rolling:onGotoPage(40)
      assert.are.same(40, rolling.current_page)
      rolling:onRestoreBookLocation(loc)
      assert.are.same(15, rolling.current_page)
    end)

    it("should handle relative page navigation boundary jumps", function()
      rolling:onGotoPage(10)
      rolling:onGotoRelativePage(-100)
      assert.is_true(rolling.current_page >= 1)
    end)
  end)

  describe("test scroll settings and panning", function()
    it("should update scroll settings", function()
      local time = require("ui/time")
      rolling:onScrollSettingsUpdated("classic", true, 200)
      assert.are.same("classic", rolling.scroll_method)
      assert.are.same(200, time.to_ms(rolling.scroll_activation_delay))
      rolling:onScrollSettingsUpdated("turbo", false, 100)
      assert.are.same("turbo", rolling.scroll_method)
      assert.are.same(100, time.to_ms(rolling.scroll_activation_delay))
    end)

    it("should handle panning in page and scroll modes", function()
      readerui.view.view_mode = "page"
      rolling:onPanning({ 0, 1 })
      readerui.view.view_mode = "scroll"
      local pos_before = rolling.current_pos
      rolling:onPanning({ 0, 1 })
      assert.are_not.same(pos_before, rolling.current_pos)
      readerui.view.view_mode = "page"
    end)
  end)

  describe("test settings handlers and mode toggles", function()
    it("should toggle hide non-linear fragments", function()
      local orig = rolling.hide_nonlinear_flows
      rolling:onToggleHideNonlinear()
      assert.are.same(not orig, rolling.hide_nonlinear_flows)
      rolling:onToggleHideNonlinear()
      assert.are.same(orig, rolling.hide_nonlinear_flows)
    end)

    it("should set status line property", function()
      rolling:onSetStatusLine(0)
      assert.is_true(rolling.cre_top_bar_enabled)
      rolling:onSetStatusLine(1)
      assert.is_false(rolling.cre_top_bar_enabled)
    end)

    it("should set visible pages count", function()
      rolling:onSetVisiblePages(2)
      assert.are.same(2, rolling.configurable.visible_pages)
      rolling:onSetVisiblePages(1)
      assert.are.same(1, rolling.configurable.visible_pages)
    end)

    it("should update view mode changes", function()
      rolling:onChangeViewMode()
      assert.is_number(rolling.current_header_height)
    end)
  end)

  describe("test swipe and gesture options", function()
    it(
      "should handle swipe gestures with normal and inverse reading order",
      function()
        rolling:onGotoPage(10)
        readerui.view.inverse_reading_order = false
        rolling:onSwipe(nil, { direction = "west" })
        assert.are.same(11, rolling.current_page)
        rolling:onSwipe(nil, { direction = "east" })
        assert.are.same(10, rolling.current_page)
        readerui.view.inverse_reading_order = true
        rolling:onSwipe(nil, { direction = "west" })
        assert.are.same(9, rolling.current_page)
        rolling:onSwipe(nil, { direction = "east" })
        assert.are.same(10, rolling.current_page)
        readerui.view.inverse_reading_order = false
      end
    )
  end)

  describe("test main menu items and battery state", function()
    it("should populate main menu items", function()
      local menu_items = {}
      rolling:addToMainMenu(menu_items)
      assert.is_table(menu_items.partial_rerendering)
      assert.is_function(menu_items.partial_rerendering.enabled_func)
      assert.is_function(menu_items.partial_rerendering.checked_func)
      assert.is_function(menu_items.partial_rerendering.callback)
    end)

    it(
      "should update battery state according to view mode and status line",
      function()
        rolling:onSetStatusLine(0)
        readerui.view.view_mode = "page"
        local batt = rolling:updateBatteryState()
        assert.is_number(batt)
        readerui.view.view_mode = "scroll"
        assert.are.same(0, rolling:updateBatteryState())
        readerui.view.view_mode = "page"
        rolling:onSetStatusLine(1)
        assert.are.same(0, rolling:updateBatteryState())
      end
    )
  end)

  describe("test key events registration", function()
    it("should register key events with left_right_keys_turn_pages", function()
      G_reader_settings:save("left_right_keys_turn_pages", true)
      rolling:registerKeyEvents()
      assert.is_table(rolling.key_events)
      G_reader_settings:save("left_right_keys_turn_pages", false)
      rolling:registerKeyEvents()
      assert.is_table(rolling.key_events)
    end)
  end)

  describe("test xpointer and position navigation", function()
    it("should navigate using xpointer", function()
      rolling:onGotoPage(5)
      local xp = rolling.xpointer
      assert.is_not_nil(xp)
      rolling:onGotoPage(12)
      assert.are.same(12, rolling.current_page)
      rolling:onGotoXPointer(xp)
      assert.are.same(5, rolling.current_page)
    end)

    it("should handle gesture reset in onHandledAsSwipe", function()
      rolling._pan_started = true
      rolling._pan_pos_at_pan_start = 50
      rolling:onHandledAsSwipe()
      assert.are.same(50, rolling.current_pos)
      assert.is_false(rolling._pan_started)
    end)

    it("should handle pan release", function()
      rolling._pan_has_scrolled = true
      rolling._pan_to_scroll_later = 0
      rolling:onPanRelease(nil, { from_mousewheel = true })
      assert.is_false(rolling._pan_started)
      assert.is_false(rolling._pan_has_scrolled)
    end)
  end)

  describe("test document events and settings persistence", function()
    it("should handle zoom event", function()
      local update_spy = spy.on(rolling, "updatePos")
      finally(function()
        update_spy:revert()
      end)
      rolling:onZoom()
      assert.spy(update_spy).was_called(1)
    end)

    it("should handle color rendering update event", function()
      local color_spy = spy.on(readerui.document, "updateColorRendering")
      finally(function()
        color_spy:revert()
      end)
      rolling:onColorRenderingUpdate()
      assert.spy(color_spy).was_called(1)
    end)

    it("should save settings correctly", function()
      rolling:onSaveSettings()
      assert.are.same(
        rolling.xpointer,
        readerui.doc_settings:read("last_xpointer")
      )
      assert.are.same(
        rolling.hide_nonlinear_flows,
        readerui.doc_settings:read("hide_nonlinear_flows")
      )
    end)
  end)

  describe("test gestures and scrolling operations", function()
    it("should handle navigation by percentage and relative page", function()
      rolling:onGotoPercent(0.5)
      assert.is_number(rolling.current_page)
      rolling:onGotoPercent(0.1)
      assert.is_number(rolling.current_page)
      rolling:onGotoRelativePage(2)
      assert.is_number(rolling.current_page)
      rolling:onGotoRelativePage(-1)
      assert.is_number(rolling.current_page)
    end)

    it("should handle swipe gestures in various directions", function()
      local orig_page = rolling.current_page
      finally(function()
        rolling:onGotoPage(orig_page)
      end)
      rolling:onGotoPage(5)
      assert.is_true(rolling:onSwipe(nil, { direction = "west", distance = 120 }))
      assert.is_true(rolling.current_page > 5)
      assert.is_true(rolling:onSwipe(nil, { direction = "east", distance = 120 }))
      assert.are.equal(5, rolling.current_page)
      local res_n = rolling:onSwipe(nil, { direction = "north", distance = 120 })
      local res_s = rolling:onSwipe(nil, { direction = "south", distance = 120 })
      assert.is_nil(res_n)
      assert.is_nil(res_s)
      assert.are.equal(5, rolling.current_page)
    end)

    it("should handle visible pages and dimensions update", function()
      rolling:onSetVisiblePages(1)
      assert.are.same(1, rolling.configurable.visible_pages)
      rolling:onSetDimensions(Screen:getSize())
      rolling:onPosUpdate(10)
      rolling:onPageUpdate(5)
      assert.are.same(5, rolling.current_page)
    end)

    it("should handle progress query and main menu items", function()
      local prog = rolling:getLastProgress()
      assert.is_not_nil(prog)
      local menu_items = {}
      rolling:addToMainMenu(menu_items)
      assert.is_not_nil(menu_items)
      rolling:updateBatteryState()
    end)
  end)

  describe("test initialization", function()
    it("should emit PageUpdate event after book is rendered", function()
      local ReaderView = require("apps/reader/modules/readerview")
      local saved_handler = ReaderView.onPageUpdate
      ReaderView.onPageUpdate = function(this, new_page_no)
        saved_handler(this, new_page_no)
        assert.are.same(6, this.ui.document:getPageCount())
      end
      local test_book = "spec/front/unit/data/sample.txt"
      require("docsettings"):open(test_book):purge()
      readerui:onExit()
      readerui:onClose()
      local tmp_readerui = ReaderUI:new({
        document = DocumentRegistry:openDocument(test_book),
      })
      ReaderView.onPageUpdate = saved_handler
      tmp_readerui:onExit()
      tmp_readerui:onClose()
    end)
  end)

  describe(
    "comprehensive tests for ReaderRolling lifecycle, DOM, and callbacks",
    function()
      local sample_epub = "spec/front/unit/data/juliet.epub"

      before_each(function()
        if not readerui or not readerui.document then
          readerui = ReaderUI:new({
            dimen = Screen:getSize(),
            document = DocumentRegistry:openDocument(sample_epub),
          })
          rolling = readerui.rolling
        end
      end)

      it("should check readerrolling instance state and save settings", function()
        local orig_hide_nonlinear = rolling.hide_nonlinear_flows
        local orig_partial = rolling.partial_rerendering
        finally(function()
          rolling.hide_nonlinear_flows = orig_hide_nonlinear
          rolling.partial_rerendering = orig_partial
          rolling:onSaveSettings()
        end)

        rolling:onGotoPage(3)
        rolling.ui.doc_settings:save("last_percent", 0.25)
        rolling.hide_nonlinear_flows = true
        rolling.partial_rerendering = true

        rolling:onSaveSettings()

        assert.is_nil(rolling.ui.doc_settings:read("last_percent"))
        assert.is_string(rolling.xpointer)
        assert.are.equal(
          rolling.xpointer,
          rolling.ui.doc_settings:read("last_xpointer")
        )
        assert.is_true(rolling.ui.doc_settings:read("hide_nonlinear_flows"))
        assert.is_true(rolling.ui.doc_settings:read("partial_rerendering"))
      end)

      it("should handle engine progress callbacks and events", function()
        -- Test all callback events
        rolling:handleEngineCallback("OnLoadFileStart")
        rolling:handleEngineCallback("OnLoadFileProgress", 50)
        rolling:handleEngineCallback("OnNodeStylesUpdateStart")
        rolling:handleEngineCallback("OnNodeStylesUpdateProgress", 50)
        rolling:handleEngineCallback("OnFormatStart")
        rolling:handleEngineCallback("OnFormatProgress", 50)
        rolling:handleEngineCallback("OnSaveCacheFileStart")
        rolling:handleEngineCallback("OnSaveCacheFileProgress", 50)
        rolling:handleEngineCallback("OnDocumentReady")
        rolling:handleEngineCallback("OnSaveCacheFileEnd")
        rolling:handleEngineCallback("OnLoadFileError", "Test error message")

        -- Test showEngineProgress with and without percent
        rolling.engine_progress_update_not_before = nil
        rolling:showEngineProgress(0.5)
        rolling.engine_progress_update_not_before = nil
        rolling:showEngineProgress()
        assert.is_nil(rolling.engine_progress_widget)
      end)

      it("should check DOM style coherence and confirm box", function()
        local orig_isBuiltDomStale = readerui.document.isBuiltDomStale
        finally(function()
          while #UIManager._window_stack > 0 do
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            if top and top ~= readerui then
              UIManager:close(top)
            else
              break
            end
          end
          readerui.document.isBuiltDomStale = orig_isBuiltDomStale
        end)
        readerui.document.isBuiltDomStale = function()
          return true
        end
        rolling:onCheckDomStyleCoherence()
        local top = UIManager._window_stack[#UIManager._window_stack]
        if top and top.widget and top.widget ~= readerui then
          assert.is_not_nil(top.widget.ok_callback)
        end
      end)

      it("should handle DOM version upgrade checks and proposal", function()
        local orig_isBuiltDomStale = readerui.document.isBuiltDomStale
        local orig_dom_ver = readerui.doc_settings.data.cre_dom_version
        local orig_dom = readerui.document.dom_version
        local orig_show = rolling.showWidget
        finally(function()
          while #UIManager._window_stack > 0 do
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            if top and top ~= readerui then
              UIManager:close(top)
            else
              break
            end
          end
          readerui.document.isBuiltDomStale = orig_isBuiltDomStale
          readerui.doc_settings.data.cre_dom_version = orig_dom_ver
          readerui.document.dom_version = orig_dom
          rolling.showWidget = orig_show
        end)

        local stale_checked = 0
        readerui.document.isBuiltDomStale = function()
          stale_checked = stale_checked + 1
          return false
        end
        readerui.doc_settings.data.cre_dom_version = 1
        readerui.document.dom_version = 2
        local shown_confirmbox
        rolling.showWidget = function(self, w)
          shown_confirmbox = w
          orig_show(self, w)
        end

        rolling:checkXPointersAndProposeDOMVersionUpgrade()
        assert.is_true(stale_checked >= 1)
        assert.is_not_nil(shown_confirmbox)
        assert.is_function(shown_confirmbox.ok_callback)
      end)

      it("should exercise touch zones and gesture handlers", function()
        rolling:setupTouchZones()

        -- Test page turns via tap forward and backward
        rolling:onGotoPage(10)
        rolling:onGotoViewRel(1)
        assert.are.same(11, rolling.current_page)
        rolling:onGotoViewRel(-1)
        assert.are.same(10, rolling.current_page)
      end)

      it(
        "should exercise all main menu items and hold callbacks in ReaderRolling",
        function()
          local orig_hnf = rolling.hide_nonlinear_flows
          local orig_pr = rolling.partial_rerendering
          local orig_pr_enabled =
            readerui.document:isPartialRerenderingEnabled()
          local orig_g_hnf = G_reader_settings:read("hide_nonlinear_flows")
          local orig_g_cre_pr = G_reader_settings:read("cre_partial_rerendering")
          finally(function()
            while #UIManager._window_stack > 0 do
              local top = UIManager._window_stack[#UIManager._window_stack].widget
              if top and top ~= readerui then
                UIManager:close(top)
              else
                break
              end
            end
            rolling.hide_nonlinear_flows = orig_hnf
            rolling.partial_rerendering = orig_pr
            readerui.document:enablePartialRerendering(orig_pr_enabled)
            G_reader_settings:save("hide_nonlinear_flows", orig_g_hnf)
            G_reader_settings:save("cre_partial_rerendering", orig_g_cre_pr)
          end)

          local menu_items = {}
          rolling:addToMainMenu(menu_items)

          -- Exercise hide_nonlinear_flows
          if menu_items.hide_nonlinear_flows then
            local hnf = menu_items.hide_nonlinear_flows
            assert.is_boolean(hnf.enabled_func())
            local initial_hnf = hnf.checked_func()
            hnf.callback()
            assert.are_not.equal(initial_hnf, hnf.checked_func())
            hnf.hold_callback()
            local top = UIManager._window_stack[#UIManager._window_stack]
            assert.is_not_nil(top and top.widget)
            assert.is_not.equal(readerui, top.widget)
            assert.is_function(top.widget.ok_callback)
            top.widget.ok_callback()
            UIManager:close(top.widget)
          end

          -- Exercise partial_rerendering
          assert.is_table(menu_items.partial_rerendering)
          local pr = menu_items.partial_rerendering
          assert.is_boolean(pr.enabled_func())
          local initial_pr = pr.checked_func()
          assert.is_boolean(initial_pr)
          pr.callback()
          assert.are_not.equal(initial_pr, pr.checked_func())
          pr.hold_callback()
          local top = UIManager._window_stack[#UIManager._window_stack]
          assert.is_not_nil(top and top.widget)
          assert.is_not.equal(readerui, top.widget)
          assert.is_function(top.widget.choice1_callback)
          assert.is_function(top.widget.choice2_callback)
          top.widget.choice1_callback()
          assert.is_false(G_reader_settings:read("cre_partial_rerendering"))
          top.widget.choice2_callback()
          assert.is_true(G_reader_settings:read("cre_partial_rerendering"))
          UIManager:close(top.widget)
        end
      )

      it(
        "should exercise batched update lifecycle and position updating",
        function()
          rolling:onBatchedUpdate()
          assert.is_true(rolling.batched_update_count > 0)
          rolling:onBatchedUpdateDone()
          assert.are.same(0, rolling.batched_update_count)

          -- Exercise onUpdatePos
          rolling:onUpdatePos(true)
          rolling:updatePos(true)
        end
      )

      it("should handle top status bar markers and battery states", function()
        rolling:onSetStatusLine(0)
        assert.is_true(rolling.cre_top_bar_enabled)
        rolling:onUpdateTopStatusBarMarkers()

        rolling:onSetStatusLine(1)
        assert.is_false(rolling.cre_top_bar_enabled)

        rolling:onResume()
        rolling:onNotCharging()
      end)

      it(
        "should exercise marker drawing and unmarking on gotoXPointer",
        function()
          rolling:onGotoPage(5)
          local xp = rolling.xpointer
          assert.is_not_nil(xp)

          rolling:onGotoXPointer(xp, xp)
          if rolling.mark_func then
            rolling.mark_func()
          end
          if rolling.unmark_func then
            rolling.unmark_func()
          end
          assert.is_nil(rolling.unmark_func)
        end
      )

      it(
        "should exercise scroll panning with all methods and mousewheel",
        function()
          local orig_view_mode = readerui.view.view_mode
          local orig_scroll_method = rolling.scroll_method
          local orig_pos = rolling.current_pos
          local orig_page = rolling.current_page
          finally(function()
            readerui.view.view_mode = orig_view_mode
            rolling.scroll_method = orig_scroll_method
            rolling:onGotoPage(orig_page)
            if orig_view_mode == "scroll" and orig_pos then
              rolling:onPosUpdate(orig_pos)
            end
          end)

          readerui.view.view_mode = "scroll"

          -- Classic scroll method
          rolling.scroll_method = readerui.scrolling.SCROLL_METHOD_CLASSIC
          rolling._pan_started = false
          rolling:onPan(nil, {
            direction = "north",
            relative = { y = -50 },
            time = 100,
          })
          rolling:onPanRelease(nil, { from_mousewheel = false })
          assert.is_false(rolling._pan_started)

          -- Turbo scroll method
          rolling.scroll_method = readerui.scrolling.SCROLL_METHOD_TURBO
          rolling._pan_started = false
          rolling:onPan(nil, {
            direction = "north",
            relative = { y = -50 },
            time = 100,
          })
          rolling:onPanRelease(nil, { from_mousewheel = false })
          assert.is_false(rolling._pan_started)

          -- On release scroll method
          rolling.scroll_method = readerui.scrolling.SCROLL_METHOD_ON_RELEASE
          rolling._pan_started = false
          local pos_before_release = rolling.current_pos
          rolling:onPan(nil, {
            direction = "north",
            relative = { y = -50 },
            time = 100,
          })
          rolling:onPanRelease(nil, { from_mousewheel = false })
          assert.is_false(rolling._pan_started)
          assert.is_true(rolling.current_pos >= pos_before_release)

          -- Mousewheel in scroll mode
          assert.is_true(rolling:onPan(nil, {
            direction = "north",
            mousewheel_direction = 1,
            relative = { y = -20 },
            time = 100,
          }))

          -- Mousewheel in page mode
          readerui.view.view_mode = "page"
          assert.is_true(rolling:onPan(nil, {
            direction = "north",
            mousewheel_direction = 1,
            relative = { y = -20 },
            time = 100,
          }))
        end
      )

      it(
        "should exercise onGotoViewRel and dim_area in scroll mode with page overlap",
        function()
          readerui.view.view_mode = "scroll"
          readerui.view.footer_visible = true
          readerui.view.footer.settings.reclaim_height = false
          readerui.view.page_overlap_enable = true

          rolling.current_pos = 500
          rolling:onGotoViewRel(1)
          assert.is_not_nil(readerui.view.dim_area)

          rolling:onGotoViewRel(-1)
          assert.is_not_nil(readerui.view.dim_area)

          -- End of document dim_area clear
          local max_pos = readerui.document.info.doc_height
            - readerui:getSize().h
            + readerui.view.footer:getHeight()
          rolling.current_pos = max_pos - 10
          rolling:onGotoViewRel(1)

          -- Page mode reset
          readerui.view.view_mode = "page"
          rolling:onGotoViewRel(1)
          rolling:onGotoViewRel(-1)
        end
      )

      it(
        "should exercise handlePartialRerendering and setupRerenderingAutomation",
        function()
          local orig_view_mode = readerui.view.view_mode
          local orig_state = rolling.rendering_state
          finally(function()
            rolling:tearDownRerenderingAutomation()
            rolling.rendering_state = orig_state
            readerui.view.view_mode = orig_view_mode
          end)

          readerui.view.view_mode = "page"
          rolling:handlePartialRerendering()

          readerui.view.view_mode = "scroll"
          rolling:handlePartialRerendering()
          readerui.view.view_mode = "page"

          -- setupRerenderingAutomation
          rolling:setupRerenderingAutomation()
          assert.is_function(rolling._stepRerenderingAutomation)
          rolling.rendering_state = "rendering"
          rolling._stepRerenderingAutomation()
          rolling:tearDownRerenderingAutomation()
          assert.is_nil(rolling._stepRerenderingAutomation)
        end
      )

      it(
        "should exercise addToMainMenu hide_nonlinear_flows enabled_func",
        function()
          local orig_hasNonLinear = readerui.document.hasNonLinearFlows
          local orig_view_mode = readerui.view.view_mode
          finally(function()
            readerui.document.hasNonLinearFlows = orig_hasNonLinear
            readerui.view.view_mode = orig_view_mode
          end)
          readerui.document.hasNonLinearFlows = function()
            return true
          end

          local menu_items = {}
          rolling:addToMainMenu(menu_items)
          assert.is_not_nil(menu_items.hide_nonlinear_flows)
          assert.is_function(menu_items.hide_nonlinear_flows.enabled_func)
          readerui.view.view_mode = "page"
          local enabled = menu_items.hide_nonlinear_flows.enabled_func()
          assert.is_boolean(enabled)
        end
      )

      it(
        "should exercise setupXpointer in page and scroll view modes",
        function()
          local orig_view_mode = readerui.view.view_mode
          local orig_xp = readerui.doc_settings.data.last_xpointer
          local orig_pct = readerui.doc_settings.data.last_percent
          local orig_page = rolling.current_page
          local orig_setup = rolling.setupXpointer
          finally(function()
            readerui.doc_settings.data.last_xpointer = orig_xp
            readerui.doc_settings.data.last_percent = orig_pct
            readerui.view.view_mode = orig_view_mode
            rolling.setupXpointer = orig_setup
            rolling:onGotoPage(orig_page)
          end)

          readerui.view.view_mode = "page"
          assert.is_function(rolling.setupXpointer)
          rolling.setupXpointer()
          assert.is_string(rolling.xpointer)

          -- Test with last_percent setting branch in onReadSettings
          readerui.doc_settings.data.last_percent = 0.5
          readerui.doc_settings.data.last_xpointer = nil
          rolling:onReadSettings(readerui.doc_settings)
          rolling.ui.view.view_mode = "page"
          rolling.setupXpointer()
          assert.is_string(rolling.xpointer)
          assert.is_true(rolling.current_page > 1)
        end
      )

      it("should exercise document close lifecycle", function()
        rolling.current_header_height = 20
        rolling:onCloseDocument()
        assert.is_nil(rolling.current_header_height)
        assert.is_nil(rolling._stepRerenderingAutomation)
      end)

      it(
        "should handle os.rename failure gracefully when backing up old DOM",
        function()
          local logger = require("logger")
          local orig_rename = os.rename
          local orig_warn = logger.warn
          local orig_scheduleIn = UIManager.scheduleIn
          local orig_filepath = readerui.doc_settings.filepath
          local orig_dom_ver = readerui.doc_settings.data.cre_dom_version
          local orig_dom = readerui.document.dom_version
          local orig_show = rolling.showWidget
          local orig_reload = readerui.reloadDocument
          finally(function()
            os.rename = orig_rename -- luacheck: ignore 122
            logger.warn = orig_warn
            UIManager.scheduleIn = orig_scheduleIn
            rolling.showWidget = orig_show
            readerui.reloadDocument = orig_reload
            readerui.doc_settings.filepath = orig_filepath
            readerui.doc_settings.data.cre_dom_version = orig_dom_ver
            readerui.document.dom_version = orig_dom
          end)

          local warned = false
          logger.warn = function(...)
            warned = true
            orig_warn(...)
          end
          os.rename = function() -- luacheck: ignore 122
            return nil, "permission denied"
          end

          local scheduled_fn = nil
          UIManager.scheduleIn = function(_, delay, fn)
            if delay == 2 then
              scheduled_fn = fn
            else
              fn()
            end
          end

          readerui.doc_settings.filepath = "/tmp/test_backup_metadata.lua"
          readerui.doc_settings.data.cre_dom_version = 1
          readerui.document.dom_version = 2

          local shown_confirmbox = nil
          rolling.showWidget = function(self, w)
            if w.ok_callback then
              shown_confirmbox = w
            else
              orig_show(self, w)
            end
          end

          readerui.reloadDocument = function() end

          rolling:checkXPointersAndProposeDOMVersionUpgrade()
          assert.is_not_nil(shown_confirmbox)
          shown_confirmbox.ok_callback()
          if scheduled_fn then
            scheduled_fn()
          end

          assert.is_true(warned)
        end
      )

      it("handles corrupted cre_dom_version safely on onReadSettings", function()
        local orig_dom_ver = readerui.doc_settings.data.cre_dom_version
        local orig_setup = rolling.setupXpointer
        local orig_page = rolling.current_page
        finally(function()
          readerui.doc_settings.data.cre_dom_version = orig_dom_ver
          rolling.setupXpointer = orig_setup
          rolling:onGotoPage(orig_page)
        end)

        readerui.doc_settings.data.cre_dom_version = "bad"
        assert.has_no.errors(function()
          rolling:onReadSettings(readerui.doc_settings)
        end)
        assert.is_number(readerui.doc_settings:read("cre_dom_version"))
      end)
    end
  )
end)
