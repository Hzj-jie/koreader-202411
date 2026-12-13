describe("ReaderCoptListener module", function()
  local ReaderCoptListener, DocumentRegistry, ReaderUI, Screen

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    ReaderCoptListener = require("apps/reader/modules/readercoptlistener")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
  end)

  it("should instantiate copt listener module", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local doc = DocumentRegistry:openDocument(sample_epub)
    local listener = ReaderCoptListener:new({
      document = doc,
      view = {},
    })

    assert.is_table(listener)
    assert.is_table(listener.additional_header_content)

    doc:close()
  end)

  it("should handle event propagation methods safely", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local doc = DocumentRegistry:openDocument(sample_epub)
    local listener = ReaderCoptListener:new({
      document = doc,
      view = {},
    })

    if type(listener.onSetCreFont) == "function" then
      listener:onSetCreFont("Noto Sans", 100)
    end

    if type(listener.onCoptChanged) == "function" then
      listener:onCoptChanged("copt_key", "copt_val")
    end

    if type(listener.onSetInterlineSpace) == "function" then
      listener:onSetInterlineSpace(120)
    end

    if type(listener.onSetGammaIndex) == "function" then
      listener:onSetGammaIndex(15)
    end

    doc:close()
  end)

  it("should handle reader ready and settings callbacks", function()
    local mock_doc = {
      configurable = { view_mode = 0, status_line = 0 },
      setViewMode = function() end,
      setPageInfoOverride = function() end,
      prop_to_cre_prop = {},
      _document = {
        setIntProperty = function() end,
        setStringProperty = function() end,
      },
    }
    local mock_ui = {
      rolling = {
        updateBatteryState = function()
          return 100
        end,
      },
      doc_settings = {
        read = function()
          return nil
        end,
      },
    }
    local listener = ReaderCoptListener:new({
      document = mock_doc,
      view = {},
      ui = mock_ui,
    })

    if type(listener.onReaderReady) == "function" then
      listener:onReaderReady()
    end
  end)

  it("should test getAltStatusBarMenu items and callbacks", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local doc = DocumentRegistry:openDocument(sample_epub)
    doc.configurable:loadDefaults(require("ui/data/creoptions"))
    local listener = ReaderCoptListener:new({
      document = doc,
      view = { view_mode = "page" },
      ui = {
        showWidget = function() end,
        view = {
          footer = {
            pageno = 1,
            settings = { progress_pct_format = "0" },
          },
        },
        document = doc,
        rolling = {
          updateBatteryState = function()
            return 100
          end,
        },
        doc_settings = {
          read = function()
            return nil
          end,
        },
        doc_props = {},
      },
    })
    listener:onReadSettings({})

    local menu = listener:getAltStatusBarMenu()
    assert.truthy(menu)
    assert.truthy(menu.sub_item_table)

    -- Toggle each menu item and test checked_func/text_func
    for _, item in ipairs(menu.sub_item_table) do
      if item.checked_func then
        pcall(item.checked_func)
      end
      if item.text_func then
        pcall(item.text_func)
      end
      if item.callback then
        pcall(item.callback)
      end
      if item.sub_item_table then
        for _, sub in ipairs(item.sub_item_table) do
          if sub.checked_func then
            pcall(sub.checked_func)
          end
          if sub.callback then
            pcall(sub.callback)
          end
        end
      end
    end

    -- Additional header content
    local test_fn = function()
      return "HEADER"
    end
    assert.is_true(listener:addAdditionalHeaderContent(test_fn))
    assert.is_false(listener:addAdditionalHeaderContent(test_fn))

    -- Test page_info_override
    listener.page_number = 1
    listener.page_count = 1
    listener.reading_percent = 1
    listener.battery = 1
    listener.battery_percent = 1
    listener.clock = 1
    local pinfo = listener:page_info_override()
    assert.is_boolean(pinfo)
    listener:page_info_override(1)

    -- Test header update and clock/battery events
    listener:_updateHeader(true)
    listener:onUpdateHeader()
    listener:onTimeFormatChanged()
    listener:onBookMetadataChanged("title")
    listener:onPageUpdate(1)
    listener:onPosUpdate(1, 1)

    assert.is_true(listener:removeAdditionalHeaderContent(test_fn))
    assert.is_false(listener:removeAdditionalHeaderContent(test_fn))

    -- Charging and screensaver handlers
    listener:onCharging()
    listener:onResume()
    listener:onOutOfScreenSaver()

    -- Config change
    listener:onConfigChange("font_size", 20)
    listener:onConfigChange("font_size", 2) -- ignored when < 5

    doc:close()
  end)

  it(
    "shows alt status bar font size spinner through ReaderUI and cleans it up on exit",
    function()
      local UIManager = require("ui/uimanager")
      local ffiUtil = require("ffi/util")
      local gettext = require("gettext")
      local base = os.tmpname()
      os.remove(base)
      local epub_copy = base .. ".epub"
      ffiUtil.copyFile("spec/front/unit/data/leaves.epub", epub_copy)

      local orig_font_size =
        G_reader_settings:read("cre_header_status_font_size")
      G_reader_settings:save("cre_header_status_font_size", 18)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(epub_copy),
      })
      local spinner
      finally(function()
        if spinner then
          UIManager:closeIfShown(spinner)
        end
        if UIManager:isWindowWidget(readerui) then
          readerui:onExit()
        end
        G_reader_settings:save("cre_header_status_font_size", orig_font_size)
        require("docsettings"):open(epub_copy):purge()
        os.remove(epub_copy)
      end)

      local expected_label = ffiUtil.template(gettext("Font size: %1"), 18)
      local font_size_item
      for _, item in ipairs(
        readerui.crelistener:getAltStatusBarMenu().sub_item_table
      ) do
        if item.text_func and item.text_func() == expected_label then
          font_size_item = item
          break
        end
      end
      assert.is_table(font_size_item)

      font_size_item.callback()
      spinner = UIManager:getTopmostVisibleWidget()
      assert.is_table(spinner)
      assert.are.equal(gettext("Size of top status bar"), spinner.title_text)
      assert.are.equal(18, spinner.value)
      assert.is_true(UIManager:isWindowWidget(spinner))

      spinner.callback({ value = 22 })
      assert.are.equal(22, G_reader_settings:read("cre_header_status_font_size"))

      readerui:onExit()
      assert.is_false(UIManager:isWindowWidget(spinner))
    end
  )

  it(
    "ignores foreign and type-mismatched ConfigChange values before ConfigDialog opens",
    function()
      local base = os.tmpname()
      os.remove(base)
      local epub_copy = base .. ".epub"
      require("ffi/util").copyFile(
        "spec/front/unit/data/leaves.epub",
        epub_copy
      )

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(epub_copy),
      })
      local UIManager = require("ui/uimanager")
      local broadcast_spy =
        require("luassert.spy").on(UIManager, "broadcastEvent")
      finally(function()
        broadcast_spy:revert()
        if UIManager:isWindowWidget(readerui) then
          readerui:onExit()
        end
        require("docsettings"):open(epub_copy):purge()
        os.remove(epub_copy)
      end)

      local orig_word_spacing = require("util").tableDeepCopy(
        readerui.document.configurable.word_spacing
      )
      assert.is_table(orig_word_spacing)

      broadcast_spy:clear()
      assert.is_nil(readerui.crelistener:onConfigChange("word_spacing", 0.375))
      assert.is_nil(readerui.crelistener:onConfigChange("text_wrap", 1))
      assert.is_nil(readerui.crelistener:onConfigChange("render_dpi", "96"))
      assert.is_nil(readerui.crelistener:onConfigChange("font_size", "20"))
      assert.are.same(
        orig_word_spacing,
        readerui.document.configurable.word_spacing
      )
      assert.are.equal(
        readerui.document.configurable.defaults.font_size,
        readerui.document.configurable.font_size
      )
      assert.is_nil(readerui.document.configurable.text_wrap)
      for _, call in ipairs(broadcast_spy.calls) do
        assert.are_not.equal(
          "onStartActivityIndicator",
          call.vals[2] and call.vals[2].handler
        )
      end

      assert.is_true(
        readerui.crelistener:onConfigChange("word_spacing", { 75, 50 })
      )
      assert.are.same({ 75, 50 }, readerui.document.configurable.word_spacing)
      local saw_indicator = false
      for _, call in ipairs(broadcast_spy.calls) do
        if
          call.vals[2] and call.vals[2].handler == "onStartActivityIndicator"
        then
          saw_indicator = true
          break
        end
      end
      assert.is_true(saw_indicator)

      assert.is_true(readerui.config:onShowConfigMenu())
      for i = 1, #readerui.config.options do
        assert.is_true(readerui.config.config_dialog:showConfigPanel(i))
      end
    end
  )
end)

