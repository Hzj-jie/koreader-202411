describe("Readerdictionary module", function()
  local DocumentRegistry, ReaderUI, UIManager, Screen, ReaderDictionary

  setup(function()
    require("commonrequire")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    UIManager = require("ui/uimanager")
    Screen = require("device").screen
    ReaderDictionary = require("apps/reader/modules/readerdictionary")
  end)

  local readerui, rolling, dictionary
  setup(function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    rolling = readerui.rolling
    dictionary = readerui.dictionary
  end)

  teardown(function()
    readerui:onExit()
    readerui:onClose()
  end)

  it("should show quick lookup window", function()
    local lookup_widget
    finally(function()
      if lookup_widget and UIManager:isWindowWidget(lookup_widget) then
        UIManager:close(lookup_widget)
      end
      if UIManager:isWindowWidget(readerui) then
        UIManager:close(readerui)
      end
    end)

    UIManager:quit()
    UIManager:show(readerui)
    rolling:onGotoPage(100)
    assert.is_true(dictionary:onLookupWord("test"))
    lookup_widget = dictionary.dict_window
    assert.is_not_nil(lookup_widget)
    assert.are.equal("test", lookup_widget.word)
    assert.is_true(UIManager:isWindowWidget(lookup_widget))
    UIManager:scheduleIn(1, function()
      UIManager:close(lookup_widget)
      UIManager:close(readerui)
      ReaderUI.instance = readerui
    end)
    UIManager:run()
    Screen:shot("screenshots/reader_dictionary.png")
  end)

  it("should attempt to deinflect (Japanese) word on lookup", function()
    UIManager:quit()
    UIManager:show(readerui)
    rolling:onGotoPage(100)

    local word = "喋っている"
    local s = spy.on(readerui.languagesupport, "extraDictionaryFormCandidates")

    dictionary:stardictLookup(word)

    assert.spy(s).was_called()
    assert.spy(s).was_called_with(match.is_ref(readerui.languagesupport), word)
    if readerui.languagesupport.plugins["japanese_support"] then
      assert.spy(s).was_returned_with(match.is_not_nil())
    end
    readerui.languagesupport.extraDictionaryFormCandidates:revert()

    UIManager:scheduleIn(1, function()
      UIManager:close(dictionary.dict_window)
      UIManager:close(readerui)
      ReaderUI.instance = readerui
    end)
    UIManager:run()
    Screen:shot("screenshots/reader_dictionary_japanese.png")
  end)

  it(
    "should close dict_window, dictionary_lookup_dialog, and download_window when uimanagedCleanUp is called",
    function()
      local Geom = require("ui/geometry")
      local Widget = require("ui/widget/widget")
      local dummy_dict_window =
        Widget:new({ dimen = Geom:new({ w = 10, h = 10 }) })
      local dummy_lookup_dialog =
        Widget:new({ dimen = Geom:new({ w = 10, h = 10 }) })
      local dummy_download_window =
        Widget:new({ dimen = Geom:new({ w = 10, h = 10 }) })

      dictionary:showWidget(dummy_dict_window)
      dictionary:showWidget(dummy_lookup_dialog)
      dictionary:showWidget(dummy_download_window)

      dictionary.dict_window = dummy_dict_window
      dictionary.dictionary_lookup_dialog = dummy_lookup_dialog
      dictionary.download_window = dummy_download_window

      assert.truthy(dictionary.dict_window)
      assert.truthy(dictionary.dictionary_lookup_dialog)
      assert.truthy(dictionary.download_window)

      assert.truthy(UIManager:isWindowWidget(dummy_dict_window))
      assert.truthy(UIManager:isWindowWidget(dummy_lookup_dialog))
      assert.truthy(UIManager:isWindowWidget(dummy_download_window))

      dictionary:uimanagedCleanUp()

      assert.falsy(dictionary.dict_window)
      assert.falsy(dictionary.dictionary_lookup_dialog)
      assert.falsy(dictionary.download_window)

      assert.falsy(UIManager:isWindowWidget(dummy_dict_window))
      assert.falsy(UIManager:isWindowWidget(dummy_lookup_dialog))
      assert.falsy(UIManager:isWindowWidget(dummy_download_window))
    end
  )

  it("should keep reader open when dict_window is closed", function()
    UIManager:quit()
    UIManager:show(readerui)
    rolling:onGotoPage(100)
    dictionary:onLookupWord("test")

    assert.truthy(UIManager:isWindowWidget(readerui))
    assert.truthy(UIManager:isWindowWidget(dictionary.dict_window))

    UIManager:close(dictionary.dict_window)

    assert.falsy(UIManager:isWindowWidget(dictionary.dict_window))
    assert.truthy(UIManager:isWindowWidget(readerui))

    UIManager:close(readerui)
  end)

  it("should read dictionary settings from doc_settings", function()
    dictionary:onReadSettings(readerui.doc_settings)
    assert.is_table(dictionary.preferred_dictionaries)
    assert.is_boolean(dictionary.disable_fuzzy_search)
  end)

  it("should handle word cleaning and main menu items", function()
    local cleaned =
      dictionary:cleanSelection("  “Testing”—words!  ", true)
    assert.is_string(cleaned)
    assert.is_truthy(cleaned:find("Testing"))

    local menu_items = {}
    dictionary:addToMainMenu(menu_items)
    assert.is_table(menu_items)
    assert.is_table(menu_items.dictionary_lookup)
  end)

  it(
    "should handle dictionary metadata, markup tidying, and options",
    function()
      local orig_show = UIManager.show
      local shown = {}
      local orig_preferred = {}
      for i, name in ipairs(dictionary.preferred_dictionaries or {}) do
        orig_preferred[i] = name
      end
      finally(function()
        UIManager.show = orig_show
        if dictionary.preferred_dictionaries then
          for i = #dictionary.preferred_dictionaries, 1, -1 do
            dictionary.preferred_dictionaries[i] = nil
          end
          for i, name in ipairs(orig_preferred) do
            dictionary.preferred_dictionaries[i] = name
          end
        end
      end)
      UIManager.show = function(_self, widget)
        table.insert(shown, widget)
      end

      local num_dicts = dictionary:getNumberOfDictionaries()
      assert.is_number(num_dicts)

      local ifos = dictionary:_getAvailableIfos()
      assert.is_table(ifos)

      local results = {
        {
          dict = "test_dict",
          definition = "<b>Word</b>: definition <br/> text",
        },
      }
      local tidied = dictionary:_tidyMarkup(results)
      assert.is_table(tidied)

      dictionary:updateSdcvDictNamesOptions()
      for i = #dictionary.preferred_dictionaries, 1, -1 do
        dictionary.preferred_dictionaries[i] = nil
      end
      dictionary.preferred_dictionaries[1] = "existing_dict"

      dictionary:onTogglePreferredDict("dummy_dict")
      assert.are.same(
        { "dummy_dict", "existing_dict" },
        dictionary.preferred_dictionaries
      )
      assert.are.equal(1, #shown)

      dictionary:onTogglePreferredDict("dummy_dict")
      assert.are.same({ "existing_dict" }, dictionary.preferred_dictionaries)
      assert.are.equal(2, #shown)
    end
  )

  describe("Dictionary Dialogs & Link Handling", function()
    it("should handle onShowDictionaryLookup and search submission", function()
      local shown_widget
      local orig_show = UIManager.show
      UIManager.show = function(self, w)
        shown_widget = w
      end

      dictionary:onShowDictionaryLookup()
      assert.is_not_nil(dictionary.dictionary_lookup_dialog)
      assert.is_not_nil(shown_widget)

      local lookup_called_with
      local orig_lookup = dictionary.onLookupWord
      dictionary.onLookupWord = function(self, word, is_sane)
        lookup_called_with = word
      end

      -- Input empty text -> no lookup
      dictionary.dictionary_lookup_dialog._input_widget:setText("")
      dictionary.dictionary_lookup_dialog.buttons[1][2].callback()
      assert.is_nil(lookup_called_with)

      -- Input valid text -> triggers lookup
      dictionary.dictionary_lookup_dialog._input_widget:setText("example")
      dictionary.dictionary_lookup_dialog.buttons[1][2].callback()
      assert.are.equal("example", lookup_called_with)

      dictionary.onLookupWord = orig_lookup
      UIManager.show = orig_show
      dictionary:uimanagedCleanUp()
    end)

    it("should handle onHtmlDictionaryLinkTapped", function()
      local lookup_word
      local orig_stardict = dictionary.stardictLookup
      dictionary.stardictLookup = function(self, word)
        lookup_word = word
      end

      -- Ignore external URLs with other protocols
      dictionary:onHtmlDictionaryLinkTapped(
        "dict",
        { uri = "http://example.com" }
      )
      assert.is_nil(lookup_word)

      -- Handle bword:// protocol
      dictionary:onHtmlDictionaryLinkTapped("dict", {
        uri = "bword://hyperlink",
        x0 = 10,
        y0 = 10,
        x1 = 50,
        y1 = 30,
      })
      assert.are.equal("hyperlink", lookup_word)

      -- Handle plain word link
      dictionary:onHtmlDictionaryLinkTapped("dict", {
        uri = "simpleword",
        x0 = 10,
        y0 = 10,
        x1 = 50,
        y1 = 30,
      })
      assert.are.equal("simpleword", lookup_word)

      dictionary.stardictLookup = orig_stardict
    end)

    it(
      "should handle cleanSelection with various punctuation and formatting",
      function()
        -- Normal clean with sane flag
        assert.are.equal("Hello", dictionary:cleanSelection("Hello", true))
        assert.are.equal(
          "Hello",
          dictionary:cleanSelection("  “Hello”  ", false)
        )
        assert.are.equal(
          "Multiple   words",
          dictionary:cleanSelection("  Multiple   words.  ", false)
        )
        assert.are.equal("word", dictionary:cleanSelection("(word)...", false))
      end
    )

    it("should generate download dictionary menus", function()
      local dl_menu = dictionary:_genDownloadDictionariesMenu()
      assert.is_table(dl_menu)
      assert.truthy(#dl_menu > 0)
    end)

    it(
      "should exercise dictionary settings menu walk, spin widgets, and history operations",
      function()
        local opened_windows = {}
        local orig_fuzzy = dictionary.disable_fuzzy_search
        local orig_fuzzy_setting =
          readerui.doc_settings:read("disable_fuzzy_search")
        local orig_history_disabled = dictionary.disable_lookup_history
        local orig_history_setting =
          G_reader_settings:read("disable_lookup_history")
        local orig_largewindow = G_reader_settings:read("dict_largewindow")
        local orig_justify = G_reader_settings:read("dict_justify")
        local orig_font_size = G_reader_settings:read("dict_font_size")
        local orig_dicts_disabled = dictionary.dicts_disabled
        local orig_dicts_order = dictionary.dicts_order
        local orig_dicts_disabled_setting =
          G_reader_settings:read("dicts_disabled")
        local orig_dicts_order_setting = G_reader_settings:read("dicts_order")
        finally(function()
          for i = #opened_windows, 1, -1 do
            if UIManager:isWindowWidget(opened_windows[i]) then
              UIManager:close(opened_windows[i])
            end
          end
          dictionary.disable_fuzzy_search = orig_fuzzy
          readerui.doc_settings:save(
            "disable_fuzzy_search",
            orig_fuzzy_setting
          )
          dictionary.disable_lookup_history = orig_history_disabled
          G_reader_settings:save(
            "disable_lookup_history",
            orig_history_setting
          )
          G_reader_settings:save("dict_largewindow", orig_largewindow)
          G_reader_settings:save("dict_justify", orig_justify)
          G_reader_settings:save("dict_font_size", orig_font_size)
          dictionary.dicts_disabled = orig_dicts_disabled
          dictionary.dicts_order = orig_dicts_order
          G_reader_settings:save("dicts_disabled", orig_dicts_disabled_setting)
          G_reader_settings:save("dicts_order", orig_dicts_order_setting)
          dictionary:updateSdcvDictNamesOptions()
        end)

        local menu_items = {}
        dictionary:addToMainMenu(menu_items)
        assert.is_nil(menu_items.search_settings)
        assert.is_table(menu_items.dictionary_settings)
        assert.is_table(menu_items.dictionary_settings.sub_item_table)
        assert.is_table(menu_items.dictionary_lookup_history)

        local walked_callbacks = 0
        local function walk_menu(tbl)
          for _, item in ipairs(tbl) do
            if item.text_func then
              assert.is_string(item.text_func())
            end
            if item.checked_func then
              assert.is_boolean(item.checked_func())
            end
            local enabled = true
            if item.enabled_func then
              enabled = item.enabled_func()
              assert.is_boolean(enabled)
            end
            if item.sub_item_table_func then
              assert.is_table(item.sub_item_table_func())
            end
            if enabled and item.callback then
              walked_callbacks = walked_callbacks + 1
              item.callback({ updateItems = function() end })
              local top = UIManager._window_stack[#UIManager._window_stack]
              if top and top.widget and top.widget ~= readerui then
                table.insert(opened_windows, top.widget)
                if top.widget.ok_callback then
                  top.widget.ok_callback()
                end
                if top.widget.callback then
                  top.widget.callback(top.widget)
                end
                UIManager:close(top.widget)
              end
            end
            if item.sub_item_table then
              walk_menu(item.sub_item_table)
            end
          end
        end

        walk_menu(menu_items.dictionary_settings.sub_item_table)
        assert.is_true(walked_callbacks >= 5)

        menu_items.dictionary_lookup_history.callback()
        local top = UIManager._window_stack[#UIManager._window_stack]
        assert.is_truthy(top and top.widget and top.widget ~= readerui)
        table.insert(opened_windows, top.widget)
        UIManager:close(top.widget)
      end
    )

    it("should exercise showDictionariesMenu and preference toggles", function()
      local orig_get_ifos = dictionary._getAvailableIfos
      local orig_dicts_disabled = dictionary.dicts_disabled
      local orig_dicts_order = dictionary.dicts_order
      local orig_dicts_disabled_setting =
        G_reader_settings:read("dicts_disabled")
      local orig_dicts_order_setting = G_reader_settings:read("dicts_order")
      local orig_preferred = {}
      for i, name in ipairs(dictionary.preferred_dictionaries or {}) do
        orig_preferred[i] = name
      end
      local opened_windows = {}
      finally(function()
        for i = #opened_windows, 1, -1 do
          if UIManager:isWindowWidget(opened_windows[i]) then
            UIManager:close(opened_windows[i])
          end
        end
        dictionary._getAvailableIfos = orig_get_ifos
        dictionary.dicts_disabled = orig_dicts_disabled
        dictionary.dicts_order = orig_dicts_order
        G_reader_settings:save("dicts_disabled", orig_dicts_disabled_setting)
        G_reader_settings:save("dicts_order", orig_dicts_order_setting)
        if dictionary.preferred_dictionaries then
          for i = #dictionary.preferred_dictionaries, 1, -1 do
            dictionary.preferred_dictionaries[i] = nil
          end
          for i, name in ipairs(orig_preferred) do
            dictionary.preferred_dictionaries[i] = name
          end
        end
        dictionary:updateSdcvDictNamesOptions()
      end)

      dictionary._getAvailableIfos = function()
        return { { name = "Sample Dictionary", file = "/tmp/sample.ifo" } }
      end
      local callback_called = false
      dictionary:showDictionariesMenu(function()
        callback_called = true
      end)

      local top = UIManager._window_stack[#UIManager._window_stack]
      assert.is_truthy(top and top.widget and top.widget ~= readerui)
      local sort_widget = top.widget
      table.insert(opened_windows, sort_widget)
      assert.is_table(sort_widget.item_table)
      assert.are.equal(1, #sort_widget.item_table)
      assert.is_boolean(sort_widget.item_table[1].checked_func())
      local was_checked = sort_widget.item_table[1].checked_func()
      sort_widget.item_table[1].callback()
      assert.are_not.equal(was_checked, sort_widget.item_table[1].checked_func())
      sort_widget.callback()
      assert.is_true(callback_called)
      UIManager:close(sort_widget)

      assert.is_true(dictionary:onTogglePreferredDict("sample_dict"))
      local info1 = UIManager._window_stack[#UIManager._window_stack]
      if info1 and info1.widget and info1.widget ~= readerui then
        table.insert(opened_windows, info1.widget)
        UIManager:close(info1.widget)
      end
      assert.are.equal("sample_dict", dictionary.preferred_dictionaries[1])

      assert.is_true(dictionary:onTogglePreferredDict("sample_dict"))
      local info2 = UIManager._window_stack[#UIManager._window_stack]
      if info2 and info2.widget and info2.widget ~= readerui then
        table.insert(opened_windows, info2.widget)
        UIManager:close(info2.widget)
      end
      assert.are_not.equal("sample_dict", dictionary.preferred_dictionaries[1])
    end)

    it(
      "should exercise stardictLookup branches, dummy results, and cancellation",
      function()
        -- Test with no enabled dictionaries
        dictionary:stardictLookup("testword", {})
        local top = UIManager._window_stack[#UIManager._window_stack]
        if top and top.widget and top.widget ~= readerui then
          UIManager:close(top.widget)
        end

        -- Test showDict with empty/nil results
        local close_spy = spy.on(UIManager, "close")
        finally(function()
          if close_spy then
            close_spy:revert()
          end
        end)
        dictionary:showDict("word", nil)
        assert.spy(close_spy).was_not_called()
        close_spy:revert()
        close_spy = nil
        top = UIManager._window_stack[#UIManager._window_stack]
        if top and top.widget and top.widget ~= readerui then
          UIManager:close(top.widget)
        end

        -- Test cleanSelection with edge cases
        assert.are.equal("", dictionary:cleanSelection(nil))
        assert.are.equal("", dictionary:cleanSelection(""))
        assert.is_string(dictionary:cleanSelection("l'histoire d'amour", false))
        assert.is_string(dictionary:cleanSelection("qu'il", false))
        assert.is_string(dictionary:cleanSelection("John's book", false))
      end
    )

    it("should exercise showDownload and download flows", function()
      local NetworkMgr = require("ui/network/manager")
      local orig_run_online = NetworkMgr.runWhenOnline
      local orig_prep = dictionary.downloadDictionaryPrep
      local opened_windows = {}
      finally(function()
        NetworkMgr.runWhenOnline = orig_run_online
        dictionary.downloadDictionaryPrep = orig_prep
        for i = #opened_windows, 1, -1 do
          UIManager:close(opened_windows[i])
        end
        dictionary.download_window = nil
      end)

      local online_called = false
      local prep_dict
      NetworkMgr.runWhenOnline = function(_self, cb)
        online_called = true
        cb()
      end
      dictionary.downloadDictionaryPrep = function(_self, dict)
        prep_dict = dict
      end

      local sample_dicts = {
        {
          name = "Test Dict",
          url = "http://example.com/testdict.tar.gz",
          lang_in = "English",
          lang_out = "French",
          license = "GPL",
          entries = "10,000",
        },
      }
      dictionary:showDownload(sample_dicts)
      assert.is_not_nil(dictionary.download_window)
      assert.is_true(UIManager:isWindowWidget(dictionary.download_window))
      local kv_page = dictionary.download_window
      table.insert(opened_windows, kv_page)
      assert.are.equal("Test Dict", kv_page.kv_pairs[1][1])
      assert.is_function(kv_page.kv_pairs[1].callback)

      kv_page.kv_pairs[1].callback()
      assert.is_true(online_called)
      assert.are.equal(sample_dicts[1], prep_dict)
    end)

    it(
      "omits Download dictionaries menu item when Device:hasNetwork() is false",
      function()
        local Device = require("device")
        local gettext = require("gettext")
        local orig_has_network = Device.hasNetwork
        finally(function()
          Device.hasNetwork = orig_has_network
        end)

        Device.hasNetwork = function()
          return false
        end
        local menu_items = {}
        dictionary:addToMainMenu(menu_items)
        assert.is_nil(menu_items.search_settings)
        assert.is_table(menu_items.dictionary_settings)
        assert.is_table(menu_items.dictionary_lookup)
        for _, item in ipairs(menu_items.dictionary_settings.sub_item_table) do
          assert.are_not.equal(gettext("Download dictionaries"), item.text)
        end
      end
    )

    it(
      "decodes newline-delimited sdcv JSON output via rapidjson without loading json and falls back cleanly",
      function()
        local DataStorage = require("datastorage")
        local Trapper = require("ui/trapper")
        local lfs = require("libs/libkoreader-lfs")
        local orig_popen = Trapper.dismissablePopen
        local orig_data_dir = dictionary.data_dir
        local orig_mod = package.loaded["apps/reader/modules/readerdictionary"]
        local tmp_dir = DataStorage:getDataDir() .. "/test_raw_sdcv_dict"
        local dummy_ifo = tmp_dir .. "/dummy.ifo"
        finally(function()
          Trapper.dismissablePopen = orig_popen
          dictionary.data_dir = orig_data_dir
          package.loaded["apps/reader/modules/readerdictionary"] = orig_mod
          os.remove(dummy_ifo)
          lfs.rmdir(tmp_dir)
        end)

        lfs.mkdir(tmp_dir)
        local fh = assert(io.open(dummy_ifo, "w"))
        fh:close()
        dictionary.data_dir = tmp_dir

        package.loaded["json"] = nil
        package.loaded["apps/reader/modules/readerdictionary"] = nil
        require("apps/reader/modules/readerdictionary")
        assert.is_nil(package.loaded["json"])

        Trapper.dismissablePopen = function()
          return true,
            '[{"dict":"D1","word":"w1","definition":"def1"}]\n{malformed\nnull\n123\n[{"dict":"D2","word":"w2","definition":"def2"}]'
        end

        local cancelled, results = dictionary:rawSdcv(
          { "w1", "bad", "null", "scalar", "w2" },
          nil,
          false
        )
        assert.is_false(cancelled)
        assert.are.equal(5, #results)
        assert.are.equal("def1", results[1][1].definition)
        assert.are.same({}, results[2])
        assert.are.same({}, results[3])
        assert.are.same({}, results[4])
        assert.are.equal("def2", results[5][1].definition)
      end
    )
  end)
end)
