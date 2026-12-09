describe("VocabBuilder plugin unit tests", function()
  local Dispatcher, UIManager, DataStorage, G_reader_settings, SQ3, Event, Blitbuffer
  local VocabBuilder, DB
  local mock_ui, db_location

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    G_reader_settings = require("luasettings"):open("reader")
    DataStorage = require("datastorage")
    SQ3 = require("lua-ljsqlite3/init")
    Event = require("ui/event")
    Blitbuffer = require("ffi/blitbuffer")
    db_location = DataStorage:getSettingsDir() .. "/vocabulary_builder.sqlite3"

    DB = require("plugins/vocabbuilder.koplugin/db")
    DB:init()

    VocabBuilder = require("plugins/vocabbuilder.koplugin/main")
  end)

  teardown(function()
    os.remove(db_location)
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    Dispatcher = require("dispatcher")
    UIManager = require("ui/uimanager")

    stub(Dispatcher, "registerAction")
    stub(UIManager, "show")
    stub(UIManager, "close")
    stub(UIManager, "setDirty")
    stub(UIManager, "broadcastEvent")

    os.remove(db_location)
    DB:init()

    mock_ui = {
      menu = {
        registerToMainMenu = spy.new(function() end),
      },
      highlight = {
        getSelectedWordContext = function()
          return "prefix context ", " suffix context"
        end,
        selected_text = {
          text = "highlighted word",
        },
      },
    }
  end)

  after_each(function()
    Dispatcher.registerAction:revert()
    UIManager.show:revert()
    UIManager.close:revert()
    UIManager.setDirty:revert()
    UIManager.broadcastEvent:revert()

    os.remove(db_location)
  end)

  local function findShownWidget(predicate)
    for _, call in ipairs(UIManager.show.calls) do
      local widget = call.refs[2]
      if widget and predicate(widget) then
        return widget
      end
    end
    return nil
  end

  local function getMenuDialog(builder)
    builder:onShowVocabBuilder()
    builder.widget:onShowMenu()
    return findShownWidget(function(w)
      return w.setupPluginMenu ~= nil
    end)
  end

  describe("Plugin initialization & registration", function()
    it("should export VocabBuilder widget container", function()
      assert.is_table(VocabBuilder)
      assert.are.equal("vocabulary_builder", VocabBuilder.name)
    end)

    it("registers dispatcher action and main menu item", function()
      local builder = VocabBuilder:new({ ui = mock_ui })
      builder:init()

      assert.stub(Dispatcher.registerAction).was_called()
      assert
        .spy(mock_ui.menu.registerToMainMenu)
        .was_called_with(mock_ui.menu, builder)
    end)

    it("adds vocabulary builder item to main menu", function()
      local builder = VocabBuilder:new({ ui = mock_ui })
      local menu_items = {}
      builder:addToMainMenu(menu_items)

      assert.is_table(menu_items.vocabbuilder)
      assert.is_function(menu_items.vocabbuilder.callback)
    end)
  end)

  describe("Database initialization & schema", function()
    it("initializes SQLite database table and schema", function()
      local conn = SQ3.open(db_location)
      local count = tonumber(conn:rowexec("SELECT count(0) FROM vocabulary;"))
      assert.are.equal(0, count)

      local title_count = tonumber(conn:rowexec("SELECT count(0) FROM title;"))
      assert.are.equal(0, title_count)
      conn:close()
    end)

    it("inserts and updates lookup data correctly", function()
      DB:insertOrUpdate({
        word = "testword",
        book_title = "Test Book",
        time = os.time(),
        prev_context = "prev",
        next_context = "next",
      })

      local conn = SQ3.open(db_location)
      local word_count = tonumber(
        conn:rowexec("SELECT count(0) FROM vocabulary WHERE word='testword';")
      )
      assert.are.equal(1, word_count)

      local title_count = tonumber(
        conn:rowexec("SELECT count(0) FROM title WHERE name='Test Book';")
      )
      assert.are.equal(1, title_count)
      conn:close()
    end)

    it("resets progress and purges database", function()
      DB:insertOrUpdate({
        word = "word1",
        book_title = "Book A",
        time = os.time(),
      })
      DB:insertOrUpdate({
        word = "word2",
        book_title = "Book A",
        time = os.time(),
      })

      DB:resetProgress()
      local conn = SQ3.open(db_location)
      local rev_count =
        tonumber(conn:rowexec("SELECT sum(review_count) FROM vocabulary;"))
      assert.are.equal(0, rev_count)

      DB:purge()
      local total_words =
        tonumber(conn:rowexec("SELECT count(0) FROM vocabulary;"))
      assert.are.equal(0, total_words)
      conn:close()
    end)
  end)

  describe("Word lookup events (onWordLookedUp)", function()
    it("skips auto-adding word when disabled and not manual", function()
      local builder = VocabBuilder:new({ ui = mock_ui })
      local menu = getMenuDialog(builder)
      menu:onChangeEnableStatus(nil, 1)

      local res = builder:onWordLookedUp("apple", "Test Book", false)
      assert.is_nil(res)

      local conn = SQ3.open(db_location)
      local count = tonumber(conn:rowexec("SELECT count(0) FROM vocabulary;"))
      conn:close()
      assert.are.equal(0, count)
    end)

    it("adds word when is_manual is true even if auto-add disabled", function()
      local builder = VocabBuilder:new({ ui = mock_ui })
      local menu = getMenuDialog(builder)
      menu:onChangeEnableStatus(nil, 1)

      local res = builder:onWordLookedUp("apple", "Test Book", true)
      assert.is_true(res)

      local conn = SQ3.open(db_location)
      local count = tonumber(
        conn:rowexec("SELECT count(0) FROM vocabulary WHERE word='apple';")
      )
      conn:close()
      assert.are.equal(1, count)
    end)

    it("adds word with context when enabled and context option on", function()
      local builder = VocabBuilder:new({ ui = mock_ui })
      local menu = getMenuDialog(builder)
      menu:onChangeEnableStatus(nil, 2)
      menu:onChangeContextStatus(nil, 2)

      local res = builder:onWordLookedUp("banana", "Test Book", false)
      assert.is_true(res)

      local conn = SQ3.open(db_location)
      local row = conn:rowexec(
        "SELECT prev_context, next_context, highlight FROM vocabulary WHERE word='banana';"
      )
      conn:close()
      assert.is_not_nil(row)
    end)
  end)

  describe("Dictionary popup integration (onDictButtonsReady)", function()
    it("adds vocabulary button to popup when disabled", function()
      local builder = VocabBuilder:new({ ui = mock_ui })
      local menu = getMenuDialog(builder)
      menu:onChangeEnableStatus(nil, 1)

      local dict_popup = {
        lookupword = "cherry",
        ui = { doc_props = { display_title = "Book Title" } },
        button_table = { button_by_id = {} },
      }
      local buttons = {}
      builder:onDictButtonsReady(dict_popup, buttons)

      assert.are.equal(1, #buttons)
      assert.are.equal("vocabulary", buttons[1][1].id)

      buttons[1][1].callback()
      assert.stub(UIManager.broadcastEvent).was_called()
    end)
  end)

  describe("VocabularyBuilderWidget & UI workflows", function()
    it("creates widget, paints to Blitbuffer, and tests UI actions", function()
      DB:insertOrUpdate({
        word = "word1",
        book_title = "Book 1",
        time = os.time(),
        prev_context = "pre",
        next_context = "post",
        highlight = "word1",
      })
      DB:insertOrUpdate({
        word = "word2",
        book_title = "Book 2",
        time = os.time(),
      })

      local builder = VocabBuilder:new({ ui = mock_ui })
      builder:onShowVocabBuilder()

      local widget = builder.widget
      local bb = Blitbuffer.new(600, 800)
      finally(function()
        bb:free()
        if widget then
          widget:onExit()
        end
      end)
      assert.is_table(widget)
      assert.are.equal(2, #widget.item_table)

      -- Paint widget to Blitbuffer
      bb:fill(Blitbuffer.COLOR_WHITE)
      widget:paintTo(bb, 0, 0)

      -- Exercise item widgets inside
      local painted_items = 0
      for _, item_widget in ipairs(widget.main_content) do
        if item_widget.item and item_widget.paintTo then
          painted_items = painted_items + 1
          item_widget:paintTo(bb, 0, 0)
        end
      end
      assert.are.equal(2, painted_items)

      local painted_non_white = false
      for y = 0, 799, 10 do
        for x = 0, 599, 10 do
          if bb:getPixel(x, y) ~= Blitbuffer.COLOR_WHITE then
            painted_non_white = true
            break
          end
        end
        if painted_non_white then
          break
        end
      end
      assert.is_true(painted_non_white)

      -- Test filter dialog
      UIManager.show:clear()
      widget:onShowFilter()
      assert.stub(UIManager.show).was_called()

      -- Test change book title dialog
      UIManager.show:clear()
      widget:showChangeBookTitleDialog({ text = "Book 1" }, function() end)
      local title_dialog = findShownWidget(function(w)
        return w.getInputText ~= nil
      end)
      assert.is_not_nil(title_dialog)
      assert.are.equal("Book 1", title_dialog:getInputText())
    end)

    it("handles pagination next, prev, and page navigation", function()
      for i = 1, 20 do
        DB:insertOrUpdate({
          word = "word" .. i,
          book_title = "Book 1",
          time = os.time(),
        })
      end

      local builder = VocabBuilder:new({ ui = mock_ui })
      builder:onShowVocabBuilder()
      local widget = builder.widget

      assert.are.equal(1, widget.show_page)
      widget:nextPage()
      assert.is_true(widget.show_page > 1)
      widget:prevPage()
      assert.are.equal(1, widget.show_page)
      widget:goToPage(2)
      assert.are.equal(2, widget.show_page)
    end)

    it("handles search dialog and filtering", function()
      DB:insertOrUpdate({
        word = "apple",
        book_title = "Fruit",
        time = os.time(),
      })
      DB:insertOrUpdate({
        word = "apricot",
        book_title = "Fruit",
        time = os.time(),
      })
      DB:insertOrUpdate({
        word = "banana",
        book_title = "Fruit",
        time = os.time(),
      })

      local builder = VocabBuilder:new({ ui = mock_ui })
      builder:onShowVocabBuilder()
      local widget = builder.widget

      widget:showSearchDialog()
      widget.search_text = "ap"
      widget.search_text_sql = "%ap%"
      widget:reloadItems()

      assert.are.equal(2, #widget.item_table)
      widget:onExit()
    end)

    it(
      "handles VocabItemWidget review actions, showMore, detail and dict integration",
      function()
        DB:insertOrUpdate({
          word = "testword",
          book_title = "Test Book",
          time = os.time() - 400,
          prev_context = "prefix ",
          next_context = " suffix",
          highlight = "testword",
        })

        UIManager.show:revert()
        UIManager.close:revert()
        local show_spy = spy.on(UIManager, "show")
        local shown_dialogs = {}
        local widget
        finally(function()
          for i = #shown_dialogs, 1, -1 do
            UIManager:close(shown_dialogs[i])
          end
          if widget then
            widget:onExit()
          end
          show_spy:revert()
          stub(UIManager, "show")
          stub(UIManager, "close")
        end)

        local builder = VocabBuilder:new({ ui = mock_ui })
        builder:onShowVocabBuilder()
        widget = builder.widget

        assert.is_true(#widget.item_table >= 1)
        local item_entry = widget.item_table[1]
        assert.is_table(item_entry)

        local T = require("ffi/util").template
        local gettext = require("gettext")
        -- Exercise VocabItemWidget via main_content
        local exercised = 0
        for _, item_widget in ipairs(widget.main_content) do
          if item_widget.item then
            exercised = exercised + 1
            -- Time since due
            local time_str = item_widget:getTimeSinceDue()
            assert.is_string(time_str)

            -- onDictButtonsReady hook when word is due
            local dict_popup =
              { word = item_widget.item.word, onExit = function() end }
            local dict_buttons = {
              {
                { id = "highlight", enabled = false },
                { id = "search", enabled = false },
              },
            }
            assert.is_true(
              item_widget:onDictButtonsReady(dict_popup, dict_buttons)
            )
            assert.are.equal("got_it", dict_buttons[1][1].id)
            assert.are.equal("forgot", dict_buttons[1][2].id)

            -- Review callbacks: onGotIt and onForgot
            item_widget:onGotIt()
            assert.is_true(item_widget.item.is_dim)

            item_widget:onForgot(true) -- no_lookup = true
            assert.is_false(item_widget.item.is_dim)
            assert.is_true(item_widget.item.due_time > os.time())

            -- showMore -> WordInfoDialog
            show_spy:clear()
            item_widget:showMore()
            local info_dialog = show_spy.calls[1] and show_spy.calls[1].refs[2]
            assert.is_not_nil(info_dialog)
            assert.are.equal(item_widget.item.word, info_dialog.title)
            table.insert(shown_dialogs, info_dialog)

            -- onShowBookAssignment -> SortWidget
            show_spy:clear()
            item_widget:onShowBookAssignment(function() end)
            local sort_widget = show_spy.calls[1] and show_spy.calls[1].refs[2]
            assert.is_not_nil(sort_widget)
            assert.are.equal(
              T(gettext('Move "%1" to book:'), item_widget.item.word),
              sort_widget.title
            )
            assert.is_table(sort_widget.item_table)
            table.insert(shown_dialogs, sort_widget)
          end
        end
        assert.is_true(exercised >= 1)
      end
    )

    it("handles MenuDialog actions, study settings, and DB methods", function()
      DB:insertOrUpdate({
        word = "word_db1",
        book_title = "Book A",
        time = os.time(),
      })
      DB:insertOrUpdate({
        word = "word_db2",
        book_title = "Book B",
        time = os.time(),
      })

      local builder = VocabBuilder:new({ ui = mock_ui })
      builder:onShowVocabBuilder()
      local widget = builder.widget

      -- Menu dialog
      local menu_dialog = getMenuDialog(builder)
      assert.is_table(menu_dialog)

      -- Test DB methods
      local books = DB:selectBooks()
      assert.is_table(books)
      assert.is_true(#books >= 2)

      local new_id = DB:insertNewBook("Virtual Book 1")
      assert.is_number(new_id)
      DB:changeBookTitle("Virtual Book 1", "Renamed Book 1")
      DB:updateBookIdOfWord("word_db1", new_id)

      DB:toggleBookFilter({ [new_id] = true })
      assert.is_true(DB:hasFilteredBook())
      DB:toggleBookFilter({ [new_id] = true })
      assert.is_false(DB:hasFilteredBook())

      -- gotOrForgot
      local item = widget.item_table[1]
      if item then
        DB:gotOrForgot(item, true)
        DB:gotOrForgot(item, false)
        DB:remove(item)
      end

      widget:onExit()
    end)

    it(
      "validates and repairs vocabulary_builder settings via LuaSettings.checkSchema",
      function()
        local gs = _G.G_reader_settings
        local orig_settings = gs:readTable("vocabulary_builder")
        local orig_mod = package.loaded["plugins/vocabbuilder.koplugin/main"]
        finally(function()
          package.loaded["plugins/vocabbuilder.koplugin/main"] = orig_mod
          if orig_settings ~= nil then
            gs:save("vocabulary_builder", orig_settings)
          else
            gs:delete("vocabulary_builder")
          end
        end)

        gs:save("vocabulary_builder", "corrupt")
        package.loaded["plugins/vocabbuilder.koplugin/main"] = nil
        require("plugins/vocabbuilder.koplugin/main")
        assert.are.same(
          { enabled = false, with_context = true },
          gs:readTable("vocabulary_builder")
        )

        gs:save("vocabulary_builder", {
          enabled = "bad",
          with_context = 123,
          extra = "keep",
        })
        package.loaded["plugins/vocabbuilder.koplugin/main"] = nil
        require("plugins/vocabbuilder.koplugin/main")
        assert.are.same(
          { enabled = false, with_context = true, extra = "keep" },
          gs:readTable("vocabulary_builder")
        )
      end
    )

    it(
      "omits Cloud sync button from menu dialog when Device:hasNetwork() is false",
      function()
        local Device = require("device")
        local gettext = require("gettext")
        local has_network_stub = stub(Device, "hasNetwork")
        finally(function()
          has_network_stub:revert()
        end)

        local function collectButtonTexts(dialog)
          local texts = {}
          for _, row in ipairs(dialog.layout or {}) do
            for _, btn in ipairs(row) do
              if btn.text then
                texts[btn.text] = true
              end
            end
          end
          return texts
        end

        has_network_stub.returns(false)
        local builder = VocabBuilder:new({ ui = mock_ui })
        local no_net_dialog = getMenuDialog(builder)
        assert.is_table(no_net_dialog)
        local no_net_texts = collectButtonTexts(no_net_dialog)
        assert.is_nil(no_net_texts[gettext("Cloud sync")])
        assert.is_true(no_net_texts[gettext("Search")])
        builder.widget:onExit()

        UIManager.show:clear()
        has_network_stub.returns(true)
        local net_builder = VocabBuilder:new({ ui = mock_ui })
        local net_dialog = getMenuDialog(net_builder)
        assert.is_table(net_dialog)
        local net_texts = collectButtonTexts(net_dialog)
        assert.is_true(net_texts[gettext("Cloud sync")])
        assert.is_true(net_texts[gettext("Search")])
        net_builder.widget:onExit()
      end
    )
  end)
end)
