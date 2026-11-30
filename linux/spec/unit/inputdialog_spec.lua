describe("InputDialog widget", function()
  local InputDialog
  setup(function()
    require("commonrequire")
    InputDialog = require("ui/widget/inputdialog")
  end)

  it(
    "should not crash when initialized with empty buttons table and save_callback",
    function()
      local dialog
      assert.has_no.errors(function()
        dialog = InputDialog:new({
          title = "Test",
          save_callback = function() end,
          buttons = {},
        })
      end)
      assert.is_not_nil(dialog)
    end
  )

  it(
    "should not crash when initialized with empty buttons table and add_scroll_buttons=true",
    function()
      local dialog
      assert.has_no.errors(function()
        dialog = InputDialog:new({
          title = "Test",
          add_scroll_buttons = true,
          buttons = {},
        })
      end)
      assert.is_not_nil(dialog)
    end
  )

  it("should set and get input text correctly", function()
    local dialog = InputDialog:new({
      title = "Test",
      input = "initial text",
    })

    assert.is.same("initial text", dialog:getInputText())

    dialog:setInputText("new text")
    assert.is.same("new text", dialog:getInputText())
  end)
  it("should preserve moved offset across recreation", function()
    local UIManager = require("ui/uimanager")
    local dialog = InputDialog:new({
      title = "Test Movable",
      input = "text",
    })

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

    -- Recreate (simulating keyboard height change or rotation)
    dialog:onKeyboardHeightChanged()

    -- Verify it is recreated and offset is preserved
    local new_offset = dialog.movable:getMovedOffset()
    assert.is.same(50, new_offset.x)
    assert.is.same(100, new_offset.y)

    UIManager:close(dialog)
  end)
  it("should resize container on SetDimensions event", function()
    local UIManager = require("ui/uimanager")
    local Screen = require("device").screen
    local Event = require("ui/event")
    local Geom = require("ui/geometry")

    local dialog = InputDialog:new({
      title = "Test Resize",
      input = "text",
    })

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local old_width = dialog:getSize().w

    -- Simulate screen rotation (change screen size)
    local old_screen_w = Screen:getWidth()
    local old_screen_h = Screen:getHeight()
    -- Mock Screen size methods
    local original_getWidth = Screen.getWidth
    local original_getHeight = Screen.getHeight
    Screen.getWidth = function()
      return old_screen_h
    end
    Screen.getHeight = function()
      return old_screen_w
    end

    -- Broadcast SetDimensions
    UIManager:broadcastEvent(
      Event:new(
        "SetDimensions",
        Geom:new({ w = old_screen_h, h = old_screen_w })
      )
    )
    UIManager:forceRepaint()

    -- Check if dialog container width changed to match new screen width
    local new_width = dialog:getSize().w
    assert.is_not.same(old_width, new_width)
    assert.is.same(old_screen_h, new_width) -- new screen width is old screen height

    -- Restore Screen mock
    Screen.getWidth = original_getWidth
    Screen.getHeight = original_getHeight

    UIManager:close(dialog)
  end)

  describe("disable_auto_keyboard configuration", function()
    it(
      "should set disable_auto_keyboard=true on InputText when add_nav_bar=true",
      function()
        local dialog = InputDialog:new({
          title = "Test Nav Bar",
          input = "",
          add_nav_bar = true,
          fullscreen = true,
        })
        assert.truthy(dialog._input_widget.disable_auto_keyboard)
      end
    )

    it(
      "should set disable_auto_keyboard=false on InputText when add_nav_bar=false/nil",
      function()
        local dialog = InputDialog:new({
          title = "Test No Nav Bar",
          input = "",
        })
        assert.falsy(dialog._input_widget.disable_auto_keyboard)
      end
    )

    it(
      "should not show keyboard on onTapTextBox when disable_auto_keyboard=true",
      function()
        local dialog = InputDialog:new({
          title = "Test Nav Bar",
          input = "",
          add_nav_bar = true,
          fullscreen = true,
        })

        local input_widget = dialog._input_widget
        local show_keyboard_called = false
        input_widget.showKeyboard = function()
          show_keyboard_called = true
        end

        input_widget:onTapTextBox(nil, {})
        assert.falsy(show_keyboard_called)
      end
    )

    it(
      "should show keyboard on onTapTextBox when disable_auto_keyboard=false",
      function()
        local dialog = InputDialog:new({
          title = "Test No Nav Bar",
          input = "",
        })

        local input_widget = dialog._input_widget
        local show_keyboard_called = false
        input_widget.showKeyboard = function()
          show_keyboard_called = true
        end

        input_widget:onTapTextBox(nil, {})
        assert.truthy(show_keyboard_called)
      end
    )
  end)

  it(
    "should close keyboard on tap outside by default, but not if onTap is overridden",
    function()
      local UIManager = require("ui/uimanager")
      local Geom = require("ui/geometry")

      -- Case 1: Default (should close)
      local dialog_default = InputDialog:new({
        title = "Test Default onTap",
        input = "",
        fullscreen = true,
      })
      UIManager:show(dialog_default)
      UIManager:forceRepaint()
      assert.is_true(dialog_default:isKeyboardVisible())

      -- Tap outside (0,0 is outside the keyboard which is at the bottom)
      dialog_default:onTap(nil, { pos = Geom:new({ x = 0, y = 0 }) })
      UIManager:forceRepaint()
      assert.falsy(dialog_default:isKeyboardVisible())
      UIManager:close(dialog_default)

      -- Case 2: Overridden (should NOT close)
      local dialog_override = InputDialog:new({
        title = "Test Override onTap",
        input = "",
        fullscreen = true,
        onTap = function()
          return true
        end,
      })
      UIManager:show(dialog_override)
      UIManager:forceRepaint()
      assert.is_true(dialog_override:isKeyboardVisible())

      dialog_override:onTap(nil, { pos = Geom:new({ x = 0, y = 0 }) })
      UIManager:forceRepaint()
      assert.is_true(dialog_override:isKeyboardVisible()) -- Still visible!
      UIManager:close(dialog_override)
    end
  )

  it("handles number input, getInputValue, and button enablement", function()
    local dialog = InputDialog:new({
      title = "Number Test",
      input = "42",
      input_type = "number",
    })

    assert.are.equal(42, dialog:getInputValue())

    -- Test button enable / disable
    local btn = dialog:button("close")
    if btn then
      dialog:disableButton("close")
      assert.is_false(btn.enabled)
      dialog:enableButton("close")
      assert.is_true(btn.enabled)
    end
  end)

  it("handles addWidget, addTextToInput, editable checks, and keyboard toggles", function()
    local UIManager = require("ui/uimanager")
    local Widget = require("ui/widget/widget")
    local dialog = InputDialog:new({
      title = "Widget Test",
      input = "initial",
      add_scroll_buttons = true,
    })

    -- addWidget
    local dummy_w = Widget:new({ dimen = require("ui/geometry"):new({ w = 10, h = 10 }) })
    dialog:addWidget(dummy_w)

    -- text ops
    dialog:addTextToInput(" extra")
    assert.is_true(dialog:isTextEditable())
    assert.is_true(dialog:isTextEdited())

    -- Toggle keyboard
    dialog:closeKeyboard()
    assert.is_falsy(dialog:isKeyboardVisible())
    dialog:showKeyboard()
    assert.is_true(dialog:isKeyboardVisible())
    dialog:closeKeyboard()
    assert.is_falsy(dialog:isKeyboardVisible())

    dialog:onCloseDialog()

  end)

  it("default enter_callback does not invoke callback when default button is disabled", function()
    local called = false
    local dialog = InputDialog:new({
      title = "Enter Callback Test",
      buttons = {
        {
          {
            text = "Save",
            id = "save",
            is_enter_default = true,
            enabled = false,
            callback = function()
              called = true
            end,
          },
        },
      },
    })

    dialog.enter_callback()
    assert.is_false(called)

    dialog:enableButton("save")
    dialog.enter_callback()
    assert.is_true(called)

    called = false
    dialog:disableButton("save")
    dialog.enter_callback()
    assert.is_false(called)
  end)

  it("opens nested Find and Go to line dialogs and restores keyboard visibility", function()
    local UIManager = require("ui/uimanager")
    local gettext = require("gettext")
    local editor = InputDialog:new({
      title = "Editor",
      input = "line 1\nline 2\nline 3",
      allow_newline = true,
      fullscreen = true,
      add_nav_bar = true,
    })
    finally(function()
      while #UIManager._window_stack > 0 do
        UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
      end
    end)

    local function findDialogByTitle(title)
      for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w.title == title then
          return w
        end
      end
    end

    UIManager:show(editor)
    assert.is_true(editor:isKeyboardVisible())

    -- Trigger Find while editor keyboard is visible
    local find_btn
    for _, row in ipairs(editor.buttons) do
      for _, btn in ipairs(row) do
        if btn.text == gettext("Find") then
          find_btn = btn
        end
      end
    end
    assert.is_table(find_btn)

    find_btn.callback()
    local find_dialog = findDialogByTitle(gettext("Enter text to search for"))
    assert.is_table(find_dialog)
    assert.is_true(UIManager:isWindowWidget(editor))
    assert.is_falsy(editor:isKeyboardVisible())
    assert.is_true(find_dialog:isKeyboardVisible())

    assert.is_true(find_dialog:onCloseDialog())
    assert.is_nil(findDialogByTitle(gettext("Enter text to search for")))
    assert.is_true(editor:isKeyboardVisible())

    -- Trigger Go to line while editor keyboard is hidden
    editor:closeKeyboard()
    assert.is_falsy(editor:isKeyboardVisible())
    editor:button("go").callback()

    local goto_dialog = findDialogByTitle(gettext("Enter line number"))
    assert.is_table(goto_dialog)
    assert.is_true(UIManager:isWindowWidget(editor))
    assert.is_true(goto_dialog:isKeyboardVisible())

    assert.is_true(goto_dialog:onCloseDialog())
    assert.is_nil(findDialogByTitle(gettext("Enter line number")))
    assert.is_falsy(editor:isKeyboardVisible())
  end)
end)


