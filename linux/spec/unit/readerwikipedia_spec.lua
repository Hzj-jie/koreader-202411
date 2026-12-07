describe("ReaderWikipedia module", function()
  local ReaderWikipedia

  setup(function()
    require("commonrequire")
    ReaderWikipedia = require("apps/reader/modules/readerwikipedia")
  end)

  it("should initialize and register to main menu via self.ui.menu", function()
    local registered = false
    local mock_ui = {
      menu = {
        registerToMainMenu = function(_self_menu, _target)
          registered = true
        end,
      },
    }

    local wiki = ReaderWikipedia:new({
      ui = mock_ui,
    })

    assert.is_not_nil(wiki)
    assert.is_true(wiki.is_wiki)
    assert.is_true(registered)
  end)
end)

describe("ReaderWikipedia module", function()
  local ReaderWikipedia, DocumentRegistry, ReaderUI, Screen

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    ReaderWikipedia = require("apps/reader/modules/readerwikipedia")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
  end)

  it("should initialize wikipedia module and manage settings", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    finally(function()
      readerui:onExit()
      readerui:onClose()
    end)

    local wikipedia = readerui.wikipedia
    assert.is_table(wikipedia)

    wikipedia:onReadSettings(readerui.doc_settings)
    assert.is_true(wikipedia.is_wiki)
    assert.is_nil(wikipedia.preferred_dictionaries)
    assert.is_nil(wikipedia.disable_fuzzy_search)
  end)

  describe("Menu & Word Handling", function()
    it("should populate main menu items", function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local wiki = ReaderWikipedia:new({
        ui = mock_ui,
      })

      local menu_items = {}
      wiki:addToMainMenu(menu_items)
      assert.is_table(menu_items.wikipedia_lookup)
      assert.is_table(menu_items.wikipedia_history)
      assert.is_table(menu_items.wikipedia_settings)
    end)

    it(
      "should format EPUB image tri-state menu items safely across valid and corrupted settings",
      function()
        local LuaSettings = require("luasettings")
        local T = require("ffi/util").template
        local gettext = require("gettext")
        local logger = require("logger")
        local orig_settings = G_reader_settings
        _G.G_reader_settings = LuaSettings:extend({ data = {} })
        local mock_ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        }
        local wiki = ReaderWikipedia:new({
          ui = mock_ui,
        })
        local menu_items = {}
        wiki:addToMainMenu(menu_items)
        local sub_items = menu_items.wikipedia_settings.sub_item_table
        local include_item = sub_items[4]
        local highres_item = sub_items[5]
        local info_stub = stub(logger, "info")
        finally(function()
          info_stub:revert()
          _G.G_reader_settings = orig_settings
        end)

        G_reader_settings:delete("wikipedia_epub_include_images")
        G_reader_settings:delete("wikipedia_epub_highres_images")
        assert.are.equal(
          T(gettext("Include images in EPUB: %1"), gettext("ask")),
          include_item.text_func()
        )
        assert.are.equal(
          T(gettext("Images quality in EPUB: %1"), gettext("ask")),
          highres_item.text_func()
        )
        assert.is_true(highres_item.enabled_func())

        G_reader_settings:save("wikipedia_epub_include_images", true)
        G_reader_settings:save("wikipedia_epub_highres_images", true)
        assert.are.equal(
          T(gettext("Include images in EPUB: %1"), gettext("always")),
          include_item.text_func()
        )
        assert.are.equal(
          T(gettext("Images quality in EPUB: %1"), gettext("higher")),
          highres_item.text_func()
        )
        assert.is_true(highres_item.enabled_func())

        G_reader_settings:save("wikipedia_epub_include_images", false)
        G_reader_settings:save("wikipedia_epub_highres_images", false)
        assert.are.equal(
          T(gettext("Include images in EPUB: %1"), gettext("never")),
          include_item.text_func()
        )
        assert.is_false(include_item.sub_item_table[1].checked_func())
        assert.is_false(include_item.sub_item_table[2].checked_func())
        assert.is_true(include_item.sub_item_table[3].checked_func())
        assert.are.equal(
          T(gettext("Images quality in EPUB: %1"), gettext("standard")),
          highres_item.text_func()
        )
        assert.is_false(highres_item.enabled_func())

        G_reader_settings:save("wikipedia_epub_include_images", "corrupted")
        G_reader_settings:save("wikipedia_epub_highres_images", 123)
        assert.are.equal(
          T(gettext("Include images in EPUB: %1"), gettext("ask")),
          include_item.text_func()
        )
        assert.is_true(include_item.sub_item_table[1].checked_func())
        assert.is_false(include_item.sub_item_table[2].checked_func())
        assert.is_false(include_item.sub_item_table[3].checked_func())
        assert.are.equal(
          T(gettext("Images quality in EPUB: %1"), gettext("ask")),
          highres_item.text_func()
        )
        assert.is_true(highres_item.enabled_func())

        G_reader_settings:save("wikipedia_epub_include_images", { "corrupt" })
        G_reader_settings:save("wikipedia_epub_highres_images", { "corrupt" })
        assert.are.equal(
          T(gettext("Include images in EPUB: %1"), gettext("ask")),
          include_item.text_func()
        )
        assert.are.equal(
          T(gettext("Images quality in EPUB: %1"), gettext("ask")),
          highres_item.text_func()
        )
        assert.is_true(highres_item.enabled_func())
        assert.stub(info_stub).was_not_called()
      end
    )

    it(
      "should open lookup input dialog and handle cancel and search buttons",
      function()
        local UIManager = require("ui/uimanager")
        local mock_ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        }
        local wiki = ReaderWikipedia:new({
          ui = mock_ui,
        })
        finally(function()
          while #UIManager._window_stack > 0 do
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            UIManager:close(top)
          end
        end)

        wiki:lookupInput()
        assert.is_not_nil(wiki.input_dialog)
        local cancel_btn = wiki.input_dialog.buttons[1][1]
        cancel_btn.callback()

        wiki:lookupInput()
        local search_btn = wiki.input_dialog.buttons[1][2]
        wiki.input_dialog:setInputText("")
        search_btn.callback()
      end
    )

    it(
      "should exercise wikipedia settings submenus and widget callbacks",
      function()
        local UIManager = require("ui/uimanager")
        local setting_keys = {
          "wikipedia_languages",
          "wikipedia_save_dir",
          "wikipedia_save_in_book_dir",
          "wikipedia_epub_include_images",
          "wikipedia_epub_highres_images",
          "wikipedia_disable_history",
          "wikipedia_show_image",
          "wikipedia_show_more_images",
        }
        local orig_settings = {}
        for _, key in ipairs(setting_keys) do
          orig_settings[key] = G_reader_settings:read(key)
        end
        finally(function()
          while #UIManager._window_stack > 0 do
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            UIManager:close(top)
          end
          for _, key in ipairs(setting_keys) do
            G_reader_settings:save(key, orig_settings[key])
          end
        end)

        local shown_widgets = {}
        local mock_ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        }
        local wiki = ReaderWikipedia:new({
          ui = mock_ui,
        })
        wiki.showWidget = function(self, w)
          table.insert(shown_widgets, w)
          UIManager:show(w)
        end

        local menu_items = {}
        wiki:addToMainMenu(menu_items)

        local settings = menu_items.wikipedia_settings.sub_item_table
        assert.is_table(settings)
        local update_calls = 0
        local mock_menu = {
          updateItems = function()
            update_calls = update_calls + 1
          end,
        }
        local callbacks_run = 0
        local sub_callbacks_run = 0

        for _, item in ipairs(settings) do
          if item.text_func then
            local text = item.text_func()
            assert.is_string(text)
            assert.is_true(#text > 0)
          end
          if item.enabled_func then
            assert.is_boolean(item.enabled_func())
          end
          if item.checked_func then
            assert.is_boolean(item.checked_func())
          end
          if item.callback then
            callbacks_run = callbacks_run + 1
            item.callback(mock_menu)
          end
          if item.sub_item_table then
            for _, sub in ipairs(item.sub_item_table) do
              if sub.checked_func then
                assert.is_boolean(sub.checked_func())
              end
              if sub.callback then
                sub_callbacks_run = sub_callbacks_run + 1
                sub.callback()
              end
            end
          end
        end

        assert.is_true(callbacks_run >= 5)
        assert.are.equal(6, sub_callbacks_run)
        assert.are.equal(2, #shown_widgets)
        assert.is_false(G_reader_settings:read("wikipedia_show_image"))
        assert.is_false(G_reader_settings:read("wikipedia_show_more_images"))
        assert.is_true(G_reader_settings:read("wikipedia_save_in_book_dir"))
        assert.is_true(G_reader_settings:read("wikipedia_disable_history"))

        local widget_actions = 0
        for _, w in ipairs(shown_widgets) do
          if w.ok_callback then
            widget_actions = widget_actions + 1
            w.ok_callback()
            UIManager:close(w)
          end
          if w.buttons and w.buttons[1] and w.buttons[1][2] then
            widget_actions = widget_actions + 1
            w.buttons[1][2].callback()
          end
        end
        assert.are.equal(2, widget_actions)
        assert.are.equal(1, update_calls)
        assert.is_table(G_reader_settings:read("wikipedia_languages"))
      end
    )
  end)

  describe("onLookupWikipedia window stack ordering", function()
    local readerui, ButtonDialog, UIManager
    before_each(function()
      UIManager = require("ui/uimanager")
      ButtonDialog = require("ui/widget/buttondialog")
      local sample_epub = "spec/front/unit/data/leaves.epub"
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      UIManager:quit()
      UIManager:show(readerui)
    end)
    after_each(function()
      if readerui.wikipedia.dict_window then
        UIManager:close(readerui.wikipedia.dict_window)
      end
      readerui:onExit()
      readerui:onClose()
      UIManager:quit()
    end)

    it(
      "should place Wikipedia DictQuickLookup on top of active modal ButtonDialog",
      function()
        local Widget = require("ui/widget/widget")
        -- Simulate an open modal dialog (like highlight menu)
        local modal_dialog = Widget:new({
          modal = true,
          dimen = require("ui/geometry"):new({ x = 0, y = 0, w = 100, h = 100 }),
        })
        UIManager:show(modal_dialog)
        assert.is_true(modal_dialog.modal)

        local modal_index = nil
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == modal_dialog then
            modal_index = idx
            break
          end
        end
        assert.is_not_nil(modal_index)

        -- Mock NetworkMgr to run immediately in test environment
        local NetworkMgr = require("ui/network/manager")
        local orig_runWhenOnline = NetworkMgr.runWhenOnline
        NetworkMgr.runWhenOnline = function(_, cb)
          cb()
          return true
        end

        -- Mock Wikipedia API to return fake search results immediately
        local Wikipedia = require("ui/wikipedia")
        local orig_search = Wikipedia.searchAndGetIntros
        Wikipedia.searchAndGetIntros = function()
          return {
            {
              title = "Test",
              extract = "Test extract",
              pageid = 1,
              length = 500,
            },
          }
        end

        -- Trigger lookup
        readerui.wikipedia:onLookupWikipedia("Test", true)

        assert.is_not_nil(readerui.wikipedia.dict_window)
        local wiki_index = nil
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == readerui.wikipedia.dict_window then
            wiki_index = idx
            break
          end
        end
        assert.is_not_nil(wiki_index)

        -- Wikipedia lookup window MUST be layered above the modal dialog
        assert.is_true(wiki_index > modal_index)

        Wikipedia.searchAndGetIntros = orig_search
        NetworkMgr.runWhenOnline = orig_runWhenOnline
        UIManager:close(modal_dialog)
      end
    )
  end)

  describe("lookupWikipedia search result ordering", function()
    it(
      "preserves ascending page.index order and handles index-less full-page results",
      function()
        local NetworkMgr = require("ui/network/manager")
        local UIManager = require("ui/uimanager")
        local Wikipedia = require("ui/wikipedia")

        local orig_run_when_online = NetworkMgr.runWhenOnline
        local orig_search = Wikipedia.searchAndGetIntros
        local orig_full = Wikipedia.getFullPage
        local readerui

        finally(function()
          NetworkMgr.runWhenOnline = orig_run_when_online
          Wikipedia.searchAndGetIntros = orig_search
          Wikipedia.getFullPage = orig_full
          if readerui then
            if readerui.wikipedia and readerui.wikipedia.dict_window then
              UIManager:closeIfShown(readerui.wikipedia.dict_window)
            end
            readerui:onExit()
            readerui:onClose()
          end
          UIManager:quit()
        end)

        readerui = ReaderUI:new({
          dimen = Screen:getSize(),
          document = DocumentRegistry:openDocument(
            "spec/front/unit/data/leaves.epub"
          ),
        })
        readerui.wikipedia.disable_history = true
        NetworkMgr.runWhenOnline = function(_, cb)
          cb()
          return true
        end

        local function lookupTitles(mock_pages, get_fullpage)
          Wikipedia.searchAndGetIntros = function()
            return mock_pages
          end
          Wikipedia.getFullPage = function()
            return mock_pages
          end
          readerui.wikipedia:onLookupWikipedia("Test", true, nil, get_fullpage)
          local titles = {}
          for _, r in ipairs(readerui.wikipedia.dict_window.results) do
            table.insert(titles, r.word)
          end
          UIManager:close(readerui.wikipedia.dict_window)
          return titles
        end

        -- Sparse 1-based MediaWiki page.index values must stay strictly ordered
        assert.are.same(
          { "Rank 1", "Rank 2", "Rank 4", "Rank 16" },
          lookupTitles({
            ["1001"] = {
              pageid = 1001,
              index = 1,
              title = "Rank 1",
              extract = "e1",
            },
            ["1002"] = {
              pageid = 1002,
              index = 16,
              title = "Rank 16",
              extract = "e16",
            },
            ["1003"] = {
              pageid = 1003,
              index = 4,
              title = "Rank 4",
              extract = "e4",
            },
            ["1004"] = {
              pageid = 1004,
              index = 2,
              title = "Rank 2",
              extract = "e2",
            },
          })
        )

        -- Contiguous 1-based sets (n = 9 across multiple key hashes) must stay 1..9
        -- (sorted_pages[page.index + 1] + pairs() scrambles n=9 on both LuaJIT and Lua 5.5)
        local expected_9 = {}
        for i = 1, 9 do
          table.insert(expected_9, "Page " .. i)
        end
        for seed = 1, 20 do
          local pages_9 = {}
          for i = 1, 9 do
            local key = "k" .. (seed * 100 + i * 73 % 97) .. "_" .. i
            pages_9[key] = {
              pageid = i,
              index = i,
              title = "Page " .. i,
              extract = "ext " .. i,
            }
          end
          assert.are.same(expected_9, lookupTitles(pages_9))
        end

        -- Index-less getFullPage response still renders properly
        assert.are.same(
          { "E-book" },
          lookupTitles({
            ["456"] = { pageid = 456, title = "E-book", extract = "Full body" },
          }, true)
        )
      end
    )
  end)
end)
