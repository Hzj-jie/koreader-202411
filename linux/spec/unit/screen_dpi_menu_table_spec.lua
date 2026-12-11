describe("Screen DPI Menu Table Spec", function()
  local ScreenDPIMenuTable
  local Device
  local Screen
  local UIManager
  local gettext
  local T

  setup(function()
    require("commonrequire")
    Device = require("device")
    Screen = Device.screen
    UIManager = require("ui/uimanager")
    gettext = require("gettext")
    T = require("ffi/util").template
    ScreenDPIMenuTable = require("ui/elements/screen_dpi_menu_table")
  end)

  local saved_state

  before_each(function()
    saved_state = {
      screen_dpi = G_reader_settings:readInt("screen_dpi"),
      custom_dpi = G_reader_settings:readInt("custom_screen_dpi"),
      dpi = Screen.dpi_override and Screen:getDPI() or nil,
      ask = UIManager.askForRestart,
      show = UIManager.show,
    }
  end)

  after_each(function()
    UIManager.askForRestart = saved_state.ask
    UIManager.show = saved_state.show
    G_reader_settings:save("screen_dpi", saved_state.screen_dpi)
    G_reader_settings:save("custom_screen_dpi", saved_state.custom_dpi)
    Device:setScreenDPI(saved_state.dpi)
  end)

  it("provides expected localized title and subitem labels", function()
    assert.is_table(ScreenDPIMenuTable)
    assert.are.equal(
      gettext("Size of user interface (Screen DPI)"),
      ScreenDPIMenuTable.text
    )
    assert.is_table(ScreenDPIMenuTable.sub_item_table)
    assert.are.equal(8, #ScreenDPIMenuTable.sub_item_table)

    local auto_item = ScreenDPIMenuTable.sub_item_table[1]
    assert.are.equal(
      T(gettext("Normal - Auto DPI (%1)"), Device:getDeviceScreenDPI() or 160),
      auto_item.text
    )
    assert.is_string(auto_item.help_text)

    local expected_presets = {
      { gettext("Small"), 120 },
      { gettext("Medium"), 160 },
      { gettext("Large"), 240 },
      { gettext("Extra Large"), 320 },
      { gettext("Extra-Extra Large"), 480 },
      { gettext("Extra-Extra-Extra Large"), 640 },
    }
    for idx, entry in ipairs(expected_presets) do
      local item = ScreenDPIMenuTable.sub_item_table[idx + 1]
      assert.are.equal(T(gettext("%1 (%2 DPI)"), entry[1], entry[2]), item.text)
    end
  end)

  it(
    "reads Device:getDeviceScreenDPI for Auto DPI label with 160 fallback",
    function()
      local orig_mod = package.loaded["ui/elements/screen_dpi_menu_table"]
      local orig_get_device_dpi = Device.getDeviceScreenDPI
      finally(function()
        Device.getDeviceScreenDPI = orig_get_device_dpi
        package.loaded["ui/elements/screen_dpi_menu_table"] = orig_mod
      end)

      Device.getDeviceScreenDPI = function()
        return 212
      end
      Device:setScreenDPI(320)
      package.loaded["ui/elements/screen_dpi_menu_table"] = nil
      local dev_menu = require("ui/elements/screen_dpi_menu_table")
      assert.are.equal(
        T(gettext("Normal - Auto DPI (%1)"), 212),
        dev_menu.sub_item_table[1].text
      )

      Device.getDeviceScreenDPI = function()
        return nil
      end
      package.loaded["ui/elements/screen_dpi_menu_table"] = nil
      local fallback_menu = require("ui/elements/screen_dpi_menu_table")
      assert.are.equal(
        T(gettext("Normal - Auto DPI (%1)"), 160),
        fallback_menu.sub_item_table[1].text
      )
    end
  )

  it("handles Auto DPI selection and callbacks", function()
    local auto_item = ScreenDPIMenuTable.sub_item_table[1]

    local restart_asked = false
    UIManager.askForRestart = function()
      restart_asked = true
    end

    assert.is_nil(Screen.dpi_override)
    Device:setScreenDPI(240)
    assert.is_false(auto_item.checked_func())

    auto_item.callback()
    assert.is_true(restart_asked)
    assert.is_nil(Screen.dpi_override)
    assert.is_nil(G_reader_settings:readInt("screen_dpi"))
    assert.is_true(auto_item.checked_func())
  end)

  it("handles predefined DPI item callbacks and checked functions", function()
    local restart_asked
    UIManager.askForRestart = function()
      restart_asked = true
    end
    G_reader_settings:save("custom_screen_dpi", nil)

    local preset_dpis = { 120, 160, 240, 320, 480, 640 }
    for idx, expected_dpi in ipairs(preset_dpis) do
      local item = ScreenDPIMenuTable.sub_item_table[idx + 1]
      restart_asked = false
      item.callback()
      assert.is_true(restart_asked)
      assert.are.equal(expected_dpi, G_reader_settings:readInt("screen_dpi"))
      assert.is_true(item.checked_func())
    end

    -- Predefined item stays unchecked when equal to custom_screen_dpi.
    G_reader_settings:save("custom_screen_dpi", 640)
    assert.is_false(ScreenDPIMenuTable.sub_item_table[7].checked_func())
  end)

  it(
    "handles Custom DPI text_func, callback, and hold_callback cleanly",
    function()
      local custom_item = ScreenDPIMenuTable.sub_item_table[8]
      assert.is_table(custom_item)

      local shown_widget
      local updated_items = 0
      local restart_count = 0
      UIManager.show = function(self, w)
        shown_widget = w
      end
      UIManager.askForRestart = function()
        restart_count = restart_count + 1
      end

      local dummy_menu = {
        updateItems = function()
          updated_items = updated_items + 1
        end,
      }

      Device:setScreenDPI(nil)
      G_reader_settings:save("custom_screen_dpi", nil)
      assert.are.equal(gettext("Custom DPI"), custom_item.text_func())
      assert.is_falsy(custom_item.checked_func())

      custom_item.callback(dummy_menu)
      assert.is_table(shown_widget)
      assert.are.equal(0, restart_count)

      shown_widget.callback({ value = 300 })
      assert.are.equal(300, G_reader_settings:readInt("custom_screen_dpi"))
      assert.are.equal(300, G_reader_settings:readInt("screen_dpi"))
      assert.are.equal(1, restart_count)
      assert.are.equal(1, updated_items)
      assert.are.equal(
        T(gettext("Custom DPI: %1 (hold to set)"), 300),
        custom_item.text_func()
      )
      assert.is_true(custom_item.checked_func())

      -- Switching back to Auto clears checked state; tapping Custom re-applies.
      Device:setScreenDPI(nil)
      assert.is_falsy(custom_item.checked_func())
      custom_item.callback(dummy_menu)
      assert.are.equal(300, G_reader_settings:readInt("screen_dpi"))
      assert.are.equal(2, restart_count)

      shown_widget = nil
      custom_item.hold_callback(dummy_menu)
      assert.is_table(shown_widget)
    end
  )
end)
