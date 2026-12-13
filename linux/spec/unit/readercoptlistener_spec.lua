describe("ReaderCoptListener module", function()
  local ReaderCoptListener, DocumentRegistry, ReaderUI, Screen, UIManager
  local gettext, T

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    ReaderCoptListener = require("apps/reader/modules/readercoptlistener")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    T = require("ffi/util").template
  end)

  it("should update view_mode using self.ui.view on read settings", function()
    local view_mode_arg
    local page_info_arg
    local int_props = {}
    local mock_doc = {
      configurable = { view_mode = 1, status_line = 0 },
      setViewMode = function(_self, mode)
        view_mode_arg = mode
      end,
      setPageInfoOverride = function(_self, info)
        page_info_arg = info
      end,
      prop_to_cre_prop = {},
      _document = {
        setIntProperty = function(_self, key, val)
          int_props[key] = val
        end,
        setStringProperty = function() end,
      },
    }
    local mock_ui = {
      view = { view_mode = "page" },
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
      ui = mock_ui,
    })

    listener:onReadSettings({})
    assert.are.equal("scroll", view_mode_arg)
    assert.are.equal("scroll", mock_ui.view.view_mode)
    assert.are.equal("", page_info_arg)
    assert.are.equal(listener.title, int_props["window.status.title"])
    assert.are.equal(100, listener.old_battery_level)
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

  it("should handle reader ready and settings callbacks", function()
    local view_mode_arg
    local alt_props = {}
    local mock_doc = {
      configurable = { view_mode = 0, status_line = 0 },
      setViewMode = function(_self, mode)
        view_mode_arg = mode
      end,
      setPageInfoOverride = function() end,
      setAltDocumentProp = function(_self, key, val)
        alt_props[key] = val
      end,
      prop_to_cre_prop = { title = "doc.title" },
      _document = {
        setIntProperty = function() end,
        setStringProperty = function() end,
      },
    }
    local mock_ui = {
      view = { view_mode = "scroll" },
      doc_props = { display_title = "Custom Title" },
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
      ui = mock_ui,
    })

    listener:onReadSettings({})
    assert.are.equal("page", view_mode_arg)
    assert.are.equal("page", mock_ui.view.view_mode)
    assert.are.equal(100, listener.old_battery_level)

    listener:onReaderReady()
    assert.are.equal("Custom Title", alt_props.title)
  end)

  describe("getAltStatusBarMenu and Header lifecycle", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local doc

    local function createMockListener()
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
      return listener
    end

    before_each(function()
      doc = DocumentRegistry:openDocument(sample_epub)
    end)

    after_each(function()
      if doc then
        doc:close()
      end
    end)

    it(
      "should populate getAltStatusBarMenu items and exercise callbacks",
      function()
        local listener = createMockListener()
        local menu = listener:getAltStatusBarMenu()
        assert.truthy(menu)
        assert.truthy(menu.sub_item_table)

        for _, item in ipairs(menu.sub_item_table) do
          if item.checked_func then
            item.checked_func()
          end
          if item.text_func then
            item.text_func()
          end
          if item.callback then
            item.callback()
          end
          if item.sub_item_table then
            for _, sub in ipairs(item.sub_item_table) do
              if sub.checked_func then
                sub.checked_func()
              end
              if sub.callback then
                sub.callback()
              end
            end
          end
        end
      end
    )

    it("should toggle alt status bar and save default on hold", function()
      local CreOptions = require("ui/data/creoptions")
      local orig_values = CreOptions.status_line.values
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      finally(function()
        CreOptions.status_line.values = orig_values
        G_reader_settings:delete("copt_status_line")
        for i = #UIManager._window_stack, 1, -1 do
          local w = UIManager._window_stack[i].widget
          if w ~= readerui then
            UIManager:close(w)
          end
        end
        readerui:onExit(true)
        readerui:onClose()
      end)

      local menu = readerui.crelistener:getAltStatusBarMenu()
      local enable_item = menu.sub_item_table[1]
      assert.is_table(enable_item)
      assert.are_equal(gettext("Enable alt status bar"), enable_item.text)
      assert.is_true(enable_item.separator)

      -- Document configurable status_line: 0 = on, 1 = off
      readerui.document.configurable.status_line = 1
      readerui.rolling.cre_top_bar_enabled = false
      assert.is_false(enable_item.checked_func())

      -- Tap to toggle on
      enable_item.callback()
      assert.are_equal(0, readerui.document.configurable.status_line)
      assert.is_true(readerui.rolling.cre_top_bar_enabled)
      assert.is_true(enable_item.checked_func())

      -- Hold to set as default
      enable_item.hold_callback()
      local confirm_box = UIManager:getTopmostVisibleWidget()
      assert.is_table(confirm_box)
      assert.are_equal(
        T(
          gettext("Set default %1 to %2?"),
          gettext("Alt Status Bar"),
          gettext("on")
        ),
        confirm_box.text
      )
      assert.are_equal(gettext("Set as default"), confirm_box.ok_text)
      confirm_box.ok_callback()
      UIManager:close(confirm_box)
      assert.are_equal(0, G_reader_settings:read("copt_status_line"))

      -- Tap to toggle off
      enable_item.callback()
      assert.are_equal(1, readerui.document.configurable.status_line)
      assert.is_false(readerui.rolling.cre_top_bar_enabled)
      assert.is_false(enable_item.checked_func())

      -- Hold to set off as default
      enable_item.hold_callback()
      local confirm_box_off = UIManager:getTopmostVisibleWidget()
      assert.is_table(confirm_box_off)
      assert.are_equal(
        T(
          gettext("Set default %1 to %2?"),
          gettext("Alt Status Bar"),
          gettext("off")
        ),
        confirm_box_off.text
      )
      assert.are_equal(gettext("Set as default"), confirm_box_off.ok_text)
      confirm_box_off.ok_callback()
      UIManager:close(confirm_box_off)
      assert.are_equal(1, G_reader_settings:read("copt_status_line"))

      -- Invalid status_line value fails checkedPosition assert
      readerui.document.configurable.status_line = 2
      assert.has.errors(enable_item.checked_func)
      assert.has.errors(enable_item.callback)
      assert.has.errors(enable_item.hold_callback)

      -- Unexpected values ordering or length fails checked_func assert
      readerui.document.configurable.status_line = 1
      CreOptions.status_line.values = { 0, 1 }
      assert.has.errors(enable_item.checked_func)
      CreOptions.status_line.values = { 1 }
      assert.has.errors(enable_item.checked_func)
      CreOptions.status_line.values = orig_values
      assert.is_false(enable_item.checked_func())
    end)

    it("should add and remove additional header content", function()
      local listener = createMockListener()
      local test_fn = function()
        return "HEADER"
      end
      assert.is_true(listener:addAdditionalHeaderContent(test_fn))
      assert.is_false(listener:addAdditionalHeaderContent(test_fn))
      assert.is_true(listener:removeAdditionalHeaderContent(test_fn))
      assert.is_false(listener:removeAdditionalHeaderContent(test_fn))
    end)

    it(
      "should calculate page_info_override and handle header update events",
      function()
        local listener = createMockListener()
        listener.page_number = 1
        listener.page_count = 1
        listener.reading_percent = 1
        listener.battery = 1
        listener.battery_percent = 1
        listener.clock = 1

        local pinfo = listener:page_info_override()
        assert.is_boolean(pinfo)
        listener:page_info_override(1)

        listener:_updateHeader(true)
        listener:onUpdateHeader()
        listener:onTimeFormatChanged()
        listener:onBookMetadataChanged("title")
        listener:onPageUpdate(1)
        listener:onPosUpdate(1, 1)
      end
    )

    it(
      "should handle battery, resume, screensaver, and config change events",
      function()
        local listener = createMockListener()
        listener:onCharging()
        listener:onResume()
        listener:onOutOfScreenSaver()

        listener:onConfigChange("font_size", 20)
        listener:onConfigChange("font_size", 2)
      end
    )

    it(
      "should handle headerRefresh and updatePageInfoOverride with page and scroll view_modes",
      function()
        local listener = createMockListener()
        listener.document.configurable.status_line = 0
        listener.ui.view.view_mode = "page"
        listener.clock = 1
        listener.battery = 1

        local header_updated = false
        listener._updateHeader = function()
          header_updated = true
        end

        -- _headerRefresh in page mode with clock
        listener:_headerRefresh()
        assert.is_true(header_updated)

        -- _headerRefresh in scroll mode
        header_updated = false
        listener.ui.view.view_mode = "scroll"
        listener:_headerRefresh()
        assert.is_false(header_updated)

        -- updatePageInfoOverride in scroll mode (resets override)
        listener:updatePageInfoOverride(5)

        -- updatePageInfoOverride in page mode with header content
        listener.ui.view.view_mode = "page"
        listener:addAdditionalHeaderContent(function()
          return "EXTRA"
        end)
        listener.page_info_override = function()
          return true
        end
        listener:updatePageInfoOverride(5)
      end
    )

    it(
      "should configure Alt status bar font size with CRE_HEADER_DEFAULT_SIZE default",
      function()
        local base = os.tmpname()
        os.remove(base)
        local epub_copy = base .. ".epub"
        require("ffi/util").copyFile(sample_epub, epub_copy)
        local orig_font_size =
          G_reader_settings:read("cre_header_status_font_size")
        G_reader_settings:delete("cre_header_status_font_size")

        local readerui = ReaderUI:new({
          dimen = Screen:getSize(),
          document = DocumentRegistry:openDocument(epub_copy),
        })
        local shown_widget
        finally(function()
          if shown_widget then
            UIManager:closeIfShown(shown_widget)
          end
          if UIManager:isWindowWidget(readerui) then
            readerui:onExit()
          end
          G_reader_settings:save("cre_header_status_font_size", orig_font_size)
          require("docsettings"):open(epub_copy):purge()
          os.remove(epub_copy)
        end)

        local menu = readerui.crelistener:getAltStatusBarMenu()
        local expected_label = T(gettext("Font size: %1"), 20)
        local font_size_item = nil
        for _, item in ipairs(menu.sub_item_table) do
          if item.text_func and item.text_func() == expected_label then
            font_size_item = item
            break
          end
        end

        assert.is_not_nil(font_size_item)
        assert.are.equal(expected_label, font_size_item.text_func())

        font_size_item.callback()
        shown_widget = UIManager:getTopmostVisibleWidget()
        assert.is_table(shown_widget)
        assert.are.equal(gettext("Size of top status bar"), shown_widget.title_text)
        assert.are.equal(20, shown_widget.default_value)
      end
    )
  end)

  it(
    "shows alt status bar font size spinner through ReaderUI and cleans it up on exit",
    function()
      local base = os.tmpname()
      os.remove(base)
      local epub_copy = base .. ".epub"
      require("ffi/util").copyFile("spec/front/unit/data/leaves.epub", epub_copy)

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

      local expected_label = T(gettext("Font size: %1"), 18)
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
