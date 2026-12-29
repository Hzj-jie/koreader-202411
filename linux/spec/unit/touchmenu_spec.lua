local spy = require("luassert.spy")

describe("TouchMenu", function()
  local TouchMenu
  local UIManager
  local Font

  local function countFooterDiffPixels(target_menu)
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = require("device").screen
    local band_x = target_menu.dimen.x
    local band_y = target_menu.footer.dimen.y
    local band_w = math.min(
      Screen.bb:getWidth(),
      band_x + target_menu.dimen.w + 20
    ) - band_x
    local band_h = target_menu.dimen.y + target_menu.dimen.h - band_y
    local actual = Blitbuffer.new(band_w, band_h, Screen.bb:getType())
    actual:blitFrom(Screen.bb, 0, 0, band_x, band_y, band_w, band_h)
    Screen.bb:paintRect(band_x, band_y, band_w, band_h, Blitbuffer.COLOR_WHITE)
    target_menu:paintTo(Screen.bb, band_x, target_menu.dimen.y)
    local diff_pixels = 0
    for dy = 0, band_h - 1 do
      for dx = 0, band_w - 1 do
        if actual:getPixel(dx, dy) ~= Screen.bb:getPixel(band_x + dx, band_y + dy) then
          diff_pixels = diff_pixels + 1
        end
      end
    end
    actual:free()
    return diff_pixels
  end

  setup(function()
    require("commonrequire")
    TouchMenu = require("ui/widget/touchmenu")
    UIManager = require("ui/uimanager")
    Font = require("ui/font")
  end)

  before_each(function()
    spy.on(UIManager, "show")
  end)

  after_each(function()
    if UIManager.show.revert then
      UIManager.show:revert()
    end
  end)

  it("shows help text on menu item hold", function()
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Test Tab",
          icon = "dummy",
          { text = "Item 1", help_text = "Help for Item 1" },
        },
      },
    })

    local item = { text = "Item 1", help_text = "Help for Item 1" }
    menu:onMenuHold(item)

    assert.spy(UIManager.show).was.called(1)
    local arg = UIManager.show.calls[1].refs[2]
    assert.is_not_nil(arg)
    assert.equal("Help for Item 1", arg.text)

    UIManager:close(arg)
  end)

  it("evaluates help_text_func if help_text is not a string", function()
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Test Tab",
          icon = "dummy",
          { text = "Item 2" },
        },
      },
    })

    local help_called = false
    local item = {
      text = "Item 2",
      help_text_func = function()
        help_called = true
        return "Dynamic Help"
      end,
    }

    menu:onMenuHold(item)

    assert.is_true(help_called)
    assert.spy(UIManager.show).was.called(1)
    local arg = UIManager.show.calls[1].refs[2]
    assert.equal("Dynamic Help", arg.text)

    UIManager:close(arg)
  end)

  it(
    "shows menu text as fallback if text is truncated and no help text is present",
    function()
      local menu = TouchMenu:new({
        tab_item_table = {
          {
            text = "Test Tab",
            icon = "dummy",
            { text = "Item 3" },
          },
        },
      })

      local item = { text = "Item 3" }
      -- call with text_truncated = true
      menu:onMenuHold(item, true)

      assert.spy(UIManager.show).was.called(1)
      local arg = UIManager.show.calls[1].refs[2]
      assert.equal("Item 3", arg.text)

      UIManager:close(arg)
    end
  )

  it("does nothing if no help text and text is not truncated", function()
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Test Tab",
          icon = "dummy",
          { text = "Item 4" },
        },
      },
    })

    local item = { text = "Item 4" }
    menu:onMenuHold(item, false)

    assert.spy(UIManager.show).was.not_called()
  end)

  it("does not crash when an item has an integer key", function()
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Test Tab",
          icon = "dummy",
          {
            text = "Item 1",
            [1] = "some value",
          },
        },
      },
    })
    assert.is_not_nil(menu)
  end)

  it("handles submenu navigation and backToUpperMenu", function()
    local sub_item = { text = "Sub 1" }
    local root_item = {
      text = "Open Submenu",
      sub_item_table = {
        sub_item,
      },
    }
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          root_item,
        },
      },
    })

    assert.are.equal(0, #menu.item_table_stack)
    menu:onMenuSelect(root_item)
    assert.are.equal(1, #menu.item_table_stack)
    assert.are.equal(sub_item, menu.item_table[1])

    -- Return to upper menu
    local returned = menu:backToUpperMenu()
    assert.is_true(returned)
    assert.are.equal(0, #menu.item_table_stack)
    assert.are.equal(root_item, menu.item_table[1])
  end)

  it("handles tab switching and pagination", function()
    local items_tab1 = {}
    for i = 1, 25 do
      table.insert(items_tab1, { text = "Tab1 Item " .. i })
    end
    local items_tab2 = {
      { text = "Tab2 Item 1" },
    }
    local tab_table = {
      items_tab1,
      items_tab2,
    }
    tab_table[1].icon = "icon1"
    tab_table[1].text = "Tab 1"
    tab_table[2].icon = "icon2"
    tab_table[2].text = "Tab 2"

    local menu = TouchMenu:new({
      tab_item_table = tab_table,
    })

    assert.are.equal(1, menu.cur_tab)
    assert.is_true(menu.page_num > 1)
    assert.are.equal(1, menu.page)

    -- Next page
    menu:onNextPage()
    assert.are.equal(2, menu.page)

    -- Prev page
    menu:onPrevPage()
    assert.are.equal(1, menu.page)

    -- Goto last and first page
    menu:onLastPage()
    assert.are.equal(menu.page_num, menu.page)
    menu:onFirstPage()
    assert.are.equal(1, menu.page)

    -- Switch tab
    menu:switchMenuTab(2)
    assert.are.equal(2, menu.cur_tab)
    assert.are.equal(1, menu.page)
  end)

  it("handles swipe gestures for page navigation and closing", function()
    local closed = false
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          { text = "Item 1" },
        },
      },
      close_callback = function()
        closed = true
      end,
    })

    -- North swipe closes menu
    menu:onSwipe(nil, { direction = "north" })
    assert.is_true(closed)
  end)

  it("triggers item callback and checkmark_callback", function()
    local item_called = false
    local checkmark_called = false
    local item = {
      text = "Checkable Item",
      checked = false,
      callback = function()
        item_called = true
      end,
      checkmark_callback = function()
        checkmark_called = true
      end,
    }
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          item,
        },
      },
    })

    menu:onMenuSelect(item, false)
    assert.is_true(item_called)

    menu:onMenuSelect(item, true)
    assert.is_true(checkmark_called)
  end)

  it(
    "searches menu items recursively and opens a found item via openMenu",
    function()
      local sub_item = { text = "Target Sub Item" }
      local root_item = {
        text = "Parent Menu",
        sub_item_table = {
          sub_item,
        },
      }
      local menu = TouchMenu:new({
        tab_item_table = {
          {
            text = "Tab 1",
            icon = "dummy",
            root_item,
          },
        },
      })

      local results = menu:search("target")
      assert.is_table(results)
      assert.are.equal(1, #results)
      assert.are.equal("Target Sub Item", results[1][1])
      local path = results[1][3]
      assert.are.equal("1.1.1", path)

      -- Open menu item path without animation
      assert.has_no.errors(function()
        menu:openMenu(path, false)
      end)
    end
  )

  it("handles onGotoPage and onTapCloseAllMenus", function()
    local Geom = require("ui/geometry")
    local closed = false
    local items = {}
    for i = 1, 30 do
      table.insert(items, { text = "Item " .. i })
    end
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          unpack(items),
        },
      },
      close_callback = function()
        closed = true
      end,
    })

    -- Go to page 2
    menu:onGotoPage(2)
    assert.are.equal(2, menu.page)

    menu.dimen = Geom:new({ x = 0, y = 0, w = 600, h = 300 })
    -- Tap outside to close all menus
    menu:onTapCloseAllMenus(
      nil,
      { pos = Geom:new({ x = 0, y = 500, w = 1, h = 1 }) }
    )
    assert.is_true(closed)
  end)

  it("handles custom tap_input and hold_input on items", function()
    local tapped_input
    local held_input
    local item = {
      text = "Input Item",
      tap_input = "CustomTap",
      hold_input = "CustomHold",
    }
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          item,
        },
      },
    })
    menu.onInput = function(self, input)
      if input == "CustomTap" then
        tapped_input = true
      elseif input == "CustomHold" then
        held_input = true
      end
    end

    local item_widget = menu.item_group[1]
    if item_widget and item_widget.onTap then
      item_widget:onTap()
      assert.is_true(tapped_input)
    end
    if item_widget and item_widget.onHold then
      item_widget:onHold()
      assert.is_true(held_input)
    end
  end)

  it("handles TouchMenuItem focus, unfocus, isEnabled, and helpText", function()
    local item = {
      text = "Test Item",
      help_text = "Detailed info",
      enabled = false,
      radio = true,
      font_func = function(size)
        return Font:getFace("cfont", size)
      end,
    }
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          item,
        },
      },
    })
    local item_widget = menu.item_group[2]
    assert.is_not_nil(item_widget)
    assert.is_false(item_widget:isEnabled())

    assert.is_true(item_widget:onFocus())
    assert.is_true(item_widget:onUnfocus())
    assert.is_true(menu:showHelpText(item))
  end)

  it("handles onExit, onBack, updateItems, and onTimesChange_1M", function()
    local closed = false
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          { text = "Item 1" },
        },
      },
      close_callback = function()
        closed = true
      end,
    })

    -- onTimesChange_1M
    assert.has_no.errors(function()
      menu:onTimesChange_1M()
      menu:updateItems()
    end)

    -- onBack and onExit
    menu:onBack()
    menu:onExit()
    assert.is_true(closed)
  end)

  it("handles onSwipe in east, west, south directions", function()
    local items = {}
    for i = 1, 30 do
      table.insert(items, { text = "Item " .. i })
    end
    local menu = TouchMenu:new({
      tab_item_table = {
        {
          text = "Tab 1",
          icon = "dummy",
          unpack(items),
        },
      },
    })
    assert.are.equal(1, menu.page)
    -- East / West swipe page navigation
    menu:onSwipe(nil, { direction = "west" })
    assert.are.equal(2, menu.page)
    menu:onSwipe(nil, { direction = "east" })
    assert.are.equal(1, menu.page)
    -- South swipe
    menu:onSwipe(nil, { direction = "south" })
  end)

  describe("onMenuSwitched lifecycle", function()
    it(
      "calls onMenuSwitched on visible submenu items when returning to upper menu from submenu",
      function()
        local item_switched_called = false
        local item_switched_menu = nil
        local sub_item = {
          text = "Sub 1",
          onMenuSwitched = function(self_menu)
            item_switched_called = true
            item_switched_menu = self_menu
          end,
        }
        local root_item = {
          text = "Open Submenu",
          sub_item_table = { sub_item },
        }
        local root_tab = {
          text = "Tab 1",
          icon = "dummy",
          root_item,
        }
        local menu = TouchMenu:new({
          tab_item_table = { root_tab },
        })

        -- Enter submenu
        menu:onMenuSelect(root_item)
        assert.is_false(item_switched_called)

        -- Return to upper menu
        menu:backToUpperMenu()
        assert.are.equal(root_tab, menu.item_table)
        assert.is_true(item_switched_called)
        assert.are.equal(menu, item_switched_menu)
      end
    )

    it(
      "calls onMenuSwitched on visible submenu items when switching tabs",
      function()
        local switched_called = false
        local switched_menu = nil
        local sub_item = {
          text = "Sub 1",
          onMenuSwitched = function(self_menu)
            switched_called = true
            switched_menu = self_menu
          end,
        }
        local root_item = {
          text = "Open Submenu",
          sub_item_table = { sub_item },
        }
        local tab1 = {
          text = "Tab 1",
          icon = "icon1",
          root_item,
        }
        local tab2 = {
          text = "Tab 2",
          icon = "icon2",
          { text = "Item 2" },
        }

        local menu = TouchMenu:new({
          tab_item_table = { tab1, tab2 },
        })

        -- Enter submenu in Tab 1
        menu:onMenuSelect(root_item)
        assert.is_false(switched_called)

        -- Switch to Tab 2
        menu:switchMenuTab(2)
        assert.is_true(switched_called)
        assert.are.equal(menu, switched_menu)
        assert.are.equal(tab2, menu.item_table)
      end
    )

    it(
      "calls onMenuSwitched on visible submenu items when menu is closed",
      function()
        local switched_called = false
        local switched_menu = nil
        local sub_item = {
          text = "Sub 1",
          onMenuSwitched = function(self_menu)
            switched_called = true
            switched_menu = self_menu
          end,
        }
        local root_item = {
          text = "Open Submenu",
          sub_item_table = { sub_item },
        }
        local menu = TouchMenu:new({
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              root_item,
            },
          },
          close_callback = function() end,
        })

        -- Enter submenu and close menu while inside
        menu:onMenuSelect(root_item)
        assert.is_false(switched_called)
        menu:closeMenu()

        assert.is_true(switched_called)
        assert.are.equal(menu, switched_menu)
      end
    )

    it(
      "calls onMenuSwitched on visible root item when switching tabs",
      function()
        local item_switched_called = false
        local root_item = {
          text = "Root Item",
          onMenuSwitched = function()
            item_switched_called = true
          end,
        }
        local tab1 = { text = "Tab 1", icon = "i1", root_item }
        local tab2 = { text = "Tab 2", icon = "i2", { text = "Item 2" } }
        local menu = TouchMenu:new({
          tab_item_table = { tab1, tab2 },
        })

        assert.is_false(item_switched_called)
        menu:switchMenuTab(2)
        assert.is_true(item_switched_called)
      end
    )

    it(
      "calls onMenuSwitched on visible root item when menu is closed",
      function()
        local item_switched_called = false
        local root_item = {
          text = "Root Item",
          onMenuSwitched = function()
            item_switched_called = true
          end,
        }
        local menu = TouchMenu:new({
          tab_item_table = {
            { text = "Tab 1", icon = "dummy", root_item },
          },
          close_callback = function() end,
        })

        assert.is_false(item_switched_called)
        menu:closeMenu()
        assert.is_true(item_switched_called)
      end
    )

    it(
      "does not trigger onMenuSwitched when updating items or paginating within same menu",
      function()
        local call_count = 0
        local items = {}
        for i = 1, 30 do
          table.insert(items, {
            text = "Item " .. i,
            onMenuSwitched = function()
              call_count = call_count + 1
            end,
          })
        end
        local tab1 = {
          text = "Tab 1",
          icon = "dummy",
          unpack(items),
        }

        local menu = TouchMenu:new({
          tab_item_table = { tab1 },
        })
        assert.are.equal(0, call_count)

        -- Paging within same menu
        menu:onNextPage()
        assert.are.equal(0, call_count)
        menu:onPrevPage()
        assert.are.equal(0, call_count)
        menu:updateItems()
        assert.are.equal(0, call_count)
      end
    )

    it("broadcasts Event MenuSwitched without arguments", function()
      local menu_switched_event = nil
      local sub_table = { { text = "Sub 1" } }
      local root_item = {
        text = "Open Submenu",
        sub_item_table = sub_table,
      }
      local menu = TouchMenu:new({
        tab_item_table = {
          {
            text = "Tab 1",
            icon = "dummy",
            root_item,
          },
        },
        close_callback = function() end,
      })

      local orig_broadcast = menu.broadcastEvent
      menu.broadcastEvent = function(self, ev)
        if ev and ev.handler == "onMenuSwitched" then
          menu_switched_event = ev
        end
        return orig_broadcast(self, ev)
      end

      -- Select item to enter submenu
      menu:onMenuSelect(root_item)

      -- Navigate back to upper menu
      menu:backToUpperMenu()
      assert.is_not_nil(menu_switched_event)
      assert.are.equal("onMenuSwitched", menu_switched_event.handler)
      assert.are.equal(
        0,
        menu_switched_event.args.n or #menu_switched_event.args
      )
    end)
  end)

  it(
    "shows help text through TouchMenu instance on hold and disabled tap",
    function()
      local UIManager = require("ui/uimanager")
      local shown = {}
      local orig_show = UIManager.show
      finally(function()
        UIManager.show = orig_show
      end)

      UIManager.show = function(_, widget)
        table.insert(shown, widget)
      end

      local item = {
        text = "Disabled Item",
        enabled = false,
        help_text = "Detailed help text",
      }
      local menu = TouchMenu:new({
        tab_item_table = {
          {
            text = "Tab 1",
            icon = "dummy",
            item,
          },
        },
      })

      menu:onMenuHold(item)
      assert.are.equal(1, #shown)
      assert.are.equal("Detailed help text", shown[1].text)
      assert.is_true(rawget(menu, "_shown_widgets")[shown[1]])
      assert.is_nil(rawget(TouchMenu, "_shown_widgets"))

      local item_widget
      for _, w in ipairs(menu.item_group) do
        if w._tapEventHandler then
          item_widget = w
          break
        end
      end
      assert.is_table(item_widget)
      item_widget:_tapEventHandler(function() end)
      assert.are.equal(2, #shown)
      assert.are.equal("Detailed help text", shown[2].text)
      assert.is_true(rawget(menu, "_shown_widgets")[shown[2]])
    end
  )

  it(
    "skips TouchMenuItem highlight when item_frame is sized but still unpainted",
    function()
      local tapped = 0
      local menu = TouchMenu:new({
        width = 400,
        tab_item_table = {
          {
            text = "Tab 1",
            icon = "dummy",
            {
              text = "Enabled Item",
              callback = function()
                tapped = tapped + 1
              end,
            },
          },
        },
      })
      local item_widget
      for _, w in ipairs(menu.item_group) do
        if w._tapEventHandler then
          item_widget = w
          break
        end
      end
      assert.is_table(item_widget)
      item_widget.item_frame:getSize()
      assert.is_not_nil(item_widget.item_frame.dimen)
      assert.is_true(item_widget.item_frame:unpainted())

      local orig_invert = UIManager.invertWidget
      local invert_calls = 0
      UIManager.invertWidget = function()
        invert_calls = invert_calls + 1
      end
      finally(function()
        UIManager.invertWidget = orig_invert
      end)

      assert.is_true(item_widget:_tapEventHandler(function()
        tapped = tapped + 1
      end))
      assert.are.equal(0, invert_calls)
      assert.are.equal(0, tapped)
    end
  )

  it(
    "scales perpage with screen height up to #Menu.ITEM_SHORTCUTS while honoring explicit height",
    function()
      local Device = require("device")
      local Geom = require("ui/geometry")
      local Menu = require("ui/widget/menu")
      local Screen = Device.screen
      local orig_w = Screen.getWidth
      local orig_h = Screen.getHeight
      local orig_size = Screen.getSize
      finally(function()
        Screen.getWidth = orig_w
        Screen.getHeight = orig_h
        Screen.getSize = orig_size
      end)

      local cur_w, cur_h = 600, 800
      Screen.getWidth = function()
        return cur_w
      end
      Screen.getHeight = function()
        return cur_h
      end
      Screen.getSize = function()
        return Geom:new({ w = cur_w, h = cur_h })
      end

      local items = {}
      for i = 1, 40 do
        table.insert(items, { text = "Item " .. i })
      end

      local function newTouchMenu(height)
        return TouchMenu:new({
          height = height,
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              table.unpack(items),
            },
          },
        })
      end

      -- Default 600x800 fits 10 items inside the 80% height budget.
      local menu_std = newTouchMenu()
      assert.are.equal(10, menu_std.perpage)
      assert.are.equal(4, menu_std.page_num)

      -- Larger screen (e.g. 1600x2000) fits more than 10 items per page.
      cur_w, cur_h = 1600, 2000
      local menu_large = newTouchMenu()
      assert.is_true(menu_large.perpage > 10)
      assert.are.equal(#Menu.ITEM_SHORTCUTS, menu_large.perpage)
      assert.are.equal(2, menu_large.page_num)

      -- Huge screen is still capped at #Menu.ITEM_SHORTCUTS (30).
      cur_w, cur_h = 2400, 3200
      local menu_huge = newTouchMenu()
      assert.are.equal(#Menu.ITEM_SHORTCUTS, menu_huge.perpage)

      -- Auto-sized medium-large height (e.g. 1200) uses ~80% of screen height.
      cur_w, cur_h = 824, 1200
      local menu_med = newTouchMenu()
      local expected_perpage = math.floor(
        (
          math.floor(1200 * 0.8)
          - menu_med.bar:getSize().h
          - menu_med.footer:getSize().h
        ) / menu_med.item_height
      )
      assert.are.equal(expected_perpage, menu_med.perpage)
      assert.is_true(menu_med.perpage > 10)

      -- Explicit height bypasses the 80% cap (up to #Menu.ITEM_SHORTCUTS) and clamps perpage >= 1.
      local menu_explicit = newTouchMenu(1150)
      assert.is_true(menu_explicit.perpage > menu_med.perpage)
      local menu_tiny = newTouchMenu(80)
      assert.are.equal(1, menu_tiny.perpage)
    end
  )

  describe("updateItems persistent widgets and footer layout", function()
    it(
      "preserves bar, footer, split_line, and margin across updateItems while freeing ephemeral rows and freeing all on shutdown",
      function()
        local tab1 = {
          text = "Tab 1",
          icon = "dummy1",
        }
        for i = 1, 20 do
          table.insert(tab1, {
            text = "Tab 1 Item " .. i,
            separator = i == 1,
          })
        end
        local tab2 = {
          text = "Tab 2",
          icon = "dummy2",
          { text = "Tab 2 Item 1" },
        }

        local menu = TouchMenu:new({
          width = 600,
          tab_item_table = { tab1, tab2 },
        })
        local bar = menu.bar
        local footer = menu.footer
        local split_line = menu.split_line
        local footer_top_margin = menu.footer_top_margin
        local tab_icon = bar.icon_widgets[1]

        local page1_items = {}
        for _, w in ipairs(menu.item_group) do
          if w.item_visible_index then
            table.insert(page1_items, w)
            spy.on(w, "free")
          end
        end
        assert.is_true(#page1_items > 0)

        spy.on(bar, "free")
        spy.on(tab_icon, "free")
        spy.on(footer, "free")
        spy.on(split_line, "free")

        menu:onNextPage()
        assert.are.equal(bar, menu.bar)
        assert.are.equal(footer, menu.footer)
        assert.are.equal(split_line, menu.split_line)
        assert.are.equal(footer_top_margin, menu.footer_top_margin)
        assert.spy(bar.free).was_not_called()
        assert.spy(tab_icon.free).was_not_called()
        assert.spy(footer.free).was_not_called()
        assert.spy(split_line.free).was_not_called()
        for _, w in ipairs(page1_items) do
          assert.spy(w.free).was.called(1)
        end

        menu:switchMenuTab(1)
        assert.are.equal(bar, menu.bar)
        assert.are.equal(footer, menu.footer)
        assert.spy(bar.free).was_not_called()
        assert.spy(footer.free).was_not_called()
        local full_group_h = menu.item_group:getSize().h
        local full_menu_h = menu.dimen.h

        -- Switching to a 1-item tab must reset item_group cached height and shrink menu dimen.h.
        menu:switchMenuTab(2)
        assert.is_true(menu.item_group:getSize().h < full_group_h)
        assert.is_true(menu.dimen.h < full_menu_h)

        menu:switchMenuTab(1)
        assert.are.equal(full_group_h, menu.item_group:getSize().h)
        assert.are.equal(full_menu_h, menu.dimen.h)

        local current_items = {}
        for _, w in ipairs(menu.item_group) do
          if w.item_visible_index then
            table.insert(current_items, w)
            spy.on(w, "free")
          end
        end

        menu:free()
        assert.spy(bar.free).was.called(1)
        assert.spy(tab_icon.free).was.called(1)
        assert.spy(footer.free).was.called(1)
        assert.spy(split_line.free).was.called(1)
        for _, w in ipairs(current_items) do
          assert.spy(w.free).was.called(1)
        end
      end
    )

    it(
      "resets page_info and device_info HorizontalGroup layouts when text changes",
      function()
        local datetime = require("datetime")
        local Device = require("device")
        local orig_secondsToHour = datetime.secondsToHour
        local orig_hasBattery = Device.hasBattery
        local orig_hasAuxBattery = Device.hasAuxBattery
        finally(function()
          datetime.secondsToHour = orig_secondsToHour
          Device.hasBattery = orig_hasBattery
          Device.hasAuxBattery = orig_hasAuxBattery
        end)

        local hour_text = "12:00"
        datetime.secondsToHour = function()
          return hour_text
        end
        Device.hasBattery = function()
          return false
        end
        Device.hasAuxBattery = function()
          return false
        end

        local tab1 = { text = "Tab 1", icon = "dummy1" }
        for i = 1, 25 do
          table.insert(tab1, { text = "Multi Page Item " .. i })
        end
        local tab2 = {
          text = "Tab 2",
          icon = "dummy2",
          { text = "Single Page Item" },
        }

        local menu = TouchMenu:new({
          width = 600,
          tab_item_table = { tab1, tab2 },
        })

        -- Multi-page vs single-page page_info width updates in both directions.
        local w_multi = menu.page_info:getSize().w
        assert.is_true(#menu.page_info._offsets > 0)

        menu:switchMenuTab(2)
        local w_single = menu.page_info:getSize().w
        assert.is_true(w_single < w_multi)

        menu:switchMenuTab(1)
        assert.are.equal(w_multi, menu.page_info:getSize().w)

        -- _updateTimeInfo / onTimesChange_1M resets device_info HorizontalGroup layout.
        local w_short = menu.device_info:getSize().w
        hour_text = "12:00 (updated longer time string)"
        menu:onTimesChange_1M()
        local w_long = menu.device_info:getSize().w
        assert.is_true(w_long > w_short)

        hour_text = "12:00"
        menu:onTimesChange_1M()
        assert.are.equal(w_short, menu.device_info:getSize().w)
      end
    )
  end)

  describe("TouchMenuItem refresh and broadcastEvent", function()
    local Blitbuffer = require("ffi/blitbuffer")
    local Device = require("device")
    local Event = require("ui/event")
    local FocusManager = require("ui/widget/focusmanager")

    local function getVisibleItems(menu)
      local items = {}
      for _, w in ipairs(menu.item_group) do
        if w.item_visible_index then
          table.insert(items, w)
        end
      end
      return items
    end

    it(
      "refreshes a single item with white background, frees old widgets, preserves dimen/focus, and skips unpainted repaints",
      function()
        local label = "MMMMMMMMMMMM Long Item Text"
        local checked = false
        local menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              {
                text_func = function()
                  return label
                end,
                checked_func = function()
                  return checked
                end,
              },
            },
          },
        })

        local item_widget = getVisibleItems(menu)[1]
        assert.is_table(item_widget)
        assert.are.equal(Blitbuffer.COLOR_WHITE, item_widget.item_frame.background)

        -- Refresh before initial paint frees old frame/widgets and skips scheduleRepaint.
        local first_frame = item_widget.item_frame
        spy.on(first_frame, "free")
        spy.on(item_widget, "scheduleRepaint")
        assert.is_true(item_widget:unpainted())

        checked = true
        label = "MMMMMMMMMMMM Short"
        item_widget:refresh()
        assert.spy(first_frame.free).was.called(1)
        assert.spy(item_widget.scheduleRepaint).was_not_called()
        assert.are_not.equal(first_frame, item_widget.item_frame)
        assert.are.equal(Blitbuffer.COLOR_WHITE, item_widget.item_frame.background)

        -- Paint onto an offscreen blitbuffer and give focus before a second refresh.
        local size = item_widget:getSize()
        local bb = Blitbuffer.new(size.w + 40, size.h + 60)
        bb:fill(Blitbuffer.COLOR_WHITE)
        finally(function()
          bb:free()
        end)

        item_widget:paintTo(bb, 15, 25)
        item_widget:onFocus()
        assert.are.equal(
          Blitbuffer.COLOR_BLACK,
          item_widget._underline_container.color
        )
        assert.is_false(item_widget:unpainted())

        -- Confirm dark pixels well inside the text column before shrinking text to empty.
        local dark_pixels = {}
        local frame_dimen = item_widget.item_frame.dimen
        local text_start_x = frame_dimen.x + item_widget.checkmark_tap_width + 40
        for py = frame_dimen.y, frame_dimen.y + frame_dimen.h - 1 do
          for px = text_start_x, frame_dimen.x + frame_dimen.w - 1 do
            if bb:getPixel(px, py) ~= Blitbuffer.COLOR_WHITE then
              table.insert(dark_pixels, { px, py })
            end
          end
        end
        assert.is_true(#dark_pixels > 0)

        local second_frame = item_widget.item_frame
        spy.on(second_frame, "free")
        label = ""
        checked = false
        item_widget:refresh()

        assert.spy(second_frame.free).was.called(1)
        assert.spy(item_widget.scheduleRepaint).was.called(1)
        assert.are.equal(15, item_widget.dimen.x)
        assert.are.equal(25, item_widget.dimen.y)
        assert.are.equal(15, item_widget._underline_container.dimen.x)
        assert.are.equal(25, item_widget._underline_container.dimen.y)
        assert.are.equal(
          Blitbuffer.COLOR_BLACK,
          item_widget._underline_container.color
        )

        -- Re-painting over the previous glyphs must wipe all old text pixels via COLOR_WHITE background.
        item_widget:paintTo(bb, 15, 25)
        for _, pt in ipairs(dark_pixels) do
          assert.are.equal(
            Blitbuffer.COLOR_WHITE,
            bb:getPixel(pt[1], pt[2])
          )
        end

        -- Refreshing when visual state is unchanged is a complete no-op.
        local stable_frame = item_widget.item_frame
        spy.on(stable_frame, "free")
        item_widget:refresh()
        assert.spy(stable_frame.free).was_not_called()
        assert.spy(item_widget.scheduleRepaint).was.called(1)
        assert.are.equal(stable_frame, item_widget.item_frame)

        -- Custom font change via font_func triggers rebuild and scheduleRepaint.
        local active_face = Font:getFace("cfont", 20)
        local face_menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "FontTab",
              icon = "dummy",
              {
                text = "Font Item",
                font_func = function()
                  return active_face
                end,
              },
            },
          },
        })
        local face_item = getVisibleItems(face_menu)[1]
        spy.on(face_item, "scheduleRepaint")
        local orig_face_frame = face_item.item_frame
        spy.on(orig_face_frame, "free")
        assert.are.equal(active_face, orig_face_frame[1][2].face)

        -- Same face is a no-op.
        face_item:refresh()
        assert.spy(orig_face_frame.free).was_not_called()
        assert.are.equal(orig_face_frame, face_item.item_frame)

        -- Different font at the same orig_size rebuilds (and clears old frame).
        face_item:paintTo(bb, 0, 0)
        active_face = Font:getFace("tfont", 20)
        face_item:refresh()
        assert.spy(orig_face_frame.free).was.called(1)
        assert.spy(face_item.scheduleRepaint).was.called(1)
        assert.are_not.equal(orig_face_frame, face_item.item_frame)
        local tfont_frame = face_item.item_frame
        spy.on(tfont_frame, "free")
        assert.are.equal(active_face, tfont_frame[1][2].face)

        -- Different font size also rebuilds (and clears old frame).
        face_item:paintTo(bb, 0, 0)
        active_face = Font:getFace("tfont", 24)
        face_item:refresh()
        assert.spy(tfont_frame.free).was.called(1)
        assert.spy(face_item.scheduleRepaint).was.called(2)
        assert.are_not.equal(tfont_frame, face_item.item_frame)
        assert.are.equal(active_face, face_item.item_frame[1][2].face)

        -- checked_func returning false must override checked = true without falling back.
        local checked_override = true
        local override_menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "OverrideTab",
              icon = "dummy",
              {
                text = "Override Item",
                checked = true,
                checked_func = function()
                  return checked_override
                end,
              },
            },
          },
        })
        local override_item = getVisibleItems(override_menu)[1]
        assert.is_true(override_item._rendered_state.checked)
        local orig_override_frame = override_item.item_frame
        spy.on(orig_override_frame, "free")

        checked_override = false
        override_item:refresh()
        assert.spy(orig_override_frame.free).was.called(1)
        assert.is_false(override_item._rendered_state.checked)
        local checkmark_widget = override_item.item_frame[1][1][1]
        assert.are.equal("", checkmark_widget[1][1].text)

        -- Repeating refresh while checked_func remains false must stay a no-op.
        local unchecked_frame = override_item.item_frame
        spy.on(unchecked_frame, "free")
        override_item:refresh()
        assert.spy(unchecked_frame.free).was_not_called()
        assert.are.equal(unchecked_frame, override_item.item_frame)
      end
    )

    it(
      "syncs menu.layout and preserves or updates FocusManager selection when isEnabled flips on refresh",
      function()
        local enabled_1 = true
        local enabled_2 = true
        local enabled_3 = true
        local menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              {
                text = "Item 1",
                enabled_func = function()
                  return enabled_1
                end,
              },
              {
                text = "Item 2",
                enabled_func = function()
                  return enabled_2
                end,
              },
              {
                text = "Item 3",
                enabled_func = function()
                  return enabled_3
                end,
              },
            },
            {
              text = "Tab 2",
              icon = "dummy2",
              { text = "Tab 2 Item" },
            },
          },
        })

        local items = getVisibleItems(menu)
        assert.are.equal(3, #items)
        -- Focus Item 2 (row 1 = bar, row 2 = Item 1, row 3 = Item 2, row 4 = Item 3).
        menu:moveFocusTo(1, 3, FocusManager.FORCED_FOCUS)
        assert.are.equal(items[2], menu:getFocusItem())
        assert.are.equal(
          Blitbuffer.COLOR_BLACK,
          items[2]._underline_container.color
        )

        -- Disabling Item 1 above shifts Item 2 up to row 2 while keeping focus on Item 2.
        enabled_1 = false
        items[1]:refresh()
        assert.is_false(items[1]:isEnabled())
        assert.are.equal(3, #menu.layout)
        assert.are.equal(items[2], menu:getFocusItem())
        assert.are.equal(2, menu.selected.y)
        assert.are.equal(
          Blitbuffer.COLOR_BLACK,
          items[2]._underline_container.color
        )

        -- Re-enabling Item 1 restores 4 rows while still keeping focus on Item 2.
        enabled_1 = true
        items[1]:refresh()
        assert.is_true(items[1]:isEnabled())
        assert.are.equal(4, #menu.layout)
        assert.are.equal(items[2], menu:getFocusItem())
        assert.are.equal(3, menu.selected.y)

        -- Focusing a tab icon on row 1 (even another tab) is preserved across item refresh.
        local tab2_icon = menu.bar.icon_widgets[2]
        spy.on(tab2_icon, "onUnfocus")
        menu:moveFocusTo(2, 1, FocusManager.FORCED_FOCUS)
        assert.are.equal(tab2_icon, menu:getFocusItem())
        enabled_1 = false
        items[1]:refresh()
        assert.is_false(items[1]:isEnabled())
        assert.are.equal(3, #menu.layout)
        assert.are.same({ x = 2, y = 1 }, menu.selected)
        assert.are.equal(tab2_icon, menu:getFocusItem())
        assert.spy(tab2_icon.onUnfocus).was_not_called()

        enabled_1 = true
        items[1]:refresh()
        menu:moveFocusTo(1, 3, FocusManager.FORCED_FOCUS)
        assert.are.equal(items[2], menu:getFocusItem())

        -- Disabling focused Item 2 unfocuses only Item 2 (no whole-tree Unfocus blast) and moves focus.
        spy.on(items[1], "onUnfocus")
        spy.on(items[2], "onUnfocus")
        spy.on(items[3], "onUnfocus")
        enabled_2 = false
        items[2]:refresh()
        assert.is_false(items[2]:isEnabled())
        assert.spy(items[2].onUnfocus).was.called(1)
        assert.spy(items[1].onUnfocus).was_not_called()
        assert.spy(items[3].onUnfocus).was_not_called()
        assert.are.equal(
          Blitbuffer.COLOR_WHITE,
          items[2]._underline_container.color
        )
        assert.are.equal(items[3], menu:getFocusItem())
        assert.is_true(menu:getFocusItem():isEnabled())

        -- Disabling all remaining items falls back cleanly to the tab bar row.
        enabled_1 = false
        items[1]:refresh()
        enabled_3 = false
        items[3]:refresh()
        assert.are.equal(1, #menu.layout)
        assert.are.equal(menu.bar.icon_widgets[1], menu:getFocusItem())
      end
    )

    it(
      "forwards item on* handlers via TouchMenuItem wrapper to menu, item_widget, and args",
      function()
        local orig_fast_repaint = UIManager.forceRepaintIfFastRefreshEnabled
        local orig_invert = UIManager.invertWidget
        local fast_repaint_calls = 0
        local invert_calls = 0
        UIManager.forceRepaintIfFastRefreshEnabled = function()
          fast_repaint_calls = fast_repaint_calls + 1
        end
        UIManager.invertWidget = function()
          invert_calls = invert_calls + 1
        end
        finally(function()
          UIManager.forceRepaintIfFastRefreshEnabled = orig_fast_repaint
          UIManager.invertWidget = orig_invert
        end)

        local calls = {}
        local shared_handler = function(menu_arg, item_widget, payload)
          table.insert(calls, {
            menu = menu_arg,
            item = item_widget,
            payload = payload,
          })
          item_widget:refresh()
        end

        local menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              {
                text = "First",
                onCustomRefresh = shared_handler,
              },
              {
                text = "Second",
                onCustomRefresh = shared_handler,
              },
            },
          },
        })

        local initial_items = getVisibleItems(menu)
        assert.are.equal(2, #initial_items)

        -- Both shared handlers run once per item, invoking wrapper fast-repaint once each.
        menu:broadcastEvent(Event:new("CustomRefresh", "ping"))
        assert.are.equal(2, #calls)
        assert.are.equal(menu, calls[1].menu)
        assert.are.equal(initial_items[1], calls[1].item)
        assert.are.equal("ping", calls[1].payload)
        assert.are.equal(menu, calls[2].menu)
        assert.are.equal(initial_items[2], calls[2].item)
        assert.are.equal("ping", calls[2].payload)
        assert.are.equal(2, fast_repaint_calls)

        -- Events without matching visible item handlers must not trigger fast repaint.
        menu:broadcastEvent(Event:new("NoMatchingItemHandler"))
        assert.are.equal(2, fast_repaint_calls)

        -- PagePress onKeyPress delivered via sendEvent / handleEvent invokes handler via wrapper.
        local pagepress_menu = require("ui/elements/pagepress_settings_menu_table")
        local press_menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "PagePress",
              icon = "dummy",
              pagepress_menu.sub_item_table[1],
            },
          },
        })
        local fake_key = {
          match = function(_, group)
            return group[1] == Device.input.group.PgFwd
          end,
        }
        assert.is_true(
          press_menu:handleEvent(Event:new("KeyPress", fake_key):asUserInput())
        )
        assert.are.equal(1, invert_calls)
        assert.are.equal(3, fast_repaint_calls)

        -- Shared PluginLoader-style onMenuSwitched across sibling rows triggers wrapper per item.
        local switched_prompts = 0
        local has_changes = true
        local shared_switched = function()
          if not has_changes then
            return
          end
          has_changes = false
          switched_prompts = switched_prompts + 1
        end
        local plugin_parent = {
          text = "Plugin management",
          onMenuSwitched = shared_switched,
          sub_item_table = {
            { text = "Plugin A", onMenuSwitched = shared_switched },
            { text = "Plugin B", onMenuSwitched = shared_switched },
            { text = "Plugin C", onMenuSwitched = shared_switched },
          },
        }
        local pl_menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            { text = "Tools", icon = "dummy", plugin_parent },
          },
        })
        pl_menu:onMenuSelect(plugin_parent)
        pl_menu:backToUpperMenu()
        assert.are.equal(1, switched_prompts)
        assert.are.equal(6, fast_repaint_calls)
      end
    )

    it(
      "refreshes checkable and checkmark_callback items in place on tap without updateItems, preserves focus, and un-inverts unchanged items",
      function()
        local logger = require("logger")
        local orig_warn = logger.warn
        local orig_fast = G_named_settings.fast_screen_refresh
        local warn_msgs = {}
        logger.warn = function(...)
          local parts = {}
          for i = 1, select("#", ...) do
            table.insert(parts, tostring(select(i, ...)))
          end
          table.insert(warn_msgs, table.concat(parts))
        end
        G_named_settings.fast_screen_refresh = function()
          return false
        end

        local invert_spy = spy.on(UIManager, "invertWidget")
        local menu
        finally(function()
          if menu then
            UIManager:close(menu)
            UIManager:_repaintDirtyWidgets()
          end
          invert_spy:revert()
          logger.warn = orig_warn
          G_named_settings.fast_screen_refresh = orig_fast
          UIManager._dirty = {}
        end)

        local radio_selected = 1
        local checkmark_checked = false
        local callback_toggle = false
        local checkmark_item = {
          text = "Checkmark Item",
          checked_func = function()
            return checkmark_checked
          end,
          checkmark_callback = function()
            checkmark_checked = not checkmark_checked
          end,
        }
        menu = TouchMenu:new({
          width = 500,
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              {
                text = "Radio 1",
                radio = true,
                checked_func = function()
                  return radio_selected == 1
                end,
                callback = function()
                  radio_selected = 1
                end,
              },
              {
                text = "Radio 2",
                radio = true,
                checked_func = function()
                  return radio_selected == 2
                end,
                callback = function()
                  radio_selected = 2
                end,
              },
              checkmark_item,
              {
                text = "Callback Broadcast",
                checked_func = function()
                  return callback_toggle
                end,
                onToggleChanged = function(_m, item_widget)
                  item_widget:refresh()
                end,
                callback = function(m)
                  callback_toggle = true
                  m:broadcastEvent(Event:new("ToggleChanged"))
                end,
              },
            },
          },
        })

        UIManager:show(menu)
        UIManager:forceRepaint()

        local rows = getVisibleItems(menu)
        assert.are.equal(4, #rows)
        -- Focus Radio 2 (row 3 in layout: bar + Radio 1 + Radio 2).
        menu:moveFocusTo(1, 3, FocusManager.FORCED_FOCUS)
        assert.are.equal(rows[2], menu:getFocusItem())

        spy.on(menu, "updateItems")
        for _, row in ipairs(rows) do
          spy.on(row, "free")
        end

        -- Tapping Radio 2 switches Radio 1 & Radio 2 in place without updateItems or losing focus.
        warn_msgs = {}
        rows[2]:onTapSelect(nil, { pos = { x = 100, y = 10 } })
        assert.spy(menu.updateItems).was_not_called()
        assert.are.same(rows, getVisibleItems(menu))
        assert.spy(rows[1].free).was.called(1)
        assert.spy(rows[2].free).was.called(1)
        assert.spy(rows[3].free).was_not_called()
        assert.spy(rows[4].free).was_not_called()
        assert.is_false(rows[1]._rendered_state.checked)
        assert.is_true(rows[2]._rendered_state.checked)
        assert.are.equal(rows[2], menu:getFocusItem())
        assert.are.equal(3, menu.selected.y)
        assert.are.equal(
          Blitbuffer.COLOR_BLACK,
          rows[2]._underline_container.color
        )
        assert.is_false(rows[2].item_frame.invert)
        UIManager:forceRepaint()
        assert.are.same({}, warn_msgs)

        -- Re-tapping already-selected Radio 2 is a state no-op but still un-inverts item_frame.
        local prev_invert_calls = #invert_spy.calls
        rows[2]:onTapSelect(nil, { pos = { x = 100, y = 10 } })
        assert.spy(menu.updateItems).was_not_called()
        assert.spy(rows[2].free).was.called(1)
        assert.is_false(rows[2].item_frame.invert)
        assert.are.equal(prev_invert_calls + 2, #invert_spy.calls)

        -- Tapping checkmark area (tap_on_checkmark) runs checkmark_callback and refreshes only row 3 in place.
        rows[3]:onTapSelect(nil, { pos = { x = 5, y = 10 } })
        assert.is_true(checkmark_checked)
        assert.spy(menu.updateItems).was_not_called()
        assert.are.same(rows, getVisibleItems(menu))
        assert.spy(rows[3].free).was.called(1)
        assert.spy(rows[1].free).was.called(1)
        assert.spy(rows[2].free).was.called(1)
        assert.spy(rows[4].free).was_not_called()
        assert.is_true(rows[3]._rendered_state.checked)

        menu:onMenuSelect(checkmark_item, true)
        assert.is_false(checkmark_checked)
        assert.spy(menu.updateItems).was_not_called()
        assert.spy(rows[3].free).was.called(2)
        assert.is_false(rows[3]._rendered_state.checked)

        -- Tapping a checkable item whose callback broadcasts refresh with fast_screen_refresh == false
        -- must leave the item attached, repaint it cleanly during onTapSelect, and emit 0 FixMe warnings.
        UIManager:forceRepaint()
        warn_msgs = {}
        local schedule_spy = spy.on(rows[4], "scheduleRepaint")
        rows[4]:onTapSelect(nil, { pos = { x = 100, y = 10 } })
        assert.spy(menu.updateItems).was_not_called()
        assert.are.same(rows, getVisibleItems(menu))
        assert.is_true(rows[4]._rendered_state.checked)
        assert.spy(schedule_spy).was.called(1)
        assert.is_nil(UIManager._dirty[rows[4]])
        assert.are.same({}, warn_msgs)
        schedule_spy:revert()
      end
    )
  end)

  it(
    "repaints footer clock cleanly without overflow or ghosting on onTimesChange_1M",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Device = require("device")
      local Screen = Device.screen
      local datetime = require("datetime")
      local orig_secondsToHour = datetime.secondsToHour
      local orig_hasBattery = Device.hasBattery
      local orig_hasAuxBattery = Device.hasAuxBattery

      local hour_text = "9:59"
      datetime.secondsToHour = function()
        return hour_text
      end
      Device.hasBattery = function()
        return false
      end
      Device.hasAuxBattery = function()
        return false
      end

      local menu
      finally(function()
        if menu then
          UIManager:close(menu)
          UIManager:_repaintDirtyWidgets()
        end
        UIManager:clearRenderStack()
        UIManager._dirty = {}
        datetime.secondsToHour = orig_secondsToHour
        Device.hasBattery = orig_hasBattery
        Device.hasAuxBattery = orig_hasAuxBattery
      end)

      menu = TouchMenu:new({
        width = 600,
        tab_item_table = {
          {
            text = "Tab 1",
            icon = "dummy",
            { text = "Item 1" },
          },
        },
      })

      Screen.bb:paintRect(0, 0, Screen.bb:getWidth(), Screen.bb:getHeight(), Blitbuffer.COLOR_WHITE)
      UIManager:show(menu)
      UIManager:forceRepaint()

      -- Grow: longer text must re-align right inside the footer without overflowing.
      assert.is_nil(menu.device_info_container)
      hour_text = "10:00 AM"
      menu:onTimesChange_1M()
      assert.is_true(UIManager._dirty[menu.footer])
      UIManager:forceRepaint()
      assert.are.equal(0, countFooterDiffPixels(menu))

      -- Shrink: shorter text must clear trailing pixels and re-align right without ghosting.
      hour_text = "1:00"
      menu:onTimesChange_1M()
      UIManager:forceRepaint()
      assert.are.equal(0, countFooterDiffPixels(menu))

      -- Unchanged text must not schedule a repaint.
      UIManager._dirty = {}
      menu:onTimesChange_1M()
      assert.is_nil(next(UIManager._dirty))
    end
  )

  it(
    "updates and repaints footer clock cleanly when tapping 12-hour clock",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Device = require("device")
      local Screen = require("device").screen
      local datetime = require("datetime")
      local gettext = require("gettext")
      local orig_time = os.time
      local orig_hasBattery = Device.hasBattery
      local orig_hasAuxBattery = Device.hasAuxBattery
      local orig_twelve_hour = G_reader_settings:read("twelve_hour_clock")
      local fixed_ts = orig_time({
        year = 2026,
        month = 12,
        day = 22,
        hour = 15,
        min = 45,
        sec = 0,
      })
      local expected_24h = datetime.secondsToHour(fixed_ts, false)
      local expected_12h = datetime.secondsToHour(fixed_ts, true)
      assert.are_not.equal(expected_24h, expected_12h)

      os.time = function(tbl)
        if tbl ~= nil then
          return orig_time(tbl)
        end
        return fixed_ts
      end
      Device.hasBattery = function()
        return false
      end
      Device.hasAuxBattery = function()
        return false
      end
      G_reader_settings:makeFalse("twelve_hour_clock")

      local menu
      finally(function()
        if menu then
          UIManager:close(menu)
          UIManager:_repaintDirtyWidgets()
        end
        UIManager:clearRenderStack()
        UIManager._dirty = {}
        os.time = orig_time
        Device.hasBattery = orig_hasBattery
        Device.hasAuxBattery = orig_hasAuxBattery
        G_reader_settings:save("twelve_hour_clock", orig_twelve_hour)
      end)

      local time_menu = require("ui/elements/time_settings_menu_table")
      local item_12h = time_menu.sub_item_table[1]
      assert.are.equal(gettext("12-hour clock"), item_12h.text)

      menu = TouchMenu:new({
        width = 600,
        tab_item_table = {
          {
            text = "Time",
            icon = "dummy",
            item_12h,
          },
        },
      })

      Screen.bb:paintRect(0, 0, Screen.bb:getWidth(), Screen.bb:getHeight(), Blitbuffer.COLOR_WHITE)
      UIManager:show(menu)
      UIManager:forceRepaint()

      local item_widget = menu.item_group[2]
      assert.are.equal(gettext("12-hour clock"), item_widget.item.text)
      assert.are.equal(expected_24h, menu.time_info.text)
      assert.is_false(item_widget._rendered_state.checked)

      item_widget:onTapSelect(nil, { pos = { x = 100, y = 10 } })
      assert.is_true(G_reader_settings:isTrue("twelve_hour_clock"))
      assert.is_true(item_widget._rendered_state.checked)
      assert.are.equal(expected_12h, menu.time_info.text)
      UIManager:forceRepaint()
      assert.are.equal(0, countFooterDiffPixels(menu))

      item_widget:onTapSelect(nil, { pos = { x = 100, y = 10 } })
      assert.is_false(G_reader_settings:isTrue("twelve_hour_clock"))
      assert.is_false(item_widget._rendered_state.checked)
      assert.are.equal(expected_24h, menu.time_info.text)
      UIManager:forceRepaint()
      assert.are.equal(0, countFooterDiffPixels(menu))
    end
  )

  describe("close_menu and hold_close_menu behavior", function()
    it("keeps menu open by default for tap callbacks and tap_input", function()
      local callback_calls = 0
      local func_calls = 0
      local inputs = {}
      local close_calls = 0

      local cb_item = {
        text = "Callback",
        callback = function()
          callback_calls = callback_calls + 1
        end,
      }
      local func_item = {
        text = "CallbackFunc",
        callback_func = function()
          return function()
            func_calls = func_calls + 1
          end
        end,
      }
      local input_item = {
        text = "TapInput",
        tap_input = "input_a",
      }
      local input_func_item = {
        text = "TapInputFunc",
        tap_input_func = function()
          return "input_b"
        end,
      }
      local menu = TouchMenu:new({
        tab_item_table = {
          {
            text = "Tab 1",
            icon = "dummy",
            cb_item,
            func_item,
            input_item,
            input_func_item,
          },
        },
        close_callback = function()
          close_calls = close_calls + 1
        end,
      })
      menu.onInput = function(_, input)
        table.insert(inputs, input)
      end

      menu:onMenuSelect(cb_item)
      menu:onMenuSelect(func_item)
      menu:onMenuSelect(input_item)
      menu:onMenuSelect(input_func_item)

      assert.are.equal(1, callback_calls)
      assert.are.equal(1, func_calls)
      assert.are.same({ "input_a", "input_b" }, inputs)
      assert.are.equal(0, close_calls)
    end)

    it(
      "closes menu before callback when close_menu = true and skips refreshItems and updateItems",
      function()
        local events = {}
        local close_calls = 0
        local refresh_calls = 0
        local update_calls = 0

        local close_cb_item = {
          text = "CloseCallback",
          close_menu = true,
          callback = function()
            table.insert(events, "callback:cb")
          end,
        }
        local close_checked_item = {
          text = "CloseChecked",
          close_menu = true,
          checked_func = function()
            return true
          end,
          callback = function()
            table.insert(events, "callback:checked")
          end,
        }
        local close_input_item = {
          text = "CloseInput",
          close_menu = true,
          tap_input = "close_in",
        }
        local menu = TouchMenu:new({
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              close_cb_item,
              close_checked_item,
              close_input_item,
            },
          },
        })
        menu.closeMenu = function()
          close_calls = close_calls + 1
          table.insert(events, "closeMenu")
        end
        menu.refreshItems = function()
          refresh_calls = refresh_calls + 1
        end
        menu.updateItems = function()
          update_calls = update_calls + 1
        end
        menu.onInput = function(_, input)
          table.insert(events, "onInput:" .. input)
        end

        menu:onMenuSelect(close_cb_item)
        menu:onMenuSelect(close_checked_item)
        menu:onMenuSelect(close_input_item)

        assert.are.same({
          "closeMenu",
          "callback:cb",
          "closeMenu",
          "callback:checked",
          "closeMenu",
          "onInput:close_in",
        }, events)
        assert.are.equal(3, close_calls)
        assert.are.equal(0, refresh_calls)
        assert.are.equal(0, update_calls)
      end
    )

    it(
      "keeps menu open on hold by default and closes on hold_close_menu = true",
      function()
        local events = {}
        local close_calls = 0

        local default_hold = {
          text = "DefaultHold",
          hold_callback = function()
            table.insert(events, "default")
          end,
        }
        local default_hold_input = {
          text = "DefaultHoldInput",
          hold_input = "hold_keep",
        }
        local close_hold = {
          text = "CloseHold",
          hold_close_menu = true,
          hold_callback_func = function()
            return function()
              table.insert(events, "close")
            end
          end,
        }
        local close_hold_input = {
          text = "CloseHoldInput",
          hold_close_menu = true,
          hold_input_func = function()
            return "hold_close"
          end,
        }
        local menu = TouchMenu:new({
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              default_hold,
              default_hold_input,
              close_hold,
              close_hold_input,
            },
          },
        })
        menu.closeMenu = function()
          close_calls = close_calls + 1
          table.insert(events, "closeMenu")
        end
        menu.onInput = function(_, input)
          table.insert(events, input)
        end

        menu:onMenuHold(default_hold)
        menu:onMenuHold(default_hold_input)
        assert.are.equal(0, close_calls)

        menu:onMenuHold(close_hold)
        menu:onMenuHold(close_hold_input)
        assert.are.equal(2, close_calls)
        assert.are.same({
          "default",
          "hold_keep",
          "closeMenu",
          "close",
          "closeMenu",
          "hold_close",
        }, events)
      end
    )

    it(
      "passes tap vs hold close flags from TouchMenuItem to _tapEventHandler",
      function()
        local keep_item = {
          text = "KeepChecked",
          checked = true,
          callback = function() end,
          hold_callback = function() end,
        }
        local tap_close_item = {
          text = "TapClose",
          close_menu = true,
          callback = function() end,
          hold_callback = function() end,
        }
        local hold_close_item = {
          text = "HoldClose",
          hold_close_menu = true,
          callback = function() end,
          hold_callback = function() end,
        }
        local menu = TouchMenu:new({
          width = 400,
          tab_item_table = {
            {
              text = "Tab 1",
              icon = "dummy",
              keep_item,
              tap_close_item,
              hold_close_item,
            },
          },
        })

        local item_widgets = {}
        for _, w in ipairs(menu.item_group) do
          if w._tapEventHandler then
            table.insert(item_widgets, w)
          end
        end
        assert.are.equal(3, #item_widgets)

        for _, w in ipairs(item_widgets) do
          w.item_frame:getSize()
          w.item_frame.dimen.x = 0
          w.item_frame.dimen.y = 0
        end

        local orig_invert = UIManager.invertWidget
        local orig_repaint = UIManager.forceRepaint
        local orig_wait = UIManager.waitForScreenRefresh
        local orig_select = menu.onMenuSelect
        local orig_hold = menu.onMenuHold
        local invert_calls = 0
        local repaint_calls = 0
        UIManager.invertWidget = function()
          invert_calls = invert_calls + 1
        end
        UIManager.forceRepaint = function()
          repaint_calls = repaint_calls + 1
        end
        UIManager.waitForScreenRefresh = function() end
        menu.onMenuSelect = function()
          return true
        end
        menu.onMenuHold = function() end
        finally(function()
          UIManager.invertWidget = orig_invert
          UIManager.forceRepaint = orig_repaint
          UIManager.waitForScreenRefresh = orig_wait
          menu.onMenuSelect = orig_select
          menu.onMenuHold = orig_hold
        end)

        -- Keep-open checked item: both tap and hold uninvert (2 invert calls) and repaint after callback.
        invert_calls, repaint_calls = 0, 0
        item_widgets[1]:onTapSelect()
        assert.are.equal(2, invert_calls)
        assert.are.equal(2, repaint_calls)

        invert_calls, repaint_calls = 0, 0
        item_widgets[1]:onHoldSelect()
        assert.are.equal(2, invert_calls)
        assert.are.equal(2, repaint_calls)

        -- Tap-closing item: tap skips uninvert/final forceRepaint; hold stays open and uninverts/repaints.
        invert_calls, repaint_calls = 0, 0
        item_widgets[2]:onTapSelect()
        assert.are.equal(1, invert_calls)
        assert.are.equal(1, repaint_calls)

        invert_calls, repaint_calls = 0, 0
        item_widgets[2]:onHoldSelect()
        assert.are.equal(2, invert_calls)
        assert.are.equal(2, repaint_calls)

        -- Hold-closing item: tap stays open and uninverts/repaints; hold skips uninvert/final forceRepaint.
        invert_calls, repaint_calls = 0, 0
        item_widgets[3]:onTapSelect()
        assert.are.equal(2, invert_calls)
        assert.are.equal(2, repaint_calls)

        invert_calls, repaint_calls = 0, 0
        item_widgets[3]:onHoldSelect()
        assert.are.equal(1, invert_calls)
        assert.are.equal(1, repaint_calls)

        -- Omitted will_close defaults to keep-open.
        invert_calls, repaint_calls = 0, 0
        item_widgets[2]:_tapEventHandler(function() end)
        assert.are.equal(2, invert_calls)
        assert.are.equal(2, repaint_calls)
      end
    )
  end)

  it(
    "does not clip page_info_right_chev against the footer right slot on multi-page menus",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Device = require("device")
      local Screen = Device.screen
      local datetime = require("datetime")
      local orig_secondsToHour = datetime.secondsToHour
      local orig_hasBattery = Device.hasBattery
      local orig_hasAuxBattery = Device.hasAuxBattery

      local hour_text = "9:59"
      datetime.secondsToHour = function()
        return hour_text
      end
      Device.hasBattery = function()
        return false
      end
      Device.hasAuxBattery = function()
        return false
      end

      local menu
      finally(function()
        if menu then
          UIManager:close(menu)
          UIManager:_repaintDirtyWidgets()
        end
        UIManager:clearRenderStack()
        UIManager._dirty = {}
        datetime.secondsToHour = orig_secondsToHour
        Device.hasBattery = orig_hasBattery
        Device.hasAuxBattery = orig_hasAuxBattery
      end)

      local function countFooterDiffPixels(target_menu)
        local band_x = target_menu.dimen.x
        local band_y = target_menu.footer.dimen.y
        local band_w = math.min(
          Screen.bb:getWidth(),
          band_x + target_menu.dimen.w + 20
        ) - band_x
        local band_h = target_menu.dimen.y + target_menu.dimen.h - band_y
        local actual = Blitbuffer.new(band_w, band_h, Screen.bb:getType())
        actual:blitFrom(Screen.bb, 0, 0, band_x, band_y, band_w, band_h)
        Screen.bb:paintRect(
          band_x,
          band_y,
          band_w,
          band_h,
          Blitbuffer.COLOR_WHITE
        )
        target_menu:paintTo(Screen.bb, band_x, target_menu.dimen.y)
        local diff_pixels = 0
        for dy = 0, band_h - 1 do
          for dx = 0, band_w - 1 do
            if
              actual:getPixel(dx, dy)
              ~= Screen.bb:getPixel(band_x + dx, band_y + dy)
            then
              diff_pixels = diff_pixels + 1
            end
          end
        end
        actual:free()
        return diff_pixels
      end

      local function countChevronDiffPixels(target_menu)
        local chev = target_menu.page_info_right_chev
        local size = chev:getSize()
        local x, y, w, h = chev.dimen.x, chev.dimen.y, size.w, size.h
        local expected = Blitbuffer.new(
          Screen.bb:getWidth(),
          Screen.bb:getHeight(),
          Screen.bb:getType()
        )
        expected:paintRect(x, y, w, h, Blitbuffer.COLOR_WHITE)
        chev:paintTo(expected, x, y)
        local diff_pixels = 0
        for dy = 0, h - 1 do
          for dx = 0, w - 1 do
            if
              Screen.bb:getPixel(x + dx, y + dy)
              ~= expected:getPixel(x + dx, y + dy)
            then
              diff_pixels = diff_pixels + 1
            end
          end
        end
        expected:free()
        return diff_pixels
      end

      local tab = { text = "Tab 1", icon = "dummy" }
      for i = 1, 1000 do
        tab[i] = { text = "Item " .. i }
      end
      menu = TouchMenu:new({
        width = 600,
        tab_item_table = { tab },
      })

      Screen.bb:paintRect(
        0,
        0,
        Screen.bb:getWidth(),
        Screen.bb:getHeight(),
        Blitbuffer.COLOR_WHITE
      )
      UIManager:show(menu)
      UIManager:forceRepaint()

      assert.is_true(menu.page_num > 1)
      local chev = menu.page_info_right_chev
      assert.are.equal(0, countChevronDiffPixels(menu))
      assert.is_true(
        chev.dimen.x + chev:getSize().w > menu.footer[1][3].dimen.x
      )
      assert.are.equal(0, countFooterDiffPixels(menu))

      -- Grow clock text
      hour_text = "10:00 AM"
      menu:onTimesChange_1M()
      UIManager:forceRepaint()
      assert.are.equal(0, countChevronDiffPixels(menu))
      assert.are.equal(0, countFooterDiffPixels(menu))

      -- Shrink clock text
      hour_text = "1:00"
      menu:onTimesChange_1M()
      UIManager:forceRepaint()
      assert.are.equal(0, countChevronDiffPixels(menu))
      assert.are.equal(0, countFooterDiffPixels(menu))
    end
  )
end)
