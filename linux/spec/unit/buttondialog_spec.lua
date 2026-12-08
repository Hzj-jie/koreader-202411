describe("ButtonDialog", function()
  local ButtonDialog
  local mock_device
  local UIManager
  local orig_close

  setup(function()
    require("commonrequire")

    mock_device = {
      hasKeys = function()
        return true
      end,
      isAndroid = function()
        return false
      end,
      isKindle = function()
        return false
      end,
      isTouchDevice = function()
        return true
      end,
      hasEinkScreen = function()
        return false
      end,
      hasDPad = function()
        return false
      end,
      hasKeyboard = function()
        return false
      end,
      input = {
        group = {
          Dismiss = { "MockDismissKey" },
        },
      },
      screen = {
        getSize = function()
          return { w = 600, h = 800 }
        end,
        getWidth = function()
          return 600
        end,
        getHeight = function()
          return 800
        end,
        scaleBySize = function(self, v)
          return v
        end,
        scaleByDPI = function(self, v)
          return v
        end,
      },
    }
    UIManager = require("ui/uimanager")
    orig_close = UIManager.close
    package.loaded["device"] = mock_device

    package.loaded["ui/widget/buttondialog"] = nil
    ButtonDialog = require("ui/widget/buttondialog")
  end)

  after_each(function()
    if UIManager and orig_close then
      UIManager.close = orig_close
    end
  end)

  teardown(function()
    package.loaded["device"] = nil
  end)

  it(
    "should map page buttons to Exit event when dismissable is true",
    function()
      local dialog = ButtonDialog:new({
        buttons = { { text = "Test", id = "test" } },
        dismissable = true,
      })

      local exit_keys = dialog.key_events.Exit[1][1]
      assert.truthy(exit_keys)

      assert.are.equal(mock_device.input.group.Dismiss, exit_keys)
    end
  )

  it(
    "should NOT map page buttons to Exit event when dismissable is false",
    function()
      local dialog = ButtonDialog:new({
        buttons = { { text = "Test", id = "test" } },
        dismissable = false,
      })

      assert.is_nil(dialog.key_events.Exit)
    end
  )

  it("should be modal by default", function()
    local dialog = ButtonDialog:new({
      buttons = { { { text = "Test", id = "test" } } },
    })
    assert.is_true(dialog.modal)
  end)

  describe("titles, button queries, and scrollable container", function()
    it("should instantiate with title and info style", function()
      local dialog = ButtonDialog:new({
        title = "Info Title",
        use_info_style = true,
        buttons = {
          {
            { text = "Btn 1", id = "btn1", callback = function() end },
            { text = "Btn 2", id = "btn2", callback = function() end },
          },
        },
      })

      assert.are.equal("Info Title", dialog.title)
      assert.truthy(dialog:getButtonById("btn1"))
      assert.are.same(dialog[1]:getSize(), dialog:getSize())
      assert.are.same(dialog.movable:getSize(), dialog:dirtyRegion())
      assert.is_nil(dialog.movable:getMovedDimen())
      assert.is_nil(dialog.getContentSize)
    end)

    it("should instantiate with title and bold title style", function()
      local dialog = ButtonDialog:new({
        title = "Bold Title",
        use_info_style = false,
        buttons = {
          {
            { text = "Action", id = "act" },
          },
        },
      })

      assert.are.equal("Bold Title", dialog.title)
    end)

    it(
      "should wrap buttons in ScrollableContainer when height exceeds max_height",
      function()
        local many_rows = {}
        for i = 1, 30 do
          table.insert(many_rows, {
            { text = "Row " .. i, id = "row" .. i, callback = function() end },
          })
        end

        local dialog = ButtonDialog:new({
          title = "Scrollable Dialog",
          rows_per_page = { 10, 5 },
          buttons = many_rows,
        })

        assert.truthy(dialog.scroll_container)
        assert.truthy(dialog:getScrolledOffset())

        -- Test setScrolledOffset
        dialog:setScrolledOffset({ x = 0, y = 100 })

        -- Test _onPageScrollToRow
        dialog:_onPageScrollToRow(5)
      end
    )

    it("should support numeric rows_per_page", function()
      local many_rows = {}
      for i = 1, 20 do
        table.insert(many_rows, {
          { text = "Item " .. i, id = "item" .. i },
        })
      end

      local dialog = ButtonDialog:new({
        rows_per_page = 8,
        buttons = many_rows,
      })

      assert.truthy(dialog.scroll_container)
    end)

    it("should update title with setTitle", function()
      local dialog = ButtonDialog:new({
        title = "Original Title",
        buttons = { { { text = "Btn", id = "btn" } } },
      })

      dialog:setTitle("Updated Title")
      assert.are.equal("Updated Title", dialog.title)
    end)
  end)

  describe("lifecycle, tap close, and focus", function()
    it(
      "should allow multiple active instances across show and nested callbacks",
      function()
        local dialog1, dialog2
        dialog1 = ButtonDialog:new({
          buttons = {
            {
              {
                text = "Open Second",
                id = "open_second",
                callback = function()
                  dialog2 = ButtonDialog:new({
                    buttons = { { { text = "Btn 2", id = "btn2" } } },
                  })
                  UIManager:show(dialog2)
                end,
              },
            },
          },
        })
        local second_dialog = ButtonDialog:new({
          buttons = { { { text = "Stacked", id = "stacked" } } },
        })
        finally(function()
          if dialog2 then
            UIManager:closeIfShown(dialog2)
          end
          UIManager:closeIfShown(second_dialog)
          UIManager:closeIfShown(dialog1)
        end)

        UIManager:show(dialog1)
        UIManager:show(second_dialog)
        assert.is_true(UIManager:isWindowWidget(dialog1))
        assert.is_true(UIManager:isWindowWidget(second_dialog))
        UIManager:close(second_dialog)
        assert.is_false(UIManager:isWindowWidget(second_dialog))

        -- Opening another ButtonDialog from inside a button callback also succeeds cleanly
        dialog1:getButtonById("open_second").callback()
        assert.truthy(dialog2)
        assert.is_true(UIManager:isWindowWidget(dialog1))
        assert.is_true(UIManager:isWindowWidget(dialog2))
        UIManager:close(dialog2)
        UIManager:close(dialog1)
      end
    )

    it("should handle onExit and tap_close_callback", function()
      local tap_closed = false
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end

      local dialog = ButtonDialog:new({
        buttons = { { { text = "Btn", id = "btn" } } },
        tap_close_callback = function()
          tap_closed = true
        end,
      })

      assert.is_true(dialog:onExit())
      assert.is_true(tap_closed)
      assert.is_true(closed)
    end)

    it(
      "should handle onTapClose dismissing when tapped outside and ignoring inside",
      function()
        local Blitbuffer = require("ffi/blitbuffer")
        local Geom = require("ui/geometry")
        local bb = Blitbuffer.new(600, 800)
        local closed = false
        UIManager.close = function(_, widget)
          closed = true
        end
        finally(function()
          bb:free()
        end)

        local dialog = ButtonDialog:new({
          buttons = { { { text = "Btn", id = "btn" } } },
        })
        dialog:paintTo(bb, 0, 0)
        local moved = dialog.movable:getMovedDimen()
        assert.are.same(dialog[1]:getSize(), dialog:getSize())
        assert.are.same(moved, dialog:dirtyRegion())
        assert.is_true(moved.x > 0)
        assert.is_true(moved.y > 0)

        -- Tap inside
        local inside_ev = {
          pos = Geom:new({
            x = moved.x + math.floor(moved.w / 2),
            y = moved.y + math.floor(moved.h / 2),
            w = 1,
            h = 1,
          }),
        }
        assert.is_true(dialog:onTapClose(nil, inside_ev))
        assert.is_false(closed)

        -- Tap outside
        local outside_ev = { pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 }) }
        assert.is_true(outside_ev.pos:notIntersectWith(moved))
        assert.is_true(dialog:onTapClose(nil, outside_ev))
        assert.is_true(closed)
      end
    )

    it("should handle onFocusMove with and without scroll_container", function()
      local Blitbuffer = require("ffi/blitbuffer")
      local orig_has_dpad = mock_device.hasDPad
      local orig_set_dirty = UIManager.setDirty
      local bb = Blitbuffer.new(600, 800)
      finally(function()
        mock_device.hasDPad = orig_has_dpad
        UIManager.setDirty = orig_set_dirty
        bb:free()
      end)

      mock_device.hasDPad = function()
        return true
      end
      UIManager.setDirty = function() end

      local dialog_plain = ButtonDialog:new({
        buttons = {
          { { text = "Btn 1", id = "btn1" } },
          { { text = "Btn 2", id = "btn2" } },
        },
      })
      assert.is_nil(dialog_plain.scroll_container)
      assert.are.same({ x = 1, y = 1 }, dialog_plain.selected)
      assert.is_true(dialog_plain:onFocusMove({ 0, 1 }))
      assert.are.same({ x = 1, y = 2 }, dialog_plain.selected)

      local many_rows = {}
      for i = 1, 30 do
        table.insert(many_rows, {
          { text = "Row " .. i, id = "row" .. i },
        })
      end
      local dialog_scroll = ButtonDialog:new({
        buttons = many_rows,
      })
      assert.is_not_nil(dialog_scroll.scroll_container)
      assert.is_true(dialog_scroll.scroll_container.hide_truncated_grid_items)
      dialog_scroll:paintTo(bb, 0, 0)
      local scroll_spy = spy.on(dialog_scroll.scroll_container, "scrollBy")
      assert.are.same({ x = 1, y = 1 }, dialog_scroll.selected)
      assert.are.equal(0, dialog_scroll:getScrolledOffset().y)

      for _ = 1, 20 do
        assert.is_true(dialog_scroll:onFocusMove({ 0, 1 }))
      end
      assert.are.same({ x = 1, y = 21 }, dialog_scroll.selected)
      assert.spy(scroll_spy).was_called()
      assert.is_true(dialog_scroll:getScrolledOffset().y > 0)

      -- Moving dialog vertically keeps onFocusMove relative to movable:getMovedDimen().y.
      local Geom = require("ui/geometry")
      local dialog_moved = ButtonDialog:new({
        buttons = many_rows,
      })
      dialog_moved.movable:setMovedOffset(Geom:new({ x = 0, y = 200 }))
      dialog_moved:paintTo(bb, 0, 0)
      local moved_spy = spy.on(dialog_moved.scroll_container, "scrollBy")
      assert.is_true(dialog_moved:onFocusMove({ 0, 1 }))
      local focus = dialog_moved:getFocusItem()
      local expected_offset = focus:getSize().y
        - dialog_moved.movable:getMovedDimen().y
        - dialog_moved.top_to_content_offset
      assert.spy(moved_spy).was_called_with(
        match.is_ref(dialog_moved.scroll_container),
        0,
        expected_offset,
        true
      )
    end)
  end)
end)
