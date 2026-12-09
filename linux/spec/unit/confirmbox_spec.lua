describe("ConfirmBox", function()
  local ConfirmBox
  local UIManager
  local Geom
  local Device

  local orig_setDirty
  local orig_show
  local orig_close
  local orig_scheduleIn
  local orig_unschedule

  setup(function()
    require("commonrequire")
    ConfirmBox = require("ui/widget/confirmbox")
    UIManager = require("ui/uimanager")
    Geom = require("ui/geometry")
    Device = require("device")

    orig_setDirty = UIManager.setDirty
    orig_show = UIManager.show
    orig_close = UIManager.close
    orig_scheduleIn = UIManager.scheduleIn
    orig_unschedule = UIManager.unschedule
  end)

  before_each(function()
    UIManager.setDirty = function() end
    UIManager.show = function() end
    UIManager.close = function() end
    UIManager.scheduleIn = function(_, delay, fn)
      if fn then
        fn()
      end
    end
    UIManager.unschedule = function() end
  end)

  after_each(function()
    UIManager.setDirty = orig_setDirty
    UIManager.show = orig_show
    UIManager.close = orig_close
    UIManager.scheduleIn = orig_scheduleIn
    UIManager.unschedule = orig_unschedule
  end)

  describe("initialization and structure", function()
    it("should instantiate with default settings", function()
      local box = ConfirmBox:new({
        text = "Are you sure?",
      })

      assert.are.equal("Are you sure?", box.text)
      assert.is_true(box.modal)
      assert.is_true(box.dismissable)
      assert.truthy(box.key_events.Exit)
      if Device:isTouchDevice() then
        assert.truthy(box.ges_events.TapClose)
      end
      assert.truthy(box.movable)
    end)

    it("should handle non-dismissable configuration", function()
      local box = ConfirmBox:new({
        text = "Required confirmation",
        dismissable = false,
      })

      assert.is_false(box.dismissable)
      assert.is_nil(box.key_events.Exit)
      assert.is_nil(box.ges_events.TapClose)
    end)

    it("should handle no_ok_button configuration", function()
      local box = ConfirmBox:new({
        text = "Alert message",
        no_ok_button = true,
      })

      local btn_table = box[1][1][1][1][3]
      assert.are.equal(1, #btn_table.buttons[1])
      assert.are.equal(box.cancel_text, btn_table.buttons[1][1].text)
    end)

    it(
      "supports optional width while preserving default width when nil",
      function()
        local Font = require("ui/font")
        local Size = require("ui/size")
        local Screen = Device.screen

        local default_box = ConfirmBox:new({
          text = "Default width",
        })
        assert.are.equal(
          math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
          default_box:getAddedWidgetAvailableWidth()
        )

        local custom_w = Screen:getWidth() - 2 * Size.margin.default
        local wide_box = ConfirmBox:new({
          text = "Wide dialog message",
          width = custom_w + 0.8,
        })
        assert.are.equal(
          math.floor(custom_w + 0.8),
          wide_box.movable[1]:getSize().w
        )
        assert.is_true(
          wide_box:getAddedWidgetAvailableWidth()
            > default_box:getAddedWidgetAvailableWidth()
        )

        -- Re-init when shrinking oversized text height preserves caller width.
        local tall_box = ConfirmBox:new({
          text = string.rep("Long repeated line.\n", 80),
          width = custom_w,
        })
        assert.is_true(
          tall_box.face.orig_size < Font:getFace("infofont").orig_size
        )
        assert.are.equal(math.floor(custom_w), tall_box.movable[1]:getSize().w)

        assert.has_error(function()
          ConfirmBox:new({
            text = "Too narrow",
            width = 10,
          })
        end)
      end
    )
  end)

  describe("button callbacks and other_buttons", function()
    it("should execute ok_callback and close dialog", function()
      local ok_called = false
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end

      local box = ConfirmBox:new({
        text = "Proceed?",
        ok_callback = function()
          ok_called = true
        end,
      })

      local btn_table = box[1][1][1][1][3]
      local ok_btn = btn_table.buttons[1][2]
      ok_btn.callback()

      assert.is_true(ok_called)
      assert.is_true(closed)
    end)

    it("should execute cancel_callback and close dialog", function()
      local cancel_called = false
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end

      local box = ConfirmBox:new({
        text = "Cancel test",
        cancel_callback = function()
          cancel_called = true
        end,
      })

      local btn_table = box[1][1][1][1][3]
      local cancel_btn = btn_table.buttons[1][1]
      cancel_btn.callback()

      assert.is_true(cancel_called)
      assert.is_true(closed)
    end)

    it("should handle keep_dialog_open = true", function()
      local ok_called = false
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end

      local box = ConfirmBox:new({
        text = "Keep open",
        keep_dialog_open = true,
        ok_callback = function()
          ok_called = true
        end,
      })

      local btn_table = box[1][1][1][1][3]
      local ok_btn = btn_table.buttons[1][2]
      ok_btn.callback()

      assert.is_true(ok_called)
      assert.is_false(closed)
    end)

    it(
      "should support other_buttons rows placed before or after default buttons",
      function()
        local other1_called = false
        local other2_called = false

        -- other_buttons_first = false
        local box_after = ConfirmBox:new({
          text = "Other buttons after",
          other_buttons = {
            {
              {
                text = "Custom 1",
                callback = function()
                  other1_called = true
                end,
              },
            },
          },
        })
        local btn_table_after = box_after[1][1][1][1][3]
        assert.are.equal(2, #btn_table_after.buttons)
        btn_table_after.buttons[2][1].callback()
        assert.is_true(other1_called)

        -- other_buttons_first = true
        local box_before = ConfirmBox:new({
          text = "Other buttons before",
          other_buttons_first = true,
          other_buttons = {
            {
              {
                text = "Custom 2",
                callback = function()
                  other2_called = true
                end,
              },
            },
          },
        })
        local btn_table_before = box_before[1][1][1][1][3]
        assert.are.equal(2, #btn_table_before.buttons)
        btn_table_before.buttons[1][1].callback()
        assert.is_true(other2_called)
      end
    )
  end)

  describe("widget extension and lifecycle", function()
    it("should add custom widgets with addWidget", function()
      local TextWidget = require("ui/widget/textwidget")
      local custom_widget = TextWidget:new({ text = "Extra info row" })

      local box = ConfirmBox:new({
        text = "Base text",
      })

      box:addWidget(custom_widget)
      assert.truthy(box._added_widgets)
      assert.are.equal(1, #box._added_widgets)
      assert.truthy(box:getAddedWidgetAvailableWidth())
    end)

    it("should handle onShow and onClose with timeouts", function()
      local scheduled_fn = nil
      UIManager.scheduleIn = function(_, delay, fn)
        scheduled_fn = fn
      end

      local box = ConfirmBox:new({
        text = "Timeout box",
        timeout = 3,
      })

      local set_dirty_calls = 0
      UIManager.setDirty = function()
        set_dirty_calls = set_dirty_calls + 1
      end
      box:onShow()
      assert.truthy(box._timeout_func)
      assert.are.equal(0, set_dirty_calls)

      box:onClose()
      assert.is_nil(box._timeout_func)
      assert.are.equal(0, set_dirty_calls)
    end)

    it("should handle onExit and onTapClose", function()
      local Blitbuffer = require("ffi/blitbuffer")
      local bb = Blitbuffer.new(600, 800)
      local cancel_called = false
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end
      finally(function()
        bb:free()
      end)

      local box = ConfirmBox:new({
        text = "Tap test",
        cancel_callback = function()
          cancel_called = true
        end,
      })

      box:paintTo(bb, 0, 0)
      local moved = box.movable:getMovedDimen()
      assert.are.same(box[1]:getSize(), box:getSize())
      assert.are.same(moved, box:dirtyRegion())

      -- Tap inside
      local inside_ev = {
        pos = Geom:new({
          x = moved.x + math.floor(moved.w / 2),
          y = moved.y + math.floor(moved.h / 2),
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(box:onTapClose(nil, inside_ev))
      assert.is_false(closed)

      -- Tap outside
      local outside_ev = { pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 }) }
      assert.is_true(outside_ev.pos:notIntersectWith(moved))
      assert.is_true(box:onTapClose(nil, outside_ev))
      assert.is_true(closed)
      assert.is_true(cancel_called)
    end)
  end)
end)

describe("ConfirmBox multiple instances", function()
  local ConfirmBox, UIManager
  local open_boxes

  setup(function()
    require("commonrequire")
    ConfirmBox = require("ui/widget/confirmbox")
    UIManager = require("ui/uimanager")
  end)

  before_each(function()
    open_boxes = {}
  end)

  after_each(function()
    for _, box in ipairs(open_boxes) do
      if UIManager:isWindowWidget(box) then
        UIManager:close(box)
      end
    end
  end)

  it("allows multiple ConfirmBoxes shown at once", function()
    local a = ConfirmBox:new({ text = "first" })
    local b = ConfirmBox:new({ text = "second" })
    table.insert(open_boxes, a)
    table.insert(open_boxes, b)

    UIManager:show(a)
    UIManager:show(b)

    assert.is_true(UIManager:isWindowWidget(a))
    assert.is_true(UIManager:isWindowWidget(b))

    UIManager:close(b)
    UIManager:close(a)
    assert.is_false(UIManager:isWindowWidget(a))
    assert.is_false(UIManager:isWindowWidget(b))
  end)

  it(
    "allows showing a ConfirmBox from another ConfirmBox ok_callback",
    function()
      local inner
      local outer = ConfirmBox:new({
        text = "outer",
        ok_callback = function()
          inner = ConfirmBox:new({ text = "inner" })
          table.insert(open_boxes, inner)
          UIManager:show(inner)
        end,
      })
      table.insert(open_boxes, outer)

      UIManager:show(outer)
      assert.is_true(UIManager:isWindowWidget(outer))

      local btn_table = outer[1][1][1][1][3]
      local ok_btn = btn_table.buttons[1][2]
      ok_btn.callback()

      assert.truthy(inner)
      assert.is_true(UIManager:isWindowWidget(inner))
      assert.is_false(UIManager:isWindowWidget(outer))

      UIManager:close(inner)
      assert.is_false(UIManager:isWindowWidget(inner))
    end
  )

  it(
    "closes ConfirmBox before running ok, cancel, other_buttons, and onExit callbacks",
    function()
      local logger = require("logger")
      local warn_spy = spy.on(logger, "warn")
      finally(function()
        warn_spy:revert()
      end)

      local function assert_closed_before(trigger_name, opts, trigger_fn, expect_open)
        local shown_inside
        local orig_cb = opts[trigger_name]
        opts[trigger_name] = function(...)
          shown_inside = UIManager:isWindowWidget(opts._box)
          if orig_cb then
            orig_cb(...)
          end
        end
        local box = ConfirmBox:new(opts)
        opts._box = box
        table.insert(open_boxes, box)
        UIManager:show(box)
        trigger_fn(box)
        assert.is_equal(expect_open, shown_inside)
        assert.is_equal(expect_open, UIManager:isWindowWidget(box))
        if expect_open then
          UIManager:close(box)
        end
      end

      assert_closed_before("ok_callback", { text = "ok" }, function(box)
        box[1][1][1][1][3].buttons[1][2].callback()
      end, false)

      assert_closed_before("cancel_callback", { text = "cancel" }, function(box)
        box[1][1][1][1][3].buttons[1][1].callback()
      end, false)

      local extra_cb = spy.new(function() end)
      local box_extra = ConfirmBox:new({
        text = "extra",
        other_buttons = {
          {
            {
              text = "Extra",
              callback = function()
                assert.is_false(
                  UIManager:isWindowWidget(open_boxes[#open_boxes])
                )
                extra_cb()
              end,
            },
          },
        },
      })
      table.insert(open_boxes, box_extra)
      UIManager:show(box_extra)
      box_extra[1][1][1][1][3].buttons[2][1].callback()
      assert.spy(extra_cb).was_called(1)
      assert.is_false(UIManager:isWindowWidget(box_extra))

      assert_closed_before("cancel_callback", { text = "exit" }, function(box)
        box:onExit()
      end, false)

      -- keep_dialog_open preserves window across ok and other_buttons callbacks
      assert_closed_before("ok_callback", {
        text = "keep ok",
        keep_dialog_open = true,
      }, function(box)
        box[1][1][1][1][3].buttons[1][2].callback()
      end, true)

      local keep_extra = ConfirmBox:new({
        text = "keep extra",
        keep_dialog_open = true,
        other_buttons = {
          {
            {
              text = "Keep Extra",
              callback = function()
                assert.is_true(
                  UIManager:isWindowWidget(open_boxes[#open_boxes])
                )
              end,
            },
          },
        },
      })
      table.insert(open_boxes, keep_extra)
      UIManager:show(keep_extra)
      keep_extra[1][1][1][1][3].buttons[2][1].callback()
      assert.is_true(UIManager:isWindowWidget(keep_extra))
      UIManager:close(keep_extra)

      for _, call in ipairs(warn_spy.calls) do
        assert.is_nil(tostring(call.vals[1]):match("FixMe"))
      end
    end
  )
end)
