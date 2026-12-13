describe("DoubleSpinWidget", function()
  local DoubleSpinWidget
  local UIManager
  local Geom
  local Device

  local orig_setDirty
  local orig_show
  local orig_close

  setup(function()
    require("commonrequire")
    DoubleSpinWidget = require("ui/widget/doublespinwidget")
    UIManager = require("ui/uimanager")
    Geom = require("ui/geometry")
    Device = require("device")

    orig_setDirty = UIManager.setDirty
    orig_show = UIManager.show
    orig_close = UIManager.close
  end)

  before_each(function()
    UIManager.setDirty = function() end
    UIManager.show = function() end
    UIManager.close = function(_, widget)
      if widget and widget.onClose then
        widget:onClose()
      end
    end
  end)

  after_each(function()
    UIManager.setDirty = orig_setDirty
    UIManager.show = orig_show
    UIManager.close = orig_close
  end)

  describe("initialization and sizing", function()
    it("should instantiate with default settings", function()
      local dspin = DoubleSpinWidget:new({
        title_text = "Margins",
        left_value = 5,
        right_value = 10,
      })

      assert.are.equal("Margins", dspin.title_text)
      assert.are.equal(5, dspin.left_value)
      assert.are.equal(10, dspin.right_value)
      assert.truthy(dspin.width)
      assert.truthy(dspin.key_events.Exit)
      if Device:isTouchDevice() then
        assert.truthy(dspin.ges_events.TapClose)
      end
      assert.is_false(dspin:hasMoved())
    end)

    it("should handle custom unit and precision", function()
      local dspin = DoubleSpinWidget:new({
        title_text = "Angles",
        left_value = 45,
        right_value = 90,
        unit = "°",
      })

      assert.are.equal("%1d", dspin.left_precision)
      assert.are.equal("%1d", dspin.right_precision)
      assert.are.equal("°", dspin.unit)
    end)

    it("should handle is_range and default buttons formatting", function()
      local dspin_range = DoubleSpinWidget:new({
        title_text = "Page Range",
        left_value = 1,
        right_value = 10,
        left_default = 1,
        right_default = 100,
        is_range = true,
        unit = "p",
      })

      local btn_table = dspin_range.widget_frame[1][3][1]
      local default_btn = btn_table.buttons[1][1]
      assert.truthy(default_btn)
      default_btn.callback()

      -- Custom default_text
      local dspin_custom = DoubleSpinWidget:new({
        title_text = "Custom Defaults",
        left_default = 2,
        right_default = 4,
        default_text = "Reset to 2/4",
      })
      local default_custom_btn =
        dspin_custom.widget_frame[1][3][1].buttons[1][1]
      assert.are.equal("Reset to 2/4", default_custom_btn.text)
      default_custom_btn.callback()
    end)
  end)

  describe("buttons and callbacks", function()
    it("should handle extra button callback", function()
      local extra_left, extra_right = nil, nil

      local dspin = DoubleSpinWidget:new({
        title_text = "Extra Button",
        left_value = 10,
        right_value = 20,
        extra_text = "Swap",
        extra_callback = function(left, right)
          extra_left = left
          extra_right = right
        end,
        keep_shown_on_apply = true,
      })

      local btn_table = dspin.widget_frame[1][3][1]
      local extra_btn = btn_table.buttons[1][1]
      assert.are.equal("Swap", extra_btn.text)

      extra_btn.callback()
      assert.are.equal(10, extra_left)
      assert.are.equal(20, extra_right)
    end)

    it("should handle apply and cancel callbacks", function()
      local applied_left, applied_right = nil, nil
      local cancelled = false
      local closed = false

      local dspin = DoubleSpinWidget:new({
        title_text = "Apply/Cancel",
        left_value = 3,
        right_value = 7,
        callback = function(l, r)
          applied_left = l
          applied_right = r
        end,
        cancel_callback = function()
          cancelled = true
        end,
        close_callback = function()
          closed = true
        end,
      })

      -- Value changed -> Apply button enabled
      dspin:update(4, 8)
      local btn_table = dspin.widget_frame[1][3][1]
      local cancel_btn = btn_table.buttons[1][1]
      local apply_btn = btn_table.buttons[1][2]

      assert.is_true(apply_btn.enabled)
      apply_btn.callback()
      assert.are.equal(4, applied_left)
      assert.are.equal(8, applied_right)
      assert.is_true(closed)

      -- Cancel callback
      cancel_btn.callback()
      assert.is_true(cancelled)
    end)

    it("should support ok_always_enabled and keep_shown_on_apply", function()
      local dspin = DoubleSpinWidget:new({
        title_text = "Always Enabled",
        left_value = 5,
        right_value = 5,
        ok_always_enabled = true,
        keep_shown_on_apply = true,
        callback = function() end,
      })

      local btn_table = dspin.widget_frame[1][3][1]
      local apply_btn = btn_table.buttons[1][2]
      assert.is_true(apply_btn.enabled)

      apply_btn.callback()
      assert.are.equal(5, dspin.left_value)
    end)
  end)

  describe("lifecycle and movable state", function()
    it("should preserve movable offset and alpha across updates", function()
      local dspin = DoubleSpinWidget:new({
        title_text = "Movable",
        left_value = 1,
        right_value = 2,
      })

      dspin.movable.alpha = 0.75
      dspin.movable:setMovedOffset(Geom:new({ x = 15, y = 25 }))
      assert.is_true(dspin:hasMoved())

      dspin:update(3, 4)
      assert.are.equal(0.75, dspin.movable.alpha)
      local offset = dspin.movable:getMovedOffset()
      assert.are.equal(15, offset.x)
      assert.are.equal(25, offset.y)
    end)

    it("should update via scheduleRepaint and handle onTapClose", function()
      local Blitbuffer = require("ffi/blitbuffer")
      local bb = Blitbuffer.new(600, 800)
      local set_dirty_calls = 0
      UIManager.setDirty = function()
        set_dirty_calls = set_dirty_calls + 1
      end
      local closed = false
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager._window_stack = {}
        UIManager._dirty = {}
        bb:free()
      end)

      local dspin = DoubleSpinWidget:new({
        title_text = "Lifecycle",
        left_value = 1,
        right_value = 2,
      })

      assert.is_nil(DoubleSpinWidget.onShow)
      assert.is_nil(DoubleSpinWidget.onClose)

      table.insert(UIManager._window_stack, { x = 0, y = 0, widget = dspin })
      UIManager._dirty = {}
      dspin:update(3, 4)
      assert.are.equal(0, set_dirty_calls)
      assert.is_true(UIManager._dirty[dspin])
      UIManager._dirty = {}
      UIManager._window_stack = {}

      dspin:paintTo(bb, 0, 0)
      local moved = dspin.movable:getMovedDimen()
      assert.are.same(dspin[1]:getSize(), dspin:getSize())
      assert.are.same(moved, dspin:dirtyRegion())

      local inside_ev = {
        pos = Geom:new({
          x = moved.x + math.floor(moved.w / 2),
          y = moved.y + math.floor(moved.h / 2),
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(dspin:onTapClose(nil, inside_ev))
      assert.is_false(closed)

      local outside_ev = { pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 }) }
      assert.is_true(outside_ev.pos:notIntersectWith(moved))
      assert.is_true(dspin:onTapClose(nil, outside_ev))
      assert.is_true(closed)
    end)

    it(
      "does not orphan pickers in _dirty or double-rebuild on Default values",
      function()
        local logger = require("logger")
        local orig_warn = logger.warn
        local warnings = {}
        logger.warn = function(...)
          table.insert(warnings, table.concat({ ... }, " "))
          return orig_warn(...)
        end
        UIManager.setDirty = orig_setDirty
        UIManager.show = orig_show
        UIManager.close = orig_close
        local dspin
        local orig_update
        finally(function()
          logger.warn = orig_warn
          if dspin and orig_update then
            dspin.update = orig_update
          end
          if dspin and UIManager:isWindowWidget(dspin) then
            orig_close(UIManager, dspin)
          end
          UIManager._window_stack = {}
          UIManager._dirty = {}
          UIManager._task_queue = {}
        end)

        dspin = DoubleSpinWidget:new({
          title_text = "Margins",
          left_value = 3,
          right_value = 7,
          left_default = 5,
          right_default = 10,
        })
        local update_calls = 0
        orig_update = dspin.update
        dspin.update = function(self_d, ...)
          update_calls = update_calls + 1
          return orig_update(self_d, ...)
        end

        UIManager:show(dspin)
        UIManager:forceRepaint()

        local widget_group = dspin.widget_frame[1][2][1]
        local left_picker = widget_group[1][1][2]
        update_calls = 0
        left_picker.frame[1][1][1].callback()
        assert.are.equal(1, update_calls)
        assert.is_nil(UIManager._dirty[left_picker])
        assert.is_true(UIManager._dirty[dspin])
        UIManager:forceRepaint()

        widget_group = dspin.widget_frame[1][2][1]
        local cur_left = widget_group[1][1][2]
        local cur_right = widget_group[3][1][2]
        update_calls = 0
        dspin.widget_frame[1][3][1].buttons[1][1].callback()
        assert.are.equal(1, update_calls)
        assert.is_nil(UIManager._dirty[cur_left])
        assert.is_nil(UIManager._dirty[cur_right])
        assert.is_true(UIManager._dirty[dspin])
        UIManager:forceRepaint()

        local new_group = dspin.widget_frame[1][2][1]
        assert.are.equal(5, new_group[1][1][2]:getValue())
        assert.are.equal(10, new_group[3][1][2]:getValue())
        assert.are.same({}, warnings)
      end
    )
  end)
end)
