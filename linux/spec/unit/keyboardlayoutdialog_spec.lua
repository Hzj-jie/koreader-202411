describe("KeyboardLayoutDialog UI component", function()
  local KeyboardLayoutDialog, Device, Screen

  setup(function()
    require("commonrequire")
    package.unloadAll()
    Device = require("device")
    require("document/canvascontext"):init(Device)
    Screen = Device.screen

    KeyboardLayoutDialog = require("ui/widget/keyboardlayoutdialog")
  end)

  before_each(function()
    _G.G_reader_settings = require("luasettings"):extend({
      data = {},
      readTableRef = function(self, _key)
        return { "en_US" }
      end,
      read = function(self, _key)
        return "en_US"
      end,
      readStr = function(self, _key)
        return "en_US"
      end,
    })
  end)

  it(
    "should instantiate without crashing when parent and keyboard state are mocked",
    function()
      local mock_keyboard = {
        lang_to_keyboard_layout = {
          en_US = {},
          fr_FR = {},
        },
        getKeyboardLayout = function()
          return "en_US"
        end,
      }
      local mock_parent = {
        keyboard = mock_keyboard,
      }
      local mock_keyboard_state = {}

      local dialog
      assert.has_no.errors(function()
        dialog = KeyboardLayoutDialog:new({
          parent = mock_parent,
          keyboard_state = mock_keyboard_state,
        })
      end)
      assert.is_not_nil(dialog)
      assert.is_not_nil(dialog.title_bar)
    end
  )

  it(
    "should initialize, run callbacks with self, and clear parent ref on close",
    function()
      local mock_keyboard = {
        getKeyboardLayout = function()
          return "en_US"
        end,
        setKeyboardLayout = spy.new(function() end),
        lang_to_keyboard_layout = { en_US = {}, fr_FR = {} },
      }
      local mock_parent = {
        keyboard = mock_keyboard,
        keyboard_layout_dialog = nil,
      }

      local dialog
      dialog = KeyboardLayoutDialog:new({
        parent = mock_parent,
        keyboard_state = {},
      })
      mock_parent.keyboard_layout_dialog = dialog

      -- Check init worked
      assert.is_not_nil(dialog.radio_button_table)
      assert.is_not_nil(dialog.button_table)

      -- Mock UIManager:close
      local UIManager = require("ui/uimanager")
      local old_close = UIManager.close
      local close_calls = {}
      UIManager.close = function(self, widget)
        table.insert(close_calls, { self, widget })
      end

      -- Find "Switch to layout" button
      local switch_btn = dialog.button_table.buttons_layout[1][2]
      assert.is_not_nil(switch_btn)

      -- Mock selection
      dialog.radio_button_table.checked_button = { provider = "fr_FR" }

      switch_btn.callback()

      -- Verify setKeyboardLayout was called with "fr_FR"
      assert
        .spy(mock_keyboard.setKeyboardLayout)
        .was_called_with(mock_keyboard, "fr_FR")
      -- Verify UIManager:close was called with dialog (self)
      assert.are.equal(1, #close_calls)
      assert.are.equal(UIManager, close_calls[1][1])
      assert.are.equal(dialog, close_calls[1][2])

      -- Trigger onClose to verify leak fix
      dialog:onClose()
      assert.is_nil(mock_parent.keyboard_layout_dialog)

      UIManager.close = old_close
    end
  )

  it(
    "should instantiate with only one language layout in lang_to_keyboard_layout",
    function()
      local mock_keyboard = {
        lang_to_keyboard_layout = {
          en_US = {},
        },
        getKeyboardLayout = function()
          return "en_US"
        end,
      }
      local mock_parent = {
        keyboard = mock_keyboard,
      }
      local mock_keyboard_state = {}

      local dialog = KeyboardLayoutDialog:new({
        parent = mock_parent,
        keyboard_state = mock_keyboard_state,
      })
      assert.is_not_nil(dialog)
      assert.is_not_nil(dialog.radio_button_table)
      -- The table has one row containing one radio button
      assert.is.same(1, #dialog.radio_button_table.radio_buttons)
    end
  )

  it("should throw error when lang_to_keyboard_layout is empty", function()
    local mock_keyboard = {
      lang_to_keyboard_layout = {},
      getKeyboardLayout = function()
        return nil
      end,
    }
    local mock_parent = {
      keyboard = mock_keyboard,
    }
    local mock_keyboard_state = {}

    assert.has.errors(function()
      KeyboardLayoutDialog:new({
        parent = mock_parent,
        keyboard_state = mock_keyboard_state,
      })
    end)
  end)

  it("should throw error when lang_to_keyboard_layout is nil", function()
    local mock_keyboard = {
      lang_to_keyboard_layout = nil,
      getKeyboardLayout = function()
        return nil
      end,
    }
    local mock_parent = {
      keyboard = mock_keyboard,
    }
    local mock_keyboard_state = {}

    assert.has.errors(function()
      KeyboardLayoutDialog:new({
        parent = mock_parent,
        keyboard_state = mock_keyboard_state,
      })
    end)
  end)

  it(
    "should throw error when lang_to_keyboard_layout is invalid (not a table)",
    function()
      local mock_keyboard = {
        lang_to_keyboard_layout = "invalid_string_type",
        getKeyboardLayout = function()
          return nil
        end,
      }
      local mock_parent = {
        keyboard = mock_keyboard,
      }
      local mock_keyboard_state = {}

      assert.has.errors(function()
        KeyboardLayoutDialog:new({
          parent = mock_parent,
          keyboard_state = mock_keyboard_state,
        })
      end)
    end
  )

  it(
    "configures ScrollableContainer with step_scroll_grid, hide_truncated_grid_items, and radio-only onFocusMove",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local UIManager = require("ui/uimanager")
      local orig_has_dpad = Device.hasDPad
      local orig_set_dirty = UIManager.setDirty
      local orig_nil_or_true = _G.G_reader_settings.nilOrTrue
      local orig_is_true = _G.G_reader_settings.isTrue
      local orig_has = _G.G_reader_settings.has
      Device.hasDPad = function()
        return true
      end
      UIManager.setDirty = function() end
      _G.G_reader_settings.nilOrTrue = function()
        return true
      end
      _G.G_reader_settings.isTrue = function()
        return false
      end
      _G.G_reader_settings.has = function()
        return false
      end
      local dialog, bb
      finally(function()
        if bb then
          bb:free()
        end
        if dialog then
          dialog.scroll_container:onClose()
        end
        Device.hasDPad = orig_has_dpad
        UIManager.setDirty = orig_set_dirty
        _G.G_reader_settings.nilOrTrue = orig_nil_or_true
        _G.G_reader_settings.isTrue = orig_is_true
        _G.G_reader_settings.has = orig_has
      end)

      local langs = {}
      for i = 1, 25 do
        langs[string.format("l%02d_XX", i)] = {}
      end
      dialog = KeyboardLayoutDialog:new({
        parent = {
          keyboard = {
            lang_to_keyboard_layout = langs,
            getKeyboardLayout = function()
              return "l01_XX"
            end,
          },
        },
        keyboard_state = {},
      })
      assert.is_true(dialog.scroll_container.hide_truncated_grid_items)
      assert.is_table(dialog.scroll_container.step_scroll_grid)
      assert.are.equal(
        dialog.scroll_container,
        dialog.radio_button_table.scroll_container
      )

      -- Moving focus before the first paintTo must not crash on uninitialized scroll_container.
      assert.is_true(dialog.scroll_container:unpainted())
      for _ = 1, 20 do
        assert.is_true(dialog:onFocusMove({ 0, 1 }))
      end
      for _ = 1, 20 do
        dialog:onFocusMove({ 0, -1 })
      end

      bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
      dialog:paintTo(bb, 0, 0)
      assert.are.equal(0, dialog.scroll_container:getScrolledOffset().y)

      for _ = 1, 20 do
        assert.is_true(dialog:onFocusMove({ 0, 1 }))
      end
      assert.is_true(dialog.scroll_container:getScrolledOffset().y > 0)

      -- Moving onto bottom button_table must not scroll radio_button_table.
      for _ = 1, 6 do
        dialog:onFocusMove({ 0, 1 })
      end
      local y_after_radio = dialog.scroll_container:getScrolledOffset().y
      dialog:onFocusMove({ 1, 0 })
      assert.are.equal(y_after_radio, dialog.scroll_container:getScrolledOffset().y)
    end
  )
end)
