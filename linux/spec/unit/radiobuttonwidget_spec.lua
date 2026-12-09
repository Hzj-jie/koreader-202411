describe("RadioButtonWidget", function()
  local RadioButtonWidget
  local UIManager
  local Geom
  local Device

  local orig_setDirty
  local orig_show
  local orig_close

  setup(function()
    require("commonrequire")
    RadioButtonWidget = require("ui/widget/radiobuttonwidget")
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

  describe("initialization and default indicators", function()
    it(
      "should instantiate with default settings and default_provider star",
      function()
        local buttons = {
          { { text = "Option 1", provider = "opt1" } },
          { { text = "Option 2", provider = "opt2", checked = true } },
        }

        local widget = RadioButtonWidget:new({
          title_text = "Select Option",
          radio_buttons = buttons,
          default_provider = "opt1",
        })

        assert.are.equal("Select Option", widget.title_text)
        assert.truthy(widget.width)
        assert.truthy(widget.key_events.Exit)
        assert.truthy(widget.ges_events.TapClose)

        local row, col = widget:getButtonIndex("opt2")
        assert.are.equal(2, row)
        assert.are.equal(1, col)
        assert.is_false(widget:hasMoved())
      end
    )
  end)

  describe("buttons and callbacks", function()
    it(
      "should execute ok_callback with selected provider and indices",
      function()
        local result_radio = nil
        local closed = false

        local buttons = {
          { { text = "Option A", provider = "a" } },
          { { text = "Option B", provider = "b", checked = true } },
        }

        local widget = RadioButtonWidget:new({
          title_text = "Radio Test",
          radio_buttons = buttons,
          callback = function(self)
            result_radio = self
          end,
          close_callback = function()
            closed = true
          end,
        })

        local btn_table = widget.widget_frame[1][3][1]
        local ok_btn = btn_table.buttons[1][2]
        ok_btn.callback()

        assert.truthy(result_radio)
        assert.are.equal("b", result_radio.provider)
        assert.are.equal(2, result_radio.row)
        assert.are.equal(1, result_radio.col)
        assert.is_true(closed)
      end
    )

    it("should execute extra button callback and cancel callback", function()
      local extra_called = false
      local cancelled = false

      local buttons = {
        { { text = "Choice", provider = "c" } },
      }

      local widget = RadioButtonWidget:new({
        title_text = "Extra Button Test",
        radio_buttons = buttons,
        extra_text = "Custom Action",
        extra_callback = function(self)
          extra_called = true
        end,
        cancel_callback = function()
          cancelled = true
        end,
        keep_shown_on_apply = true,
      })

      local btn_table = widget.widget_frame[1][3][1]
      local cancel_btn = btn_table.buttons[1][1]
      local extra_btn = btn_table.buttons[2][1]

      extra_btn.callback()
      assert.is_true(extra_called)

      cancel_btn.callback()
      assert.is_true(cancelled)
    end)
  end)

  describe("lifecycle and tap close", function()
    it("uses _refresh_mode and onClose reset instead of onShow setDirty", function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Device = require("device")
      local Screen = Device.screen
      local bb = Blitbuffer.new(600, 800)
      local set_dirty_calls = 0
      UIManager.setDirty = function()
        set_dirty_calls = set_dirty_calls + 1
      end
      local closed = false
      UIManager.close = function()
        closed = true
      end
      local orig_is_color = Screen.isColorEnabled
      local orig_kaleido = Device.hasKaleidoWfm
      finally(function()
        Screen.isColorEnabled = orig_is_color
        Device.hasKaleidoWfm = orig_kaleido
        UIManager._window_stack = {}
        bb:free()
      end)

      assert.is_nil(RadioButtonWidget.onShow)

      local buttons = { { { text = "Choice", provider = "c" } } }
      local widget = RadioButtonWidget:new({
        title_text = "Lifecycle Test",
        radio_buttons = buttons,
      })
      assert.are.equal(0, set_dirty_calls)
      assert.are.equal("ui", widget:refreshMode())

      Screen.isColorEnabled = function()
        return true
      end
      Device.hasKaleidoWfm = function()
        return true
      end
      local color_widget = RadioButtonWidget:new({
        title_text = "Color Test",
        radio_buttons = buttons,
        colorful = true,
      })
      assert.are.equal("full", color_widget:refreshMode())
      color_widget:onClose()
      assert.are.equal("ui", color_widget:refreshMode())

      widget:paintTo(bb, 0, 0)
      local moved = widget.movable:getMovedDimen()
      assert.are.same(widget[1]:getSize(), widget:getSize())
      assert.are.same(moved, widget:dirtyRegion())

      local inside_ev = {
        pos = Geom:new({
          x = moved.x + math.floor(moved.w / 2),
          y = moved.y + math.floor(moved.h / 2),
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(widget:onTapClose(nil, inside_ev))
      assert.is_false(closed)

      local outside_ev = { pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 }) }
      assert.is_true(outside_ev.pos:notIntersectWith(moved))
      assert.is_true(widget:onTapClose(nil, outside_ev))
      assert.is_true(closed)
    end)
  end)
end)

describe("RadioButtonWidget real UIManager warnings", function()
  local RadioButtonWidget, UIManager, logger

  setup(function()
    require("commonrequire")
    RadioButtonWidget = require("ui/widget/radiobuttonwidget")
    UIManager = require("ui/uimanager")
    logger = require("logger")
  end)

  after_each(function()
    UIManager:quit()
  end)

  it("does not emit FixMe Unknown widget before show", function()
    local orig_warn = logger.warn
    local unknown_warnings = {}
    logger.warn = function(...)
      local msg = table.concat({ ... }, " ")
      if msg:find("FixMe: Unknown widget", 1, true) then
        table.insert(unknown_warnings, msg)
      end
    end
    finally(function()
      logger.warn = orig_warn
    end)

    local widget = RadioButtonWidget:new({
      title_text = "Real UIManager Test",
      radio_buttons = {
        { { text = "Option 1", provider = "opt1", checked = true } },
      },
    })
    UIManager:show(widget)
    assert.are.same({}, unknown_warnings)

    UIManager._dirty = {}
    widget:update()
    assert.is_true(UIManager._dirty[widget])
    assert.are.same({}, unknown_warnings)
  end)
end)
