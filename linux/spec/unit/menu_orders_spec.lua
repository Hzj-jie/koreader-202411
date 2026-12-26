describe("menu_order modules", function()
  setup(function()
    require("commonrequire")
  end)

  it("should merge common_menu_order with custom tables", function()
    local common_menu_order = require("ui/elements/common_menu_order")
    assert.is_function(common_menu_order)

    local merged = common_menu_order({
      custom_category = { "item1", "item2" },
    })
    assert.is_table(merged)
    assert.is_table(merged.custom_category)
    assert.is_table(merged.device)
    assert.is_table(merged.navigation)
    assert.is_table(merged.network)
    assert.is_table(merged.help)
    assert.is_table(merged.exit_menu)
    assert.is_table(merged.setting)
    assert.is_table(merged.screen)
    assert.is_table(merged.taps_and_gestures)
    assert.is_table(merged.tools)
    assert.is_table(merged.search)
    assert.is_table(merged.main)
  end)

  it("should generate filemanager_menu_order structure", function()
    local fm_order = require("ui/elements/filemanager_menu_order")
    assert.is_table(fm_order)
    assert.is_table(fm_order["KOMenu:menu_buttons"])
    assert.is_table(fm_order.filemanager_settings)
    assert.is_table(fm_order.plus_menu)
    assert.is_table(fm_order.search)
    assert.is_nil(fm_order.search_settings)
  end)

  it("should generate reader_menu_order structure", function()
    local reader_order = require("ui/elements/reader_menu_order")
    assert.is_table(reader_order)
    assert.is_table(reader_order["KOMenu:menu_buttons"])
    assert.is_table(reader_order.navi)
    assert.is_table(reader_order.navi_settings)
    assert.is_table(reader_order.typeset)
    assert.is_table(reader_order.filemanager)
    assert.is_table(reader_order.setting)
    assert.is_table(reader_order.screen)
    assert.is_table(reader_order.document)
    assert.is_table(reader_order.taps_and_gestures)
    assert.is_table(reader_order.search)
    assert.is_nil(reader_order.search_settings)
    assert.is_table(reader_order.main)
  end)

  it(
    "should place annotation_sync_plugin in document menu and not in navigation",
    function()
      local util = require("util")
      local common_menu_order = require("ui/elements/common_menu_order")
      local merged = common_menu_order({})
      assert.is_false(
        util.arrayContains(merged.navigation, "annotation_sync_plugin")
      )
      assert.is_truthy(
        util.arrayContains(merged.document, "annotation_sync_plugin")
      )

      local fm_order = require("ui/elements/filemanager_menu_order")
      assert.is_false(
        util.arrayContains(fm_order.navigation, "annotation_sync_plugin")
      )
      assert.is_truthy(
        util.arrayContains(fm_order.document, "annotation_sync_plugin")
      )

      local reader_order = require("ui/elements/reader_menu_order")
      assert.is_false(
        util.arrayContains(reader_order.navigation, "annotation_sync_plugin")
      )
      assert.is_truthy(
        util.arrayContains(reader_order.document, "annotation_sync_plugin")
      )
      assert.is_false(
        util.arrayContains(reader_order.tools, "annotation_sync_plugin")
      )
    end
  )

  it("should place ota_update immediately before help in main menu", function()
    local common_menu_order = require("ui/elements/common_menu_order")
    local fm_order = require("ui/elements/filemanager_menu_order")
    local reader_order = require("ui/elements/reader_menu_order")

    for _, order in ipairs({
      common_menu_order({}).main,
      fm_order.main,
      reader_order.main,
    }) do
      local ota_idx, help_idx
      for i, key in ipairs(order) do
        if key == "ota_update" then
          ota_idx = i
        elseif key == "help" then
          help_idx = i
        end
      end
      assert.is_number(ota_idx)
      assert.is_number(help_idx)
      assert.are.equal(help_idx - 1, ota_idx)
    end
  end)

  it("should place lua_benchmark before about in help menu", function()
    local common_menu_order = require("ui/elements/common_menu_order")
    local fm_order = require("ui/elements/filemanager_menu_order")
    local reader_order = require("ui/elements/reader_menu_order")

    for _, help_order in ipairs({
      common_menu_order({}).help,
      fm_order.help,
      reader_order.help,
    }) do
      local bench_idx, about_idx
      for i, key in ipairs(help_order) do
        if key == "lua_benchmark" then
          bench_idx = i
        elseif key == "about" then
          about_idx = i
        end
      end
      assert.is_number(bench_idx)
      assert.is_number(about_idx)
      assert.is_true(bench_idx < about_idx)
    end
  end)

  it(
    "should remove search_settings and place search settings after functional items",
    function()
      local common_menu_order = require("ui/elements/common_menu_order")
      local fm_order = require("ui/elements/filemanager_menu_order")
      local reader_order = require("ui/elements/reader_menu_order")
      local MenuSorter = require("ui/menusorter")
      local util = require("util")

      local common = common_menu_order({})
      assert.is_nil(common.search_settings)
      assert.are.same({
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "----------------------------",
        "ai_assistant_ask",
        "ai_assistant_ask_book",
        "----------------------------",
        "wikipedia_lookup",
        "wikipedia_history",
        "----------------------------",
        "dictionary_settings",
        "wikipedia_settings",
        "ai_assistant",
      }, common.search)
      for _, search_order in ipairs({
        common.search,
        fm_order.search,
        reader_order.search,
      }) do
        assert.is_false(util.arrayContains(search_order, "search_settings"))
      end

      local function index_of(list, key)
        for i, item in ipairs(list) do
          if item == key then
            return i
          end
        end
        return nil
      end

      local reader_functional = {
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "ai_assistant_ask_book",
        "wikipedia_lookup",
        "wikipedia_history",
        "translate_current_page",
        "find_book_in_calibre_catalog",
        "fulltext_search",
        "fulltext_search_findall_results",
        "bookmark_search",
      }
      local reader_settings = {
        "dictionary_settings",
        "wikipedia_settings",
        "translation_settings",
        "fulltext_search_settings",
        "ai_assistant",
      }
      local max_func = 0
      for _, key in ipairs(reader_functional) do
        local idx = index_of(reader_order.search, key)
        assert.is_number(idx, key)
        if idx > max_func then
          max_func = idx
        end
      end
      local min_setting = math.huge
      for _, key in ipairs(reader_settings) do
        local idx = index_of(reader_order.search, key)
        assert.is_number(idx, key)
        if idx < min_setting then
          min_setting = idx
        end
      end
      assert.is_true(max_func + 1 < min_setting)
      assert.are.equal(
        "----------------------------",
        reader_order.search[min_setting - 1]
      )

      local fm_functional = {
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "ai_assistant_ask",
        "wikipedia_lookup",
        "wikipedia_history",
        "file_search",
        "file_search_results",
        "find_book_in_calibre_catalog",
        "opds",
      }
      local fm_settings = {
        "dictionary_settings",
        "wikipedia_settings",
        "ai_assistant",
      }
      max_func = 0
      for _, key in ipairs(fm_functional) do
        local idx = index_of(fm_order.search, key)
        assert.is_number(idx, key)
        if idx > max_func then
          max_func = idx
        end
      end
      min_setting = math.huge
      for _, key in ipairs(fm_settings) do
        local idx = index_of(fm_order.search, key)
        assert.is_number(idx, key)
        if idx < min_setting then
          min_setting = idx
        end
      end
      assert.is_true(max_func + 1 < min_setting)
      assert.are.equal(
        "----------------------------",
        fm_order.search[min_setting - 1]
      )
      assert.is_true(
        index_of(fm_order.search, "vocabbuilder")
          < index_of(fm_order.search, "ai_assistant_ask")
      )
      assert.is_true(
        index_of(fm_order.search, "ai_assistant_ask")
          < index_of(fm_order.search, "wikipedia_lookup")
      )

      -- End-to-end MenuSorter verification: Reader keeps Ask book entry before Wikipedia,
      -- FileManager keeps general Ask entry in the same slot, and both append settings last.
      local function make_items(include_reader)
        local items = {
          ["KOMenu:menu_buttons"] = {},
          search = { text = "Search" },
          dictionary_lookup = { text = "Dictionary lookup" },
          dictionary_lookup_history = { text = "Dictionary lookup history" },
          vocabbuilder = { text = "Vocabulary builder" },
          wikipedia_lookup = { text = "Wikipedia lookup" },
          wikipedia_history = { text = "Wikipedia history" },
          find_book_in_calibre_catalog = { text = "Calibre metadata search" },
          dictionary_settings = {
            text = "Dictionary settings",
            sub_item_table = { { text = "D1" }, { text = "D2" } },
          },
          wikipedia_settings = {
            text = "Wikipedia settings",
            sub_item_table = { { text = "W1" }, { text = "W2" } },
          },
          ai_assistant = {
            text = "AI Assistant settings",
            sub_item_table = { { text = "A1" }, { text = "A2" } },
          },
        }
        if include_reader then
          items.ai_assistant_ask_book = { text = "Ask Claude about this book" }
          items.translate_current_page = { text = "Translate current page" }
          items.fulltext_search = { text = "Fulltext search" }
          items.fulltext_search_findall_results = { text = "Last results" }
          items.bookmark_search = { text = "Bookmark search" }
          items.translation_settings = {
            text = "Translation settings",
            sub_item_table = { { text = "T1" }, { text = "T2" } },
          }
          items.fulltext_search_settings = {
            text = "Fulltext search settings",
            sub_item_table = { { text = "F1" }, { text = "F2" } },
          }
        else
          items.ai_assistant_ask = { text = "Ask Claude" }
          items.file_search = { text = "File search" }
          items.file_search_results = { text = "Last file search results" }
          items.opds = { text = "OPDS catalog" }
        end
        return items
      end

      local sorted_reader = MenuSorter:_sort(make_items(true), reader_order)
      local reader_search_ids = {}
      for _, entry in ipairs(sorted_reader[1]) do
        table.insert(reader_search_ids, entry.id)
      end
      assert.are.same({
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "ai_assistant_ask_book",
        "wikipedia_lookup",
        "wikipedia_history",
        "translate_current_page",
        "find_book_in_calibre_catalog",
        "fulltext_search",
        "fulltext_search_findall_results",
        "bookmark_search",
        "dictionary_settings",
        "wikipedia_settings",
        "translation_settings",
        "fulltext_search_settings",
        "ai_assistant",
      }, reader_search_ids)
      assert.is_true(sorted_reader[1][11].separator)

      local sorted_fm = MenuSorter:_sort(make_items(false), fm_order)
      local fm_search_ids = {}
      for _, entry in ipairs(sorted_fm[1]) do
        table.insert(fm_search_ids, entry.id)
      end
      assert.are.same({
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "ai_assistant_ask",
        "wikipedia_lookup",
        "wikipedia_history",
        "file_search",
        "file_search_results",
        "find_book_in_calibre_catalog",
        "opds",
        "dictionary_settings",
        "wikipedia_settings",
        "ai_assistant",
      }, fm_search_ids)
      assert.is_true(sorted_fm[1][3].separator)
      assert.is_true(sorted_fm[1][4].separator)
      assert.is_true(sorted_fm[1][10].separator)
    end
  )
end)
