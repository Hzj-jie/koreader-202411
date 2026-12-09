describe("MultiConfirmBox", function()
  local MultiConfirmBox
  local UIManager
  local Geom
  local Device

  local orig_setDirty
  local orig_show
  local orig_close

  setup(function()
    require("commonrequire")
    MultiConfirmBox = require("ui/widget/multiconfirmbox")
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

  describe("initialization and structure", function()
    it("should instantiate with default settings", function()
      local box = MultiConfirmBox:new({
        text = "Do you want to proceed?",
      })

      assert.are.equal("Do you want to proceed?", box.text)
      assert.is_true(box.modal)
      assert.is_true(box.dismissable)
      assert.truthy(box.key_events.Exit)
      if Device:isTouchDevice() then
        assert.truthy(box.ges_events.TapClose)
      end
      assert.truthy(box[1]) -- CenterContainer
      assert.truthy(box[1][1]) -- MovableContainer
    end)

    it("should handle non-dismissable configuration", function()
      local box = MultiConfirmBox:new({
        text = "Mandatory choice",
        dismissable = false,
      })

      assert.is_false(box.dismissable)
      assert.is_nil(box.key_events.Exit)
      assert.is_nil(box.ges_events.TapClose)
    end)
  end)

  describe("button callbacks and actions", function()
    it("should execute cancel button callback and close widget", function()
      local cancel_called = false
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end

      local box = MultiConfirmBox:new({
        text = "Confirm action",
        cancel_callback = function()
          cancel_called = true
        end,
      })

      -- Button table is in VerticalGroup inside FrameContainer inside MovableContainer
      local button_table = box[1][1][1][1][3]
      assert.truthy(button_table)

      local cancel_btn = button_table.buttons[1][1]
      assert.are.equal(box.cancel_text, cancel_btn.text)
      cancel_btn.callback()

      assert.is_true(cancel_called)
      assert.is_true(closed)
    end)

    it(
      "should execute choice1 and choice2 callbacks with custom labels",
      function()
        local choice1_called = false
        local choice2_called = false
        local closed_count = 0
        UIManager.close = function(_, widget)
          closed_count = closed_count + 1
        end

        local box = MultiConfirmBox:new({
          text = "Font selection",
          choice1_text = "Default Font",
          choice1_callback = function()
            choice1_called = true
          end,
          choice2_text = "Fallback Font",
          choice2_callback = function()
            choice2_called = true
          end,
        })

        local button_table = box[1][1][1][1][3]
        local choice1_btn = button_table.buttons[1][2]
        local choice2_btn = button_table.buttons[1][3]

        assert.are.equal("Default Font", choice1_btn.text)
        choice1_btn.callback()
        assert.is_true(choice1_called)
        assert.are.equal(1, closed_count)

        assert.are.equal("Fallback Font", choice2_btn.text)
        choice2_btn.callback()
        assert.is_true(choice2_called)
        assert.are.equal(2, closed_count)
      end
    )

    it(
      "should support dynamic text functions and enabled states for choices",
      function()
        local box = MultiConfirmBox:new({
          text = "Dynamic test",
          choice1_text_func = function()
            return "Dynamic Choice 1"
          end,
          choice1_enabled = false,
          choice2_text_func = function()
            return "Dynamic Choice 2"
          end,
          choice2_enabled = true,
        })

        local button_table = box[1][1][1][1][3]
        local choice1_btn = button_table.buttons[1][2]
        local choice2_btn = button_table.buttons[1][3]

        assert.truthy(choice1_btn.text_func)
        assert.is_false(choice1_btn.enabled)
        assert.truthy(choice2_btn.text_func)
        assert.is_true(choice2_btn.enabled)
      end
    )
  end)

  describe("lifecycle and event handlers", function()
    it("refreshes moved dialog bounds on show and close without setDirty handlers", function()
      local orig_schedule = UIManager.scheduleRefresh
      local set_dirty_calls = 0
      local scheduled = {}
      UIManager.setDirty = function(self_uim, ...)
        set_dirty_calls = set_dirty_calls + 1
        return orig_setDirty(self_uim, ...)
      end
      UIManager.show = orig_show
      UIManager.close = orig_close
      UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
        table.insert(scheduled, {
          mode = mode,
          region = region and region:copy(),
        })
        return orig_schedule(self_uim, mode, region, dither)
      end

      local box = MultiConfirmBox:new({
        text = "Lifecycle test",
      })
      finally(function()
        UIManager.scheduleRefresh = orig_schedule
        if UIManager:isWindowWidget(box) then
          UIManager:close(box)
        end
        UIManager:clearRenderStack()
      end)

      assert.is_nil(MultiConfirmBox.onShow)
      assert.is_nil(MultiConfirmBox.onClose)

      UIManager:clearRenderStack()
      box.movable:setMovedOffset(Geom:new({ x = 0, y = -80 }))
      UIManager:show(box)
      UIManager:forceRepaint()
      assert.are.equal(0, set_dirty_calls)
      local shown_rect = box:dirtyRegion():copy()
      assert.are.same("ui", scheduled[#scheduled].mode)
      assert.are.same(shown_rect, scheduled[#scheduled].region)

      scheduled = {}
      box.movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
      UIManager:close(box)
      UIManager:_refreshScreen()
      assert.are.equal(0, set_dirty_calls)
      assert.are.same("ui", scheduled[#scheduled].mode)
      assert.are.same(box:dirtyRegion(), scheduled[#scheduled].region)
    end)

    it("should handle onExit", function()
      local closed = false
      UIManager.close = function(_, widget)
        closed = true
      end

      local box = MultiConfirmBox:new({
        text = "Exit test",
      })

      assert.is_true(box:onExit())
      assert.is_true(closed)
    end)

    it(
      "should handle onTapClose dismissing when tapped outside and ignoring inside",
      function()
        local Blitbuffer = require("ffi/blitbuffer")
        local bb = Blitbuffer.new(600, 800)
        local closed = false
        UIManager.close = function(_, widget)
          closed = true
        end
        finally(function()
          bb:free()
        end)

        local box = MultiConfirmBox:new({
          text = "Tap test",
        })

        box:paintTo(bb, 0, 0)
        local moved = box[1][1]:getMovedDimen()
        assert.are.same(box[1]:getSize(), box:getSize())
        assert.are.same(moved, box:dirtyRegion())

        -- Tap inside MovableContainer
        local inside_ev = {
          pos = Geom:new({
            x = moved.x + math.floor(moved.w / 2),
            y = moved.y + math.floor(moved.h / 2),
            w = 1,
            h = 1,
          }),
        }
        assert.is_false(box:onTapClose(nil, inside_ev))
        assert.is_false(closed)

        -- Tap outside MovableContainer
        local outside_ev = { pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 }) }
        assert.is_true(outside_ev.pos:notIntersectWith(moved))
        assert.is_true(box:onTapClose(nil, outside_ev))
        assert.is_true(closed)
      end
    )
  end)
end)

describe("MultiConfirmBox real UIManager close-before-callback", function()
  local MultiConfirmBox
  local UIManager

  setup(function()
    require("commonrequire")
    MultiConfirmBox = require("ui/widget/multiconfirmbox")
    UIManager = require("ui/uimanager")
  end)

  it(
    "closes itself via UIManager before invoking cancel, choice1, and choice2 callbacks",
    function()
      local logger = require("logger")
      local warn_spy = spy.on(logger, "warn")
      local open_boxes = {}
      finally(function()
        warn_spy:revert()
        for _, box in ipairs(open_boxes) do
          UIManager:closeIfShown(box)
        end
      end)

      local function assert_closes_before(cb_key, col)
        local is_shown_inside
        local box
        local cb_called = spy.new(function()
          is_shown_inside = UIManager:isWindowWidget(box)
        end)
        box = MultiConfirmBox:new({
          text = "Question",
          [cb_key] = cb_called,
        })
        table.insert(open_boxes, box)
        UIManager:show(box)
        box[1][1][1][1][3].buttons[1][col].callback()
        assert.spy(cb_called).was_called(1)
        assert.is_false(is_shown_inside)
        assert.is_false(UIManager:isWindowWidget(box))
      end

      assert_closes_before("cancel_callback", 1)
      assert_closes_before("choice1_callback", 2)
      assert_closes_before("choice2_callback", 3)

      for _, call in ipairs(warn_spy.calls) do
        assert.is_nil(tostring(call.vals[1]):match("FixMe"))
      end
    end
  )
end)
