local spy = require("luassert.spy")

describe("TextViewer", function()
  local TextViewer
  local UIManager
  local temp_file_small = "spec/unit/test_small.txt"
  local temp_file_large = "spec/unit/test_large.txt"

  setup(function()
    require("commonrequire")
    TextViewer = require("ui/widget/textviewer")
    UIManager = require("ui/uimanager")

    -- Create small file (10 bytes)
    local f = io.open(temp_file_small, "w")
    f:write("Small file")
    f:close()

    -- Create large file (> 400,000 bytes, e.g. 400,010 bytes)
    f = io.open(temp_file_large, "w")
    f:write(string.rep("A", 400010))
    f:close()
  end)

  teardown(function()
    os.remove(temp_file_small)
    os.remove(temp_file_large)
  end)

  it("opens small file directly", function()
    spy.on(UIManager, "show")

    TextViewer:openFile(temp_file_small)

    assert.spy(UIManager.show).was.called(1)
    local widget = UIManager.show.calls[1].refs[2]
    assert.is_not_nil(widget)
    assert.equal("Small file", widget.text)
    assert.equal(temp_file_small, widget.title)

    UIManager:close(widget)
    UIManager.show:revert()
  end)

  it("shows ConfirmBox for large file, and opens it after OK", function()
    spy.on(UIManager, "show")

    TextViewer:openFile(temp_file_large)

    -- Should show ConfirmBox first
    assert.spy(UIManager.show).was.called(1)
    local confirm_box = UIManager.show.calls[1].refs[2]
    assert.is_not_nil(confirm_box)

    -- We cannot easily check the class name, but we can check if it has ok_text and cancel_text
    assert.equal("Open", confirm_box.ok_text)

    -- Now trigger OK callback
    confirm_box.ok_callback()

    -- Should show TextViewer now (total 2 calls to UIManager.show)
    assert.spy(UIManager.show).was.called(2)
    local text_viewer = UIManager.show.calls[2].refs[2]
    assert.is_not_nil(text_viewer)
    assert.equal(temp_file_large, text_viewer.title)
    assert.equal(400010, #text_viewer.text)

    UIManager:close(confirm_box)
    UIManager:close(text_viewer)
    UIManager.show:revert()
  end)

  it(
    "should be placed above modal widgets in the UIManager window stack",
    function()
      local Widget = require("ui/widget/widget")
      local Geom = require("ui/geometry")
      local mock_modal = Widget:new({
        modal = true,
        dimen = Geom:new({ w = 100, h = 100 }),
      })
      local tv = TextViewer:new({ text = "test" })

      UIManager:show(mock_modal)
      UIManager:show(tv)

      local modal_idx, tv_idx
      for idx, win in ipairs(UIManager._window_stack) do
        if win.widget == mock_modal then
          modal_idx = idx
        elseif win.widget == tv then
          tv_idx = idx
        end
      end

      -- Clean up UIManager stack first
      UIManager:close(tv)
      UIManager:close(mock_modal)

      assert.is_true(
        tv_idx > modal_idx,
        "TextViewer should be above mock_modal in the stack"
      )
    end
  )

  it("handles gestures, search, menu, and text selection", function()
    local Geom = require("ui/geometry")
    local tv = TextViewer:new({
      text = "Line 1\nLine 2\nLine 3\nSearchTarget here\nLine 5",
      title = "Viewer Test",
    })

    UIManager:show(tv)
    UIManager:forceRepaint()

    -- Gestures
    tv:onTapClose(nil, { pos = Geom:new({ x = -100, y = -100 }) })
    tv:onSwipe(nil, { pos = tv.textw.dimen:copy(), direction = "west" })
    tv:onSwipe(nil, { pos = tv.textw.dimen:copy(), direction = "east" })
    tv:onMultiSwipe({})

    -- Forwarding
    tv:onHoldStartText(nil, { pos = tv.textw.dimen:copy() })
    tv:onHoldPanText(nil, { pos = tv.textw.dimen:copy() })
    tv:onHoldReleaseText(nil, { pos = tv.textw.dimen:copy() })
    tv:onForwardingTouch(nil, { pos = tv.textw.dimen:copy() })
    tv:onForwardingPan(nil, { pos = tv.textw.dimen:copy() })
    tv:onForwardingPanRelease(nil, { pos = tv.textw.dimen:copy() })

    -- Text Bold & Selection
    tv:setTextBold(1, 6)
    tv:handleTextSelection(nil, "Line", { 1, 4 }, { x = 50, y = 50 })

    -- Find Dialog & Search
    tv:findDialog()
    tv.search_value = "SearchTarget"
    tv:findCallback()

    -- Show Menu
    tv:onShowMenu()

    -- Register
    local mock_reg = {
      addAuxProvider = function(self, prov)
        if prov.enabled_func then
          prov.enabled_func("test.txt")
        end
      end,
      isTextFile = function()
        return true
      end,
    }
    tv:register(mock_reg)

    UIManager:close(tv)
  end)

  it("forwards arg to movable onHoldPanText", function()
    local tv = TextViewer:new({
      text = "Sample text",
      title = "Viewer Test",
    })
    local forwarded_arg, forwarded_ges
    tv.movable._touch_pre_pan_was_inside = true
    tv.movable.onMovableHoldPan = function(self, arg, ges)
      forwarded_arg = arg
      forwarded_ges = ges
      return true
    end

    local test_arg = { custom = "data" }
    local test_ges = { pos = { x = 10, y = 10 } }
    local res = tv:onHoldPanText(test_arg, test_ges)
    assert.is_true(res)
    assert.are.equal(test_arg, forwarded_arg)
    assert.are.equal(test_ges, forwarded_ges)
  end)

  it("does not duplicate default buttons on reinit", function()
    local custom_buttons = { { { text = "Custom", id = "custom" } } }
    local tv = TextViewer:new({
      text = "Sample text",
      title = "Viewer Test",
      buttons_table = custom_buttons,
      add_default_buttons = true,
    })
    local row_count = #tv.buttons_table
    tv:reinit()
    assert.are.equal(row_count, #tv.buttons_table)
  end)

  it("uses _refresh_mode partial without onShow or onClose setDirty overrides", function()
    local Geom = require("ui/geometry")
    local orig_schedule = UIManager.scheduleRefresh
    local set_dirty_spy = spy.on(UIManager, "setDirty")
    local scheduled = {}
    UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
      table.insert(scheduled, { mode = mode, region = region and region:copy() })
      return orig_schedule(self_uim, mode, region, dither)
    end

    local tv = TextViewer:new({
      text = "Partial refresh test",
      title = "Viewer",
      width = 300,
      height = 200,
    })
    finally(function()
      set_dirty_spy:revert()
      UIManager.scheduleRefresh = orig_schedule
      if UIManager:isWindowWidget(tv) then
        UIManager:close(tv)
      end
      UIManager:clearRenderStack()
    end)

    assert.are.equal("partial", tv:refreshMode())
    assert.is_nil(TextViewer.onShow)
    assert.is_nil(TextViewer.onClose)

    UIManager:clearRenderStack()
    tv.movable:setMovedOffset(Geom:new({ x = 0, y = -50 }))
    UIManager:show(tv)
    UIManager:forceRepaint()
    assert.spy(set_dirty_spy).was_not_called()
    assert.are.same("partial", scheduled[#scheduled].mode)
    assert.are.same(tv:dirtyRegion(), scheduled[#scheduled].region)

    scheduled = {}
    UIManager:close(tv)
    UIManager:_refreshScreen()
    assert.spy(set_dirty_spy).was_not_called()
    assert.are.same("partial", scheduled[#scheduled].mode)
    assert.are.same(tv:dirtyRegion(), scheduled[#scheduled].region)
  end)

  it("ignores corrupted non-table textviewer_text_types setting", function()
    local logger = require("logger")
    local warn_stub = stub(logger, "warn")
    local tv
    finally(function()
      if tv then
        UIManager:close(tv)
      end
      warn_stub:revert()
      G_reader_settings:delete("textviewer_text_types")
    end)

    G_reader_settings:save("textviewer_text_types", 123)
    assert.has_no.errors(function()
      tv = TextViewer:new({
        text = "Sample text",
        title = "Corrupt text types",
      })
    end)
    assert.is_false(tv.monospace_font)
    assert.are.equal(20, tv.text_font_size)
    assert.stub(warn_stub).was_called(1)
  end)
end)
