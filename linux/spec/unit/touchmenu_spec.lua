local spy = require("luassert.spy")

describe("TouchMenu", function()
  local TouchMenu
  local UIManager
  local Font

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
        local orig_schedule_repaint = menu.time_info.scheduleRepaint
        menu.time_info.scheduleRepaint = function() end
        finally(function()
          menu.time_info.scheduleRepaint = orig_schedule_repaint
        end)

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
end)
