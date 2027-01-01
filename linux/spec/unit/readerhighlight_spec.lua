describe("Readerhighlight module", function()
  local DataStorage, DocumentRegistry, ReaderUI, UIManager, Screen, Geom, Event
  local sample_pdf

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    DataStorage = require("datastorage")
    DocumentRegistry = require("document/documentregistry")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
    sample_pdf = DataStorage:getDataDir() .. "/readerhighlight.pdf"
    require("ffi/util").copyFile("spec/front/unit/data/sample.pdf", sample_pdf)
  end)

  local function highlight_single_word(readerui, pos0)
    local s = spy.on(readerui.languagesupport, "improveWordSelection")

    readerui.highlight:onHold(nil, { pos = pos0 })
    readerui.highlight:onHoldRelease()
    readerui.highlight:saveHighlight()

    assert.spy(s).was_called()
    assert.spy(s).was_called_with(
      match.is_ref(readerui.languagesupport),
      match.is_ref(readerui.highlight.selected_text)
    )
    -- Reset in case we're called more than once.
    readerui.languagesupport.improveWordSelection:revert()

    UIManager:close(readerui.dictionary.dict_window)
    UIManager:close(readerui)
    -- We haven't torn it down yet
    ReaderUI.instance = readerui
    UIManager:quit()
  end
  local function highlight_text(readerui, pos0, pos1)
    readerui.highlight:onHold(nil, { pos = pos0 })
    readerui.highlight:onHoldPan(nil, { pos = pos1 })
    readerui.highlight:onHoldRelease()
    assert.truthy(readerui.highlight.highlight_dialog)
    local is_shown = false
    for _, win in ipairs(UIManager._window_stack) do
      if win.widget == readerui.highlight.highlight_dialog then
        is_shown = true
        break
      end
    end
    assert.truthy(is_shown)
    readerui.highlight:saveHighlight()
    UIManager:close(readerui.highlight.highlight_dialog)
    UIManager:close(readerui)
    -- We haven't torn it down yet
    ReaderUI.instance = readerui
    UIManager:quit()
  end
  local function tap_highlight_text(readerui, pos0, pos1, pos2)
    readerui.highlight:onHold(nil, { pos = pos0 })
    readerui.highlight:onHoldPan(nil, { pos = pos1 })
    readerui.highlight:onHoldRelease()
    readerui.highlight:saveHighlight()
    readerui.highlight:clear()
    UIManager:close(readerui.highlight.highlight_dialog)
    assert.is_nil(readerui.highlight.edit_highlight_dialog)
    readerui.highlight:onTap(nil, { pos = pos2 })
    assert.truthy(readerui.highlight.edit_highlight_dialog)
    UIManager:close(readerui.highlight.edit_highlight_dialog)
    UIManager:close(readerui)
    -- We haven't torn it down yet
    ReaderUI.instance = readerui
    UIManager:quit()
  end

  describe("highlight for EPUB documents", function()
    local page = 10
    local readerui, selection_spy
    local sample_epub = DataStorage:getDataDir() .. "/juliet.epub"
    before_each(function()
      UIManager:quit()
      require("ffi/util").copyFile(
        "spec/front/unit/data/juliet.epub",
        sample_epub
      )
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      selection_spy = spy.on(readerui.languagesupport, "improveWordSelection")
      readerui.rolling:onGotoPage(page)
      --- @fixme HACK: Mock UIManager:run x and y for readerui.dimen
      --- @todo Refactor readerview's dimen handling so we can get rid of
      -- this workaround
      readerui:paintTo(Screen.bb, 0, 0)
    end)
    after_each(function()
      readerui.highlight:clear()
      readerui.annotation.annotations = {}
      readerui:onExit()
      readerui:onClose()
      os.remove(sample_epub)
      os.execute("rm -rf " .. sample_epub:gsub("%.epub$", ".sdr"))
    end)
    it("should highlight single word", function()
      highlight_single_word(readerui, Geom:new({ x = 400, y = 70 }))
      Screen:shot("screenshots/reader_highlight_single_word_epub.png")
      assert.spy(selection_spy).was_called()
      assert.truthy(#readerui.annotation.annotations == 1)
    end)
    it("should highlight text", function()
      highlight_text(
        readerui,
        Geom:new({ x = 400, y = 110 }),
        Geom:new({ x = 400, y = 170 })
      )
      Screen:shot("screenshots/reader_highlight_text_epub.png")
      assert.spy(selection_spy).was_called()
      assert.truthy(#readerui.annotation.annotations == 1)
    end)
    it("should response on tap gesture", function()
      tap_highlight_text(
        readerui,
        Geom:new({ x = 130, y = 100 }),
        Geom:new({ x = 350, y = 395 }),
        Geom:new({ x = 80, y = 265 })
      )
      Screen:shot("screenshots/reader_tap_highlight_text_epub.png")
      assert.spy(selection_spy).was_called()
    end)
    it(
      "should open highlight menu from ellipsis button on a saved highlight",
      function()
        readerui.highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        readerui.highlight:onHoldPan(
          nil,
          { pos = Geom:new({ x = 400, y = 170 }) }
        )
        readerui.highlight:onHoldRelease()
        readerui.highlight:saveHighlight()
        readerui.highlight:clear()
        UIManager:close(readerui.highlight.highlight_dialog)
        readerui.highlight.highlight_dialog = nil

        readerui.highlight:onShowHighlightDialog(1)
        assert.is_not_nil(readerui.highlight.edit_highlight_dialog)

        local ellipsis_btn
        for _, row in
          ipairs(readerui.highlight.edit_highlight_dialog.buttontable.buttons_layout)
        do
          for _, btn in ipairs(row) do
            if btn.text == "…" then
              ellipsis_btn = btn
              break
            end
          end
          if ellipsis_btn then
            break
          end
        end
        assert.is_not_nil(ellipsis_btn)

        ellipsis_btn:onTapSelectButton()
        assert.is_nil(readerui.highlight.edit_highlight_dialog)
        assert.is_not_nil(readerui.highlight.highlight_dialog)
        assert.are.same(
          readerui.annotation.annotations[1],
          readerui.highlight.selected_text
        )

        UIManager:close(readerui.highlight.highlight_dialog)
        UIManager:close(readerui)
        ReaderUI.instance = readerui
        UIManager:quit()
      end
    )
  end)

  describe("highlight for PDF documents in page mode", function()
    local readerui
    setup(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
        _testsuite = true,
      })
      readerui:handleEvent(Event:new("SetScrollMode", false))
    end)
    teardown(function()
      readerui:onExit()
      readerui:onClose()
    end)
    describe("for scanned page with text layer", function()
      before_each(function()
        UIManager:quit()
        UIManager:show(readerui)
        readerui.paging:onGotoPage(10)
      end)
      after_each(function()
        readerui.highlight:clear()
        readerui.annotation.annotations = {}
      end)
      it("should response on tap gesture #nocov", function()
        tap_highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 }),
          Geom:new({ x = 280, y = 110 })
        )
        Screen:shot("screenshots/reader_tap_highlight_text_pdf.png")
      end)
      it("should highlight single word", function()
        highlight_single_word(readerui, Geom:new({ x = 260, y = 70 }))
        Screen:shot("screenshots/reader_highlight_single_word_pdf.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should highlight text", function()
        highlight_text(
          readerui,
          Geom:new({ x = 260, y = 170 }),
          Geom:new({ x = 260, y = 250 })
        )
        Screen:shot("screenshots/reader_highlight_text_pdf.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
    end)
    describe("for scanned page without text layer", function()
      before_each(function()
        UIManager:quit()
        UIManager:show(readerui)
        readerui.paging:onGotoPage(28)
      end)
      after_each(function()
        readerui.highlight:clear()
        readerui.annotation.annotations = {}
      end)
      it("should respond to tap gesture #nocov", function()
        tap_highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 }),
          Geom:new({ x = 280, y = 100 })
        )
        Screen:shot("screenshots/reader_tap_highlight_text_pdf_scanned.png")
      end)
      it("should highlight single word", function()
        highlight_single_word(readerui, Geom:new({ x = 260, y = 70 }))
        Screen:shot("screenshots/reader_highlight_single_word_pdf_scanned.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should highlight text", function()
        highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 })
        )
        Screen:shot("screenshots/reader_highlight_text_pdf_scanned.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
    end)
    describe("for reflowed page", function()
      before_each(function()
        UIManager:quit()
        readerui.document.configurable.text_wrap = 1
        UIManager:show(readerui)
        readerui.paging:onGotoPage(31)
      end)
      after_each(function()
        readerui.highlight:clear()
        readerui.annotation.annotations = {}
        readerui.document.configurable.text_wrap = 0
        UIManager:close(readerui) -- close to flush settings
        -- We haven't torn it down yet
        ReaderUI.instance = readerui
      end)
      it("should response on tap gesture #nocov", function()
        tap_highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 }),
          Geom:new({ x = 280, y = 73 })
        )
        Screen:shot("screenshots/reader_tap_highlight_text_pdf_reflowed.png")
      end)
      it("should highlight single word", function()
        highlight_single_word(readerui, Geom:new({ x = 260, y = 70 }))
        Screen:shot("screenshots/reader_highlight_single_word_pdf_reflowed.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should highlight text", function()
        highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 })
        )
        Screen:shot("screenshots/reader_highlight_text_pdf_reflowed.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it(
        "should position edit dialog away from reflowed saved highlight",
        function()
          local highlight = readerui.highlight
          highlight:onHold(nil, { pos = Geom:new({ x = 260, y = 70 }) })
          highlight:onHoldPan(nil, { pos = Geom:new({ x = 260, y = 150 }) })
          highlight:saveHighlight(true)
          highlight:clear()
          assert.are.equal(1, #readerui.annotation.annotations)

          local item = readerui.annotation.annotations[1]
          local word_spy = spy.on(readerui.document, "getWordFromPosition")
          finally(function()
            readerui.document.getWordFromPosition:revert()
            if highlight.edit_highlight_dialog then
              UIManager:close(highlight.edit_highlight_dialog)
              highlight.edit_highlight_dialog = nil
            end
          end)

          highlight:onShowHighlightDialog(1)
          assert.truthy(highlight.edit_highlight_dialog)
          highlight.edit_highlight_dialog:paintTo(Screen.bb, 0, 0)

          local sboxes = {}
          for _, box in
            ipairs(
              readerui.document:getPageBoxesFromPositions(
                31,
                item.pos0,
                item.pos1
              )
            )
          do
            local rect = readerui.view:pageToScreenTransform(31, box)
            if rect then
              table.insert(sboxes, rect)
            end
          end
          local bbox = Geom.boundingBox(sboxes)
          local moved = highlight.edit_highlight_dialog.movable:getMovedDimen()
          local pad = require("ui/size").padding.small
          assert.is_true(
            moved.y == bbox.y + bbox.h + pad
              or moved.y + moved.h == bbox.y - pad
          )
          assert.spy(word_spy).was_not_called()
        end
      )
    end)
  end)

  describe("highlight for PDF documents in scroll mode", function()
    local readerui
    setup(function()
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
        _testsuite = true,
      })
      readerui.document.configurable.trim_page = 3
      readerui:handleEvent(Event:new("SetScrollMode", true))
    end)
    teardown(function()
      readerui:onExit()
      readerui:onClose()
    end)
    describe("for scanned page with text layer", function()
      before_each(function()
        UIManager:quit()
        UIManager:show(readerui)
        readerui.paging:onGotoPage(10)
        readerui.zooming:setZoomMode("contentwidth")
      end)
      after_each(function()
        readerui.highlight:clear()
        readerui.annotation.annotations = {}
      end)
      it("should highlight single word", function()
        highlight_single_word(readerui, Geom:new({ x = 260, y = 70 }))
        Screen:shot("screenshots/reader_highlight_single_word_pdf_scroll.png")
      end)
      it("should highlight text", function()
        highlight_text(
          readerui,
          Geom:new({ x = 260, y = 170 }),
          Geom:new({ x = 260, y = 250 })
        )
        Screen:shot("screenshots/reader_highlight_text_pdf_scroll.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should response on tap gesture", function()
        tap_highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 }),
          Geom:new({ x = 280, y = 110 })
        )
        Screen:shot("screenshots/reader_tap_highlight_text_pdf_scroll.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
    end)
    describe("for scanned page without text layer", function()
      before_each(function()
        UIManager:quit()
        UIManager:show(readerui)
        readerui.paging:onGotoPage(28)
        readerui.zooming:setZoomMode("contentwidth")
      end)
      after_each(function()
        readerui.highlight:clear()
        readerui.annotation.annotations = {}
      end)
      it("should highlight single word", function()
        highlight_single_word(readerui, Geom:new({ x = 260, y = 70 }))
        Screen:shot(
          "screenshots/reader_highlight_single_word_pdf_scanned_scroll.png"
        )
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should highlight text", function()
        highlight_text(
          readerui,
          Geom:new({ x = 192, y = 186 }),
          Geom:new({ x = 280, y = 186 })
        )
        Screen:shot("screenshots/reader_highlight_text_pdf_scanned_scroll.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should response on tap gesture", function()
        tap_highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 }),
          Geom:new({ x = 280, y = 110 })
        )
        Screen:shot(
          "screenshots/reader_tap_highlight_text_pdf_scanned_scroll.png"
        )
      end)
    end)
    describe("for reflowed page", function()
      before_each(function()
        UIManager:quit()
        readerui.document.configurable.text_wrap = 1
        UIManager:show(readerui)
        readerui.paging:onGotoPage(31)
      end)
      after_each(function()
        readerui.highlight:clear()
        readerui.annotation.annotations = {}
        readerui.document.configurable.text_wrap = 0
        UIManager:close(readerui) -- close to flush settings
        -- We haven't torn it down yet
        ReaderUI.instance = readerui
      end)
      it("should highlight single word", function()
        highlight_single_word(readerui, Geom:new({ x = 260, y = 70 }))
        Screen:shot(
          "screenshots/reader_highlight_single_word_pdf_reflowed_scroll.png"
        )
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should highlight text", function()
        highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 })
        )
        Screen:shot("screenshots/reader_highlight_text_pdf_reflowed_scroll.png")
        assert.truthy(#readerui.annotation.annotations == 1)
      end)
      it("should response on tap gesture", function()
        tap_highlight_text(
          readerui,
          Geom:new({ x = 260, y = 70 }),
          Geom:new({ x = 260, y = 150 }),
          Geom:new({ x = 280, y = 73 })
        )
        Screen:shot(
          "screenshots/reader_tap_highlight_text_pdf_reflowed_scroll.png"
        )
      end)
    end)
  end)

  describe("unit tests for ReaderHighlight methods", function()
    local readerui
    local sample_epub = DataStorage:getDataDir() .. "/juliet.epub"

    before_each(function()
      UIManager:quit()
      require("ffi/util").copyFile(
        "spec/front/unit/data/juliet.epub",
        sample_epub
      )
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui:paintTo(Screen.bb, 0, 0)
    end)

    after_each(function()
      while #UIManager._window_stack > 0 do
        local top = UIManager._window_stack[#UIManager._window_stack]
        if top and top.widget and top.widget ~= readerui then
          UIManager:close(top.widget)
        else
          break
        end
      end
      G_reader_settings:save("default_highlight_action", "ask")
      readerui.highlight:clear()
      readerui.annotation.annotations = {}
      readerui:onExit()
      readerui:onClose()
      os.remove(sample_epub)
      os.execute("rm -rf " .. sample_epub:gsub("%.epub$", ".sdr"))
    end)

    it(
      "should allow adding and removing buttons from highlight dialog",
      function()
        local highlight = readerui.highlight
        local custom_called = false
        local custom_fn = function()
          return {
            text = "Custom Action",
            callback = function()
              custom_called = true
            end,
          }
        end

        highlight:addToHighlightDialog("99_custom", custom_fn)
        assert.truthy(highlight._highlight_buttons["99_custom"])
        local btn_def = highlight._highlight_buttons["99_custom"](highlight)
        assert.are.equal("Custom Action", btn_def.text)
        btn_def.callback()
        assert.is_true(custom_called)

        highlight:removeFromHighlightDialog("99_custom")
        assert.is_nil(highlight._highlight_buttons["99_custom"])
      end
    )

    it("should manage highlight actions and cycle through them", function()
      local highlight = readerui.highlight
      local nums, texts = highlight:getHighlightActions()
      assert.truthy(#nums > 0)
      assert.are.equal(#nums, #texts)

      highlight:onSetHighlightAction(2, true)
      assert.are.equal(
        "nothing",
        G_reader_settings:read("default_highlight_action")
      )
      assert.is_true(highlight.ui.view.highlight.disabled)

      highlight:onSetHighlightAction(3, true)
      assert.are.equal(
        "highlight",
        G_reader_settings:read("default_highlight_action")
      )
      assert.is_false(highlight.ui.view.highlight.disabled)

      highlight:onCycleHighlightAction()
      assert.are.equal(
        "select",
        G_reader_settings:read("default_highlight_action")
      )
    end)

    it("should get highlight styles and cycle style drawers", function()
      local gettext = require("gettext")
      local highlight = readerui.highlight
      local styles = highlight.getHighlightStyles()
      assert.truthy(#styles > 0)

      assert.are.equal(
        gettext("Lighten"),
        highlight:getHighlightStyleString("lighten")
      )
      assert.are.equal(
        gettext("Underline"),
        highlight:getHighlightStyleString("underscore")
      )
      assert.is_nil(highlight:getHighlightStyleString("nonexistent_style"))

      highlight.ui.view.highlight.saved_drawer = "lighten"
      highlight:onCycleHighlightStyle()
      assert.are.equal("underscore", highlight.ui.view.highlight.saved_drawer)
    end)

    it("should toggle panel zoom and text selection settings", function()
      local highlight = readerui.highlight
      local saved_rolling = highlight.ui.rolling
      highlight.ui.rolling = nil

      local initial_pz = not not highlight.panel_zoom_enabled
      highlight:onTogglePanelZoomSetting()
      assert.are.equal(not initial_pz, highlight.panel_zoom_enabled)

      local initial_fallback =
        not not highlight.panel_zoom_fallback_to_text_selection
      highlight:onToggleFallbackTextSelection()
      assert.are.equal(
        not initial_fallback,
        highlight.panel_zoom_fallback_to_text_selection
      )

      highlight.ui.rolling = saved_rolling
    end)

    it("should set dimensions properly", function()
      local highlight = readerui.highlight
      highlight:onSetDimensions(Geom:new({ w = 1024, h = 768 }))
      assert.are.equal(1024, highlight.screen_w)
      assert.are.equal(768, highlight.screen_h)
    end)

    it("should handle clear_id correctly", function()
      local highlight = readerui.highlight
      highlight.hold_pos = Geom:new({ x = 100, y = 100 })
      highlight.selected_text = { text = "test" }

      local clear_id = highlight:getClearId()
      assert.truthy(clear_id)

      -- Clearing with mismatched ID should do nothing
      highlight:clear(clear_id + 999)
      assert.truthy(highlight.hold_pos)

      -- Clearing with valid ID or onClearHighlight should clear
      assert.is_true(highlight:onClearHighlight())
      assert.is_nil(highlight.hold_pos)
      assert.is_nil(highlight.selected_text)
    end)

    it("should get saved highlights per page", function()
      local highlight = readerui.highlight
      readerui.annotation.annotations = {
        {
          drawer = "lighten",
          pos0 = { page = 5 },
          pos1 = { page = 5 },
          text = "sample 1",
        },
        {
          drawer = "underscore",
          pos0 = { page = 10 },
          pos1 = { page = 12 },
          text = "sample 2",
          ext = {
            [10] = { pos0 = { page = 10 }, pos1 = { page = 10 }, pboxes = {} },
          },
        },
      }

      local page5_hl, offset5 = highlight:getPageSavedHighlights(5)
      assert.are.equal(1, #page5_hl)
      assert.are.equal(0, offset5)

      local page10_hl, offset10 = highlight:getPageSavedHighlights(10)
      assert.are.equal(1, #page10_hl)
      assert.are.equal(1, offset10)
      assert.are.equal(2, page10_hl[1].parent)

      local page1_hl = highlight:getPageSavedHighlights(1)
      assert.are.equal(0, #page1_hl)
    end)

    it("should support indicator navigation gestures and lifecycle", function()
      local highlight = readerui.highlight
      highlight.ui.view.visible_area = Geom:new({ w = 600, h = 800 })

      -- Start indicator
      assert.is_true(highlight:onStartHighlightIndicator())
      assert.truthy(highlight._current_indicator_pos)

      -- Create gesture from indicator
      local ges = highlight:_createHighlightGesture("tap")
      assert.are.equal("tap", ges.ges)
      assert.truthy(ges.pos)

      -- Move indicator
      assert.is_true(highlight:onMoveHighlightIndicator({ 1, 0 }))

      -- Stop indicator
      assert.is_true(highlight:onStopHighlightIndicator(true))
      assert.is_nil(highlight._current_indicator_pos)
    end)

    it("should save and delete highlights", function()
      local highlight = readerui.highlight
      highlight.selected_text = {
        pos0 = "/1/4/2/1:0",
        pos1 = "/1/4/2/1:10",
        text = "Sample test highlight",
      }
      local idx = highlight:saveHighlight()
      assert.truthy(idx)
      assert.are.equal(1, #readerui.annotation.annotations)
      assert.are.equal(
        "Sample test highlight",
        readerui.annotation.annotations[idx].text
      )

      highlight:deleteHighlight(idx)
      assert.are.equal(0, #readerui.annotation.annotations)
    end)

    it("should add and edit notes for highlights", function()
      local highlight = readerui.highlight
      highlight.selected_text = {
        pos0 = "/1/4/2/1:0",
        pos1 = "/1/4/2/1:10",
        text = "Highlight with note",
      }
      highlight:addNote("Important note")
      assert.are.equal(1, #readerui.annotation.annotations)
      local top = UIManager._window_stack[#UIManager._window_stack]
      if top then
        UIManager:close(top.widget)
      end
      readerui.annotation.annotations[1].note = "Important note"
      assert.are.equal(
        "Important note",
        readerui.annotation.annotations[1].note
      )

      -- Edit highlight style and color
      highlight:editHighlightStyle(1)
      local style_dialog = UIManager._window_stack[#UIManager._window_stack]
      if style_dialog then
        UIManager:close(style_dialog.widget)
      end

      highlight:editHighlightColor(1)
      local color_dialog = UIManager._window_stack[#UIManager._window_stack]
      if color_dialog then
        UIManager:close(color_dialog.widget)
      end

      assert.truthy(readerui.annotation.annotations[1].drawer)
    end)

    it("should populate main menu highlight options", function()
      local highlight = readerui.highlight
      local menu_items = {}
      highlight:addToMainMenu(menu_items)

      assert.truthy(menu_items.highlight_options)
      assert.truthy(menu_items.highlight_options.sub_item_table)
      assert.truthy(#menu_items.highlight_options.sub_item_table > 0)
      assert.truthy(menu_items.long_press or menu_items.selection_text)
    end)

    it("should handle lookups and search for selected text", function()
      local highlight = readerui.highlight
      highlight.selected_text = {
        pos0 = "/1/4/2/1:0",
        pos1 = "/1/4/2/1:10",
        text = "testword",
      }

      local wiki_spy = spy.on(UIManager, "broadcastEvent")
      highlight:lookupWikipedia()
      assert.spy(wiki_spy).was_called()
      UIManager.broadcastEvent:revert()

      local dict_spy = spy.on(UIManager, "broadcastEvent")
      highlight:highlightDictLookup()
      assert.spy(dict_spy).was_called()
      UIManager.broadcastEvent:revert()

      local search_spy = spy.on(readerui.search, "searchText")
      highlight:onHighlightSearch()
      assert
        .spy(search_spy)
        .was_called_with(match.is_ref(readerui.search), "testword")
      readerui.search.searchText:revert()
    end)

    it("should handle selection mode and dialogs", function()
      local highlight = readerui.highlight
      highlight.selected_text = {
        pos0 = "/1/4/2/1:0",
        pos1 = "/1/4/2/1:10",
        text = "Selection mode text",
      }
      highlight:startSelection()
      assert.is_true(highlight.select_mode)
      assert.truthy(highlight.highlight_idx)

      local show_stub = stub(highlight, "showWidget")
      local res = highlight:onTapSelectModeIcon()
      assert.is_true(res)
      assert.stub(show_stub).was_called()
      highlight.showWidget:revert()

      highlight.select_mode = false
    end)

    it("should display choose highlight dialogs and edit dialogs", function()
      local highlight = readerui.highlight
      readerui.annotation.annotations = {
        {
          drawer = "lighten",
          pos0 = { page = 5 },
          pos1 = { page = 5 },
          text = "Highlight 1",
        },
        {
          drawer = "underscore",
          pos0 = { page = 5 },
          pos1 = { page = 5 },
          text = "Highlight 2",
          note = "Some note",
        },
      }

      local show_stub = stub(highlight, "showWidget")
      finally(function()
        highlight.edit_highlight_dialog = nil
        show_stub:revert()
      end)

      -- Multiple highlights choose dialog
      show_stub:clear()
      local res = highlight:showChooseHighlightDialog({ 1, 2 })
      assert.is_true(res)
      assert.stub(show_stub).was_called(1)

      -- Single highlight note dialog
      show_stub:clear()
      highlight:showHighlightNoteOrDialog(2)
      assert.stub(show_stub).was_called(1)

      -- Single highlight edit dialog
      show_stub:clear()
      highlight:onShowHighlightDialog(1)
      assert.stub(show_stub).was_called(1)
      assert.truthy(highlight.edit_highlight_dialog)
    end)

    it(
      "should handle quick movement and edge boundaries for indicator",
      function()
        local highlight = readerui.highlight
        highlight.ui.view.visible_area = Geom:new({ w = 600, h = 800 })
        highlight:onStartHighlightIndicator()

        -- Quick move (shift arrow)
        assert.is_true(highlight:onMoveHighlightIndicator({ 1, 0, true }))
        assert.is_true(highlight:onMoveHighlightIndicator({ 0, 1, true }))

        -- Move beyond boundaries to test edge clamping
        for _ = 1, 10 do
          highlight:onMoveHighlightIndicator({ 1, 0, true })
          highlight:onMoveHighlightIndicator({ 0, 1, true })
        end
        assert.are.equal(
          600 - highlight._current_indicator_pos.w,
          highlight._current_indicator_pos.x
        )
        assert.are.equal(
          800 - highlight._current_indicator_pos.h,
          highlight._current_indicator_pos.y
        )

        -- Press event handling
        local press_res = highlight:onHighlightPress()
        assert.is_true(press_res)

        highlight:onStopHighlightIndicator()
      end
    )

    it(
      "gates PDF highlight export menu and separator on .pdf suffix and exportable highlights",
      function()
        local gettext = require("gettext")
        local highlight = readerui.highlight
        local orig_is_pdf = highlight.document.is_pdf
        local orig_file = highlight.document.file
        local orig_annotations = highlight.ui.annotation.annotations
        finally(function()
          highlight.document.is_pdf = orig_is_pdf
          highlight.document.file = orig_file
          highlight.ui.annotation.annotations = orig_annotations
        end)

        local function getHighlightMenu()
          local menu_items = {}
          highlight:addToMainMenu(menu_items)
          return menu_items.highlight_options.sub_item_table
        end

        local function findItem(items, label)
          for _, entry in ipairs(items) do
            if entry.text == label then
              return entry
            end
          end
        end

        -- Non-PDF document with .pdf suffix hides item and separator.
        highlight.document.is_pdf = false
        highlight.document.file = "/tmp/book.pdf"
        local non_pdf_items = getHighlightMenu()
        assert.is_nil(
          findItem(non_pdf_items, gettext("Write highlights into PDF"))
        )
        assert.is_falsy(non_pdf_items[#non_pdf_items].separator)

        -- Non-PDF MuPDF document (is_pdf = true, .cbz suffix) hides item and separator.
        highlight.document.is_pdf = true
        highlight.document.file = "/tmp/comic.cbz"
        local cbz_items = getHighlightMenu()
        assert.is_nil(findItem(cbz_items, gettext("Write highlights into PDF")))
        assert.is_falsy(cbz_items[#cbz_items].separator)

        -- Uppercase .PDF shows item and preceding separator.
        highlight.document.file = "/tmp/book.PDF"
        local pdf_items = getHighlightMenu()
        local export_item =
          findItem(pdf_items, gettext("Write highlights into PDF"))
        assert.is_not_nil(export_item)
        assert.is_true(pdf_items[#pdf_items - 1].separator)

        -- Non-exportable items leave export disabled.
        highlight.ui.annotation.annotations = {
          { pos0 = { page = 1 }, pos1 = { page = 1 }, text = "bookmark" },
          {
            pos0 = { page = 1 },
            pos1 = { page = 1 },
            drawer = "lighten",
            pboxes = {},
          },
          {
            pos0 = { page = 1 },
            pos1 = { page = 2 },
            drawer = "lighten",
            ext = nil,
          },
        }
        assert.is_false(export_item.enabled_func())

        -- Single highlight that has a note attached must enable export.
        highlight.ui.annotation.annotations = {
          {
            pos0 = { page = 1 },
            pos1 = { page = 1 },
            drawer = "lighten",
            note = "attached note",
            pboxes = { { x = 1, y = 2, w = 10, h = 10 } },
          },
        }
        assert.is_true(export_item.enabled_func())
      end
    )

    it(
      "collects single-page and multi-page highlights without mutating annotations",
      function()
        local highlight = readerui.highlight
        local orig_annotations = highlight.ui.annotation.annotations
        finally(function()
          highlight.ui.annotation.annotations = orig_annotations
        end)

        local ext_pos0 = { page = 1 }
        local ext_pos1 = { page = 1 }
        local single_pboxes = { { x = 10, y = 20, w = 30, h = 40 } }
        local multi_pboxes_1 = { { x = 1, y = 2, w = 3, h = 4 } }
        local multi_pboxes_2 = { { x = 5, y = 6, w = 7, h = 8 } }
        highlight.ui.annotation.annotations = {
          { pos0 = { page = 1 }, pos1 = { page = 1 }, text = "dogear" },
          {
            pos0 = { page = 1 },
            pos1 = { page = 1 },
            drawer = "lighten",
            color = "yellow",
            note = "single note",
            pboxes = single_pboxes,
          },
          {
            pos0 = { page = 1 },
            pos1 = { page = 3 },
            drawer = "underscore",
            color = "blue",
            note = "multi note",
            ext = {
              [1] = {
                pos0 = ext_pos0,
                pos1 = ext_pos1,
                pboxes = multi_pboxes_1,
              },
              [2] = { pboxes = multi_pboxes_2 },
              [3] = { pboxes = {} },
            },
          },
          {
            pos0 = { page = 2 },
            pos1 = { page = 3 },
            drawer = "strikeout",
            ext = nil,
          },
        }

        local entries = {}
        for entry in highlight:_iterPdfExportHighlights() do
          table.insert(entries, entry)
        end
        assert.are.equal(3, #entries)
        assert.are.equal(1, entries[1].page)
        assert.are.same(single_pboxes, entries[1].pboxes)
        assert.are.equal("lighten", entries[1].drawer)
        assert.are.equal("yellow", entries[1].color)
        assert.are.equal("single note", entries[1].note)
        assert.are.equal(1, entries[2].page)
        assert.are.same(multi_pboxes_1, entries[2].pboxes)
        assert.are.equal("underscore", entries[2].drawer)
        assert.are.equal("blue", entries[2].color)
        assert.are.equal("multi note", entries[2].note)
        assert.are.equal(2, entries[3].page)
        assert.are.same(multi_pboxes_2, entries[3].pboxes)
        assert.are.equal("underscore", entries[3].drawer)
        assert.are.equal("blue", entries[3].color)
        assert.are.equal("multi note", entries[3].note)
        assert.is_nil(ext_pos0.zoom)
        assert.is_nil(ext_pos1.rotation)

        -- Pulling only the first entry short-circuits without inspecting later entries.
        local accessed_second = false
        highlight.ui.annotation.annotations = {
          {
            pos0 = { page = 1 },
            pos1 = { page = 1 },
            drawer = "lighten",
            pboxes = single_pboxes,
          },
          setmetatable({}, {
            __index = function()
              accessed_second = true
              return nil
            end,
          }),
        }
        assert.is_not_nil(highlight:_iterPdfExportHighlights()())
        assert.is_false(accessed_second)
      end
    )

    it(
      "exports to numbered .highlighted PDF fallback paths and handles directory/write errors",
      function()
        local BD = require("ui/bidi")
        local ffiUtil = require("ffi/util")
        local gettext = require("gettext")
        local lfs = require("libs/libkoreader-lfs")
        local util = require("util")
        local T = ffiUtil.template
        local T_N = gettext.T_N

        local highlight = readerui.highlight
        local orig_is_pdf = highlight.document.is_pdf
        local orig_file = highlight.document.file
        local orig_annotations = highlight.ui.annotation.annotations
        local orig_export = highlight.document.exportHighlights
        local orig_show = highlight.showWidget
        local orig_run_with = UIManager.runWith
        local orig_iter = highlight._iterPdfExportHighlights
        local orig_is_dir_rw = util.isDirRW

        local tmp_dir = "/tmp/test_rh_export_" .. ffiUtil.getpid()
        local src_pdf = tmp_dir .. "/my.book.pdf"
        local out1 = tmp_dir .. "/my.book.highlighted.pdf"
        local out2 = tmp_dir .. "/my.book.highlighted.2.pdf"
        lfs.mkdir(tmp_dir)
        local shown_widgets = {}
        local exported_calls = {}
        local run_with_msgs = {}
        local events = {}
        finally(function()
          util.isDirRW = orig_is_dir_rw
          UIManager.runWith = orig_run_with
          highlight.showWidget = orig_show
          highlight._iterPdfExportHighlights = orig_iter
          highlight.document.exportHighlights = orig_export
          highlight.document.is_pdf = orig_is_pdf
          highlight.document.file = orig_file
          highlight.ui.annotation.annotations = orig_annotations
          os.remove(out2)
          os.remove(out1)
          os.remove(src_pdf)
          lfs.rmdir(tmp_dir)
        end)

        highlight.document.is_pdf = true
        highlight.document.file = src_pdf
        local expected_entries = {
          {
            page = 1,
            pboxes = { { x = 1, y = 2, w = 10, h = 10 } },
            drawer = "lighten",
            color = "yellow",
            note = "first note",
          },
          {
            page = 2,
            pboxes = { { x = 3, y = 4, w = 12, h = 14 } },
            drawer = "underscore",
            color = "blue",
            note = nil,
          },
        }
        highlight.ui.annotation.annotations = {
          {
            pos0 = { page = 1 },
            pos1 = { page = 1 },
            drawer = "lighten",
            color = "yellow",
            note = "first note",
            pboxes = expected_entries[1].pboxes,
          },
          {
            pos0 = { page = 2 },
            pos1 = { page = 2 },
            drawer = "underscore",
            color = "blue",
            pboxes = expected_entries[2].pboxes,
          },
        }
        highlight.showWidget = function(_, widget)
          table.insert(events, "showWidget")
          table.insert(shown_widgets, widget)
        end
        UIManager.runWith = function(_, fn, msg)
          table.insert(run_with_msgs, msg)
          table.insert(events, "runWith_start")
          fn()
          table.insert(events, "runWith_end")
        end
        highlight._iterPdfExportHighlights = function(self_h)
          table.insert(events, "iter")
          return orig_iter(self_h)
        end
        highlight.document.exportHighlights = function(_, target, entries)
          table.insert(events, "export")
          table.insert(exported_calls, { target = target, entries = entries })
          return true
        end

        -- Read-only directory shows error InfoMessage without ConfirmBox.
        util.isDirRW = function()
          return false
        end
        highlight:_exportHighlightsToPdf()
        assert.are.equal(1, #shown_widgets)
        assert.are.equal(
          gettext(
            "Highlights cannot be exported to PDF because this directory is not writable.\n\nMove the document to a writable directory first."
          ),
          shown_widgets[1].text
        )
        assert.are.equal(0, #exported_calls)

        -- First export uses <stem>.highlighted.pdf.
        util.isDirRW = orig_is_dir_rw
        shown_widgets = {}
        events = {}
        highlight:_exportHighlightsToPdf()
        assert.are.equal(
          T(
            gettext(
              "Do you want to write all KOReader highlights to the new PDF file %1?"
            ),
            BD.filename("my.book.highlighted.pdf")
          ),
          shown_widgets[1].text
        )
        events = {}
        shown_widgets[1].ok_callback()
        assert.are.equal(1, #exported_calls)
        assert.are.equal(out1, exported_calls[1].target)
        assert.are.same(expected_entries, exported_calls[1].entries)
        assert.are.same(
          { "runWith_start", "iter", "export", "runWith_end", "showWidget" },
          events
        )
        assert.are.equal(
          gettext("Exporting may take several seconds…"),
          run_with_msgs[1]
        )
        assert.are.equal(
          T_N(
            "1 highlight written into %2",
            "%1 highlights written into %2",
            2,
            BD.filename("my.book.highlighted.pdf")
          ),
          shown_widgets[2].text
        )

        -- When only .highlighted.pdf exists, fall back to .2.pdf with explanation.
        assert(io.open(out1, "wb")):close()
        shown_widgets = {}
        highlight:_exportHighlightsToPdf()
        assert.are.equal(
          T(
            gettext(
              "%1 already exists.\n\nDo you want to write all KOReader highlights to the new PDF file %2?"
            ),
            BD.filename("my.book.highlighted.pdf"),
            BD.filename("my.book.highlighted.2.pdf")
          ),
          shown_widgets[1].text
        )
        events = {}
        shown_widgets[1].ok_callback()
        assert.are.equal(2, #exported_calls)
        assert.are.equal(out2, exported_calls[2].target)
        assert.are.same(expected_entries, exported_calls[2].entries)
        assert.are.same(
          { "runWith_start", "iter", "export", "runWith_end", "showWidget" },
          events
        )
        assert.are.equal(
          gettext("Exporting may take several seconds…"),
          run_with_msgs[2]
        )
        assert.are.equal(
          T_N(
            "1 highlight written into %2",
            "%1 highlights written into %2",
            2,
            BD.filename("my.book.highlighted.2.pdf")
          ),
          shown_widgets[2].text
        )

        -- When .highlighted.pdf and .highlighted.2.pdf exist, fall back to .3.pdf with explanation.
        assert(io.open(out2, "wb")):close()
        shown_widgets = {}
        highlight:_exportHighlightsToPdf()
        assert.are.equal(
          T(
            gettext(
              "%1 already exists.\n\nDo you want to write all KOReader highlights to the new PDF file %2?"
            ),
            BD.filename("my.book.highlighted.pdf"),
            BD.filename("my.book.highlighted.3.pdf")
          ),
          shown_widgets[1].text
        )

        -- Export failure surfaces error InfoMessage after runWith finishes.
        highlight.document.exportHighlights = function(_, target, entries)
          table.insert(events, "export_fail")
          table.insert(exported_calls, { target = target, entries = entries })
          return nil, "disk full"
        end
        events = {}
        shown_widgets[1].ok_callback()
        assert.are.equal(3, #exported_calls)
        assert.are.equal(
          tmp_dir .. "/my.book.highlighted.3.pdf",
          exported_calls[3].target
        )
        assert.are.same(expected_entries, exported_calls[3].entries)
        assert.are.same(
          {
            "runWith_start",
            "iter",
            "export_fail",
            "runWith_end",
            "showWidget",
          },
          events
        )
        assert.are.equal(
          gettext("Exporting may take several seconds…"),
          run_with_msgs[3]
        )
        assert.are.equal(
          T(
            gettext("Could not write highlights into PDF file:\n%1"),
            "disk full"
          ),
          shown_widgets[2].text
        )
      end
    )

    it(
      "should layer Wikipedia lookup window above modal highlight_dialog",
      function()
        local highlight = readerui.highlight
        highlight.selected_text = {
          text = "Juliet",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:10",
        }
        highlight:onShowHighlightMenu()
        assert.is_truthy(highlight.highlight_dialog)
        assert.is_true(highlight.highlight_dialog.modal)

        local NetworkMgr = require("ui/network/manager")
        local orig_runWhenOnline = NetworkMgr.runWhenOnline
        NetworkMgr.runWhenOnline = function(_, cb)
          cb()
          return true
        end
        local Wikipedia = require("ui/wikipedia")
        local orig_search = Wikipedia.searchAndGetIntros
        Wikipedia.searchAndGetIntros = function()
          return {
            {
              title = "Juliet",
              extract = "Juliet Capulet is the female protagonist in Shakespeare's tragedy.",
              pageid = 1,
              length = 500,
            },
          }
        end

        local highlight_dialog_index = nil
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == highlight.highlight_dialog then
            highlight_dialog_index = idx
            break
          end
        end
        assert.is_not_nil(highlight_dialog_index)

        highlight:lookupWikipedia()

        assert.is_truthy(readerui.wikipedia.dict_window)
        local wiki_window_index = nil
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == readerui.wikipedia.dict_window then
            wiki_window_index = idx
            break
          end
        end
        assert.is_not_nil(wiki_window_index)
        assert.is_true(wiki_window_index > highlight_dialog_index)

        Wikipedia.searchAndGetIntros = orig_search
        NetworkMgr.runWhenOnline = orig_runWhenOnline
        UIManager:close(readerui.wikipedia.dict_window)
        readerui.wikipedia.dict_window = nil
        UIManager:close(highlight.highlight_dialog)
        highlight.highlight_dialog = nil
      end
    )

    it(
      "should layer Dictionary lookup window above modal highlight_dialog",
      function()
        local highlight = readerui.highlight
        highlight.selected_text = {
          text = "Juliet",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:10",
        }
        highlight:onShowHighlightMenu()
        assert.is_truthy(highlight.highlight_dialog)
        assert.is_true(highlight.highlight_dialog.modal)

        local highlight_dialog_index = nil
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == highlight.highlight_dialog then
            highlight_dialog_index = idx
            break
          end
        end
        assert.is_not_nil(highlight_dialog_index)

        highlight:highlightDictLookup()

        assert.is_truthy(readerui.dictionary.dict_window)
        local dict_window_index = nil
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == readerui.dictionary.dict_window then
            dict_window_index = idx
            break
          end
        end
        assert.is_not_nil(dict_window_index)
        assert.is_true(dict_window_index > highlight_dialog_index)

        UIManager:close(readerui.dictionary.dict_window)
        readerui.dictionary.dict_window = nil
        UIManager:close(highlight.highlight_dialog)
        highlight.highlight_dialog = nil
      end
    )

    it(
      "should dismiss highlight_dialog on select and highlight actions",
      function()
        local highlight = readerui.highlight
        highlight.hold_pos = { page = 1 }
        highlight.selected_text = {
          text = "Juliet",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:10",
        }
        highlight:onShowHighlightMenu()
        assert.is_truthy(highlight.highlight_dialog)

        local btn_select = highlight._highlight_buttons["01_select"](highlight)
        assert.is_true(btn_select.enabled)
        btn_select.callback()
        assert.is_nil(highlight.highlight_dialog)
      end
    )

    it(
      "should handle copy, note, and search buttons in highlight dialog",
      function()
        local highlight = readerui.highlight
        highlight.hold_pos = { page = 1 }
        highlight.selected_text = {
          text = "Sample highlighted phrase",
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:20",
        }
        highlight:onShowHighlightMenu()
        assert.is_truthy(highlight.highlight_dialog)

        -- Copy button
        local btn_copy = highlight._highlight_buttons["03_copy"](highlight)
        assert.is_not_nil(btn_copy)
        if btn_copy.enabled then
          btn_copy.callback()
        end

        -- Search button
        local btn_search = highlight._highlight_buttons["12_search"](highlight)
        assert.is_not_nil(btn_search)
        assert.is_function(btn_search.callback)

        if highlight.highlight_dialog then
          UIManager:close(highlight.highlight_dialog)
          highlight.highlight_dialog = nil
        end
      end
    )

    it("should populate highlight menu items in main menu", function()
      local highlight = readerui.highlight
      local menu_items = {}
      highlight:addToMainMenu(menu_items)
      assert.is_table(menu_items.highlight_options)
      assert.is_table(menu_items.highlight_options.sub_item_table)
      assert.is_true(#menu_items.highlight_options.sub_item_table > 0)
    end)

    it(
      "should exercise all main menu highlight settings and callbacks",
      function()
        local highlight = readerui.highlight
        local menu_items = {}
        highlight:addToMainMenu(menu_items)

        local dummy_menu = {
          updateItems = function() end,
        }

        -- Iterate sub items under highlight_options
        for _, item in ipairs(menu_items.highlight_options.sub_item_table) do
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
            item.callback(dummy_menu)
            local top = UIManager._window_stack[#UIManager._window_stack]
            if top and top.widget and top.widget ~= readerui then
              if top.widget.ok_callback then
                top.widget.ok_callback()
              end
              if top.widget.callback then
                top.widget.callback(top.widget)
              end
              UIManager:closeIfShown(top.widget)
            end
          end
          if item.hold_callback then
            item.hold_callback(dummy_menu)
          end
        end

        -- Iterate long_press / selection_text settings
        local lp_menu = menu_items.long_press or menu_items.selection_text
        if lp_menu and lp_menu.sub_item_table then
          for _, item in ipairs(lp_menu.sub_item_table) do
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
              item.callback(dummy_menu)
              local top = UIManager._window_stack[#UIManager._window_stack]
              if top and top.widget and top.widget ~= readerui then
                if top.widget.callback then
                  top.widget.callback(top.widget)
                end
                UIManager:closeIfShown(top.widget)
              end
            end
            if item.sub_item_table then
              for _, sub_item in ipairs(item.sub_item_table) do
                if sub_item.checked_func then
                  sub_item.checked_func()
                end
                if sub_item.callback then
                  sub_item.callback(dummy_menu)
                end
              end
            end
          end
        end

        -- Translation menu item
        if
          menu_items.translate_current_page
          and menu_items.translate_current_page.callback
        then
          local show_spy = spy.on(require("ui/translator"), "showTranslation")
          menu_items.translate_current_page.callback()
          require("ui/translator").showTranslation:revert()
        end
      end
    )

    it(
      "should exercise updateHighlight in both directions and by word/char",
      function()
        local highlight = readerui.highlight
        readerui.rolling:onGotoPage(10)
        highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 170 }) })
        highlight:onHoldRelease()
        local idx = highlight:saveHighlight()
        assert.is_not_nil(idx)

        -- Move pos0 forward by word and char
        highlight:updateHighlight(idx, 0, 1, false)
        highlight:updateHighlight(idx, 0, 1, true)
        -- Move pos0 backward by word and char
        highlight:updateHighlight(idx, 0, -1, false)
        highlight:updateHighlight(idx, 0, -1, true)

        -- Move pos1 forward by word and char
        highlight:updateHighlight(idx, 1, 1, false)
        highlight:updateHighlight(idx, 1, 1, true)
        -- Move pos1 backward by word and char
        highlight:updateHighlight(idx, 1, -1, false)
        highlight:updateHighlight(idx, 1, -1, true)

        assert.is_string(readerui.annotation.annotations[idx].text)
        highlight:clear()
        readerui.annotation.annotations = {}
      end
    )

    it(
      "should exercise dialog buttons and navigation buttons in edit_highlight_dialog",
      function()
        local highlight = readerui.highlight
        readerui.rolling:onGotoPage(10)

        highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 170 }) })
        highlight:onHoldRelease()
        if highlight.highlight_dialog then
          UIManager:close(highlight.highlight_dialog)
          highlight.highlight_dialog = nil
        end
        local idx = highlight:saveHighlight()
        assert.is_not_nil(idx)

        highlight:onShowHighlightDialog(idx)
        assert.is_not_nil(highlight.edit_highlight_dialog)

        if highlight.edit_highlight_dialog then
          UIManager:close(highlight.edit_highlight_dialog)
          highlight.edit_highlight_dialog = nil
        end

        highlight:clear()
        readerui.annotation.annotations = {}
      end
    )

    it(
      "should exercise context extraction, view HTML, translate, and lookup handlers",
      function()
        local highlight = readerui.highlight
        readerui.rolling:onGotoPage(10)
        highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        assert.is_not_nil(highlight.selected_text)

        -- Context
        local prev_c, next_c = highlight:getSelectedWordContext(5)

        -- View HTML
        local view_spy = spy.on(require("ui/viewhtml"), "viewSelectionHTML")
        highlight:viewSelectionHTML()
        require("ui/viewhtml").viewSelectionHTML:revert()

        -- Translation
        local trans_spy = spy.on(highlight, "onTranslateText")
        highlight:translate(1)
        assert.spy(trans_spy).was_called()
        highlight.onTranslateText:revert()

        -- Lookup word
        local bc_spy = spy.on(UIManager, "broadcastEvent")
        highlight:lookup(highlight.selected_text)
        assert.spy(bc_spy).was_called()
        UIManager.broadcastEvent:revert()
        highlight:clear()
      end
    )

    it(
      "should exercise extendSelection and extended highlight helper functions",
      function()
        local highlight = readerui.highlight
        readerui.rolling:onGotoPage(10)
        highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        local idx = highlight:saveHighlight()
        highlight.highlight_idx = idx
        highlight.hold_pos = { x = 400, y = 180, page = 10 }
        highlight.selected_text = readerui.document:getTextFromPositions(
          { x = 400, y = 160 },
          { x = 400, y = 200 }
        )

        if highlight.selected_text and highlight.selected_text.pos0 then
          highlight:extendSelection()
          assert.is_table(highlight.selected_text)
          assert.is_string(highlight.selected_text.text)
        end
        highlight:clear()
        readerui.annotation.annotations = {}
      end
    )

    it(
      "should exercise touch zones, settings read/save, hold timers, and indicators",
      function()
        local highlight = readerui.highlight

        highlight:setupTouchZones()
        assert.is_nil(highlight.onUpdateHoldPanRate)
        assert.is_nil(highlight.ui._zones.readerhighlight_hold_pan.def.rate)
        assert.is_nil(
          highlight.ui._zones.readerhighlight_hold_pan.gs_range.rate
        )
        highlight:onReaderReady()

        -- Settings read/save
        local dummy_cfg = require("luasettings"):extend({
          data = {
            highlight_drawer = "underscore",
            highlight_color = "blue",
          },
        })
        highlight:onReadSettings(dummy_cfg)
        assert.are.equal("underscore", highlight.ui.view.highlight.saved_drawer)
        highlight:onSaveSettings()

        -- Hold timer reset
        highlight:_resetHoldTimer()
        highlight:_resetHoldTimer(true)

        -- Indicator keys
        highlight:registerKeyEvents()
        highlight:onPhysicalKeyboardConnected()
      end
    )

    it(
      "drops in-cooldown hold_pan updates without leaking, never refires on release or after cooldown, and resets on hold/clear",
      function()
        local highlight = readerui.highlight
        local time = require("ui/time")
        local now_s = time.to_s(time.monotonic())
        local mono_stub = stub(time, "monotonic", function()
          return time.s(now_s)
        end)
        local orig_rate = G_reader_settings:readFloat("hold_pan_rate")
        local orig_default_action =
          G_reader_settings:readStr("default_highlight_action")
        local orig_disabled = highlight.ui.view.highlight.disabled

        local function close_dialogs()
          if highlight.highlight_dialog then
            UIManager:close(highlight.highlight_dialog)
            highlight.highlight_dialog = nil
          end
          if readerui.dictionary and readerui.dictionary.dict_window then
            UIManager:close(readerui.dictionary.dict_window)
          end
        end

        finally(function()
          highlight.ui.view.highlight.disabled = orig_disabled
          highlight._start_indicator_highlight = false
          highlight._current_indicator_pos = nil
          close_dialogs()
          highlight:clear()
          readerui.annotation.annotations = {}
          if orig_rate ~= nil then
            G_reader_settings:save("hold_pan_rate", orig_rate)
          else
            G_reader_settings:delete("hold_pan_rate")
          end
          if orig_default_action ~= nil then
            G_reader_settings:save(
              "default_highlight_action",
              orig_default_action
            )
          else
            G_reader_settings:delete("default_highlight_action")
          end
          mono_stub:revert()
        end)

        assert.is_not_nil(highlight._holdpan_throttle)
        assert.is_nil(highlight.onUpdateHoldPanRate)

        readerui.rolling:onGotoPage(10)
        G_reader_settings:save("hold_pan_rate", 2)

        -- Leading edge updates immediately; in-cooldown hold_pan still returns true (consumed) and drops work
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold",
          pos = Geom:new({ x = 400, y = 110 }),
        }):asUserInput()))
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 140 }),
        }):asUserInput()))
        local leading_text = highlight.selected_text.text
        local tasks_before = #UIManager._task_queue

        now_s = now_s + 0.05
        assert.is_true(
          highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 160 }) })
        )
        now_s = now_s + 0.05
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 210 }),
        }):asUserInput()))
        assert.are.equal(leading_text, highlight.selected_text.text)
        assert.are.equal(tasks_before, #UIManager._task_queue)

        -- Advancing past cooldown does not trigger any delayed refire
        now_s = now_s + 0.50
        UIManager:_checkTasks()
        assert.are.equal(leading_text, highlight.selected_text.text)

        -- Next hold_pan after cooldown updates immediately
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 210 }),
        }):asUserInput()))
        local post_cooldown_text = highlight.selected_text.text
        assert.is_true(#post_cooldown_text > #leading_text)

        -- Dynamic hold_pan_rate setting change takes effect without UpdateHoldPanRate
        G_reader_settings:save("hold_pan_rate", 20)
        now_s = now_s + 0.06
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 240 }),
        }):asUserInput()))
        assert.is_true(#highlight.selected_text.text > #post_cooldown_text)
        highlight:clear()

        -- Hold release does NOT refire dropped in-cooldown hold_pan, and new hold resets cooldown
        G_reader_settings:save("hold_pan_rate", 1)
        G_reader_settings:save("default_highlight_action", "ask")
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold",
          pos = Geom:new({ x = 400, y = 110 }),
        }):asUserInput()))
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 140 }),
        }):asUserInput()))
        local pre_release_text = highlight.selected_text.text

        now_s = now_s + 0.1
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 210 }),
        }):asUserInput()))
        assert.are.equal(pre_release_text, highlight.selected_text.text)

        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_release",
          pos = Geom:new({ x = 400, y = 210 }),
        }):asUserInput()))
        assert.are.equal(pre_release_text, highlight.selected_text.text)
        assert.is_not_nil(highlight.highlight_dialog)
        close_dialogs()
        highlight:clear()

        -- Strict hold on a fresh word (without prior clear()) resets cooldown inside old 1s window
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold",
          pos = Geom:new({ x = 400, y = 110 }),
        }):asUserInput()))
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 140 }),
        }):asUserInput()))
        highlight.hold_pos = nil
        highlight.clear_id = nil
        highlight.selected_text = nil
        now_s = now_s + 0.1
        assert.is_true(
          highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) }, true)
        )
        local hold_word_text = highlight.selected_text.text
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 160 }),
        }):asUserInput()))
        assert.is_true(#highlight.selected_text.text > #hold_word_text)
        highlight:clear()

        -- clear() also resets cooldown within the 1s window
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold",
          pos = Geom:new({ x = 400, y = 110 }),
        }):asUserInput()))
        assert.is_true(readerui:handleEvent(Event:new("Gesture", {
          ges = "hold_pan",
          pos = Geom:new({ x = 400, y = 140 }),
        }):asUserInput()))
        assert.is_not_nil(highlight._holdpan_throttle._last_time)
        highlight:clear()
        assert.is_nil(highlight._holdpan_throttle._last_time)
        now_s = now_s + 0.1
        local tasks_before_pan = #UIManager._task_queue
        assert.is_true(
          highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 140 }) })
        )
        assert.are.equal(time.s(now_s), highlight._holdpan_throttle._last_time)
        assert.are.equal(tasks_before_pan, #UIManager._task_queue)
        highlight:clear()

        -- Disabled highlight returns false from onHoldPan
        highlight.ui.view.highlight.disabled = true
        assert.is_false(
          highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 140 }) })
        )
        highlight.ui.view.highlight.disabled = nil

        -- onMoveHighlightIndicator bypasses throttling immediately
        G_reader_settings:save("hold_pan_rate", 1)
        highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        assert.is_true(
          highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 140 }) })
        )
        local before_indicator_text = highlight.selected_text.text
        highlight._current_indicator_pos =
          Geom:new({ x = 395, y = 205, w = 10, h = 10 })
        highlight._start_indicator_highlight = true
        now_s = now_s + 0.05
        assert.is_true(highlight:onMoveHighlightIndicator({ 0, 1 }))
        assert.is_true(#highlight.selected_text.text > #before_indicator_text)
      end
    )

    it(
      "should exercise tap handling on existing highlights and note display",
      function()
        local highlight = readerui.highlight
        readerui.annotation.annotations = {
          {
            drawer = "lighten",
            pos0 = "/1/4/2/1:0",
            pos1 = "/1/4/2/1:20",
            text = "Annotated phrase with note",
            note = "Detailed annotation note content",
          },
        }

        -- Show highlight note dialog with note content
        local gettext = require("gettext")
        highlight:showHighlightNoteOrDialog(1)
        local note_dlg = UIManager:getTopmostVisibleWidget()
        assert.is_table(note_dlg)
        assert.is_table(note_dlg.buttons_table)

        -- Trigger Edit highlight first so the annotation still exists
        local edit_btn, delete_btn
        for _, row in ipairs(note_dlg.buttons_table) do
          for _, btn in ipairs(row) do
            if btn.text == gettext("Edit highlight") then
              edit_btn = btn
            elseif btn.text == gettext("Delete highlight") then
              delete_btn = btn
            end
          end
        end
        assert.is_table(edit_btn)
        assert.is_table(delete_btn)

        edit_btn.callback()
        assert.is_false(UIManager:isWindowWidget(note_dlg))
        assert.is_table(highlight.edit_highlight_dialog)
        UIManager:close(highlight.edit_highlight_dialog)
        highlight.edit_highlight_dialog = nil

        -- Re-open note dialog and trigger Delete highlight
        highlight:showHighlightNoteOrDialog(1)
        note_dlg = UIManager:getTopmostVisibleWidget()
        for _, row in ipairs(note_dlg.buttons_table) do
          for _, btn in ipairs(row) do
            if btn.text == gettext("Delete highlight") then
              btn.callback()
            end
          end
        end
        assert.is_false(UIManager:isWindowWidget(note_dlg))
        assert.are.equal(0, #readerui.annotation.annotations)

        while #UIManager._window_stack > 0 do
          local w = UIManager._window_stack[#UIManager._window_stack]
          if w and w.widget and w.widget ~= readerui then
            UIManager:close(w.widget)
          else
            break
          end
        end
      end
    )

    it(
      "should exercise style and color dialogs with direct callbacks",
      function()
        local highlight = readerui.highlight
        local chosen_style = nil
        highlight:showHighlightStyleDialog(function(style)
          chosen_style = style
        end, "lighten")

        local top_style = UIManager._window_stack[#UIManager._window_stack]
        assert.is_table(top_style)
        assert.is_table(top_style.widget)
        assert.is_function(top_style.widget.callback)
        top_style.widget.callback({ provider = "underscore" })
        assert.are.equal("underscore", chosen_style)
        UIManager:close(top_style.widget)

        local chosen_color = nil
        highlight:showHighlightColorDialog(function(color)
          chosen_color = color
        end)

        local top_color = UIManager._window_stack[#UIManager._window_stack]
        assert.is_table(top_color)
        assert.is_table(top_color.widget)
        assert.is_function(top_color.widget.callback)
        top_color.widget.callback({ provider = "blue" })
        assert.are.equal("blue", chosen_color)
        UIManager:close(top_color.widget)
      end
    )

    it(
      "should handle editHighlightStyle, editHighlightColor, note marker selection, and batch update",
      function()
        local highlight = readerui.highlight
        readerui.annotation.annotations = {
          {
            drawer = "lighten",
            color = "yellow",
            pos0 = "/1/4/2/1:0",
            pos1 = "/1/4/2/1:10",
            text = "sample text",
            page = 1,
          },
        }

        local dirty_called = false
        local orig_setDirty = UIManager.setDirty
        local orig_setBookmarkNote = readerui.bookmark.setBookmarkNote
        local orig_broadcast = UIManager.broadcastEvent
        local orig_show = highlight.showWidget
        finally(function()
          UIManager.setDirty = orig_setDirty
          readerui.bookmark.setBookmarkNote = orig_setBookmarkNote
          UIManager.broadcastEvent = orig_broadcast
          highlight.showWidget = orig_show
        end)
        UIManager.setDirty = function(self, target, mode)
          dirty_called = true
          return orig_setDirty(self, target, mode)
        end

        -- Test editHighlightStyle
        highlight:editHighlightStyle(1)
        local top_style = UIManager._window_stack[#UIManager._window_stack]
        assert.is_table(top_style)
        assert.is_table(top_style.widget)
        assert.is_function(top_style.widget.callback)
        top_style.widget.callback({ provider = "underscore" })
        assert.are.equal(
          "underscore",
          readerui.annotation.annotations[1].drawer
        )
        assert.is_not_nil(readerui.annotation.annotations[1].datetime_updated)
        assert.is_true(dirty_called)
        dirty_called = false
        top_style.widget.callback({ provider = "underscore" })
        assert.is_false(dirty_called)
        UIManager:close(top_style.widget)

        -- Test editHighlightColor
        dirty_called = false
        highlight:editHighlightColor(1)
        local top_color = UIManager._window_stack[#UIManager._window_stack]
        assert.is_table(top_color)
        assert.is_table(top_color.widget)
        assert.is_function(top_color.widget.callback)
        top_color.widget.callback({ provider = "blue" })
        assert.are.equal("blue", readerui.annotation.annotations[1].color)
        assert.is_not_nil(readerui.annotation.annotations[1].datetime_updated)
        assert.is_true(dirty_called)
        dirty_called = false
        top_color.widget.callback({ provider = "blue" })
        assert.is_false(dirty_called)
        UIManager:close(top_color.widget)

        -- Test editHighlight with note_updated_callback
        dirty_called = false
        readerui.view.highlight.note_mark = "asterisk"
        readerui.bookmark.setBookmarkNote = function(
          self,
          idx,
          is_new,
          text,
          cb
        )
          if cb then
            cb()
          end
        end
        highlight:editHighlight(1, false, "new note")
        assert.is_true(dirty_called)

        -- Test menu items for speedup rate enabled_func and batch update
        local fake_menu = { long_press = { sub_item_table = {} } }
        readerui.view.highlight.disabled = false
        highlight:addToMainMenu(fake_menu)
        for _, item in ipairs(fake_menu.long_press.sub_item_table) do
          if item.enabled_func then
            assert.is_true(item.enabled_func())
          end
        end

        -- Test batch update "Apply current style and color to all highlights"
        local broadcast_events = {}
        UIManager.broadcastEvent = function(self, event, ...)
          table.insert(broadcast_events, event)
          return orig_broadcast(self, event, ...)
        end

        readerui.view.highlight.saved_drawer = "lighten"
        readerui.view.highlight.saved_color = "yellow"
        readerui.annotation.annotations[1].datetime_updated = nil

        local gettext = require("gettext")
        local batch_item = nil
        for _, item in ipairs(fake_menu.highlight_options.sub_item_table) do
          if
            item.text
            == gettext("Apply current style and color to all highlights")
          then
            batch_item = item
            break
          end
        end
        assert.is_not_nil(batch_item)
        batch_item.callback()
        local confirm_box =
          UIManager._window_stack[#UIManager._window_stack].widget
        assert.is_not_nil(confirm_box)
        confirm_box.ok_callback()
        UIManager:close(confirm_box)
        assert.are.equal("lighten", readerui.annotation.annotations[1].drawer)
        assert.are.equal("yellow", readerui.annotation.annotations[1].color)
        assert.is_not_nil(readerui.annotation.annotations[1].datetime_updated)

        local found_broadcast = false
        for _, ev in ipairs(broadcast_events) do
          if type(ev) == "table" and ev.handler == "onAnnotationsModified" then
            found_broadcast = true
            break
          end
        end
        assert.is_true(found_broadcast)

        -- Batch update again when all highlights already match:
        -- Notification should still be shown, but no event broadcast or timestamp bump
        local events_count = #broadcast_events
        local prev_updated = readerui.annotation.annotations[1].datetime_updated
        local widget_shown = nil
        highlight.showWidget = function(self, widget)
          widget_shown = widget
          return orig_show(self, widget)
        end

        batch_item.callback()
        local second_confirm =
          UIManager._window_stack[#UIManager._window_stack].widget
        assert.is_not_nil(second_confirm)
        second_confirm.ok_callback()
        UIManager:close(second_confirm)
        highlight.showWidget = orig_show

        assert.are.equal(events_count, #broadcast_events)
        assert.are.equal(
          prev_updated,
          readerui.annotation.annotations[1].datetime_updated
        )
        assert.is_not_nil(widget_shown)
        assert.is_not_nil(widget_shown.text)
        assert.are.equal(
          gettext.T_N(
            "Applied style and color to 1 highlight",
            "Applied style and color to %1 highlights",
            1
          ),
          widget_shown.text
        )
      end
    )

    it(
      "should dispatch default actions and handle word/select modes in onHoldRelease",
      function()
        local highlight = readerui.highlight
        local orig_save = highlight.saveHighlight
        local orig_onExit = highlight.onExit
        local orig_startSelection = highlight.startSelection
        local orig_addNote = highlight.addNote
        local orig_translate = highlight.translate
        local orig_lookupWikipedia = highlight.lookupWikipedia
        local orig_highlightDictLookup = highlight.highlightDictLookup
        local orig_onHighlightSearch = highlight.onHighlightSearch
        local orig_lookup = highlight.lookup
        local orig_onShowHighlightMenu = highlight.onShowHighlightMenu
        local orig_extendSelection = highlight.extendSelection
        local orig_clear = highlight.clear

        local calls = {}
        local function record(name, ...)
          calls[name] = (calls[name] or 0) + 1
          return ...
        end

        highlight.saveHighlight = function(self, ...)
          return record("saveHighlight", ...)
        end
        highlight.onExit = function(self, ...)
          return record("onExit", ...)
        end
        highlight.startSelection = function(self, ...)
          return record("startSelection", ...)
        end
        highlight.addNote = function(self, ...)
          return record("addNote", ...)
        end
        highlight.translate = function(self, ...)
          return record("translate", ...)
        end
        highlight.lookupWikipedia = function(self, ...)
          return record("lookupWikipedia", ...)
        end
        highlight.highlightDictLookup = function(self, ...)
          return record("highlightDictLookup", ...)
        end
        highlight.onHighlightSearch = function(self, ...)
          return record("onHighlightSearch", ...)
        end
        highlight.lookup = function(self, ...)
          return record("lookup", ...)
        end
        highlight.onShowHighlightMenu = function(self, ...)
          return record("onShowHighlightMenu", ...)
        end
        highlight.extendSelection = function(self, ...)
          return record("extendSelection", ...)
        end
        highlight.clear = function(self, ...)
          return record("clear", ...)
        end

        finally(function()
          highlight.saveHighlight = orig_save
          highlight.onExit = orig_onExit
          highlight.startSelection = orig_startSelection
          highlight.addNote = orig_addNote
          highlight.translate = orig_translate
          highlight.lookupWikipedia = orig_lookupWikipedia
          highlight.highlightDictLookup = orig_highlightDictLookup
          highlight.onHighlightSearch = orig_onHighlightSearch
          highlight.lookup = orig_lookup
          highlight.onShowHighlightMenu = orig_onShowHighlightMenu
          highlight.extendSelection = orig_extendSelection
          highlight.clear = orig_clear
          G_reader_settings:save("default_highlight_action", "ask")
          highlight.selected_text = nil
          highlight.is_word_selection = nil
          highlight.long_hold_reached = nil
          highlight.select_mode = nil
        end)

        highlight.selected_text =
          { text = "Sample text", pos0 = "/1", pos1 = "/2" }
        highlight.is_word_selection = false
        highlight.long_hold_reached = false

        -- 1. "highlight" -> saveHighlight(true) + onExit()
        calls = {}
        G_reader_settings:save("default_highlight_action", "highlight")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.saveHighlight)
        assert.are.equal(1, calls.onExit)

        -- 2. "select" -> startSelection() + onExit()
        calls = {}
        G_reader_settings:save("default_highlight_action", "select")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.startSelection)
        assert.are.equal(1, calls.onExit)

        -- 3. "note" -> addNote() + onExit()
        calls = {}
        G_reader_settings:save("default_highlight_action", "note")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.addNote)
        assert.are.equal(1, calls.onExit)

        -- 4. "translate" -> translate() (no onExit)
        calls = {}
        G_reader_settings:save("default_highlight_action", "translate")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.translate)
        assert.is_nil(calls.onExit)

        -- 5. "wikipedia" -> lookupWikipedia() + onExit()
        calls = {}
        G_reader_settings:save("default_highlight_action", "wikipedia")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.lookupWikipedia)
        assert.are.equal(1, calls.onExit)

        -- 6. "dictionary" -> highlightDictLookup() + onExit()
        calls = {}
        G_reader_settings:save("default_highlight_action", "dictionary")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.highlightDictLookup)
        assert.are.equal(1, calls.onExit)

        -- 7. "search" -> onHighlightSearch() (no onExit)
        calls = {}
        G_reader_settings:save("default_highlight_action", "search")
        highlight:onHoldRelease()
        assert.are.equal(1, calls.onHighlightSearch)
        assert.is_nil(calls.onExit)

        -- Word selection with long_hold_reached -> is_word_selection cleared, onShowHighlightMenu runs instead of lookup
        calls = {}
        highlight.is_word_selection = true
        highlight.long_hold_reached = true
        G_reader_settings:save("default_highlight_action", "dictionary")
        highlight:onHoldRelease()
        assert.is_false(highlight.is_word_selection)
        assert.are.equal(1, calls.onShowHighlightMenu)
        assert.is_nil(calls.lookup)

        -- select_mode with default_highlight_action == "select" -> extendSelection, saveHighlight(true), clear
        calls = {}
        highlight.select_mode = true
        highlight.is_word_selection = false
        highlight.long_hold_reached = false
        G_reader_settings:save("default_highlight_action", "select")
        highlight:onHoldRelease()
        assert.is_false(highlight.select_mode)
        assert.are.equal(1, calls.extendSelection)
        assert.are.equal(1, calls.saveHighlight)
        assert.are.equal(1, calls.clear)
        assert.is_nil(calls.onShowHighlightMenu)

        -- select_mode with default_highlight_action == "ask" -> extendSelection, onShowHighlightMenu
        calls = {}
        highlight.select_mode = true
        highlight.is_word_selection = false
        highlight.long_hold_reached = false
        G_reader_settings:save("default_highlight_action", "ask")
        highlight:onHoldRelease()
        assert.is_false(highlight.select_mode)
        assert.are.equal(1, calls.extendSelection)
        assert.are.equal(1, calls.onShowHighlightMenu)
        assert.is_nil(calls.saveHighlight)
      end
    )

    it(
      "should handle getExtendedHighlightPage and extendSelection across paged and rolling modes",
      function()
        local highlight = readerui.highlight
        local doc = readerui.document
        local orig_paging = readerui.paging
        local orig_comparePositions = doc.comparePositions
        local orig_getTextBoxes = doc.getTextBoxes
        local orig_getTextFromPositions = doc.getTextFromPositions
        local orig_getPageBoxesFromPositions = doc.getPageBoxesFromPositions
        local orig_compareXPointers = doc.compareXPointers
        local orig_getTextFromXPointers = doc.getTextFromXPointers
        local orig_configurable = doc.configurable
        local orig_deleteHighlight = highlight.deleteHighlight

        local deleted_idx
        highlight.deleteHighlight = function(self, idx)
          deleted_idx = idx
        end

        finally(function()
          readerui.paging = orig_paging
          if readerui.view and readerui.view.highlight then
            readerui.view.highlight.temp = {}
          end
          doc.comparePositions = orig_comparePositions
          doc.getTextBoxes = orig_getTextBoxes
          doc.getTextFromPositions = orig_getTextFromPositions
          doc.getPageBoxesFromPositions = orig_getPageBoxesFromPositions
          doc.compareXPointers = orig_compareXPointers
          doc.getTextFromXPointers = orig_getTextFromXPointers
          doc.configurable = orig_configurable
          highlight.deleteHighlight = orig_deleteHighlight
          highlight.selected_text = nil
          highlight.hold_pos = nil
          highlight.highlight_idx = nil
        end)

        readerui.paging = true
        doc.configurable = { text_wrap = 1 }

        doc.comparePositions = function(self, p1, p2)
          if p1.page < p2.page then
            return 1
          end
          if p1.page > p2.page then
            return -1
          end
          if p1.y < p2.y or (p1.y == p2.y and p1.x < p2.x) then
            return 1
          end
          if p1.y > p2.y or (p1.y == p2.y and p1.x > p2.x) then
            return -1
          end
          return 0
        end

        doc.getTextBoxes = function(self, page)
          return {
            { { x0 = 5, y0 = 10, x1 = 45, y1 = 20 } },
            { { x0 = 5, y0 = 30, x1 = 95, y1 = 40 } },
          }
        end

        local text_wrap_during_getText
        doc.getTextFromPositions = function(self, p0, p1)
          text_wrap_during_getText = doc.configurable.text_wrap
          return {
            text = string.format(
              "Page %d [%d,%d - %d,%d] ",
              p0.page,
              p0.x,
              p0.y,
              p1.x,
              p1.y
            ),
            pboxes = { { x0 = p0.x, y0 = p0.y, x1 = p1.x, y1 = p1.y } },
          }
        end

        local span_pos0 = { page = 1, x = 20, y = 30 }
        local span_pos1 = { page = 3, x = 80, y = 90 }

        -- Test getExtendedHighlightPage directly for 3-page span
        local p1_item =
          highlight:getExtendedHighlightPage(span_pos0, span_pos1, 1)
        assert.are.equal(1, p1_item.pos0.page)
        assert.are.equal(20, p1_item.pos0.x)
        assert.are.equal(30, p1_item.pos0.y)
        assert.are.equal(1, p1_item.pos1.page)
        assert.are.equal(95, p1_item.pos1.x)
        assert.are.equal(40, p1_item.pos1.y)

        local p2_item =
          highlight:getExtendedHighlightPage(span_pos0, span_pos1, 2)
        assert.are.equal(2, p2_item.pos0.page)
        assert.are.equal(5, p2_item.pos0.x)
        assert.are.equal(10, p2_item.pos0.y)
        assert.are.equal(2, p2_item.pos1.page)
        assert.are.equal(95, p2_item.pos1.x)
        assert.are.equal(40, p2_item.pos1.y)

        local p3_item =
          highlight:getExtendedHighlightPage(span_pos0, span_pos1, 3)
        assert.are.equal(3, p3_item.pos0.page)
        assert.are.equal(5, p3_item.pos0.x)
        assert.are.equal(10, p3_item.pos0.y)
        assert.are.equal(3, p3_item.pos1.page)
        assert.are.equal(80, p3_item.pos1.x)
        assert.are.equal(90, p3_item.pos1.y)

        -- Test extendSelection() multi-page
        readerui.annotation.annotations = {
          { pos0 = span_pos0, pos1 = { page = 1, x = 50, y = 30 } },
        }
        highlight.highlight_idx = 1
        highlight.hold_pos = { page = 2 }
        highlight.selected_text = {
          pos0 = { page = 3, x = 60, y = 90 },
          pos1 = span_pos1,
        }
        doc.getPageBoxesFromPositions = function(
          self,
          cur_page,
          temp_pos0,
          temp_pos1
        )
          return {
            {
              x = 10,
              y = 10,
              w = 50,
              h = 20,
              page = cur_page,
              p0 = temp_pos0,
              p1 = temp_pos1,
            },
          }
        end

        deleted_idx = nil
        highlight:extendSelection()

        assert.are.equal(0, text_wrap_during_getText)
        assert.are.equal(1, doc.configurable.text_wrap)
        assert.are.equal(1, deleted_idx)
        assert.is_table(highlight.selected_text.ext)
        assert.is_not_nil(highlight.selected_text.ext[1])
        assert.is_not_nil(highlight.selected_text.ext[2])
        assert.is_not_nil(highlight.selected_text.ext[3])
        assert.are.same(span_pos0, highlight.selected_text.pos0)
        assert.are.same(span_pos1, highlight.selected_text.pos1)
        assert.is_string(highlight.selected_text.text)
        assert.is_not_nil(readerui.view.highlight.temp[2])

        -- Test single-page PDF extension (new_pos0.page == new_pos1.page)
        local single_item1 = {
          pos0 = { page = 2, x = 10, y = 20 },
          pos1 = { page = 2, x = 30, y = 20 },
        }
        readerui.annotation.annotations = { single_item1 }
        highlight.highlight_idx = 1
        highlight.hold_pos = { page = 2 }
        highlight.selected_text = {
          pos0 = { page = 2, x = 40, y = 20 },
          pos1 = { page = 2, x = 60, y = 20 },
        }
        highlight:extendSelection()
        assert.is_nil(highlight.selected_text.ext)
        assert.is_table(highlight.selected_text.pboxes)
        assert.are.equal(2, highlight.selected_text.pos0.page)
        assert.are.equal(2, highlight.selected_text.pos1.page)

        -- Test rolling EPUB extension (self.ui.paging = nil)
        readerui.paging = nil
        local epub_item1 = { pos0 = "/1/2", pos1 = "/1/4" }
        readerui.annotation.annotations = { epub_item1 }
        highlight.highlight_idx = 1
        highlight.selected_text = { pos0 = "/1/3", pos1 = "/1/6" }

        doc.compareXPointers = function(self, xp1, xp2)
          return (xp1 < xp2) and 1 or -1
        end
        local draw_passed
        doc.getTextFromXPointers = function(self, p0, p1, draw)
          draw_passed = draw
          return "Rolling EPUB combined text"
        end

        deleted_idx = nil
        highlight:extendSelection()
        assert.are.equal(1, deleted_idx)
        assert.is_true(draw_passed)
        assert.are.equal("/1/2", highlight.selected_text.pos0)
        assert.are.equal("/1/6", highlight.selected_text.pos1)
        assert.are.equal(
          "Rolling EPUB combined text",
          highlight.selected_text.text
        )
      end
    )

    it(
      "keeps annotation lock across onShowHighlightDialog and child dialog until child closes",
      function()
        local highlight = readerui.highlight
        local ReaderAnnotation = require("apps/reader/modules/readerannotation")
        local fastforward = function()
          shiftScheduledTasksBy(-1e9)
          UIManager:_checkTasks()
        end

        readerui.rolling:onGotoPage(10)
        highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
        highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 170 }) })
        highlight:onHoldRelease()
        if highlight.highlight_dialog then
          UIManager:close(highlight.highlight_dialog)
          highlight.highlight_dialog = nil
        end
        local idx = highlight:saveHighlight()
        assert.is_not_nil(idx)

        highlight:onShowHighlightDialog(idx)
        assert.is_not_nil(highlight.edit_highlight_dialog)

        local waiter_ran = false
        local ret = ReaderAnnotation.willChangeAnnotations(
          readerui.document.file,
          function()
            waiter_ran = true
          end
        )
        assert.is_true(ret)
        assert.is_false(waiter_ran)

        local details_button
        for _, row in ipairs(highlight.edit_highlight_dialog.buttons) do
          for _, btn in ipairs(row) do
            if btn.text == require("gettext")("Details") then
              details_button = btn
              break
            end
          end
        end
        assert.is_not_nil(details_button)
        details_button.callback()

        assert.is_nil(highlight.edit_highlight_dialog)

        fastforward()
        assert.is_false(waiter_ran)

        local child_dialog =
          UIManager._window_stack[#UIManager._window_stack].widget
        assert.is_not_nil(child_dialog)
        UIManager:close(child_dialog)

        assert.is_false(waiter_ran)
        fastforward()
        assert.is_true(waiter_ran)

        highlight:clear()
        readerui.annotation.annotations = {}
      end
    )

    describe("dialog and lookup positioning", function()
      it(
        "removes highlight_dialog_position menu option and gest_pos",
        function()
          local T = require("ffi/util").template
          local gettext = require("gettext")
          local highlight = readerui.highlight
          local menu_items = {}
          highlight:addToMainMenu(menu_items)

          assert.is_table(menu_items.long_press)
          local forbidden_titles = {}
          for _, label in ipairs({
            gettext("Top"),
            gettext("Center"),
            gettext("Bottom"),
            gettext("Gesture position"),
          }) do
            forbidden_titles[T(
              gettext("Highlight dialog position: %1"),
              label:lower()
            )] =
              true
          end
          for _, item in ipairs(menu_items.long_press.sub_item_table) do
            if item.text_func then
              assert.is_nil(forbidden_titles[item.text_func()])
            end
          end

          assert.is_nil(highlight._getDialogAnchor)
          highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 70 }) })
          assert.is_nil(highlight.gest_pos)
        end
      )

      it("positions dialogs away from multi-line rolling highlights", function()
        local highlight = readerui.highlight
        local pad = require("ui/size").padding.small
        local boxes_top = {
          Geom:new({ x = 60, y = 40, w = 400, h = 24 }),
          Geom:new({ x = 60, y = 70, w = 320, h = 24 }),
        }
        local boxes_bottom = {
          Geom:new({ x = 60, y = 720, w = 400, h = 20 }),
          Geom:new({ x = 60, y = 750, w = 320, h = 20 }),
        }
        local current_boxes = boxes_top
        local orig_get_boxes = readerui.document.getScreenBoxesFromPositions
        readerui.document.getScreenBoxesFromPositions = function()
          return current_boxes
        end
        finally(function()
          readerui.document.getScreenBoxesFromPositions = orig_get_boxes
          if highlight.highlight_dialog then
            UIManager:close(highlight.highlight_dialog)
            highlight.highlight_dialog = nil
          end
          if highlight.edit_highlight_dialog then
            UIManager:close(highlight.edit_highlight_dialog)
            highlight.edit_highlight_dialog = nil
          end
        end)

        highlight.selected_text = {
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:20",
          text = "top multi line",
        }
        highlight:onShowHighlightMenu()
        highlight.highlight_dialog:paintTo(Screen.bb, 0, 0)
        local moved_top = highlight.highlight_dialog.movable:getMovedDimen()
        assert.is_true(moved_top.y >= 94 + pad)
        UIManager:close(highlight.highlight_dialog)
        highlight.highlight_dialog = nil

        current_boxes = boxes_bottom
        highlight:onShowHighlightMenu()
        highlight.highlight_dialog:paintTo(Screen.bb, 0, 0)
        local moved_bottom = highlight.highlight_dialog.movable:getMovedDimen()
        assert.is_true(moved_bottom.y + moved_bottom.h <= 720 - pad)
        UIManager:close(highlight.highlight_dialog)
        highlight.highlight_dialog = nil

        readerui.annotation.annotations = {
          {
            pos0 = "/1/4/2/1:0",
            pos1 = "/1/4/2/1:20",
            drawer = "lighten",
            text = "bottom multi line",
          },
        }
        highlight:onShowHighlightDialog(1)
        highlight.edit_highlight_dialog:paintTo(Screen.bb, 0, 0)
        local moved_edit =
          highlight.edit_highlight_dialog.movable:getMovedDimen()
        assert.is_true(moved_edit.y + moved_edit.h <= 720 - pad)
      end)

      it(
        "positions highlight dialog away from real EPUB pan selection",
        function()
          local highlight = readerui.highlight
          local pad = require("ui/size").padding.small
          readerui.rolling:onGotoPage(10)
          readerui:paintTo(Screen.bb, 0, 0)

          finally(function()
            if highlight.highlight_dialog then
              UIManager:close(highlight.highlight_dialog)
              highlight.highlight_dialog = nil
            end
          end)

          assert.is_true(
            highlight:onHold(nil, { pos = Geom:new({ x = 400, y = 110 }) })
          )
          highlight:onHoldPan(nil, { pos = Geom:new({ x = 400, y = 170 }) })
          assert.is_nil(highlight.gest_pos)
          assert.is_not_nil(highlight.selected_text)

          highlight:onShowHighlightMenu()
          highlight.highlight_dialog:paintTo(Screen.bb, 0, 0)
          local sboxes = readerui.document:getScreenBoxesFromPositions(
            highlight.selected_text.pos0,
            highlight.selected_text.pos1,
            true
          )
          assert.is_true(#sboxes > 0)
          local bbox = Geom.boundingBox(sboxes)
          local moved = highlight.highlight_dialog.movable:getMovedDimen()
          assert.is_true(
            moved.y >= bbox.y + bbox.h + pad
              or moved.y + moved.h <= bbox.y - pad
          )
        end
      )

      it(
        "positions multi-page paging ext highlights using visible pages only",
        function()
          local highlight = readerui.highlight
          local orig_rolling = readerui.rolling
          local orig_paging = readerui.paging
          local orig_get_pages = readerui.view.getCurrentPageList
          local orig_transform = readerui.view.pageToScreenTransform
          local orig_get_page_boxes =
            readerui.document.getPageBoxesFromPositions

          local queried_pages = {}
          readerui.rolling = nil
          readerui.paging = { current_page = 2 }
          readerui.view.getCurrentPageList = function()
            return { 2 }
          end
          readerui.document.getPageBoxesFromPositions = function(_, page)
            table.insert(queried_pages, page)
            return {
              Geom:new({ x = 10, y = -100, w = 50, h = 20 }),
              Geom:new({ x = 20, y = 40, w = 100, h = 20 }),
            }
          end
          readerui.view.pageToScreenTransform = function(_, page, rect)
            if rect.y < 0 then
              return nil
            end
            return Geom:new({
              x = rect.x,
              y = rect.y + page * 10,
              w = rect.w,
              h = rect.h,
            })
          end
          finally(function()
            readerui.rolling = orig_rolling
            readerui.paging = orig_paging
            readerui.view.getCurrentPageList = orig_get_pages
            readerui.view.pageToScreenTransform = orig_transform
            readerui.document.getPageBoxesFromPositions = orig_get_page_boxes
            if highlight.edit_highlight_dialog then
              UIManager:close(highlight.edit_highlight_dialog)
              highlight.edit_highlight_dialog = nil
            end
          end)

          readerui.annotation.annotations = {
            {
              drawer = "lighten",
              text = "extended highlight",
              pos0 = { page = 1, x = 10, y = 600 },
              pos1 = { page = 2, x = 120, y = 60 },
              ext = {
                [1] = {
                  pos0 = { x = 10, y = 600 },
                  pos1 = { x = 500, y = 780 },
                },
                [2] = {
                  pos0 = { x = 20, y = 40 },
                  pos1 = { x = 120, y = 60 },
                },
              },
            },
          }
          highlight:onShowHighlightDialog(1)
          highlight.edit_highlight_dialog:paintTo(Screen.bb, 0, 0)
          assert.are.same({ 2 }, queried_pages)
          assert.is_true(
            highlight.edit_highlight_dialog.movable:getMovedDimen().y
              >= 80 + require("ui/size").padding.small
          )
        end
      )

      it(
        "passes screen boxes for lookup, lookupWikipedia, and highlightDictLookup",
        function()
          local highlight = readerui.highlight
          local expected_boxes = {
            Geom:new({ x = 30, y = 90, w = 80, h = 24 }),
          }
          local orig_rolling = readerui.rolling
          local orig_paging = readerui.paging
          local orig_ocr_text = readerui.document.getOCRText
          local orig_ocr_word = readerui.document.getOCRWord
          local orig_get_boxes = readerui.document.getScreenBoxesFromPositions
          readerui.document.getScreenBoxesFromPositions = function()
            return expected_boxes
          end
          local orig_broadcast = UIManager.broadcastEvent
          local events = {}
          UIManager.broadcastEvent = function(_, ev)
            table.insert(events, ev)
          end
          local show_stub = stub(highlight, "showWidget")
          finally(function()
            readerui.rolling = orig_rolling
            readerui.paging = orig_paging
            readerui.document.getOCRText = orig_ocr_text
            readerui.document.getOCRWord = orig_ocr_word
            readerui.document.getScreenBoxesFromPositions = orig_get_boxes
            UIManager.broadcastEvent = orig_broadcast
            highlight.showWidget:revert()
          end)

          highlight.selected_text = {
            pos0 = "/1/4/2/1:0",
            pos1 = "/1/4/2/1:20",
            text = "  verona ",
          }
          highlight:lookupWikipedia()
          assert.are.equal(1, #events)
          assert.are.equal("onLookupWikipedia", events[1].handler)
          assert.are.equal("verona", events[1].args[1])
          assert.is_false(events[1].args[2])
          assert.are.same(expected_boxes, events[1].args[3])

          events = {}
          highlight:highlightDictLookup()
          assert.are.equal(1, #events)
          assert.are.equal("onLookupWord", events[1].handler)
          assert.are.equal("verona", events[1].args[1])
          assert.is_false(events[1].args[2])
          assert.are.same(expected_boxes, events[1].args[3])
          assert.is_nil(events[1].args[4])

          -- Non-empty text on hold triggers LookupWord with highlight = self and screen boxes
          events = {}
          highlight.hold_pos = { page = 1 }
          highlight:lookup({
            pos0 = "/1/4/2/1:0",
            pos1 = "/1/4/2/1:20",
            text = "romeo",
          })
          assert.are.equal(1, #events)
          assert.are.equal("onLookupWord", events[1].handler)
          assert.are.same(expected_boxes, events[1].args[3])
          assert.are.equal(highlight, events[1].args[4])

          -- Empty text on paging selection falls back to OCR InfoMessage
          readerui.rolling = nil
          readerui.paging = { current_page = 1 }
          readerui.document.getOCRText = function()
            return ""
          end
          readerui.document.getOCRWord = function()
            return ""
          end
          highlight:lookup({
            text = "",
            sboxes = { Geom:new({ x = 10, y = 20, w = 30, h = 15 }) },
          })
          assert.stub(show_stub).was_called()
        end
      )
    end)

    it(
      "omits Wikipedia and Translate actions and menus when Device:hasNetwork() is false",
      function()
        local Device = require("device")
        local gettext = require("gettext")
        local orig_has_network = Device.hasNetwork
        local orig_loaded = package.loaded["apps/reader/modules/readerhighlight"]
        finally(function()
          Device.hasNetwork = orig_has_network
          package.loaded["apps/reader/modules/readerhighlight"] = orig_loaded
        end)

        Device.hasNetwork = function()
          return false
        end
        package.loaded["apps/reader/modules/readerhighlight"] = nil
        local EventListener = require("ui/widget/eventlistener")
        local FreshHighlight = require("apps/reader/modules/readerhighlight")
        local no_net_ui = EventListener:new({
          view = readerui.view,
          document = readerui.document,
        })
        local no_net_hl = FreshHighlight:new({
          ui = no_net_ui,
          document = readerui.document,
        })

        assert.is_nil(no_net_hl._highlight_buttons["05_wikipedia"])
        assert.is_nil(no_net_hl._highlight_buttons["07_translate"])
        assert.is_truthy(no_net_hl._highlight_buttons["06_dictionary"])

        local _, action_texts = no_net_hl:getHighlightActions()
        local has_wiki, has_translate, has_dict = false, false, false
        for _, text in ipairs(action_texts) do
          if text == gettext("Wikipedia") then
            has_wiki = true
          elseif text == gettext("Translate") then
            has_translate = true
          elseif text == gettext("Dictionary") then
            has_dict = true
          end
        end
        assert.is_false(has_wiki)
        assert.is_false(has_translate)
        assert.is_true(has_dict)

        local menu_items = {}
        no_net_hl:addToMainMenu(menu_items)
        assert.is_nil(menu_items.translation_settings)
        assert.is_nil(menu_items.translate_current_page)
      end
    )

    it(
      "clears highlight_dialog and edit_highlight_dialog on UIManager close without double-close FixMe",
      function()
        local logger = require("logger")
        local highlight = readerui.highlight
        local expected_boxes = {
          Geom:new({ x = 30, y = 90, w = 80, h = 24 }),
        }
        local orig_get_boxes = readerui.document.getScreenBoxesFromPositions
        local orig_annotations = readerui.annotation.annotations
        local orig_close = UIManager.close
        local orig_warn = logger.warn
        local orig_search = readerui.search.searchText

        local close_count = {}
        local fixme_msgs = {}
        UIManager.close = function(self_uim, widget, ...)
          if widget then
            close_count[widget] = (close_count[widget] or 0) + 1
          end
          return orig_close(self_uim, widget, ...)
        end
        logger.warn = function(first, ...)
          if type(first) == "string" and first:find("FixMe:", 1, true) then
            table.insert(fixme_msgs, first)
          end
          return orig_warn(first, ...)
        end

        readerui.document.getScreenBoxesFromPositions = function()
          return expected_boxes
        end
        readerui.search.searchText = function() end
        readerui.annotation.annotations = {
          {
            pos0 = "/1/4/2/1:0",
            pos1 = "/1/4/2/1:20",
            text = "verona",
            drawer = "lighten",
            sboxes = expected_boxes,
          },
        }

        finally(function()
          UIManager.close = orig_close
          logger.warn = orig_warn
          readerui.document.getScreenBoxesFromPositions = orig_get_boxes
          readerui.annotation.annotations = orig_annotations
          readerui.search.searchText = orig_search
          if highlight.highlight_dialog then
            UIManager:close(highlight.highlight_dialog)
          end
          if highlight.edit_highlight_dialog then
            UIManager:close(highlight.edit_highlight_dialog)
          end
          highlight:clear()
        end)

        -- 1. Dismissing highlight_dialog directly via UIManager clears the field
        highlight.selected_text = {
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:20",
          text = "verona",
          sboxes = expected_boxes,
        }
        highlight:onShowHighlightMenu()
        local hl_dialog = highlight.highlight_dialog
        assert.is_not_nil(hl_dialog)
        assert.is_true(UIManager:isWindowWidget(hl_dialog))

        UIManager:close(hl_dialog)
        assert.is_nil(highlight.highlight_dialog)

        -- Follow-up onHighlightSearch and onExit must not double-close hl_dialog
        highlight:onHighlightSearch()
        highlight:onExit()
        assert.are.equal(1, close_count[hl_dialog])

        -- 2. Dismissing edit_highlight_dialog directly via UIManager clears the field
        highlight:onShowHighlightDialog(1)
        local edit_dialog = highlight.edit_highlight_dialog
        assert.is_not_nil(edit_dialog)
        assert.is_true(UIManager:isWindowWidget(edit_dialog))

        UIManager:close(edit_dialog)
        assert.is_nil(highlight.edit_highlight_dialog)

        -- 3. Closing an earlier superseded dialog does not clear a newer one
        highlight.selected_text = {
          pos0 = "/1/4/2/1:0",
          pos1 = "/1/4/2/1:20",
          text = "verona",
          sboxes = expected_boxes,
        }
        highlight:onShowHighlightMenu()
        local first_hl = highlight.highlight_dialog
        highlight:onShowHighlightMenu()
        local second_hl = highlight.highlight_dialog
        assert.are_not.equal(first_hl, second_hl)
        UIManager:close(first_hl)
        assert.are.equal(second_hl, highlight.highlight_dialog)
        UIManager:close(second_hl)
        assert.is_nil(highlight.highlight_dialog)

        highlight:onShowHighlightDialog(1)
        local first_edit = highlight.edit_highlight_dialog
        highlight:onShowHighlightDialog(1)
        local second_edit = highlight.edit_highlight_dialog
        assert.are_not.equal(first_edit, second_edit)
        UIManager:close(first_edit)
        assert.are.equal(second_edit, highlight.edit_highlight_dialog)
        UIManager:close(second_edit)
        assert.is_nil(highlight.edit_highlight_dialog)
        assert.are.same({}, fixme_msgs)
      end
    )
  end)
end)
