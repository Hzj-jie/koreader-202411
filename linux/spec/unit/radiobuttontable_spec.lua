describe("RadioButtonTable", function()
  local RadioButtonTable
  local Device

  setup(function()
    require("commonrequire")
    RadioButtonTable = require("ui/widget/radiobuttontable")
    Device = require("device")
  end)

  it(
    "should initialize with default buttons and select first button",
    function()
      local selected_entry = nil
      local table_widget = RadioButtonTable:new({
        width = 300,
        radio_buttons = {
          {
            { text = "Option A", provider = "a" },
            { text = "Option B", provider = "b" },
          },
        },
        button_select_callback = function(entry)
          selected_entry = entry
        end,
      })

      assert.truthy(table_widget.checked_button)
      assert.are.equal("Option A", table_widget.checked_button.text)

      -- Click second button
      local btn2 = table_widget.radio_buttons_layout[1][2]
      btn2.callback()

      assert.are.equal(btn2, table_widget.checked_button)
      assert.truthy(selected_entry)
      assert.are.equal("b", selected_entry.provider)

      -- Clicking already checked button does nothing
      btn2.callback()
      assert.are.equal(btn2, table_widget.checked_button)
    end
  )

  it("should support zero_sep = true", function()
    local table_widget = RadioButtonTable:new({
      width = 300,
      zero_sep = true,
      radio_buttons = {
        {
          { text = "One", checked = true },
          { text = "Two" },
        },
      },
    })

    assert.truthy(table_widget.container)
    assert.are.equal("One", table_widget.checked_button.text)
  end)

  it("should support multiple rows of radio buttons", function()
    local table_widget = RadioButtonTable:new({
      width = 400,
      radio_buttons = {
        { { text = "Row 1, Col 1" }, { text = "Row 1, Col 2" } },
        { { text = "Row 2, Col 1" }, { text = "Row 2, Col 2" } },
      },
    })

    assert.are.equal(2, #table_widget.radio_buttons_layout)
    assert.are.equal(2, #table_widget.radio_buttons_layout[1])
    assert.are.equal(2, #table_widget.radio_buttons_layout[2])
  end)

  it("should add horizontal separators", function()
    local table_widget = RadioButtonTable:new({
      width = 300,
      radio_buttons = {
        { { text = "Only Option" } },
      },
    })

    local initial_count = #table_widget.container
    table_widget:addHorizontalSep(true, true, true, true)
    assert.is_true(#table_widget.container > initial_count)
  end)

  it(
    "builds contiguous step_scroll_grid and skips dirty repaint on off-screen previous selection",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Geom = require("ui/geometry")
      local Size = require("ui/size")
      local ScrollableContainer =
        require("ui/widget/container/scrollablecontainer")
      local UIManager = require("ui/uimanager")

      for _, zero_sep in ipairs({ false, true }) do
        local rows = {}
        for i = 1, 6 do
          table.insert(rows, { { text = "Item " .. i, provider = "p" .. i } })
        end
        local tbl = RadioButtonTable:new({
          width = 300,
          zero_sep = zero_sep,
          radio_buttons = rows,
        })
        local grid = tbl:getStepScrollGrid()
        local leading_h = (zero_sep and tbl.sep_width or 0)
          + Size.span.vertical_default
        assert.are.equal(6, #grid)
        assert.are.equal(0, grid[1].top)
        assert.is_true(grid[1].content_top > 0)
        assert.are.equal(leading_h, grid[1].content_top)
        assert.are.equal(tbl:getSize().h - 1, grid[#grid].bottom)
        assert.is_true(grid[#grid].content_bottom < grid[#grid].bottom)
        assert.are.equal(
          grid[#grid].bottom - Size.span.vertical_default,
          grid[#grid].content_bottom
        )
        for i = 1, #grid do
          assert.are.equal(i, grid[i].row_num)
          local row_h = tbl.radio_buttons_layout[i][1]:getSize().h
          assert.are.equal(row_h, grid[i].content_bottom - grid[i].content_top + 1)
          if i > 1 then
            assert.are.equal(grid[i - 1].bottom + 1, grid[i].top)
          end
        end
      end

      local many = {}
      for i = 1, 15 do
        table.insert(many, { { text = "Lang " .. i, provider = "l" .. i } })
      end
      local rbt = RadioButtonTable:new({
        width = 300,
        radio_buttons = many,
      })
      local scroller = ScrollableContainer:new({
        dimen = Geom:new({ w = 320, h = 150 }),
        hide_truncated_grid_items = true,
        step_scroll_grid = rbt:getStepScrollGrid(),
        rbt,
      })
      rbt.scroll_container = scroller
      local orig_setDirty
      local bb = Blitbuffer.new(320, 400)
      UIManager:show(scroller)
      finally(function()
        if orig_setDirty then
          UIManager.setDirty = orig_setDirty
        end
        UIManager:close(scroller)
        bb:free()
        scroller:onClose()
      end)
      scroller:paintTo(bb, 0, 100)
      -- Scroll to bottom so row 1 (checked_button) is off-screen above viewport.
      scroller:scrollToRatio(nil, 1.0)
      scroller:paintTo(bb, 0, 100)

      local dirty_targets = {}
      orig_setDirty = UIManager.setDirty
      UIManager.setDirty = function(_, w)
        table.insert(dirty_targets, w)
      end

      local last_btn = rbt.radio_buttons_layout[15][1]
      last_btn.callback()
      assert.are.equal(1, #dirty_targets)
      assert.are.equal(last_btn, dirty_targets[1])
    end
  )
end)
