describe("ReaderLink module", function()
  local DocumentRegistry, ReaderUI, UIManager, sample_epub, sample_pdf, Event, Screen
  local DataStorage, DocSettings, Geom, gettext, time

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    DataStorage = require("datastorage")
    DocSettings = require("docsettings")
    DocumentRegistry = require("document/documentregistry")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    ReaderUI = require("apps/reader/readerui")
    UIManager = require("ui/uimanager")
    Screen = require("device").screen
    gettext = require("gettext")
    time = require("ui/time")
    sample_epub = "spec/front/unit/data/leaves.epub"
    sample_pdf = "spec/front/unit/data/paper.pdf"
  end)

  local readerui

  local function fastforward_ui_events()
    -- Fast forward all scheduled tasks.
    shiftScheduledTasksBy(-1e9)
    UIManager:handleInput()
  end

  after_each(function()
    if readerui then
      readerui:onExit()
      readerui:onClose()
      readerui = nil
    end
    UIManager:quit()
    UIManager._exit_code = nil
  end)

  describe("with epub", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
    end)

    it("should jump to links #nocov", function()
      readerui.rolling:onGotoPage(5)
      readerui.link:onTap(nil, { pos = { x = 320, y = 190 } })
      assert.is.same(37, readerui.rolling.current_page)
    end)

    it("should be able to go back after link jump #nocov", function()
      readerui.rolling:onGotoPage(5)
      readerui.link:onTap(nil, { pos = { x = 320, y = 190 } })
      assert.is.same(37, readerui.rolling.current_page)
      readerui.link:onGoBackLink()
      assert.is.same(5, readerui.rolling.current_page)
    end)
  end)

  describe("with pdf", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
    end)

    it("should jump to links in page mode", function()
      readerui:handleEvent(Event:new("SetScrollMode", false))
      readerui:handleEvent(Event:new("SetZoomMode", "page"))
      readerui.paging:onGotoPage(1)
      readerui.link:onTap(nil, { pos = { x = 363, y = 565 } })
      fastforward_ui_events()
      assert.is.same(22, readerui.paging.current_page)
    end)

    it("should jump to links in scroll mode", function()
      readerui:handleEvent(Event:new("SetScrollMode", true))
      readerui:handleEvent(Event:new("SetZoomMode", "page"))
      readerui.paging:onGotoPage(1)
      assert.is.same(1, readerui.paging.current_page)
      readerui.link:onTap(nil, { pos = { x = 228, y = 534 } })
      fastforward_ui_events()
      assert.truthy(
        readerui.paging.current_page == 21 or readerui.paging.current_page == 20
      )
    end)

    it("should be able to go back after link jump in page mode", function()
      readerui:handleEvent(Event:new("SetScrollMode", false))
      readerui:handleEvent(Event:new("SetZoomMode", "page"))
      readerui.paging:onGotoPage(1)
      readerui.link:onTap(nil, { pos = { x = 363, y = 565 } })
      fastforward_ui_events()
      assert.is.same(22, readerui.paging.current_page)
      readerui.link:onGoBackLink()
      assert.is.same(1, readerui.paging.current_page)
    end)

    it("should be able to go back after link jump in scroll mode", function()
      readerui:handleEvent(Event:new("SetScrollMode", true))
      readerui:handleEvent(Event:new("SetZoomMode", "page"))
      readerui.paging:onGotoPage(1)
      assert.is.same(1, readerui.paging.current_page)
      readerui.link:onTap(nil, { pos = { x = 228, y = 534 } })
      fastforward_ui_events()
      assert.truthy(
        readerui.paging.current_page == 21 or readerui.paging.current_page == 20
      )
      readerui.link:onGoBackLink()
      assert.is.same(1, readerui.paging.current_page)
    end)

    it(
      "should be able to go back to the same position after link jump in scroll mode",
      function()
        local expected_page_states = {
          {
            gamma = 1,
            offset = { x = 17, y = 0 },
            page = 3,
            page_area = {
              x = 0,
              y = 0,
              h = 800,
              w = 566,
            },
            rotation = 0,
            visible_area = {
              x = 0,
              y = 694,
              h = 106,
              w = 566,
            },
            zoom = 0.95032191328269044472,
          },
          {
            gamma = 1,
            offset = { x = 17, y = 0 },
            page = 4,
            page_area = {
              h = 800,
              w = 566,
              x = 0,
              y = 0,
            },
            rotation = 0,
            visible_area = {
              h = 686,
              w = 566,
              x = 0,
              y = 0,
            },
            zoom = 0.95032191328269044472,
          },
        }
        -- disable footer
        G_reader_settings:save("reader_footer_mode", 0)
        require("docsettings"):open(sample_pdf):purge()
        if readerui then
          readerui:onExit()
          readerui:onClose()
          readerui = nil
        end
        readerui = ReaderUI:new({
          dimen = Screen:getSize(),
          document = DocumentRegistry:openDocument(sample_pdf),
        })
        readerui:handleEvent(Event:new("SetZoomMode", "page"))
        assert.is.falsy(readerui.view.footer_visible)
        readerui.paging:onGotoPage(1)
        assert.is.same(1, readerui.paging.current_page)
        readerui.view:onSetScrollMode(true)
        assert.is.same(true, readerui.view.page_scroll)
        assert.is.same(1, readerui.paging.current_page)

        readerui.paging:onGotoViewRel(1)
        assert.is.same(2, readerui.paging.current_page)

        readerui.paging:onGotoViewRel(-1)
        assert.is.same(1, readerui.paging.current_page)

        readerui.paging:onGotoViewRel(1)
        readerui.paging:onGotoViewRel(1)
        assert.is.same(3, readerui.paging.current_page)

        readerui.paging:onGotoViewRel(-1)
        assert.is.same(2, readerui.paging.current_page)

        readerui.paging:onGotoViewRel(1)
        readerui.paging:onGotoViewRel(1)
        assert.is.same(4, readerui.paging.current_page)
        assert.are.same(expected_page_states, readerui.view.page_states)

        readerui.link:onTap(nil, { pos = { x = 164, y = 366 } })
        fastforward_ui_events()
        assert.is.same(22, readerui.paging.current_page)
        readerui.link:onGoBackLink()
        assert.is.same(3, readerui.paging.current_page)
        assert.are.same(expected_page_states, readerui.view.page_states)
      end
    )

    it("should go to nearest link on page with onGoToPageLink", function()
      readerui:handleEvent(Event:new("SetScrollMode", false))
      readerui:handleEvent(Event:new("SetZoomMode", "page"))
      readerui.paging:onGotoPage(1)
      readerui.link:onGoToPageLink({ pos = { x = 363, y = 565 } })
      fastforward_ui_events()
      assert.is.same(22, readerui.paging.current_page)
    end)
  end)

  describe("location stack management", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
    end)

    it("should add, pop, and clear location stack", function()
      local link_mod = readerui.link
      link_mod:onClearLocationStack()
      assert.is.same(0, #link_mod.location_stack)
      assert.is.same(0, #link_mod.forward_location_stack)

      link_mod:addCurrentLocationToStack({ xpointer = "/1/2/3" })
      assert.is.same(1, #link_mod.location_stack)

      local prev_pages = link_mod:getPreviousLocationPages()
      assert.truthy(prev_pages)

      local pop_loc = link_mod:popFromLocationStack()
      assert.is.same("/1/2/3", pop_loc.xpointer)
      assert.is.same(0, #link_mod.location_stack)

      link_mod:addCurrentLocationToStack({ xpointer = "/1/4/5" })
      link_mod:onClearLocationStack()
      assert.is.same(0, #link_mod.location_stack)
    end)

    it("should handle forward location stack navigation", function()
      local link_mod = readerui.link
      link_mod:onClearLocationStack()

      readerui.rolling:onGotoPage(5)
      link_mod:addCurrentLocationToStack()
      readerui.rolling:onGotoPage(37)

      assert.is.same(1, #link_mod.location_stack)
      assert.is.same(0, #link_mod.forward_location_stack)

      link_mod:onGoBackLink()
      assert.is.same(5, readerui.rolling.current_page)
      assert.is.same(0, #link_mod.location_stack)

      link_mod:onGoForwardLink()
      assert.is.same(37, readerui.rolling.current_page)
      assert.is.same(2, #link_mod.location_stack)
      assert.is.same(0, #link_mod.forward_location_stack)
    end)

    it("should compare current location to saved location", function()
      local link_mod = readerui.link
      readerui.rolling:onGotoPage(5)
      local cur_loc = link_mod:getCurrentLocation()

      local same, loc = link_mod:compareLocationToCurrent(cur_loc)
      assert.is_true(same)
      assert.is.same(cur_loc.xpointer, loc.xpointer)

      local diff_loc = { xpointer = "/different/xpointer" }
      local same_diff, _ = link_mod:compareLocationToCurrent(diff_loc)
      assert.is_false(same_diff)
    end)

    it("should notify on adding location to stack", function()
      local link_mod = readerui.link
      link_mod:onClearLocationStack()
      local res = link_mod:onAddCurrentLocationToStack(true)
      assert.is_true(res)
      assert.is.same(1, #link_mod.location_stack)

      local res2 = link_mod:onAddCurrentLocationToStackNonTouch()
      assert.is_true(res2)
      assert.is.same(2, #link_mod.location_stack)
    end)

    it(
      "should handle showAsFootnotePopup and close_callback dirty updates",
      function()
        local link_mod = readerui.link
        readerui.rolling:onGotoPage(5)
        local loc = readerui.rolling:getBookLocation()
        local orig_isLinkToFootnote = readerui.document.isLinkToFootnote
        readerui.document.isLinkToFootnote = function()
          return true, "test footnote", nil, nil, nil
        end
        local popup = link_mod:showAsFootnotePopup({
          from_xpointer = loc,
          xpointer = loc,
          link_y = 100,
        })
        assert.is_true(popup)
        for i = #UIManager._window_stack, 1, -1 do
          local w = UIManager._window_stack[i].widget
          if w ~= readerui then
            if w.close_callback then
              w.close_callback(50)
            end
            UIManager:close(w)
          end
        end
        readerui.document.isLinkToFootnote = orig_isLinkToFootnote
      end
    )
  end)

  describe("external links and custom buttons", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
    end)

    it("should generate external link dialog buttons", function()
      local link_mod = readerui.link
      local url = "https://en.wikipedia.org/wiki/Lua"
      local buttons, title = link_mod:getButtonsForExternalLinkDialog(url)
      assert.truthy(buttons)
      assert.truthy(title)
      assert.truthy(title:find("Wikipedia"))
    end)

    it("should allow registering custom external link buttons", function()
      local link_mod = readerui.link
      local custom_called = false
      link_mod:addToExternalLinkDialog("50_custom", function(this, link_url)
        return {
          text = "Custom Action",
          callback = function()
            custom_called = true
          end,
        }
      end)

      local buttons, _ =
        link_mod:getButtonsForExternalLinkDialog("https://example.com")
      local found = false
      for _, row in ipairs(buttons) do
        for _, btn in ipairs(row) do
          if btn.text == "Custom Action" then
            found = true
            btn.callback()
          end
        end
      end
      assert.is_true(found)
      assert.is_true(custom_called)
    end)

    it("should open external link dialog for supported URL schemes", function()
      local link_mod = readerui.link
      local url = "https://koreader.rocks"
      local res = link_mod:onGoToExternalLink(url)
      assert.is_true(res)
      assert.truthy(link_mod.external_link_dialog)
      UIManager:close(link_mod.external_link_dialog)
    end)

    it("should handle invalid or unsupported external link", function()
      local link_mod = readerui.link
      local fake_link = { xpointer = "invalid_scheme://test" }
      local handled = link_mod:onGotoLink(fake_link)
      assert.is_true(handled)
    end)
  end)

  describe("keyboard link selection", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
    end)

    it("should select next and prev page links", function()
      local link_mod = readerui.link
      readerui.rolling:onGotoPage(5)

      local has_link = link_mod:onSelectNextPageLink()
      if has_link then
        assert.truthy(link_mod.cur_selected_link)
        assert.is.same(1, link_mod.cur_selected_page_link_num)

        link_mod:onSelectPrevPageLink()
        assert.is_nil(link_mod.cur_selected_link)
      end
    end)

    it("should clear selected link on page and position update", function()
      local link_mod = readerui.link
      link_mod.cur_selected_link = { xpointer = "/test" }
      link_mod.cur_selected_page_link_num = 1

      link_mod:onPageUpdate()
      assert.is_nil(link_mod.cur_selected_link)
      assert.is_nil(link_mod.cur_selected_page_link_num)

      link_mod.cur_selected_link = { xpointer = "/test" }
      link_mod:onPosUpdate()
      assert.is_nil(link_mod.cur_selected_link)
    end)
  end)

  describe("swipe gestures and settings", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
    end)

    it("should handle swipe east to go back when enabled", function()
      local link_mod = readerui.link
      G_reader_settings:save("swipe_to_go_back", true)

      readerui.rolling:onGotoPage(5)
      link_mod:addCurrentLocationToStack()
      readerui.rolling:onGotoPage(37)

      local handled = link_mod:onSwipe(nil, { direction = "east" })
      assert.is_true(handled)
      assert.is.same(5, readerui.rolling.current_page)
    end)

    it("should resist empty location history swipe east", function()
      local link_mod = readerui.link
      G_reader_settings:save("swipe_to_go_back", true)
      link_mod:onClearLocationStack()

      local handled = link_mod:onSwipe(nil, { direction = "east" })
      assert.is.falsy(handled)

      link_mod.swipe_back_resist = true
      local handled_resist = link_mod:onSwipe(nil, { direction = "east" })
      assert.is_true(handled_resist)
      assert.is_false(link_mod.swipe_back_resist)
    end)

    it("should handle swipe west to jump to latest bookmark", function()
      local link_mod = readerui.link
      G_reader_settings:save("swipe_to_follow_nearest_link", false)
      G_reader_settings:save("swipe_to_jump_to_latest_bookmark", true)

      readerui.rolling:onGotoPage(10)
      table.insert(readerui.annotation.annotations, {
        datetime = "2026-07-25 12:00:00",
        page = readerui.rolling:getBookLocation(),
      })

      readerui.rolling:onGotoPage(2)
      local handled = link_mod:onSwipe(nil, { direction = "west" })
      assert.truthy(handled)
      assert.is.same(10, readerui.rolling.current_page)
    end)
  end)

  describe("main menu integration and footnote checks", function()
    before_each(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
    end)

    it("should register link items in main menu", function()
      local link_mod = readerui.link
      local menu_items = {}
      link_mod:addToMainMenu(menu_items)

      assert.truthy(menu_items.go_to_previous_location)
      assert.truthy(menu_items.go_to_next_location)

      assert.is.falsy(menu_items.go_to_previous_location.enabled_func())
      assert.is.falsy(menu_items.go_to_next_location.enabled_func())

      link_mod:addCurrentLocationToStack({ xpointer = "/test" })
      assert.is_true(menu_items.go_to_previous_location.enabled_func())

      link_mod:onGoBackLink()
      assert.is_true(menu_items.go_to_next_location.enabled_func())
    end)

    it("should handle footnote popup check in paging mode", function()
      if readerui then
        readerui:onExit()
        readerui:onClose()
        readerui = nil
      end
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      local link_mod = readerui.link
      assert.is_false(link_mod:showAsFootnotePopup({ xpointer = "/test" }))
    end)

    it("should execute built-in external link buttons", function()
      local link_mod = readerui.link
      local Device = require("device")
      local orig_openLink = Device.openLink
      local orig_setClip = Device.input.setClipboardText
      finally(function()
        Device.openLink = orig_openLink
        Device.input.setClipboardText = orig_setClip
        while #UIManager._window_stack > 0 do
          local top = UIManager._window_stack[#UIManager._window_stack].widget
          if top and top ~= readerui then
            UIManager:close(top)
          else
            break
          end
        end
      end)

      local opened_url = nil
      Device.openLink = function(self_dev, link)
        opened_url = link
      end
      local clipped_text = nil
      Device.input.setClipboardText = function(text)
        clipped_text = text
      end

      local url = "https://en.wikipedia.org/wiki/Test"
      local buttons, _ = link_mod:getButtonsForExternalLinkDialog(url)
      assert.truthy(buttons)

      -- Open dialog
      link_mod:onGoToExternalLink(url)
      assert.truthy(link_mod.external_link_dialog)

      -- Test 10_copy
      local copy_btn = link_mod._external_link_buttons["10_copy"](link_mod, url)
      copy_btn.callback()
      assert.are.equal(url, clipped_text)

      -- Test 20_qrcode
      link_mod:onGoToExternalLink(url)
      local dlg = link_mod.external_link_dialog
      local qr_btn = link_mod._external_link_buttons["20_qrcode"](link_mod, url)
      local stack_before_qr = #UIManager._window_stack
      qr_btn.callback()
      assert.are.equal(stack_before_qr, #UIManager._window_stack)
      local qr_widget =
        UIManager._window_stack[#UIManager._window_stack].widget
      assert.is_not.equal(dlg, qr_widget)
      assert.are.equal(url, qr_widget.text)
      UIManager:close(qr_widget)

      -- Test 30_browser
      link_mod:onGoToExternalLink(url)
      local browser_btn =
        link_mod._external_link_buttons["30_browser"](link_mod, url)
      browser_btn.callback()
      assert.is.same(url, opened_url)

      -- Test 90_cancel
      link_mod:onGoToExternalLink(url)
      local cancel_dlg = link_mod.external_link_dialog
      assert.is_not_nil(cancel_dlg)
      local stack_before_cancel = #UIManager._window_stack
      local cancel_btn =
        link_mod._external_link_buttons["90_cancel"](link_mod, url)
      cancel_btn.callback()
      assert.are.equal(stack_before_cancel - 1, #UIManager._window_stack)
      assert.are_not.equal(cancel_dlg, UIManager:getTopmostVisibleWidget())
    end)

    it("should test isXpointerCoherent and onGoToInternalPageLink", function()
      local link_mod = readerui.link
      assert.is_false(
        link_mod:isXpointerCoherent("/body/DocFragment/body/div/p[1]")
      )

      readerui.rolling:onGotoPage(5)
      local link_pos = { x = 320, y = 190 }
      local _, link_xpointer = readerui.document:getLinkFromPosition(link_pos)
      assert.is_string(link_xpointer)
      assert.is_true(link_mod:isXpointerCoherent(link_xpointer))

      local stack_before = #link_mod.location_stack
      link_mod:onGoToInternalPageLink({ pos = link_pos })
      assert.are.equal(stack_before + 1, #link_mod.location_stack)
      assert.are.equal(35, readerui.rolling.current_page)
    end)

    it(
      "should exercise main menu items, settings sub-menus, and spin widgets",
      function()
        local setting_keys = {
          "footnote_popup_absolute_font_size",
          "footnote_popup_relative_font_size",
          "footnote_popup_use_book_font",
          "footnote_link_in_popup",
          "link_prefer_footnote",
          "swipe_link_footnote_popup",
          "swipe_to_follow_nearest_link",
          "swipe_to_go_back",
          "swipe_to_jump_to_latest_bookmark",
          "tap_ignore_external_links",
          "tap_link_footnote_popup",
          "swipe_ignore_external_links",
          "tap_to_follow_links",
          "larger_tap_area_to_follow_links",
        }
        local orig_settings = {}
        for _, key in ipairs(setting_keys) do
          orig_settings[key] = G_reader_settings:read(key)
        end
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
        end)

        local link_mod = readerui.link
        local menu_items = {}
        link_mod:addToMainMenu(menu_items)

        local callbacks_run = 0
        local hold_callbacks_run = 0
        local dialogs_opened = 0

        local function close_dialogs()
          while #UIManager._window_stack > 0 do
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            if top and top ~= readerui then
              UIManager:close(top)
            else
              break
            end
          end
        end

        local function walk_menu(tbl)
          for _, item in ipairs(tbl) do
            if item.text_func then
              local text = item.text_func()
              assert.is_string(text)
              assert.is_true(#text > 0)
            end
            if item.checked_func then
              assert.is_boolean(item.checked_func())
            end
            if item.enabled_func then
              assert.is_boolean(item.enabled_func())
            end
            if item.callback then
              callbacks_run = callbacks_run + 1
              item.callback({ closeMenu = function() end })
              local top = UIManager._window_stack[#UIManager._window_stack]
              if top and top.widget and top.widget ~= readerui then
                dialogs_opened = dialogs_opened + 1
                if top.widget.ok_callback then
                  top.widget.ok_callback()
                end
                if top.widget.callback then
                  top.widget.callback(top.widget)
                end
                if top.widget.extra_callback then
                  top.widget.extra_callback()
                  local toggled =
                    UIManager._window_stack[#UIManager._window_stack]
                  if
                    toggled
                    and toggled.widget
                    and toggled.widget ~= readerui
                    and toggled.widget.callback
                  then
                    toggled.widget.callback(toggled.widget)
                  end
                end
                close_dialogs()
              end
            end
            if item.hold_callback then
              hold_callbacks_run = hold_callbacks_run + 1
              item.hold_callback({ closeMenu = function() end })
              local top = UIManager._window_stack[#UIManager._window_stack]
              if top and top.widget and top.widget ~= readerui then
                dialogs_opened = dialogs_opened + 1
                if top.widget.ok_callback then
                  top.widget.ok_callback()
                end
                close_dialogs()
              end
            end
            if item.sub_item_table then
              walk_menu(item.sub_item_table)
            end
          end
        end

        assert.is_table(menu_items.follow_links)
        assert.is_table(menu_items.follow_links.sub_item_table)
        walk_menu(menu_items.follow_links.sub_item_table)
        assert.is_true(callbacks_run >= 8)
        assert.is_true(hold_callbacks_run >= 1 or dialogs_opened >= 1)
        assert.is_true(
          G_reader_settings:read("footnote_popup_absolute_font_size") ~= nil
            or G_reader_settings:read("footnote_popup_relative_font_size")
              ~= nil
        )
      end
    )

    it(
      "should exercise bookmark jump, keyboard actions, and location stack",
      function()
        local link_mod = readerui.link
        -- Test onGoToLatestBookmark
        link_mod:onGoToLatestBookmark()

        -- Add annotation and test jump
        readerui.rolling:onGotoPage(10)
        table.insert(readerui.annotation.annotations, {
          datetime = "2026-08-24 12:00:00",
          page = readerui.rolling:getBookLocation(),
        })
        link_mod:onGoToLatestBookmark()

        -- Test location stack methods
        link_mod:onAddCurrentLocationToStack(true)
        link_mod:onAddCurrentLocationToStackNonTouch()
        local prev_pages = link_mod:getPreviousLocationPages()
        assert.is_table(prev_pages)
        link_mod:onGoBackLink(true)
        link_mod:onGoForwardLink()
        link_mod:onClearLocationStack(true)
        link_mod:onClearForwardLocationStack()

        -- Test onSelectNextPageLink / onSelectPrevPageLink
        link_mod:onSelectNextPageLink()
        link_mod:onSelectPrevPageLink()
        link_mod:onPageUpdate()
        link_mod:onPosUpdate()

        -- Test onGotoSelectedPageLink
        link_mod.cur_selected_link =
          { xpointer = readerui.rolling:getBookLocation() }
        link_mod:onGotoSelectedPageLink()

        -- Test event handlers
        link_mod:onGesture()
        link_mod:onPhysicalKeyboardConnected()
        link_mod:registerKeyEvents()
        link_mod:onReadSettings()

        -- Test gestures
        link_mod:onSwipe(
          nil,
          { direction = "east", pos = { x = 100, y = 100 } }
        )
        link_mod:onSwipe(
          nil,
          { direction = "west", pos = { x = 100, y = 100 } }
        )
      end
    )

    it(
      "hides online Wikipedia lookup when Device:hasNetwork() is false while keeping saved EPUB access",
      function()
        local BD = require("ui/bidi")
        local DataStorage = require("datastorage")
        local Device = require("device")
        local ffiutil = require("ffi/util")
        local gettext = require("gettext")
        local lfs = require("libs/libkoreader-lfs")
        local T = ffiutil.template

        local orig_has_network = Device.hasNetwork
        local orig_wiki_dir = G_reader_settings:read("wikipedia_save_dir")
        local orig_lastfile = G_reader_settings:read("lastfile")
        local wiki_dir = DataStorage:getDataDir() .. "/test_wiki_saved_offline"
        finally(function()
          Device.hasNetwork = orig_has_network
          G_reader_settings:save("wikipedia_save_dir", orig_wiki_dir)
          G_reader_settings:save("lastfile", orig_lastfile)
          ffiutil.purgeDir(wiki_dir)
        end)

        if readerui then
          readerui:onExit()
          readerui:onClose()
          readerui = nil
        end

        Device.hasNetwork = function()
          return false
        end
        readerui = ReaderUI:new({
          dimen = Screen:getSize(),
          document = DocumentRegistry:openDocument(sample_epub),
        })

        assert.is_nil(readerui.link._external_link_buttons["40_wiki_lookup"])
        assert.truthy(readerui.link._external_link_buttons["45_wiki_saved"])

        local unsaved_url = "https://en.wikipedia.org/wiki/HasNoNetworkUnsaved"
        local buttons, title =
          readerui.link:getButtonsForExternalLinkDialog(unsaved_url)
        for _, row in ipairs(buttons) do
          for _, btn in ipairs(row) do
            assert.are_not.equal(gettext("Read online"), btn.text)
            assert.are_not.equal(gettext("Read EPUB"), btn.text)
          end
        end
        assert.are.equal(
          T(gettext("External link:\n\n%1"), BD.url(unsaved_url)),
          title
        )

        lfs.mkdir(wiki_dir)
        local epub_path = wiki_dir .. "/HasNoNetworkSaved.EN.epub"
        local f = assert(io.open(epub_path, "wb"))
        f:write("dummy")
        f:close()
        G_reader_settings:save("wikipedia_save_dir", wiki_dir)
        G_reader_settings:save("lastfile", nil)

        local saved_url = "https://en.wikipedia.org/wiki/HasNoNetworkSaved"
        local saved_buttons =
          readerui.link:getButtonsForExternalLinkDialog(saved_url)
        local has_read_online, has_read_epub = false, false
        for _, row in ipairs(saved_buttons) do
          for _, btn in ipairs(row) do
            if btn.text == gettext("Read online") then
              has_read_online = true
            elseif btn.text == gettext("Read EPUB") then
              has_read_epub = true
            end
          end
        end
        assert.is_false(has_read_online)
        assert.is_true(has_read_epub)
      end
    )

    it(
      "toggles footnote popup font size SpinWidget mode via extra button without FixMe double-close",
      function()
        local gettext = require("gettext")
        local logger = require("logger")
        local orig_abs =
          G_reader_settings:read("footnote_popup_absolute_font_size")
        local orig_rel =
          G_reader_settings:read("footnote_popup_relative_font_size")
        local warn_spy = spy.on(logger, "warn")
        local shown_spins = {}

        finally(function()
          warn_spy:revert()
          for _, spin in ipairs(shown_spins) do
            UIManager:closeIfShown(spin)
          end
          if orig_abs == nil then
            G_reader_settings:delete("footnote_popup_absolute_font_size")
          else
            G_reader_settings:save("footnote_popup_absolute_font_size", orig_abs)
          end
          if orig_rel == nil then
            G_reader_settings:delete("footnote_popup_relative_font_size")
          else
            G_reader_settings:save("footnote_popup_relative_font_size", orig_rel)
          end
        end)

        G_reader_settings:delete("footnote_popup_absolute_font_size")
        local menu_items = {}
        readerui.link:addToMainMenu(menu_items)

        local font_size_item
        local function find_item(items)
          for _, item in ipairs(items) do
            if item.text == gettext("Set footnote popup font size") then
              font_size_item = item
              return true
            elseif item.sub_item_table and find_item(item.sub_item_table) then
              return true
            end
          end
        end
        assert.is_true(find_item(menu_items.follow_links.sub_item_table))

        local function tap_button(spin, label)
          for _, row in ipairs(spin.vgroup[#spin.vgroup][1].buttons) do
            for _, btn in ipairs(row) do
              if btn.text == label then
                btn.callback()
                return true
              end
            end
          end
          return false
        end

        font_size_item.callback()
        local spin1 = UIManager._window_stack[#UIManager._window_stack].widget
        table.insert(shown_spins, spin1)
        assert.is_true(
          tap_button(spin1, gettext("Set an absolute font size instead"))
        )
        assert.is_false(UIManager:isWindowWidget(spin1))

        local spin2 = UIManager._window_stack[#UIManager._window_stack].widget
        table.insert(shown_spins, spin2)
        assert.are_not.equal(spin1, spin2)
        assert.is_true(
          tap_button(spin2, gettext("Set a relative font size instead"))
        )
        assert.is_false(UIManager:isWindowWidget(spin2))

        local spin3 = UIManager._window_stack[#UIManager._window_stack].widget
        table.insert(shown_spins, spin3)
        assert.are_not.equal(spin2, spin3)
        assert.is_true(UIManager:isWindowWidget(spin3))

        for _, call in ipairs(warn_spy.calls) do
          assert.is_nil(tostring(call.vals[1]):match("FixMe"))
        end
      end
    )
  end)

  describe("touch-zone priorities", function()
    local function closeOverlays(rui)
      while
        UIManager:getTopmostVisibleWidget()
        and UIManager:getTopmostVisibleWidget() ~= rui
      do
        UIManager:close(UIManager:getTopmostVisibleWidget())
      end
    end

    local function openLinkBook(tag)
      local book = DataStorage:getDataDir()
        .. "/readerlink_priority_"
        .. tag
        .. ".html"
      local f = assert(io.open(book, "w"))
      local filler = {}
      for i = 1, 200 do
        table.insert(
          filler,
          "<p>Filler paragraph number "
            .. i
            .. " with enough words to push the target onto a later page.</p>"
        )
      end
      f:write(
        "<html><head><title>Link Priority</title></head><body>"
          .. '<p><a href="#target">LINKLINKLINKLINKLINKLINK</a> first paragraph text.</p>'
          .. table.concat(filler)
          .. '<p id="target">Target paragraph.</p></body></html>'
      )
      f:close()
      local rui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(book),
      })
      closeOverlays(rui)
      rui:handleEvent(Event:new("GotoPage", 1))
      return rui, book
    end

    local function cleanupLinkBook(rui, book)
      if rui then
        if rui.highlight then
          rui.highlight.select_mode = false
        end
        closeOverlays(rui)
        if rui.document then
          rui:onExit(true)
        else
          UIManager:close(rui)
        end
      end
      UIManager:quit()
      UIManager._exit_code = nil
      if book then
        DocSettings:open(book):purge()
        os.remove(DocSettings:getHistoryPath(book))
        os.remove(book)
      end
    end

    local function findLinkInTopLeft(rui)
      local zone = G_defaults:read("DTAP_ZONE_TOP_LEFT")
      local max_x = math.floor(Screen:getWidth() * zone.w) - 1
      local max_y = math.floor(Screen:getHeight() * zone.h) - 1
      for y = 1, max_y, 2 do
        for x = 1, max_x, 2 do
          if rui.link:getLinkFromGes({ pos = Geom:new({ x = x, y = y }) }) then
            return x, y
          end
        end
      end
    end

    local function dispatchTap(x, y)
      return UIManager:userInput(Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = x, y = y }),
        time = time.monotonic(),
      }):asUserInput())
    end

    it(
      "prioritizes tap_link over readerhighlight_tap when tapping a link inside a saved highlight",
      function()
        local rui, book
        finally(function()
          cleanupLinkBook(rui, book)
        end)

        rui, book = openLinkBook("highlight")
        local lx, ly = findLinkInTopLeft(rui)
        assert.is_not_nil(lx)

        rui.highlight:onHold(nil, { pos = Geom:new({ x = lx, y = ly }) })
        rui.highlight:onHoldPan(
          nil,
          { pos = Geom:new({ x = lx + 60, y = ly }) }
        )
        rui.highlight:onHoldRelease()
        rui.highlight:saveHighlight()
        rui.highlight:onExit()
        closeOverlays(rui)

        assert.are.equal(1, #rui.annotation.annotations)
        assert.are.equal(1, rui.document:getCurrentPage())
        assert.is_truthy(
          rui.link:getLinkFromGes({ pos = Geom:new({ x = lx + 20, y = ly }) })
        )

        dispatchTap(lx + 20, ly)

        assert.is_nil(rui.highlight.edit_highlight_dialog)
        assert.is_true(rui.document:getCurrentPage() > 1)
      end
    )

    it(
      "prioritizes readerhighlight_tap_select_mode over tap_link in DTAP_ZONE_TOP_LEFT when select_mode is active",
      function()
        local rui, book
        finally(function()
          cleanupLinkBook(rui, book)
        end)

        rui, book = openLinkBook("select_on")
        local lx, ly = findLinkInTopLeft(rui)
        assert.is_not_nil(lx)

        rui.highlight.select_mode = true
        dispatchTap(lx, ly)

        assert.are.equal(1, rui.document:getCurrentPage())
        local top = UIManager:getTopmostVisibleWidget()
        assert.are_not.equal(rui, top)
        assert.are.equal(
          gettext(
            "You are currently in SELECT mode.\nTo finish highlighting, long press where the highlight should end and press the HIGHLIGHT button.\nYou can also exit select mode by tapping on the start of the highlight."
          ),
          top.text
        )
      end
    )

    it(
      "follows tap_link in DTAP_ZONE_TOP_LEFT when select_mode is inactive",
      function()
        local rui, book
        finally(function()
          cleanupLinkBook(rui, book)
        end)

        rui, book = openLinkBook("select_off")
        local lx, ly = findLinkInTopLeft(rui)
        assert.is_not_nil(lx)
        assert.is_falsy(rui.highlight.select_mode)

        dispatchTap(lx, ly)

        assert.is_true(rui.document:getCurrentPage() > 1)
        assert.are.equal(rui, UIManager:getTopmostVisibleWidget())
      end
    )
  end)
end)
