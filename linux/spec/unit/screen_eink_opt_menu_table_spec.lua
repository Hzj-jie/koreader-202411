describe("Screen Eink Opt Menu Table Spec", function()
  local EinkSettingsTable
  local Device

  setup(function()
    require("commonrequire")
    Device = require("device")
    EinkSettingsTable = require("ui/elements/screen_eink_opt_menu_table")
  end)

  it("should provide eink settings menu structure", function()
    assert.is_table(EinkSettingsTable)
    assert.is_string(EinkSettingsTable.text)
    assert.is_table(EinkSettingsTable.sub_item_table)
  end)

  it("should handle low_pan_rate and avoid_flashing_ui options", function()
    local gettext = require("gettext")
    local orig_low_pan = G_reader_settings:read("low_pan_rate")
    local orig_avoid_flash = G_reader_settings:read("avoid_flashing_ui")
    finally(function()
      if orig_low_pan == nil then
        G_reader_settings:delete("low_pan_rate")
      else
        G_reader_settings:save("low_pan_rate", orig_low_pan)
      end
      if orig_avoid_flash == nil then
        G_reader_settings:delete("avoid_flashing_ui")
      else
        G_reader_settings:save("avoid_flashing_ui", orig_avoid_flash)
      end
    end)

    local target_texts = {
      [gettext("Use lower refresh rate when appropriate")] = true,
      [gettext("Avoid mandatory black flashes in UI")] = true,
    }
    local matched = 0
    for _, item in ipairs(EinkSettingsTable.sub_item_table) do
      if target_texts[item.text] then
        matched = matched + 1
        local before = item.checked_func()
        assert.is_boolean(before)
        item.callback()
        assert.are.equal(not before, item.checked_func())
        item.callback()
        assert.are.equal(before, item.checked_func())
      end
    end
    assert.are.equal(2, matched)
  end)

  it("should support waveform_level when Screen.wf_level_max > 0", function()
    local UIManager = require("ui/uimanager")
    local Screen = Device.screen
    local orig_max = Screen.wf_level_max
    local orig_wf_level = Screen.wf_level
    local orig_wf_setting = G_reader_settings:read("wf_level")
    local restart_stub = stub(UIManager, "askForRestartOrReload")
    finally(function()
      restart_stub:revert()
      Screen.wf_level_max = orig_max
      Screen.wf_level = orig_wf_level
      if orig_wf_setting == nil then
        G_reader_settings:delete("wf_level")
      else
        G_reader_settings:save("wf_level", orig_wf_setting)
      end
      package.loaded["ui/elements/waveform_level"] = nil
    end)

    Screen.wf_level_max = 3
    package.loaded["ui/elements/waveform_level"] = nil
    local WaveformLevel = require("ui/elements/waveform_level")
    assert.is_table(WaveformLevel)
    assert.is_table(WaveformLevel.sub_item_table)
    assert.are_equal(4, #WaveformLevel.sub_item_table)

    for idx, item in ipairs(WaveformLevel.sub_item_table) do
      item.callback()
      assert.are.equal(idx - 1, Screen.wf_level)
      assert.are.equal(idx - 1, G_reader_settings:read("wf_level"))
      assert.is_true(item.checked_func())
    end
    assert.stub(restart_stub).was_called(4)
  end)
end)
