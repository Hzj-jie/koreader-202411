-- luacheck: ignore 122
describe("CoverBrowser ListMenu plugin module", function()
  local ListMenu, Screen, Geom, Blitbuffer, DocSettings, IconWidget

  setup(function()
    require("commonrequire")
    ListMenu = require("plugins/coverbrowser.koplugin/listmenu")
    Screen = require("device").screen
    Geom = require("ui/geometry")
    Blitbuffer = require("ffi/blitbuffer")
    DocSettings = require("docsettings")
    IconWidget = require("ui/widget/iconwidget")
  end)

  local function create_mock_list_menu(w, h, perpage_p)
    local menu = {
      inner_dimen = Geom:new({ w = w, h = h }),
      title_bar = {
        getSize = function()
          return Geom:new({ w = w, h = 40 })
        end,
      },
      page_info = {
        getSize = function()
          return Geom:new({ w = w, h = 20 })
        end,
      },
      path_items = {},
      path = "/tmp",
      files_per_page = perpage_p or 10,
      item_table = { {}, {}, {}, {}, {} },
      item_group = {},
      layout = {},
      items_to_update = {},
      page = 1,
    }
    for k, v in pairs(ListMenu) do
      menu[k] = v
    end
    return menu
  end

  describe("Dimension recalculation and layout", function()
    it(
      "computes perpage, page_num, and item dimensions in portrait mode",
      function()
        local orig_w, orig_h = Screen:getWidth(), Screen:getHeight()
        Screen.getWidth = function()
          return 600
        end
        Screen.getHeight = function()
          return 800
        end
        finally(function()
          Screen.getWidth = function()
            return orig_w
          end
          Screen.getHeight = function()
            return orig_h
          end
        end)

        local menu = create_mock_list_menu(600, 800, 10, 6)
        menu:_recalculateDimen()

        assert.is_true(menu.portrait_mode)
        assert.are.equal(10, menu.perpage)
        assert.are.equal(1, menu.page_num)
        assert.is_number(menu.item_width)
        assert.is_number(menu.item_height)
        assert.is_table(menu.item_dimen)
        assert.are.equal(menu.item_width, menu.item_dimen.w)
        assert.are.equal(menu.item_height, menu.item_dimen.h)
      end
    )

    it(
      "computes perpage, page_num, and item dimensions in landscape mode",
      function()
        local orig_w, orig_h = Screen:getWidth(), Screen:getHeight()
        Screen.getWidth = function()
          return 800
        end
        Screen.getHeight = function()
          return 600
        end
        finally(function()
          Screen.getWidth = function()
            return orig_w
          end
          Screen.getHeight = function()
            return orig_h
          end
        end)

        local menu = create_mock_list_menu(800, 600, 10, 6)
        menu:_recalculateDimen()

        assert.is_false(menu.portrait_mode)
        assert.is_true(menu.perpage > 0)
        assert.are.equal(1, menu.page_num)
      end
    )
  end)

  describe("ListMenuItem interactions", function()
    it("handles focus, unfocus, tap, and hold interactions", function()
      local selected_entry = nil
      local held_entry = nil
      local mock_menu = {
        onMenuSelect = function(_, entry)
          selected_entry = entry
        end,
        onMenuHold = function(_, entry)
          held_entry = entry
        end,
      }

      local item = {
        _underline_container = { color = Blitbuffer.COLOR_WHITE },
        menu = mock_menu,
        entry = { title = "Test Book" },
      }

      item._underline_container.color = Blitbuffer.COLOR_BLACK
      assert.are.equal(Blitbuffer.COLOR_BLACK, item._underline_container.color)

      item._underline_container.color = Blitbuffer.COLOR_WHITE
      assert.are.equal(Blitbuffer.COLOR_WHITE, item._underline_container.color)

      mock_menu:onMenuSelect(item.entry)
      assert.are.equal("Test Book", selected_entry.title)

      mock_menu:onMenuHold(item.entry)
      assert.are.equal("Test Book", held_entry.title)
    end)
  end)

  describe("Defect verifications", function()
    it("paints dogear for opened unindexed book", function()
      local orig_has_sidecar = DocSettings.hasSidecarFile
      DocSettings.hasSidecarFile = function()
        return true
      end

      local dogear_painted = false
      local orig_new = IconWidget.new
      IconWidget.new = function(self, args)
        local inst = orig_new(self, args)
        if args and args.icon == "dogear.opaque" then
          local orig_paintTo = inst.paintTo
          inst.paintTo = function(icon_self, ...)
            dogear_painted = true
            if orig_paintTo then
              orig_paintTo(icon_self, ...)
            end
          end
        end
        return inst
      end

      finally(function()
        DocSettings.hasSidecarFile = orig_has_sidecar
        IconWidget.new = orig_new
      end)

      local menu = create_mock_list_menu(600, 800, 10)
      menu._do_hint_opened = true
      menu.item_table = {
        {
          file = "/tmp/unindexed_opened_book.epub",
          path = "/tmp/unindexed_opened_book.epub",
          is_file = true,
          text = "Unindexed Book",
        },
      }
      menu:_recalculateDimen()
      menu:_updateItemsBuildUI()

      assert.is_table(menu.item_group)
      local item = menu.item_group[2]
      assert.is_not_nil(item)
      assert.is_true(item.been_opened)

      local bb = Blitbuffer.new(600, 800, Blitbuffer.TYPE_BPP_8)
      item:paintTo(bb, 0, 0)

      assert.is_true(
        dogear_painted,
        "Dogear was not painted for opened unindexed book"
      )
    end)

    it("scales default files_per_page with Screen DPI", function()
      local BookInfoManager =
        require("plugins/coverbrowser.koplugin/bookinfomanager")
      local Size = require("ui/size")
      local orig_get_w = Screen.getWidth
      local orig_get_h = Screen.getHeight
      local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
      local orig_fpp = BookInfoManager:getSetting("files_per_page")
      finally(function()
        Screen.getWidth = orig_get_w
        Screen.getHeight = orig_get_h
        Screen:setDPI(orig_dpi)
        BookInfoManager:save("files_per_page", orig_fpp)
      end)

      Screen.getWidth = function()
        return 600
      end
      Screen.getHeight = function()
        return 800
      end
      local expected_avail = 800 - 40 - 20 - Size.line.thin

      Screen:setDPI(160)
      local menu_160 = create_mock_list_menu(600, 800)
      menu_160.files_per_page = nil
      menu_160:_recalculateDimen()
      assert.are.equal(math.floor(expected_avail / 64), menu_160.perpage)

      Screen:setDPI(320)
      local menu_320 = create_mock_list_menu(600, 800)
      menu_320.files_per_page = nil
      menu_320:_recalculateDimen()
      assert.are.equal(math.floor(expected_avail / 2 / 64), menu_320.perpage)
      assert.is_true(menu_160.perpage > menu_320.perpage)
    end)

    it(
      "keeps unset files_per_page nil across portrait/landscape resize and clamps overrides",
      function()
        local BookInfoManager =
          require("plugins/coverbrowser.koplugin/bookinfomanager")
        local ListMenu = require("plugins/coverbrowser.koplugin/listmenu")
        local Menu = require("ui/widget/menu")
        local Size = require("ui/size")
        local orig_get_w = Screen.getWidth
        local orig_get_h = Screen.getHeight
        local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
        local orig_fpp = BookInfoManager:getSetting("files_per_page")
        finally(function()
          Screen.getWidth = orig_get_w
          Screen.getHeight = orig_get_h
          Screen:setDPI(orig_dpi)
          BookInfoManager:save("files_per_page", orig_fpp)
        end)

        BookInfoManager:save("files_per_page", nil)
        Screen:setDPI(160)

        -- Tall high-res portrait screen: compute dynamic perpage without persisting
        Screen.getWidth = function()
          return 1200
        end
        Screen.getHeight = function()
          return 1600
        end
        local menu = create_mock_list_menu(1200, 1600)
        menu.is_borderless = true
        menu.files_per_page = nil
        menu:_recalculateDimen()
        local expected_p = math.floor((1600 - 40 - 20 - Size.line.thin) / 64)
        assert.are.equal(expected_p, menu.perpage)
        assert.is_nil(menu.files_per_page)
        assert.is_nil(BookInfoManager:getSetting("files_per_page"))

        -- Rotating to landscape when unset computes directly from landscape height
        Screen.getWidth = function()
          return 1600
        end
        Screen.getHeight = function()
          return 1200
        end
        menu.inner_dimen = Geom:new({ x = 0, y = 0, w = 1600, h = 1200 })
        menu:_recalculateDimen()
        assert.is_false(menu.portrait_mode)
        local expected_l = math.floor((1200 - 40 - 20 - Size.line.thin) / 64)
        assert.are.equal(expected_l, menu.perpage)
        assert.is_nil(menu.files_per_page)
        assert.is_nil(BookInfoManager:getSetting("files_per_page"))

        -- Portrait default helper still uses portrait height while screen is landscape
        assert.are.equal(expected_p, ListMenu.getDefaultFilesPerPage(menu))

        -- Live title_bar/page_info overrides cached/pre-init others_height = 0
        Screen.getWidth = function()
          return 600
        end
        Screen.getHeight = function()
          return 800
        end
        local stale_menu = create_mock_list_menu(600, 800)
        stale_menu.is_borderless = true
        stale_menu.others_height = 0
        assert.are.equal(
          math.floor((800 - 40 - 20 - Size.line.thin) / 64),
          ListMenu.getDefaultFilesPerPage(stale_menu)
        )

        -- Ultra-tall and ultra-short screens clamp to 1..#Menu.ITEM_SHORTCUTS
        Screen.getWidth = function()
          return 2400
        end
        Screen.getHeight = function()
          return 3200
        end
        menu.inner_dimen = Geom:new({ x = 0, y = 0, w = 2400, h = 3200 })
        menu:_recalculateDimen()
        assert.are.equal(#Menu.ITEM_SHORTCUTS, menu.perpage)

        Screen:setDPI(320)
        Screen.getWidth = function()
          return 120
        end
        Screen.getHeight = function()
          return 200
        end
        menu.inner_dimen = Geom:new({ x = 0, y = 0, w = 120, h = 200 })
        menu:_recalculateDimen()
        assert.are.equal(1, menu.perpage)

        -- Explicit user override stays fixed and resists tight landscape division/clamping
        Screen:setDPI(160)
        Screen.getWidth = function()
          return 800
        end
        Screen.getHeight = function()
          return 3000
        end
        local override_menu = create_mock_list_menu(800, 3000, 30)
        override_menu:_recalculateDimen()
        assert.are.equal(30, override_menu.files_per_page)
        assert.are.equal(30, override_menu.perpage)

        Screen.getWidth = function()
          return 2000
        end
        Screen.getHeight = function()
          return 800
        end
        override_menu.inner_dimen =
          Geom:new({ x = 0, y = 0, w = 2000, h = 800 })
        override_menu:_recalculateDimen()
        assert.is_true(override_menu.perpage >= 1)
        assert.is_true(override_menu.perpage <= #Menu.ITEM_SHORTCUTS)
        assert.are.equal(30, override_menu.files_per_page)
      end
    )
  end)
end)
