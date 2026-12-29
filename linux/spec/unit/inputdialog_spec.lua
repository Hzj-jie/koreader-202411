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

  it(
    "reactivates virtual keyboard and preserves cursor position when tapping textbox after dismissal",
    function()
      local Device = require("device")
      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local InputText = require("ui/widget/inputtext")
      local UIManager = require("ui/uimanager")

      local orig_is_touch = Device.isTouchDevice
      local orig_has_dpad = Device.hasDPad
      local orig_layout = G_reader_settings:read("keyboard_layout")
      local dialog

      finally(function()
        if dialog then
          UIManager:close(dialog)
        end
        while #UIManager._window_stack > 0 do
          UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
        end
        G_reader_settings:save("keyboard_layout", orig_layout)
        Device.isTouchDevice = orig_is_touch
        Device.hasDPad = orig_has_dpad
        InputText.initInputEvents()
      end)

      Device.isTouchDevice = function()
        return true
      end
      Device.hasDPad = function()
        return false
      end
      InputText.initInputEvents()

      local function assertNoKeyboardOverlap(dlg)
        local frame_dim = dlg.dialog_frame.dimen
        local kb_dim = dlg._input_widget.keyboard:visibleSize()
        assert.is_true(
          frame_dim.y + frame_dim.h <= kb_dim.y,
          string.format(
            "dialog frame (%d+%d=%d) overlaps keyboard (y=%d)",
            frame_dim.y,
            frame_dim.h,
            frame_dim.y + frame_dim.h,
            kb_dim.y
          )
        )
      end

      for _, layout in ipairs({ "en", "zh_CN" }) do
        G_reader_settings:save("keyboard_layout", layout)
        dialog = InputDialog:new({
          title = "Test Reactivate " .. layout,
          input = "abcdefghij",
          buttons = {
            {
              {
                text = "Cancel",
                id = "close",
                callback = function()
                  UIManager:close(dialog)
                end,
              },
            },
            {
              {
                text = "Extra",
                callback = function() end,
              },
            },
          },
        })
        UIManager:show(dialog)
        UIManager:forceRepaint()

        assert.is_true(dialog:isKeyboardVisible(), layout)
        assert.is_true(dialog._should_show_keyboard, layout)
        assert.are.equal(11, dialog._input_widget.charpos, layout)
        assertNoKeyboardOverlap(dialog)
        local open_frame_dim = dialog.dialog_frame.dimen:copy()
        local orig_input_widget = dialog._input_widget

        -- Tapping inside textbox while keyboard is already open must keep keyboard
        -- open across full InputDialog dispatch and move cursor left.
        local open_text_dim = dialog._input_widget._frame_textwidget.dimen
        assert.is_true(
          dialog:handleEvent(Event:new("Gesture", {
            ges = "tap",
            pos = Geom:new({
              x = open_text_dim.x + 15,
              y = open_text_dim.y + math.floor(open_text_dim.h / 2),
            }),
          }):asUserInput()),
          layout .. " open tap"
        )
        UIManager:forceRepaint()
        assert.is_true(dialog:isKeyboardVisible(), layout .. " stay open")
        assert.is_true(dialog._should_show_keyboard, layout .. " stay flag")
        assert.is_true(dialog._input_widget.charpos < 5, layout .. " open move left")

        -- Cycle 1 & 2: tap outside dialog to close keyboard, then tap textbox through
        -- InputDialog:handleEvent to reactivate cleanly without overlapping the keyboard.
        for cycle = 1, 2 do
          local outside_tap = Event:new("Gesture", {
            ges = "tap",
            pos = Geom:new({ x = 5, y = 5 }),
          }):asUserInput()
          dialog:handleEvent(outside_tap)
          UIManager:forceRepaint()

          assert.is_falsy(dialog:isKeyboardVisible(), layout .. " cycle " .. cycle .. " closed")
          assert.is_falsy(dialog._should_show_keyboard, layout .. " cycle " .. cycle .. " flag")
          assert.are.equal(orig_input_widget, dialog._input_widget, layout .. " cycle " .. cycle .. " reused")
          assert.are.same(open_frame_dim, dialog.dialog_frame.dimen, layout .. " cycle " .. cycle .. " stationary")

          local text_dim = dialog._input_widget._frame_textwidget.dimen
          local tap_pos = cycle == 1
              and Geom:new({
                x = text_dim.x + text_dim.w - 10,
                y = text_dim.y + math.floor(text_dim.h / 2),
              })
            or Geom:new({
              x = text_dim.x + 15,
              y = text_dim.y + math.floor(text_dim.h / 2),
            })
          local inside_tap = Event:new("Gesture", {
            ges = "tap",
            pos = tap_pos,
          }):asUserInput()
          assert.is_true(
            dialog:handleEvent(inside_tap),
            layout .. " cycle " .. cycle .. " tap"
          )
          UIManager:forceRepaint()

          assert.is_true(dialog:isKeyboardVisible(), layout .. " cycle " .. cycle .. " open")
          assert.is_true(dialog._should_show_keyboard, layout .. " cycle " .. cycle .. " flag open")
          assert.are.equal(orig_input_widget, dialog._input_widget, layout .. " cycle " .. cycle .. " still reused")
          assert.are.same(open_frame_dim, dialog.dialog_frame.dimen, layout .. " cycle " .. cycle .. " still stationary")
          assertNoKeyboardOverlap(dialog)
          if cycle == 1 then
            assert.is_true(dialog._input_widget.charpos > 5, layout .. " cursor end")
          else
            assert.is_true(dialog._input_widget.charpos < 5, layout .. " cursor start")
          end
        end

        UIManager:close(dialog)
        dialog = nil
      end

      -- Fullscreen add_nav_bar keeps disable_auto_keyboard=true and uses keyboard button.
      G_reader_settings:save("keyboard_layout", "en")
      dialog = InputDialog:new({
        title = "Fullscreen Editor",
        input = "line 1\nline 2",
        allow_newline = true,
        fullscreen = true,
        add_nav_bar = true,
      })
      UIManager:show(dialog)
      assert.is_true(dialog:isKeyboardVisible())
      assert.are.equal("↓⌨", dialog:button("keyboard").text)
      dialog:button("keyboard").callback()
      assert.is_falsy(dialog:isKeyboardVisible())
      assert.are.equal("↑⌨", dialog:button("keyboard").text)
      local fs_dim = dialog._input_widget._frame_textwidget.dimen
      assert.is_true(dialog._input_widget:handleEvent(Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({
          x = fs_dim.x + 10,
          y = fs_dim.y + math.floor(fs_dim.h / 2),
        }),
      }):asUserInput()))
      assert.is_falsy(dialog:isKeyboardVisible())
      dialog:button("keyboard").callback()
      assert.is_true(dialog:isKeyboardVisible())
      assert.are.equal("↓⌨", dialog:button("keyboard").text)
      UIManager:close(dialog)
      dialog = nil

      -- DPad Back key closes keyboard while keeping _should_show_keyboard = true;
      -- tapping textbox must still reactivate the keyboard.
      Device.hasDPad = function()
        return true
      end
      G_reader_settings:save("keyboard_layout", "en")
      InputText.initInputEvents()
      dialog = InputDialog:new({
        title = "Back Reactivate",
        input = "hello",
      })
      UIManager:show(dialog)
      UIManager:forceRepaint()
      assert.is_true(dialog:isKeyboardVisible())
      dialog._input_widget.keyboard:onKeyboardBack()
      assert.is_falsy(dialog:isKeyboardVisible())

      local text_dim = dialog._input_widget._frame_textwidget.dimen
      local tap_ev = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({
          x = text_dim.x + 10,
          y = text_dim.y + math.floor(text_dim.h / 2),
        }),
      }):asUserInput()
      assert.is_true(dialog._input_widget:handleEvent(tap_ev))
      assert.is_true(dialog:isKeyboardVisible())
      assert.is_true(dialog._should_show_keyboard)
    end
  )

  it("resets cached dimen across showKeyboard and closeKeyboard transitions in fullscreen", function()
    local UIManager = require("ui/uimanager")
    local dialog = InputDialog:new({
      title = "Dimen Cache",
      input = "hello",
      fullscreen = true,
    })
    finally(function()
      UIManager:close(dialog)
    end)

    UIManager:show(dialog)
    UIManager:forceRepaint()

    local open_h = dialog:getSize().h
    local kb_h = dialog._input_widget:getKeyboardDimen().h
    assert.are.equal(dialog.screen_height - kb_h, open_h)
    assert.are.equal(dialog[1]:getSize().h, open_h)

    dialog:closeKeyboard()
    local closed_size = dialog:getSize()
    assert.are.equal(dialog.screen_height, closed_size.h)
    assert.are.equal(dialog[1]:getSize().h, closed_size.h)

    dialog:showKeyboard()
    local reopened_size = dialog:getSize()
    assert.are.equal(open_h, reopened_size.h)
    assert.are.equal(dialog[1]:getSize().h, reopened_size.h)
  end)

  it(
    "repaints vacated dialog regions across showKeyboard and closeKeyboard",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local Device = require("device")
      local FrameContainer = require("ui/widget/container/framecontainer")
      local Screen = Device.screen
      local UIManager = require("ui/uimanager")
      local Widget = require("ui/widget/widget")

      local screen_size = Screen:getSize()
      local bg = FrameContainer:new({
        dimen = screen_size:copy(),
        width = screen_size.w,
        height = screen_size.h,
        bordersize = 0,
        margin = 0,
        padding = 0,
        background = Blitbuffer.COLOR_GRAY_E,
        Widget:new({ dimen = screen_size:copy() }),
      })
      local orig_has_dpad = Device.hasDPad
      local dialog
      finally(function()
        Device.hasDPad = orig_has_dpad
        UIManager:closeIfShown(dialog)
        UIManager:closeIfShown(bg)
      end)

      Device.hasDPad = function()
        return false
      end

      UIManager:show(bg)
      dialog = InputDialog:new({
        title = "Repaint Region",
        input = "hello",
        fullscreen = true,
        buttons = {
          {
            { text = "OK" },
          },
        },
      })
      UIManager:show(dialog)
      UIManager:forceRepaint()

      local open_dimen = dialog.dialog_frame.dimen:copy()
      local kb_top = screen_size.h - dialog._input_widget:getKeyboardDimen().h
      assert.are.equal(kb_top, open_dimen.h)

      dialog:closeKeyboard()
      UIManager:forceRepaint()
      local closed_dimen = dialog.dialog_frame.dimen:copy()
      assert.are.equal(screen_size.h, closed_dimen.h)
      assert.are.equal(
        Blitbuffer.COLOR_WHITE.a,
        Screen.bb:getPixel(screen_size.w - 5, kb_top + 2).a
      )

      -- Re-showing the keyboard shrinks fullscreen dialog back up; VK paints bottom area cleanly.
      dialog:showKeyboard()
      UIManager:forceRepaint()
      assert.are.equal(kb_top, dialog.dialog_frame.dimen.h)
      assert.are.same(
        Screen.bb:getPixel(screen_size.w - 2, kb_top + 2),
        dialog._input_widget.keyboard[1][1].background
      )

      -- Even when keyboard window was already closed, closeKeyboard() must expand & repaint cleanly.
      dialog._input_widget.keyboard:hideKeyboard()
      UIManager:forceRepaint()
      assert.are.equal(
        Blitbuffer.COLOR_GRAY_E.a,
        Screen.bb:getPixel(screen_size.w - 5, kb_top + 2).a
      )
      dialog:closeKeyboard()
      UIManager:forceRepaint()
      assert.are.equal(screen_size.h, dialog.dialog_frame.dimen.h)
      assert.are.equal(
        Blitbuffer.COLOR_WHITE.a,
        Screen.bb:getPixel(screen_size.w - 5, kb_top + 2).a
      )
    end
  )

  it(
    "keeps non-fullscreen InputDialog and MultiInputDialog stationary without rebuild on keyboard toggle or hidden reinit",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local FrameContainer = require("ui/widget/container/framecontainer")
      local MultiInputDialog = require("ui/widget/multiinputdialog")
      local Screen = require("device").screen
      local UIManager = require("ui/uimanager")
      local Widget = require("ui/widget/widget")

      local screen_size = Screen:getSize()
      local bg = FrameContainer:new({
        dimen = screen_size:copy(),
        width = screen_size.w,
        height = screen_size.h,
        bordersize = 0,
        margin = 0,
        padding = 0,
        background = Blitbuffer.COLOR_GRAY_E,
        Widget:new({ dimen = screen_size:copy() }),
      })
      local dialog, ro_dialog, multi_dialog
      finally(function()
        if multi_dialog then
          UIManager:closeIfShown(multi_dialog)
        end
        if ro_dialog then
          UIManager:closeIfShown(ro_dialog)
        end
        if dialog then
          UIManager:closeIfShown(dialog)
        end
        UIManager:closeIfShown(bg)
      end)

      UIManager:show(bg)
      dialog = InputDialog:new({
        title = "Stationary",
        input = "hello",
        buttons = { { { text = "OK" } } },
      })
      UIManager:show(dialog)
      UIManager:forceRepaint()

      local kb_h = dialog._input_widget:getKeyboardDimen().h
      local open_dimen = dialog.dialog_frame.dimen:copy()
      local open_widget = dialog._input_widget
      assert.are.equal(screen_size.h - kb_h, dialog:getSize().h)

      -- Closing keyboard keeps dialog frame and _input_widget unchanged, and repaints VK area to bg.
      dialog:closeKeyboard()
      UIManager:forceRepaint()
      assert.are.equal(open_widget, dialog._input_widget)
      assert.are.same(open_dimen, dialog.dialog_frame.dimen)
      assert.are.equal(screen_size.h - kb_h, dialog:getSize().h)
      assert.are.equal(
        Blitbuffer.COLOR_GRAY_E.a,
        Screen.bb:getPixel(math.floor(screen_size.w / 2), screen_size.h - math.floor(kb_h / 2)).a
      )

      -- Reinit while hidden (e.g. rotation / dimension change) still reserves keyboard space.
      dialog:reinit()
      UIManager:forceRepaint()
      assert.is_falsy(dialog:isKeyboardVisible())
      assert.are.same(open_dimen, dialog.dialog_frame.dimen)
      assert.are.equal(screen_size.h - kb_h, dialog:getSize().h)

      local after_reinit_widget = dialog._input_widget
      dialog:showKeyboard()
      UIManager:forceRepaint()
      assert.is_true(dialog:isKeyboardVisible())
      assert.are.equal(after_reinit_widget, dialog._input_widget)
      assert.are.same(open_dimen, dialog.dialog_frame.dimen)
      assert.is_true(
        open_dimen.y + open_dimen.h <= dialog._input_widget.keyboard:visibleSize().y
      )
      UIManager:close(dialog)
      dialog = nil

      -- Readonly non-fullscreen and fullscreen dialogs use full height and no-op on keyboard toggles.
      ro_dialog = InputDialog:new({
        title = "Read Only",
        input = "hello",
        readonly = true,
        use_available_height = true,
      })
      local ro_widget = ro_dialog._input_widget
      UIManager:show(ro_dialog)
      UIManager:forceRepaint()
      local ro_dimen = ro_dialog.dialog_frame.dimen:copy()
      assert.are.equal(screen_size.h, ro_dialog:getSize().h)
      assert.is_true(ro_dimen.h > screen_size.h - kb_h)
      assert.is_nil(ro_widget.keyboard)
      ro_dialog:showKeyboard()
      ro_dialog:closeKeyboard()
      assert.are.equal(ro_widget, ro_dialog._input_widget)
      assert.are.same(ro_dimen, ro_dialog.dialog_frame.dimen)
      assert.is_falsy((ro_dialog:isKeyboardVisible()))
      assert.is_false(ro_dialog._should_show_keyboard)
      UIManager:close(ro_dialog)
      ro_dialog = nil

      ro_dialog = InputDialog:new({
        title = "Read Only Fullscreen",
        input = "hello",
        fullscreen = true,
        readonly = true,
      })
      local ro_fs_widget = ro_dialog._input_widget
      UIManager:show(ro_dialog)
      UIManager:forceRepaint()
      local ro_fs_dimen = ro_dialog.dialog_frame.dimen:copy()
      assert.are.equal(screen_size.h, ro_dialog:getSize().h)
      assert.is_nil(ro_fs_widget.keyboard)
      ro_dialog:showKeyboard()
      ro_dialog:closeKeyboard()
      assert.are.equal(ro_fs_widget, ro_dialog._input_widget)
      assert.are.same(ro_fs_dimen, ro_dialog.dialog_frame.dimen)
      assert.is_falsy((ro_dialog:isKeyboardVisible()))
      assert.is_false(ro_dialog._should_show_keyboard)
      UIManager:close(ro_dialog)
      ro_dialog = nil

      -- MultiInputDialog also toggles keyboard without rebuilding fields or moving frame.
      multi_dialog = MultiInputDialog:new({
        title = "Multi Stationary",
        fields = {
          { text = "one", hint = "first" },
          { text = "two", hint = "second" },
        },
        buttons = { { { text = "OK" } } },
      })
      UIManager:show(multi_dialog)
      UIManager:forceRepaint()
      local m_open_dimen = multi_dialog.dialog_frame.dimen:copy()
      local m_field1 = multi_dialog.input_fields[1]
      local m_widget = multi_dialog._input_widget

      multi_dialog:closeKeyboard()
      UIManager:forceRepaint()
      assert.is_falsy(multi_dialog:isKeyboardVisible())
      assert.are.equal(m_field1, multi_dialog.input_fields[1])
      assert.are.equal(m_widget, multi_dialog._input_widget)
      assert.are.same(m_open_dimen, multi_dialog.dialog_frame.dimen)

      multi_dialog:showKeyboard()
      UIManager:forceRepaint()
      assert.is_true(multi_dialog:isKeyboardVisible())
      assert.are.equal(m_field1, multi_dialog.input_fields[1])
      assert.are.equal(m_widget, multi_dialog._input_widget)
      assert.are.same(m_open_dimen, multi_dialog.dialog_frame.dimen)
    end
  )

  it("consumes tap outside without leaking to beneath widget on dismiss", function()
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")

    local under_tapped = 0
    local under = InputContainer:new({
      dimen = Screen:getSize(),
    })
    under.ges_events = {
      Tap = {
        GestureRange:new({
          ges = "tap",
          range = Screen:getSize(),
        }),
      },
    }
    function under:onTap()
      under_tapped = under_tapped + 1
      return true
    end

    local dialog
    finally(function()
      UIManager:closeIfShown(dialog)
      UIManager:closeIfShown(under)
    end)

    UIManager:show(under)
    dialog = InputDialog:new({
      title = "Dismiss No Leak",
      input = "hello",
      buttons = {
        {
          {
            text = "Cancel",
            id = "close",
            callback = function()
              UIManager:close(dialog)
            end,
          },
        },
      },
    })
    UIManager:show(dialog)
    UIManager:forceRepaint()

    -- First tap outside hides keyboard without reaching beneath widget.
    UIManager:userInput(
      Event:new("Gesture", { ges = "tap", pos = Geom:new({ x = 10, y = 10 }) })
    )
    UIManager:forceRepaint()
    assert.is_true(UIManager:isWindowWidget(dialog))
    assert.is_falsy(dialog:isKeyboardVisible())
    assert.are.equal(0, under_tapped)

    -- Second tap outside dismisses dialog and must not leak to beneath widget.
    UIManager:userInput(
      Event:new("Gesture", { ges = "tap", pos = Geom:new({ x = 10, y = 10 }) })
    )
    assert.is_false(UIManager:isWindowWidget(dialog))
    assert.are.equal(0, under_tapped)
  end)

  it(
    "sizes box for multi-line password hint without enabling scrollbar",
    function()
      local Font = require("ui/font")
      local InputText = require("ui/widget/inputtext")
      local RenderText = require("ui/rendertext")
      local gettext = require("gettext")

      local probe, hint_dlg
      finally(function()
        if hint_dlg then
          hint_dlg._input_widget:onClose()
          hint_dlg:free()
        end
        if probe then
          probe:onClose()
        end
      end)

      probe = InputText:new({ text = "x", width = 200 })
      local gutter = probe.text_widget.reserved_width
      local face = InputDialog.input_face or Font:getFace("x_smallinfofont")
      local hint = gettext("password (leave empty for open networks)")
      local hint_w = RenderText:sizeUtf8Text(0, false, face, hint).x
      local target_text_w = hint_w + math.floor(gutter / 2)
      hint_dlg = InputDialog:new({
        title = "Wi-Fi",
        input = "",
        input_hint = hint,
        input_type = "text",
        text_type = "password",
        width = math.ceil(target_text_w / 0.9),
        text_width = target_text_w,
        buttons = { { { text = "Cancel" }, { text = "Connect" } } },
      })
      local stw = hint_dlg._input_widget.text_widget
      local tbw = stw.text_widget
      assert.is_false(stw.v_scroll_bar.enable)
      assert.are.equal(tbw:getAllLineCount(), tbw:getVisLineCount())
      assert.is_true(tbw:getAllLineCount() >= 2)
    end
  )

  it(
    "accounts for _password_toggle padding when use_available_height is enabled",
    function()
      local Font = require("ui/font")
      local InputText = require("ui/widget/inputtext")
      local RenderText = require("ui/rendertext")
      local Screen = require("device").screen
      local gettext = require("gettext")

      local probe, plain_avail_dlg, avail_dlg
      finally(function()
        if avail_dlg then
          avail_dlg._input_widget:onClose()
          avail_dlg:free()
        end
        if plain_avail_dlg then
          plain_avail_dlg._input_widget:onClose()
          plain_avail_dlg:free()
        end
        if probe then
          probe:onClose()
        end
      end)

      probe = InputText:new({ text = "x", width = 200 })
      local face = InputDialog.input_face or Font:getFace("x_smallinfofont")
      local hint = gettext("password (leave empty for open networks)")
      local target_text_w = RenderText:sizeUtf8Text(0, false, face, hint).x
        + math.floor(probe.text_widget.reserved_width / 2)
      local dlg_width = math.ceil(target_text_w / 0.9)
      plain_avail_dlg = InputDialog:new({
        title = "Wi-Fi Avail",
        input = "",
        input_hint = hint,
        input_type = "text",
        text_type = "text",
        width = dlg_width,
        text_width = target_text_w,
        use_available_height = true,
        buttons = { { { text = "Cancel" }, { text = "Connect" } } },
      })
      avail_dlg = InputDialog:new({
        title = "Wi-Fi Avail",
        input = "",
        input_hint = hint,
        input_type = "text",
        text_type = "password",
        width = dlg_width,
        text_width = target_text_w,
        use_available_height = true,
        buttons = { { { text = "Cancel" }, { text = "Connect" } } },
      })
      local max_h = Screen:getHeight()
        - avail_dlg:_getReservedKeyboardHeight(avail_dlg._input_widget)
      assert.is_true(avail_dlg.dialog_frame:getSize().h <= max_h)
      assert.is_true(avail_dlg.text_height < plain_avail_dlg.text_height)
    end
  )

  it(
    "measures masked password characters rather than unmasked narrow characters",
    function()
      local Font = require("ui/font")
      local InputText = require("ui/widget/inputtext")
      local RenderText = require("ui/rendertext")

      local probe, masked_dlg
      finally(function()
        if masked_dlg then
          masked_dlg._input_widget:onClose()
          masked_dlg:free()
        end
        if probe then
          probe:onClose()
        end
      end)

      probe = InputText:new({ text = "x", width = 200 })
      local gutter = probe.text_widget.reserved_width
      local face = InputDialog.input_face or Font:getFace("x_smallinfofont")
      local w_i = RenderText:sizeUtf8Text(0, false, face, "i").x
      local w_star = RenderText:sizeUtf8Text(0, false, face, "*").x
      assert.is_true(w_star > w_i)
      local box_w = 240
      local inner_w = box_w - gutter
      local n = math.floor(inner_w / w_star) + 2
      while n * w_i > inner_w do
        box_w = box_w + 40
        inner_w = box_w - gutter
        n = math.floor(inner_w / w_star) + 2
      end
      assert.is_true(n * w_i <= inner_w)
      masked_dlg = InputDialog:new({
        title = "Masked Password",
        input = string.rep("i", n),
        input_type = "text",
        text_type = "password",
        text_width = box_w,
        buttons = { { { text = "Cancel" }, { text = "Connect" } } },
      })
      local m_stw = masked_dlg._input_widget.text_widget
      local m_tbw = m_stw.text_widget
      assert.is_false(m_stw.v_scroll_bar.enable)
      assert.is_true(m_tbw:getAllLineCount() >= 2)
      assert.are.equal(m_tbw:getAllLineCount(), m_tbw:getVisLineCount())
    end
  )

  it(
    "sizes fullscreen dialog with multi-line input_hint within available height",
    function()
      local Screen = require("device").screen

      local fs_dlg
      finally(function()
        if fs_dlg then
          fs_dlg._input_widget:onClose()
          fs_dlg:free()
        end
      end)

      fs_dlg = InputDialog:new({
        title = "Fullscreen",
        fullscreen = true,
        input = "",
        input_hint = "Line 1\nLine 2\nLine 3\nLine 4",
        buttons = { { { text = "Cancel" }, { text = "OK" } } },
      })
      local fs_max_h = Screen:getHeight()
        - fs_dlg:_getReservedKeyboardHeight(fs_dlg._input_widget)
      local fs_tbw = fs_dlg._input_widget.text_widget.text_widget
      assert.is_true(fs_dlg.dialog_frame:getSize().h <= fs_max_h)
      assert.is_false(fs_dlg._input_widget.text_widget.v_scroll_bar.enable)
      assert.are.equal(4, fs_tbw:getAllLineCount())
      assert.is_true(fs_tbw:getAllLineCount() <= fs_tbw:getVisLineCount())
    end
  )

  it(
    "restores input_hint in rendered text after clearing typed or pre-filled input",
    function()
      local hint = "Enter value"
      local function renderedText(dlg)
        local tbw = dlg._input_widget.text_widget.text_widget
        if tbw.use_xtext then
          return #tbw._xtext == 0 and "" or tbw._xtext:getText(1, #tbw._xtext)
        end
        return table.concat(tbw.charlist)
      end
      local dlgs = {}
      local function track(dlg)
        table.insert(dlgs, dlg)
        return dlg
      end
      finally(function()
        for _, dlg in ipairs(dlgs) do
          dlg._input_widget:onClose()
          dlg:free()
        end
      end)

      -- 1. Password InputDialog: type "ab", delete both -> hint, no ghost "*"
      local pw_dlg = track(InputDialog:new({
        title = "Password",
        input = "",
        input_hint = hint,
        text_type = "password",
      }))
      pw_dlg._input_widget:addChars("a")
      pw_dlg._input_widget:addChars("b")
      pw_dlg._input_widget:delChar()
      pw_dlg._input_widget:delChar()
      assert.are.equal("", pw_dlg:getInputText())
      assert.are.equal(hint, renderedText(pw_dlg))

      -- 2. Normal InputDialog: type "a", delete -> hint, not ""
      local normal_dlg = track(InputDialog:new({
        title = "Normal",
        input = "",
        input_hint = hint,
      }))
      normal_dlg._input_widget:addChars("a")
      normal_dlg._input_widget:delChar()
      assert.are.equal("", normal_dlg:getInputText())
      assert.are.equal(hint, renderedText(normal_dlg))

      -- 3. Multi-line text cleared with setInputText("") -> hint, 1 line, scrollbar disabled
      local ml_dlg = track(InputDialog:new({
        title = "Multiline",
        input = "",
        input_hint = hint,
        allow_newline = true,
      }))
      ml_dlg:setInputText("L1\nL2\nL3\nL4\nL5\nL6\nL7\nL8")
      ml_dlg:setInputText("")
      assert.are.equal("", ml_dlg:getInputText())
      assert.are.equal(hint, renderedText(ml_dlg))
      assert.are.equal(
        1,
        ml_dlg._input_widget.text_widget.text_widget:getAllLineCount()
      )
      assert.is_false(ml_dlg._input_widget.text_widget.v_scroll_bar.enable)

      -- 4. Pre-filled password InputDialog cleared with setInputText("") -> hint
      local prefilled_pw_dlg = track(InputDialog:new({
        title = "Prefilled Password",
        input = "secret",
        input_hint = hint,
        text_type = "password",
      }))
      prefilled_pw_dlg:setInputText("")
      assert.are.equal("", prefilled_pw_dlg:getInputText())
      assert.are.equal(hint, renderedText(prefilled_pw_dlg))
    end
  )
end)


