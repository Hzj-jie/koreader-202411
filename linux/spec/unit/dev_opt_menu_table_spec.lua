describe("DevOptMenuTable element", function()
  local DevOptMenuTable
  local UIManager
  local Device
  local dbg

  setup(function()
    require("commonrequire")
    UIManager = require("ui/uimanager")
    Device = require("device")
    dbg = require("dbg")
    DevOptMenuTable = require("ui/elements/dev_opt_menu_table")
  end)

  it("should return a valid developer menu options table", function()
    assert.is_table(DevOptMenuTable)
    assert.is_string(DevOptMenuTable.text)
    assert.is_table(DevOptMenuTable.sub_item_table)
  end)

  local function find_item(text)
    for _, item in ipairs(DevOptMenuTable.sub_item_table) do
      if item.text == text then
        return item
      end
    end
  end

  it("should handle Clear caches callback", function()
    local item = find_item("Clear caches")
    assert.is_not_nil(item)

    local FFIUtil = require("ffi/util")
    local DataStorage = require("datastorage")
    local orig_show = UIManager.show
    local orig_ask = UIManager.askForRestart
    local orig_purge = FFIUtil.purgeDir
    finally(function()
      FFIUtil.purgeDir = orig_purge
      UIManager.show = orig_show
      UIManager.askForRestart = orig_ask
    end)

    local shown_widget
    local asked_restart = false
    UIManager.show = function(self, w)
      shown_widget = w
    end
    UIManager.askForRestart = function()
      asked_restart = true
    end

    item.callback()
    assert.is_not_nil(shown_widget)
    local purged_dir
    FFIUtil.purgeDir = function(dir)
      purged_dir = dir
    end

    shown_widget.ok_callback()
    assert.is_true(asked_restart)
    assert.are.equal(DataStorage:getCacheDir(), purged_dir)
  end)

  it("should handle debug logging toggles", function()
    local item_dbg = find_item("Enable debug logging")
    assert.is_not_nil(item_dbg)

    local orig_debug = G_reader_settings:read("debug")
    local orig_verbose = G_reader_settings:read("debug_verbose")
    local was_dbg_on = dbg.is_on
    local was_dbg_verbose = dbg.is_verbose
    finally(function()
      G_reader_settings:save("debug", orig_debug)
      G_reader_settings:save("debug_verbose", orig_verbose)
      dbg:setVerbose(was_dbg_verbose)
      if was_dbg_on then
        dbg:turnOn()
      else
        dbg:turnOff()
      end
    end)

    G_reader_settings:makeFalse("debug")
    assert.is_false(item_dbg.checked_func())

    item_dbg.callback()
    assert.is_true(G_reader_settings:isTrue("debug"))
    assert.is_true(item_dbg.checked_func())

    item_dbg.callback()
    assert.is_false(G_reader_settings:isTrue("debug"))
    assert.is_false(item_dbg.checked_func())
  end)

  it("should handle verbose debug logging toggles", function()
    local item_vdbg = find_item("Enable verbose debug logging")
    assert.is_not_nil(item_vdbg)

    local orig_debug = G_reader_settings:read("debug")
    local orig_verbose = G_reader_settings:read("debug_verbose")
    local was_dbg_verbose = dbg.is_verbose
    finally(function()
      G_reader_settings:save("debug", orig_debug)
      G_reader_settings:save("debug_verbose", orig_verbose)
      dbg:setVerbose(was_dbg_verbose)
    end)

    G_reader_settings:makeFalse("debug")
    assert.is_false(item_vdbg.enabled_func())

    G_reader_settings:makeTrue("debug")
    assert.is_true(item_vdbg.enabled_func())

    G_reader_settings:makeFalse("debug_verbose")
    assert.is_false(item_vdbg.checked_func())

    item_vdbg.callback()
    assert.is_true(G_reader_settings:isTrue("debug_verbose"))
    assert.is_true(item_vdbg.checked_func())

    item_vdbg.callback()
    assert.is_false(G_reader_settings:isTrue("debug_verbose"))
    assert.is_false(item_vdbg.checked_func())
  end)

  it("should handle Disable C blitter item", function()
    local item = find_item("Disable C blitter")
    assert.is_not_nil(item)

    assert.is_boolean(item.enabled_func())
    assert.is_boolean(item.checked_func())

    local prev = G_reader_settings:isTrue("dev_no_c_blitter")
    item.callback()
    assert.are_not_equal(prev, G_reader_settings:isTrue("dev_no_c_blitter"))
    item.callback()
    assert.are.equal(prev, G_reader_settings:isTrue("dev_no_c_blitter"))
  end)

  it("should handle Anti-alias rounded corners toggle", function()
    local item = find_item("Anti-alias rounded corners")
    assert.is_not_nil(item)

    local prev = item.checked_func()
    item.callback()
    assert.are_not_equal(prev, item.checked_func())
    item.callback()
    assert.are.equal(prev, item.checked_func())
  end)

  it("should handle Disable enhanced UI text shaping (xtext)", function()
    local item = find_item("Disable enhanced UI text shaping (xtext)")
    assert.is_not_nil(item)

    local asked_restart = false
    local orig_ask = UIManager.askForRestart
    UIManager.askForRestart = function()
      asked_restart = true
    end

    local prev = item.checked_func()
    item.callback()
    assert.is_true(asked_restart)
    assert.are_not_equal(prev, item.checked_func())
    item.callback()
    assert.are.equal(prev, item.checked_func())

    UIManager.askForRestart = orig_ask
  end)

  it(
    "should handle UI layout mirroring and text direction sub-items",
    function()
      local item = find_item("UI layout mirroring and text direction")
      assert.is_not_nil(item)
      assert.is_table(item.sub_item_table)

      local asked_restart = false
      local orig_ask = UIManager.askForRestart
      UIManager.askForRestart = function()
        asked_restart = true
      end

      for _, sub in ipairs(item.sub_item_table) do
        assert.is_string(sub.text)
        local prev = sub.checked_func()
        sub.callback()
        assert.is_true(asked_restart)
        assert.are_not_equal(prev, sub.checked_func())
        sub.callback()
        assert.are.equal(prev, sub.checked_func())
      end

      UIManager.askForRestart = orig_ask
    end
  )

  it("should handle CRE call cache item and hold callback", function()
    local item
    for _, it in ipairs(DevOptMenuTable.sub_item_table) do
      if it.text_func and it.hold_callback then
        item = it
        break
      end
    end
    assert.is_not_nil(item)

    G_reader_settings:makeTrue("use_cre_call_cache")
    G_reader_settings:makeFalse("use_cre_call_cache_log_stats")
    assert.is_string(item.text_func())
    assert.is_true(item.checked_func())

    G_reader_settings:makeTrue("use_cre_call_cache_log_stats")
    assert.is_true(item.text_func():find("stats") ~= nil)

    item.callback()
    assert.is_false(item.checked_func())
    item.callback()
    assert.is_true(item.checked_func())

    local updated = false
    local mock_menu = {
      updateItems = function()
        updated = true
      end,
    }
    item.hold_callback(mock_menu)
    assert.is_true(updated)
  end)

  it("should handle Dump the fontlist cache callback", function()
    local item = find_item("Dump the fontlist cache")
    assert.is_not_nil(item)
    item.callback()
  end)

  it(
    "should dynamically load platform-specific options under different devices",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local FontList = require("fontlist")
      local gettext = require("gettext")

      local orig_is_kobo = Device.isKobo
      local orig_is_sunxi = Device.isSunxi
      local orig_has_color = Device.hasColorScreen
      local orig_has_eink = Device.hasEinkScreen
      local orig_can_hw_dither = Device.canHWDither
      local orig_is_remarkable = Device.isRemarkable
      local orig_is_pocketbook = Device.isPocketBook
      local orig_is_android = Device.isAndroid
      local orig_can_toggle_led = Device.canToggleChargingLED
      local orig_is_b288 = Device.isB288SoC
      local orig_has_reliable_wait = Device.hasReliableMxcWaitFor
      local orig_test = Device.test
      local orig_menu_mod = package.loaded["ui/elements/dev_opt_menu_table"]
      local orig_show = UIManager.show
      local orig_ask = UIManager.askForRestart
      local orig_dirty = UIManager.setDirty
      local orig_dump_fontlist = FontList.dumpFontList
      local orig_enable_cbb = Blitbuffer.enableCBB
      local orig_toggle_hw = Device.screen.toggleHWDithering
      local orig_toggle_sw = Device.screen.toggleSWDithering
      local orig_hw_dithering = Device.screen.hw_dithering
      local orig_sw_dithering = Device.screen.sw_dithering
      local was_dbg_on = dbg.is_on
      local was_dbg_verbose = dbg.is_verbose

      local setting_keys = {
        "debug",
        "debug_verbose",
        "dev_abort_on_crash",
        "dev_no_c_blitter",
        "dev_no_hw_dither",
        "dev_no_sw_dither",
        "no_cfa_post_processing",
        "anti_alias_ui",
        "mxcfb_bypass_wait_for",
        "pb_ignore_b288_quirks",
        "use_xtext",
        "use_cre_call_cache",
        "pm_debug_entry_failure",
      }
      local orig_settings = {}
      for _, k in ipairs(setting_keys) do
        orig_settings[k] = G_reader_settings:read(k)
      end

      finally(function()
        Device.isKobo = orig_is_kobo
        Device.isSunxi = orig_is_sunxi
        Device.hasColorScreen = orig_has_color
        Device.hasEinkScreen = orig_has_eink
        Device.canHWDither = orig_can_hw_dither
        Device.isRemarkable = orig_is_remarkable
        Device.isPocketBook = orig_is_pocketbook
        Device.isAndroid = orig_is_android
        Device.canToggleChargingLED = orig_can_toggle_led
        Device.isB288SoC = orig_is_b288
        Device.hasReliableMxcWaitFor = orig_has_reliable_wait
        Device.test = orig_test
        package.loaded["ui/elements/dev_opt_menu_table"] = orig_menu_mod
        UIManager.show = orig_show
        UIManager.askForRestart = orig_ask
        UIManager.setDirty = orig_dirty
        FontList.dumpFontList = orig_dump_fontlist
        Blitbuffer.enableCBB = orig_enable_cbb
        Device.screen.toggleHWDithering = orig_toggle_hw
        Device.screen.toggleSWDithering = orig_toggle_sw
        Device.screen.hw_dithering = orig_hw_dithering
        Device.screen.sw_dithering = orig_sw_dithering
        dbg:setVerbose(was_dbg_verbose)
        if was_dbg_on then
          dbg:turnOn()
        else
          dbg:turnOff()
        end
        for _, k in ipairs(setting_keys) do
          G_reader_settings:save(k, orig_settings[k])
        end
        Blitbuffer:enableCBB(G_reader_settings:nilOrFalse("dev_no_c_blitter"))
      end)

      local shown_count = 0
      local restart_count = 0
      local device_test_called = false
      local cbb_calls = 0
      UIManager.show = function()
        shown_count = shown_count + 1
      end
      UIManager.askForRestart = function()
        restart_count = restart_count + 1
      end
      UIManager.setDirty = function() end
      FontList.dumpFontList = function() end
      Blitbuffer.enableCBB = function()
        cbb_calls = cbb_calls + 1
      end
      Device.screen.toggleHWDithering = function(self_s, val)
        if val == nil then
          self_s.hw_dithering = not self_s.hw_dithering
        else
          self_s.hw_dithering = val
        end
      end
      Device.screen.toggleSWDithering = function(self_s, val)
        if val == nil then
          self_s.sw_dithering = not self_s.sw_dithering
        else
          self_s.sw_dithering = val
        end
      end

      Device.isKobo = function()
        return true
      end
      Device.isSunxi = function()
        return false
      end
      Device.hasColorScreen = function()
        return true
      end
      Device.hasEinkScreen = function()
        return true
      end
      Device.canHWDither = function()
        return true
      end
      Device.isRemarkable = function()
        return true
      end
      Device.isPocketBook = function()
        return true
      end
      Device.isAndroid = function()
        return true
      end
      Device.canToggleChargingLED = function()
        return true
      end
      Device.isB288SoC = function()
        return true
      end
      Device.hasReliableMxcWaitFor = function()
        return false
      end
      Device.test = function()
        device_test_called = true
      end

      package.loaded["ui/elements/dev_opt_menu_table"] = nil
      local custom_menu = require("ui/elements/dev_opt_menu_table")
      assert.is_table(custom_menu)

      local seen_texts = {}
      for _, it in ipairs(custom_menu.sub_item_table) do
        if it.text then
          seen_texts[it.text] = it
        elseif it.text_func then
          seen_texts[it.text_func()] = it
        end
        if it.checked_func then
          assert.is_boolean(it.checked_func())
        end
        if it.enabled_func then
          assert.is_boolean(it.enabled_func())
        end
        if it.callback then
          it.callback()
        end
      end

      assert.is_table(seen_texts[gettext("Always abort on crash")])
      assert.is_table(seen_texts[gettext("Disable HW dithering")])
      assert.is_table(seen_texts[gettext("Disable SW dithering")])
      assert.is_table(seen_texts[gettext("Disable CFA post-processing")])
      assert.is_table(seen_texts[gettext("Bypass the WAIT_FOR ioctls")])
      assert.is_table(seen_texts[gettext("Ignore feature bans on B288 SoCs")])
      assert.is_table(seen_texts[gettext("Start compatibility test")])
      assert.is_table(
        seen_texts[gettext("Turn on the LED on PM entry failure")]
      )
      assert.is_true(device_test_called)
      assert.is_true(restart_count >= 5)
      assert.are.equal(1, shown_count)
      assert.are.equal(1, cbb_calls)
    end
  )
end)
