describe("Coverbrowser ListMenu module", function()
  local ListMenu, Geom, BookInfoManager, UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Geom = require("ui/geometry")
    UIManager = require("ui/uimanager")
    BookInfoManager = require("plugins/coverbrowser.koplugin/bookinfomanager")
    BookInfoManager:init()
    ListMenu = require("plugins/coverbrowser.koplugin/listmenu")
  end)

  after_each(function()
    UIManager._task_queue = {}
    UIManager._next_tick_tasks = {}
  end)

  describe("Initialization & Mixin", function()
    it("should expose ListMenu methods table", function()
      assert.is_table(ListMenu)
      assert.is_function(ListMenu._recalculateDimen)
      assert.is_function(ListMenu._updateItemsBuildUI)
    end)

    it("should recalculate dimensions in portrait and landscape", function()
      local mock_menu = {
        item_table = {
          { text = "Book 1", path = "/tmp/book1.epub" },
        },
        page = 1,
        perpage = 1,
        width = 400,
        height = 600,
        item_group = { clear = function() end, appendWidget = function() end },
        layout = {},
        items_to_update = {},
        path_items = {},
        inner_dimen = Geom:new({ x = 0, y = 0, w = 400, h = 600 }),
        item_dimen = Geom:new({ x = 0, y = 0, w = 400, h = 50 }),
      }
      setmetatable(mock_menu, { __index = ListMenu })

      mock_menu:_recalculateDimen()
      assert.is_boolean(mock_menu.portrait_mode)
      assert.is_number(mock_menu.perpage)
      assert.is_number(mock_menu.item_height)
    end)

    it("should build UI items for directories and files", function()
      local selected_entries = {}
      local held_entries = {}
      local mock_menu = {
        item_table = {
          { text = "Folder 1", path = "/tmp", is_directory = true },
          { text = "Book 1", path = "/tmp/book1.epub" },
        },
        page = 1,
        perpage = 5,
        width = 400,
        height = 600,
        item_group = {},
        layout = {},
        items_to_update = {},
        path_items = {},
        inner_dimen = Geom:new({ x = 0, y = 0, w = 400, h = 600 }),
        item_dimen = Geom:new({ x = 0, y = 0, w = 400, h = 60 }),
        select_number = 1,
        is_path_chooser = false,
        _do_cover_images = true,
        _do_filename_only = false,
        _do_hint_opened = true,
        onMenuSelect = function(_self, entry)
          table.insert(selected_entries, entry)
        end,
        onMenuHold = function(_self, entry)
          table.insert(held_entries, entry)
        end,
      }
      setmetatable(mock_menu, { __index = ListMenu })

      mock_menu:_recalculateDimen()
      local sel = mock_menu:_updateItemsBuildUI()
      assert.is_nil(sel)
      assert.is_true(#mock_menu.item_group >= 1)

      -- Exercise items
      for _, row in ipairs(mock_menu.layout) do
        local item_widget = row[1]
        assert.is_true(item_widget:onTapSelect())
        assert.is_true(item_widget:onHoldSelect())
      end
      assert.are.equal(2, #selected_entries)
      assert.are.equal(2, #held_entries)
      assert.are.equal("Folder 1", selected_entries[1].text)
      assert.are.equal("Book 1", held_entries[2].text)
    end)

    it(
      "should build and paint items with rich bookinfo, covers, and sidecar data",
      function()
        local Blitbuffer = require("ffi/blitbuffer")
        local DocSettings = require("docsettings")

        local sample_cover = Blitbuffer.new(60, 90, Blitbuffer.TYPE_BB8)
        sample_cover:fill(Blitbuffer.COLOR_DARK_GRAY)
        local bb
        local get_stub, sidecar_stub
        finally(function()
          if get_stub then
            get_stub:revert()
          end
          if sidecar_stub then
            sidecar_stub:revert()
          end
          if bb then
            bb:free()
          end
          sample_cover:free()
        end)

        local mock_bookinfo = {
          title = "Rich Sample Book",
          authors = "Author One\nAuthor Two",
          series = "Test Series",
          series_index = 3,
          has_cover = "Y",
          cover_w = 60,
          cover_h = 90,
          cover_sizetag = "60x90",
          cover_bb = sample_cover,
          description = "A detailed book description for testing list item widgets.",
          pages = 420,
          cover_fetched = "Y",
        }

        get_stub = stub(BookInfoManager, "getBookInfo", function()
          return mock_bookinfo
        end)
        sidecar_stub = stub(DocSettings, "hasSidecarFile", function()
          return true
        end)

        local selected_entries = {}
        local held_entries = {}
        local mock_menu = {
          item_table = {
            {
              text = "Rich Book 1",
              path = "/tmp/rich_book1.epub",
              is_file = true,
              mandatory = "1.2 MB",
            },
            {
              text = "Rich Book 2",
              path = "/tmp/rich_book2.epub",
              is_file = true,
              mandatory = "2.5 MB",
            },
          },
          page = 1,
          perpage = 5,
          width = 400,
          height = 600,
          item_group = {},
          layout = {},
          items_to_update = {},
          path_items = {},
          inner_dimen = Geom:new({ x = 0, y = 0, w = 400, h = 600 }),
          item_dimen = Geom:new({ x = 0, y = 0, w = 400, h = 100 }),
          select_number = 1,
          is_path_chooser = false,
          _do_cover_images = true,
          _do_filename_only = false,
          _do_hint_opened = true,
          updateCache = function(self_m, path, _, _, pages)
            self_m.cover_info_cache[path] =
              { pages or 420, 0.5, "reading", true }
            self_m.cover_info_cache[path].n = 4
          end,
          cover_info_cache = {},
          onMenuSelect = function(_self, entry)
            table.insert(selected_entries, entry)
          end,
          onMenuHold = function(_self, entry)
            table.insert(held_entries, entry)
          end,
        }
        setmetatable(mock_menu, { __index = ListMenu })

        mock_menu:_recalculateDimen()
        mock_menu:_updateItemsBuildUI()
        assert.is_true(#mock_menu.item_group >= 2)
        assert.are.equal(2, #mock_menu.layout)

        bb = Blitbuffer.new(400, 600)
        bb:fill(Blitbuffer.COLOR_WHITE)
        for idx, row in ipairs(mock_menu.layout) do
          local item_widget = row[1]
          item_widget:paintTo(bb, 0, (idx - 1) * 100)
          assert.is_true(item_widget:onTapSelect())
          assert.is_true(item_widget:onHoldSelect())
        end

        local painted_non_white = false
        for y = 0, 199, 5 do
          for x = 0, 399, 5 do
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
        assert.are.equal(2, #selected_entries)
        assert.are.equal(2, #held_entries)
      end
    )
  end)
end)
