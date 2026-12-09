describe("OpenWithDialog widget", function()
  local OpenWithDialog
  local UIManager

  setup(function()
    require("commonrequire")
    OpenWithDialog = require("ui/widget/openwithdialog")
    UIManager = require("ui/uimanager")
  end)

  it(
    "should initialize open with dialog and update check buttons on radio selection",
    function()
      local dialog = OpenWithDialog:new({
        title = "Open with...",
        file = "sample.pdf",
        radio_buttons = {
          {
            {
              text = "Engine 1 (All enabled)",
              provider = { disable_file = false, disable_type = false },
            },
            {
              text = "Engine 2 (Disabled options)",
              provider = { disable_file = true, disable_type = true },
            },
          },
        },
      })

      assert.is_table(dialog)
      assert.truthy(dialog._check_file_button)
      assert.truthy(dialog._check_global_button)
      assert.is_true(dialog._check_file_button.enabled)
      assert.is_true(dialog._check_global_button.enabled)

      -- Trigger select of Engine 2 (which has disable_file = true, disable_type = true)
      local btn2 = {
        provider = { disable_file = true, disable_type = true },
      }
      dialog.radio_button_table.button_select_callback(btn2)
      assert.is_false(dialog._check_file_button.enabled)
      assert.is_false(dialog._check_global_button.enabled)

      -- Trigger select of Engine 1 (re-enables)
      local btn1 = {
        provider = { disable_file = false, disable_type = false },
      }
      dialog.radio_button_table.button_select_callback(btn1)
      assert.is_true(dialog._check_file_button.enabled)
      assert.is_true(dialog._check_global_button.enabled)
    end
  )

  it("refreshes dialog bounds on close via UIManager without manual setDirty", function()
    local Geom = require("ui/geometry")
    local orig_schedule = UIManager.scheduleRefresh
    local orig_setDirty = UIManager.setDirty
    local set_dirty_calls = 0
    local scheduled = {}
    UIManager.setDirty = function(self_uim, ...)
      set_dirty_calls = set_dirty_calls + 1
      return orig_setDirty(self_uim, ...)
    end
    UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
      table.insert(scheduled, { mode = mode, region = region and region:copy() })
      return orig_schedule(self_uim, mode, region, dither)
    end

    local dialog = OpenWithDialog:new({
      file = "sample.pdf",
      radio_buttons = {
        {
          {
            text = "Engine 1",
            provider = { disable_file = false, disable_type = false },
          },
        },
      },
    })
    finally(function()
      UIManager.setDirty = orig_setDirty
      UIManager.scheduleRefresh = orig_schedule
      if UIManager:isWindowWidget(dialog) then
        UIManager:close(dialog)
      end
      UIManager:clearRenderStack()
    end)

    assert.are.equal(require("ui/widget/inputdialog").onClose, OpenWithDialog.onClose)

    UIManager:clearRenderStack()
    dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -60 }))
    UIManager:show(dialog)
    UIManager:forceRepaint()

    scheduled = {}
    set_dirty_calls = 0
    UIManager:close(dialog)
    UIManager:_refreshScreen()
    assert.are.equal(0, set_dirty_calls)
    assert.are.same("ui", scheduled[#scheduled].mode)
    assert.are.same(dialog:dirtyRegion(), scheduled[#scheduled].region)
  end)
end)
