describe("MultiInputDialog widget", function()
  local MultiInputDialog, InputText, UIManager
  setup(function()
    require("commonrequire")
    MultiInputDialog = require("ui/widget/multiinputdialog")
    InputText = require("ui/widget/inputtext")
    UIManager = require("ui/uimanager")
  end)

  it("should close all input fields when closed", function()
    local Event = require("ui/event")

    local calls = 0
    local original_onClose = InputText.onClose
    InputText.onClose = function(self)
      calls = calls + 1
      return original_onClose(self)
    end

    local dialog = MultiInputDialog:new({
      title = "Test",
      fields = {
        { text = "1" },
        { text = "2" },
        { text = "3" },
      },
    })

    dialog:broadcastEvent(Event:new("Show"))
    dialog:broadcastEvent(Event:new("Close"))

    -- 1 (measurement dummy) + 1 (discarded main dummy) + 3 (fields) = 5
    assert.are.equal(5, calls)

    InputText.onClose = original_onClose
  end)

  it("should toggle password visibility when checkbox is tapped", function()
    local Event = require("ui/event")
    local Screen = require("device").screen

    local dialog = MultiInputDialog:new({
      title = "Password Test",
      fields = {
        { text = "123", text_type = "password" },
      },
      width = Screen:getWidth(),
    })
    assert.is_nil(UIManager._dirty[dialog])

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local input_field = dialog.input_fields[1]
    assert.is.same("password", input_field.text_type)
    assert.truthy(input_field._check_button)
    assert.is.same(false, input_field._check_button.checked)

    -- Get coordinates of the checkbox
    local cb_dimen = input_field._check_button:getSize()

    -- Simulate tap on the checkbox
    local Geom = require("ui/geometry")
    local tap_pos = Geom:new({
      x = cb_dimen.x + cb_dimen.w / 2,
      y = cb_dimen.y + cb_dimen.h / 2,
      w = 0,
      h = 0,
    })
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = tap_pos,
    })

    dialog:handleEvent(tap_event:asUserInput())

    -- Expect it to be toggled
    local new_input_field = dialog.input_fields[1]
    assert.is.same("text", new_input_field.text_type)
    assert.is.same(true, new_input_field._check_button.checked)

    UIManager:close(dialog)
  end)

  it(
    "should toggle password visibility on unfocused field without focusing it",
    function()
      local Event = require("ui/event")
      local Screen = require("device").screen

      local dialog = MultiInputDialog:new({
        title = "Password Test 2",
        fields = {
          { text = "123", input_type = "number" },
          { text = "456", text_type = "password" },
        },
        width = Screen:getWidth(),
      })

      UIManager:show(dialog)
      UIManager:forceRepaint()

      local input_field1 = dialog.input_fields[1]
      local input_field2 = dialog.input_fields[2]

      assert.truthy(input_field1.focused)
      assert.falsy(input_field2.focused)

      -- Get coordinates of the second checkbox
      local cb_dimen2 = input_field2._check_button:getSize()
      local Geom = require("ui/geometry")
      local tap_pos = Geom:new({
        x = cb_dimen2.x + cb_dimen2.w / 2,
        y = cb_dimen2.y + cb_dimen2.h / 2,
        w = 0,
        h = 0,
      })
      local tap_event = Event:new("Gesture", {
        ges = "tap",
        pos = tap_pos,
      })

      dialog:handleEvent(tap_event:asUserInput())

      -- Manually trigger re-layout (simulating screen resize / keyboard height change)
      -- to verify that state (text_type) is preserved across recreation.
      dialog:onKeyboardHeightChanged()

      -- Expect field 2 to be toggled
      local active_field2 = dialog.input_fields[2]
      assert.is_not.equal(input_field2, active_field2)
      assert.is.same("text", active_field2.text_type)
      assert.is.same(true, active_field2._check_button.checked)

      -- Check focus (expecting change)
      assert.falsy(dialog.input_fields[1].focused)
      assert.truthy(dialog.input_fields[2].focused)

      UIManager:close(dialog)
    end
  )
  it("should preserve moved offset across recreation", function()
    local Screen = require("device").screen
    local dialog = MultiInputDialog:new({
      title = "Test Movable Multi",
      fields = {
        { text = "1" },
      },
      width = Screen:getWidth(),
    })
    assert.is_nil(UIManager._dirty[dialog])

    UIManager:show(dialog)
    UIManager:forceRepaint()

    assert.truthy(dialog.movable)
    local initial_offset = dialog.movable:getMovedOffset()
    assert.is.same(0, initial_offset.x)
    assert.is.same(0, initial_offset.y)

    -- Move it
    dialog.movable:_moveBy(50, 100)
    local moved_offset = dialog.movable:getMovedOffset()
    assert.is.same(50, moved_offset.x)
    assert.is.same(100, moved_offset.y)

    -- Recreate
    dialog:onKeyboardHeightChanged()

    -- Verify offset is preserved
    local new_offset = dialog.movable:getMovedOffset()
    assert.is.same(50, new_offset.x)
    assert.is.same(100, new_offset.y)

    UIManager:close(dialog)
  end)

  it("handles getFields, onSwitchFocus, descriptions, and addWidget", function()
    local Widget = require("ui/widget/widget")
    local Geom = require("ui/geometry")
    local Screen = require("device").screen

    local dialog = MultiInputDialog:new({
      title = "Multi Test",
      fields = {
        { description = "Desc 1", text = "First", hint = "H1" },
        { description = "Desc 2", text = "Second", hint = "H2" },
      },
      width = Screen:getWidth(),
    })
    assert.is_nil(UIManager._dirty[dialog])

    UIManager:show(dialog)
    UIManager:forceRepaint()

    -- getFields
    local fields = dialog:getFields()
    assert.are.same({ "First", "Second" }, fields)

    -- onSwitchFocus
    assert.are.equal(1, dialog.focused_field_idx)
    local unfocus_calls = 0
    local focus_calls = 0
    local first_field = dialog.input_fields[1]
    local second_field = dialog.input_fields[2]
    local orig_unfocus = first_field.unfocus
    local orig_focus = second_field.focus
    first_field.unfocus = function(self)
      unfocus_calls = unfocus_calls + 1
      return orig_unfocus(self)
    end
    second_field.focus = function(self)
      focus_calls = focus_calls + 1
      return orig_focus(self)
    end

    dialog:onSwitchFocus(second_field)
    first_field.unfocus = orig_unfocus
    second_field.focus = orig_focus

    assert.are.equal(1, unfocus_calls)
    assert.are.equal(1, focus_calls)
    assert.are.equal(2, dialog.focused_field_idx)
    assert.are.equal(second_field, dialog._input_widget)

    -- addWidget
    local dummy_widget = Widget:new({ dimen = Geom:new({ w = 10, h = 10 }) })
    dialog:addWidget(dummy_widget)
    assert.is_not_nil(dialog._added_widgets)
    assert.are.equal(1, #dialog._added_widgets)

    -- Test recreation preserving added widgets
    dialog:onKeyboardHeightChanged()
    assert.are.equal(1, #dialog._added_widgets)

    UIManager:close(dialog)
  end)

  it("does not call _closeKeyboard during init", function()
    local orig_close_kb = MultiInputDialog._closeKeyboard
    local close_kb_calls = 0
    MultiInputDialog._closeKeyboard = function(self)
      close_kb_calls = close_kb_calls + 1
      return orig_close_kb(self)
    end

    local dialog
    finally(function()
      MultiInputDialog._closeKeyboard = orig_close_kb
      if dialog then
        UIManager:closeIfShown(dialog)
      end
    end)

    dialog = MultiInputDialog:new({
      title = "Init Test",
      fields = {
        { text = "First" },
        { text = "Second" },
      },
    })

    assert.are.equal(0, close_kb_calls)
    assert.is_nil(dialog.onExit)
    UIManager:show(dialog)
  end)

  it("saves view position in onKeyboardHeightChanged without onExit", function()
    local dialog = MultiInputDialog:new({
      title = "Keyboard Height",
      fields = {
        { text = "First" },
        { text = "Second" },
      },
    })

    local save_pos_calls = 0
    local orig_save_pos = MultiInputDialog.saveViewPos
    MultiInputDialog.saveViewPos = function(self)
      save_pos_calls = save_pos_calls + 1
      return orig_save_pos(self)
    end

    finally(function()
      MultiInputDialog.saveViewPos = orig_save_pos
      UIManager:closeIfShown(dialog)
    end)

    UIManager:show(dialog)
    assert.is_nil(dialog.onExit)
    dialog:onKeyboardHeightChanged()
    assert.are.equal(1, save_pos_calls)
  end)

  it(
    "closes each existing input field once during onKeyboardHeightChanged",
    function()
      local InputText = require("ui/widget/inputtext")
      local orig_on_close = InputText.onClose
      local close_counts = {}
      InputText.onClose = function(widget)
        close_counts[widget] = (close_counts[widget] or 0) + 1
        return orig_on_close(widget)
      end

      local dialog
      finally(function()
        InputText.onClose = orig_on_close
        if dialog then
          UIManager:closeIfShown(dialog)
        end
      end)

      dialog = MultiInputDialog:new({
        title = "Reinit Close Count",
        fields = {
          { text = "First" },
          { text = "Second" },
        },
      })
      UIManager:show(dialog)

      local field1 = dialog.input_fields[1]
      local field2 = dialog.input_fields[2]
      close_counts = {}

      dialog:onKeyboardHeightChanged()

      assert.are.equal(1, close_counts[field1])
      assert.are.equal(1, close_counts[field2])
      assert.are.same({ "First", "Second" }, dialog:getFields())
    end
  )

  it(
    "uses scheduleRepaint on reinit and moved dirtyRegion onSwitchFocus without setDirty closures",
    function()
      local Geom = require("ui/geometry")
      local dialog = MultiInputDialog:new({
        title = "Switch Focus Refresh",
        fields = {
          { text = "First" },
          { text = "Second" },
        },
      })
      local set_dirty_calls = {}
      local orig_set_dirty = UIManager.setDirty
      finally(function()
        UIManager.setDirty = orig_set_dirty
        UIManager:closeIfShown(dialog)
        UIManager:clearRenderStack()
      end)

      UIManager:clearRenderStack()
      dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -80 }))
      UIManager:show(dialog)
      UIManager:forceRepaint()

      local moved = dialog.movable:getMovedDimen()
      assert.are_not.same(dialog.movable:getSize(), moved)

      UIManager.setDirty = function(self_uim, widget, mode, region)
        table.insert(
          set_dirty_calls,
          { widget = widget, mode = mode, region = region }
        )
        return orig_set_dirty(self_uim, widget, mode, region)
      end

      dialog:onSwitchFocus(dialog.input_fields[2])
      local found_switch = false
      for _, call in ipairs(set_dirty_calls) do
        if call.widget == nil and call.mode == "ui" then
          assert.are.same(moved, call.region)
          found_switch = true
        end
      end
      assert.is_true(found_switch)

      set_dirty_calls = {}
      dialog:onKeyboardHeightChanged()
      local init_closure_calls = 0
      for _, call in ipairs(set_dirty_calls) do
        if call.widget == dialog and type(call.mode) == "function" then
          init_closure_calls = init_closure_calls + 1
        end
      end
      assert.are.equal(0, init_closure_calls)
    end
  )
end)
