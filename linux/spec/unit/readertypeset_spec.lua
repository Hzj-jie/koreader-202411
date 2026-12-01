describe("ReaderTypeset module", function()
  local ReaderTypeset, DocumentRegistry, ReaderUI, Screen, UIManager

  setup(function()
    require("commonrequire")
    ReaderTypeset = require("apps/reader/modules/readertypeset")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
  end)

  local function createReaderUI()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    return ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
  end

  after_each(function()
    while #UIManager._window_stack > 0 do
      local top = UIManager._window_stack[#UIManager._window_stack]
      UIManager:close(top.widget)
    end
    UIManager._dirty = {}
  end)

  it("should initialize typeset module and register to main menu", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    assert.is_table(typeset)

    local menu_items = {}
    typeset:addToMainMenu(menu_items)
    assert.is_table(menu_items.set_render_style)
  end)

  it("should handle horizontal and top/bottom page margin settings", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    local applied = false
    typeset:onSetPageHorizMargins({ 10, 10 }, function()
      applied = true
    end)
    local info_msg = UIManager:getTopmostVisibleWidget()
    if info_msg and info_msg.dismiss_callback then
      info_msg.dismiss_callback()
    end
    UIManager:close(info_msg)
    assert.is_true(applied)

    typeset.sync_t_b_page_margins = true
    typeset:onSetPageTopMargin(15)
    assert.are.equal(typeset.unscaled_margins[4], 15)
    typeset:onSetPageBottomMargin(18)
    assert.are.equal(typeset.unscaled_margins[2], 18)

    typeset:onSetPageTopAndBottomMargin({ 20, 25 })
    assert.is_false(typeset.sync_t_b_page_margins)

    typeset:onSetPageTopAndBottomMargin({ 22, 22 })
  end)

  it("should synchronize top and bottom page margins when toggled", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    typeset.unscaled_margins = { 10, 10, 10, 20 }
    typeset:onSyncPageTopBottomMargins(true)
    assert.is_true(typeset.sync_t_b_page_margins)
    assert.are.equal(typeset.unscaled_margins[2], 15)
    assert.are.equal(typeset.unscaled_margins[4], 15)

    typeset:onSyncPageTopBottomMargins(false)
    assert.is_false(typeset.sync_t_b_page_margins)
  end)

  it("should handle page margins with callback and reclaim_height", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    readerui.view.footer.reclaim_height = true
    local callback_called = false
    typeset:onSetPageMargins({ 10, 20, 10, 20 }, function()
      callback_called = true
    end)
    local top_w = UIManager:getTopmostVisibleWidget()
    if top_w and top_w.dismiss_callback then
      top_w.dismiss_callback()
    end
    UIManager:close(top_w)
    assert.is_true(callback_called)

    readerui.view.footer.reclaim_height = false
    typeset:onSetPageMargins({ 10, 20, 10, 20 })
  end)

  it("should toggle rendering and styling feature flags", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    typeset:onToggleEmbeddedStyleSheet(true)
    assert.are.equal(1, typeset.configurable.embedded_css)
    typeset:onToggleEmbeddedStyleSheet(false)
    assert.are.equal(0, typeset.configurable.embedded_css)

    typeset:onToggleEmbeddedFonts(true)
    assert.are.equal(1, typeset.configurable.embedded_fonts)
    typeset:onToggleEmbeddedFonts(false)
    assert.are.equal(0, typeset.configurable.embedded_fonts)

    typeset:onToggleImageScaling(true)
    assert.are.equal(1, typeset.configurable.smooth_scaling)
    typeset:onToggleImageScaling(false)
    assert.are.equal(0, typeset.configurable.smooth_scaling)

    typeset:onToggleNightmodeImages(true)
    assert.are.equal(1, typeset.configurable.nightmode_images)
    typeset:onToggleNightmodeImages(false)
    assert.are.equal(0, typeset.configurable.nightmode_images)

    typeset:onSetBlockRenderingMode(0)
    assert.are.equal(0, typeset.block_rendering_mode)
    typeset:onSetBlockRenderingMode(1)
    assert.are.equal(1, typeset.block_rendering_mode)
    typeset:onSetBlockRenderingMode(2)
    assert.are.equal(2, typeset.block_rendering_mode)
    typeset:onSetBlockRenderingMode(3)
    assert.are.equal(3, typeset.block_rendering_mode)
    typeset:onSetBlockRenderingMode(10)
    assert.are.equal(3, typeset.block_rendering_mode)
    typeset:ensureSanerBlockRenderingFlags()

    typeset:onSetRenderDPI(96)
    assert.are.equal(96, typeset.configurable.render_dpi)
    typeset:onSetRenderDPI(120)
    assert.are.equal(120, typeset.configurable.render_dpi)
  end)

  it("should generate stylesheet menu and handle item callbacks", function()
    local orig_copt_css = G_reader_settings:read("copt_css")
    local orig_copt_fb2_css = G_reader_settings:read("copt_fb2_css")
    local readerui = createReaderUI()
    finally(function()
      if orig_copt_css == nil then
        G_reader_settings:delete("copt_css")
      else
        G_reader_settings:save("copt_css", orig_copt_css)
      end
      if orig_copt_fb2_css == nil then
        G_reader_settings:delete("copt_fb2_css")
      else
        G_reader_settings:save("copt_fb2_css", orig_copt_fb2_css)
      end
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    local sheet_menu = typeset:genStyleSheetMenu()
    assert.is_table(sheet_menu)

    local update_spy = spy.new(function() end)
    local mock_menu = { updateItems = update_spy }
    local saw_hold = 0
    for _, item in ipairs(sheet_menu) do
      assert.is_string(item:text_func())
      assert.is_boolean(item:checked_func())
      if item.enabled_func then
        assert.is_boolean(item:enabled_func())
      end
      if item.callback then
        item:callback()
      end
      if item.hold_callback then
        saw_hold = saw_hold + 1
        item.hold_callback(mock_menu)
        local confirm = UIManager:getTopmostVisibleWidget()
        assert.is_not_nil(confirm)
        assert.are_not.equal(readerui, confirm)
        assert.is_function(confirm.ok_callback)
        confirm.ok_callback()
        UIManager:close(confirm)
      end
      if item.sub_item_table then
        for _, sub in ipairs(item.sub_item_table) do
          assert.is_string(sub:text_func())
          assert.is_boolean(sub:checked_func())
          if sub.enabled_func then
            assert.is_boolean(sub:enabled_func())
          end
          sub:callback()
          assert.is_true(sub:checked_func())
          sub.hold_callback(mock_menu)
          local confirm = UIManager:getTopmostVisibleWidget()
          assert.is_not_nil(confirm)
          assert.are_not.equal(readerui, confirm)
          assert.is_function(confirm.ok_callback)
          confirm.ok_callback()
          UIManager:close(confirm)
        end
      end
    end

    assert.is_true(saw_hold > 0)
    assert.spy(update_spy).was_called()
    assert.is_string(G_reader_settings:read("copt_css"))
  end)

  it("should generate stylesheet menu for FB2 documents", function()
    local orig_copt_css = G_reader_settings:read("copt_css")
    local orig_copt_fb2_css = G_reader_settings:read("copt_fb2_css")
    local readerui = createReaderUI()
    local orig_is_fb2 = readerui.document.is_fb2
    finally(function()
      readerui.document.is_fb2 = orig_is_fb2
      if orig_copt_css == nil then
        G_reader_settings:delete("copt_css")
      else
        G_reader_settings:save("copt_css", orig_copt_css)
      end
      if orig_copt_fb2_css == nil then
        G_reader_settings:delete("copt_fb2_css")
      else
        G_reader_settings:save("copt_fb2_css", orig_copt_fb2_css)
      end
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    readerui.document.is_fb2 = true
    local update_spy = spy.new(function() end)
    local mock_menu = { updateItems = update_spy }
    local fb2_menu = typeset:genStyleSheetMenu()
    local found_fb2 = false
    for _, item in ipairs(fb2_menu) do
      assert.is_string(item:text_func())
      assert.is_boolean(item:checked_func())
      if item.enabled_func then
        assert.is_boolean(item:enabled_func())
      end
      if item.hold_callback then
        item.hold_callback(mock_menu)
        local confirm = UIManager:getTopmostVisibleWidget()
        assert.is_not_nil(confirm)
        assert.are_not.equal(readerui, confirm)
        assert.is_function(confirm.ok_callback)
        confirm.ok_callback()
        UIManager:close(confirm)
        found_fb2 = true
      end
    end

    assert.is_true(found_fb2)
    assert.spy(update_spy).was_called()
    assert.is_not_nil(G_reader_settings:read("copt_fb2_css"))
  end)

  it("should apply stylesheets and persist settings", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local typeset = readerui.typeset
    typeset:setStyleSheet("data/epub.css")
    assert.are.equal("data/epub.css", typeset.css)
    assert.is_true(typeset:onApplyStyleSheet())

    typeset:onSaveSettings()
    assert.are.equal("data/epub.css", readerui.doc_settings:read("css"))

    typeset.css = nil
    typeset:onReadSettings(readerui.doc_settings)
    assert.are.equal("data/epub.css", typeset.css)
  end)
end)
