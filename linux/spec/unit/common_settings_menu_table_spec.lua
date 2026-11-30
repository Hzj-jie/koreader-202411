describe("Common Settings Menu Table Spec", function()
  local common_settings
  local Device
  local DocSettings
  local Event
  local InfoMessage
  local UIManager
  local Screen

  setup(function()
    require("commonrequire")
    Device = require("device")
    DocSettings = require("docsettings")
    Event = require("ui/event")
    InfoMessage = require("ui/widget/infomessage")
    UIManager = require("ui/uimanager")
    Screen = Device.screen
    common_settings = require("ui/elements/common_settings_menu_table")
  end)

  it("should provide top-level menu definitions", function()
    assert.is_table(common_settings)
    assert.is_table(common_settings.network)
    assert.is_table(common_settings.screen)
    assert.is_table(common_settings.navigation)
    assert.is_table(common_settings.document)
    assert.is_table(common_settings.device)
  end)

  it("should handle night mode toggles and event broadcasts", function()
    assert.is_table(common_settings.night_mode)
    local broadcast_events = {}
    local orig_broadcast = UIManager.broadcastEvent
    finally(function()
      UIManager.broadcastEvent = orig_broadcast
      G_reader_settings:delete("night_mode")
    end)

    G_reader_settings:save("night_mode", false)
    assert.is_false(common_settings.night_mode.checked_func())

    UIManager.broadcastEvent = function(self, ev)
      table.insert(broadcast_events, ev)
    end

    common_settings.night_mode.callback()
    assert.are.equal(1, #broadcast_events)
    assert.are.equal("onToggleNightMode", broadcast_events[1].handler)

    G_reader_settings:save("night_mode", true)
    assert.is_true(common_settings.night_mode.checked_func())
  end)

  it("should handle frontlight dialog callback", function()
    assert.is_table(common_settings.frontlight)
    local broadcast_events = {}
    local orig_broadcast = UIManager.broadcastEvent
    finally(function()
      UIManager.broadcastEvent = orig_broadcast
    end)

    UIManager.broadcastEvent = function(self, ev)
      table.insert(broadcast_events, ev)
    end
    common_settings.frontlight.callback()
    assert.are.equal(1, #broadcast_events)
    assert.are.equal("onShowFlDialog", broadcast_events[1].handler)
  end)

  it("should handle charging LED and sleepcover options", function()
    local orig_can_toggle_led = rawget(Device, "canToggleChargingLED")
    local orig_is_kobo = rawget(Device, "isKobo")
    local orig_ask = UIManager.askForRestart
    local orig_module = package.loaded["ui/elements/common_settings_menu_table"]
    finally(function()
      Device.canToggleChargingLED = orig_can_toggle_led
      Device.isKobo = orig_is_kobo
      UIManager.askForRestart = orig_ask
      package.loaded["ui/elements/common_settings_menu_table"] = orig_module
      G_reader_settings:delete("enable_charging_led")
      G_reader_settings:delete("ignore_power_sleepcover")
      G_reader_settings:delete("ignore_open_sleepcover")
    end)

    Device.canToggleChargingLED = function()
      return true
    end
    Device.isKobo = function()
      return true
    end
    package.loaded["ui/elements/common_settings_menu_table"] = nil
    local reloaded = require("ui/elements/common_settings_menu_table")

    assert.is_table(reloaded.charging_led)
    G_reader_settings:save("enable_charging_led", true)
    assert.is_true(reloaded.charging_led.checked_func())
    reloaded.charging_led.callback()
    assert.is_false(reloaded.charging_led.checked_func())

    local ask_count = 0
    UIManager.askForRestart = function()
      ask_count = ask_count + 1
    end

    assert.is_table(reloaded.ignore_sleepcover)
    assert.is_table(reloaded.ignore_open_sleepcover)
    G_reader_settings:save("ignore_power_sleepcover", false)
    G_reader_settings:save("ignore_open_sleepcover", true)
    assert.is_false(reloaded.ignore_sleepcover.checked_func())
    assert.is_true(reloaded.ignore_open_sleepcover.checked_func())

    reloaded.ignore_sleepcover.callback()
    assert.is_true(reloaded.ignore_sleepcover.checked_func())
    assert.is_false(reloaded.ignore_open_sleepcover.checked_func())
    assert.are.equal(1, ask_count)

    reloaded.ignore_open_sleepcover.callback()
    assert.is_true(reloaded.ignore_open_sleepcover.checked_func())
    assert.is_false(reloaded.ignore_sleepcover.checked_func())
    assert.are.equal(2, ask_count)
  end)

  it("should handle Kindle cover events option", function()
    local PowerD = Device:getPowerDevice()
    local orig_is_kindle = rawget(Device, "isKindle")
    local orig_has_hall = rawget(PowerD, "hasHallSensor")
    local orig_hall_enabled = rawget(PowerD, "isHallSensorEnabled")
    local orig_toggle_hall = rawget(PowerD, "onToggleHallSensor")
    local orig_module = package.loaded["ui/elements/common_settings_menu_table"]
    finally(function()
      Device.isKindle = orig_is_kindle
      PowerD.hasHallSensor = orig_has_hall
      PowerD.isHallSensorEnabled = orig_hall_enabled
      PowerD.onToggleHallSensor = orig_toggle_hall
      package.loaded["ui/elements/common_settings_menu_table"] = orig_module
    end)

    local hall_enabled = true
    Device.isKindle = function()
      return true
    end
    PowerD.hasHallSensor = function()
      return true
    end
    PowerD.isHallSensorEnabled = function()
      return hall_enabled
    end
    PowerD.onToggleHallSensor = function()
      hall_enabled = not hall_enabled
    end
    package.loaded["ui/elements/common_settings_menu_table"] = nil
    local reloaded = require("ui/elements/common_settings_menu_table")

    assert.is_table(reloaded.cover_events)
    assert.is_false(reloaded.cover_events.checked_func())
    reloaded.cover_events.callback()
    assert.is_true(reloaded.cover_events.checked_func())
    reloaded.cover_events.callback()
    assert.is_false(reloaded.cover_events.checked_func())
  end)

  it("should handle taps and gestures ignore hold corners", function()
    assert.is_table(common_settings.ignore_hold_corners)
    local broadcast_events = {}
    local orig_broadcast = UIManager.broadcastEvent
    finally(function()
      UIManager.broadcastEvent = orig_broadcast
      G_reader_settings:delete("ignore_hold_corners")
    end)

    G_reader_settings:save("ignore_hold_corners", false)
    assert.is_false(common_settings.ignore_hold_corners.checked_func())

    UIManager.broadcastEvent = function(self, ev)
      table.insert(broadcast_events, ev)
    end
    common_settings.ignore_hold_corners.callback()
    assert.are.equal(1, #broadcast_events)
    assert.are.equal("onIgnoreHoldCorners", broadcast_events[1].handler)
  end)

  it("should handle disable out of order input tap setting", function()
    assert.is_table(common_settings.disable_out_of_order_tap)
    G_reader_settings:save("disable_out_of_order_input", true)
    assert.is_true(common_settings.disable_out_of_order_tap.checked_func())
    common_settings.disable_out_of_order_tap.callback()
    assert.is_false(common_settings.disable_out_of_order_tap.checked_func())
    common_settings.disable_out_of_order_tap.callback()
    assert.is_true(common_settings.disable_out_of_order_tap.checked_func())
  end)

  it("should handle navigation back_to_exit settings", function()
    assert.is_table(common_settings.back_to_exit)
    assert.is_string(common_settings.back_to_exit.text_func())

    for _, item in ipairs(common_settings.back_to_exit.sub_item_table) do
      item.callback()
      assert.is_true(item.checked_func())
    end
  end)

  it("should handle navigation back_in_filemanager settings", function()
    assert.is_table(common_settings.back_in_filemanager)
    assert.is_string(common_settings.back_in_filemanager.text_func())

    for _, item in ipairs(common_settings.back_in_filemanager.sub_item_table) do
      if item.text_func then
        assert.is_string(item.text_func())
      end
      item.callback()
      assert.is_true(item.checked_func())
    end
  end)

  it("should handle navigation back_in_reader settings", function()
    assert.is_table(common_settings.back_in_reader)
    assert.is_string(common_settings.back_in_reader.text_func())

    for _, item in ipairs(common_settings.back_in_reader.sub_item_table) do
      if item.text_func then
        assert.is_string(item.text_func())
      end
      item.callback()
      assert.is_true(item.checked_func())
    end
  end)

  it(
    "should handle opening_page_location_stack and skim_dialog_position",
    function()
      assert.is_table(common_settings.opening_page_location_stack)
      G_reader_settings:save("opening_page_location_stack", false)
      assert.is_false(
        common_settings.opening_page_location_stack.checked_func()
      )
      common_settings.opening_page_location_stack.callback()
      assert.is_true(common_settings.opening_page_location_stack.checked_func())

      assert.is_table(common_settings.skim_dialog_position)
      assert.is_string(common_settings.skim_dialog_position.text_func())
      for _, item in ipairs(common_settings.skim_dialog_position.sub_item_table) do
        item.callback()
        assert.is_true(item.checked_func())
      end
    end
  )

  it(
    "should handle document metadata location submenu and callbacks",
    function()
      assert.is_table(common_settings.document_metadata_location)
      assert.is_string(common_settings.document_metadata_location.text_func())

      local shown = {}
      local orig_show = UIManager.show
      UIManager.show = function(self, widget)
        table.insert(shown, widget)
      end

      for _, item in
        ipairs(common_settings.document_metadata_location.sub_item_table)
      do
        if item.text_func then
          assert.is_string(item.text_func())
        end
        if item.enabled_func then
          item.enabled_func()
        end
        if item.callback then
          item.callback()
        end
      end

      -- Test switching between doc, dir, and hash locations
      G_reader_settings:save("document_metadata_folder", "doc")
      for _, item in
        ipairs(common_settings.document_metadata_location.sub_item_table)
      do
        if item.checked_func and item.radio then
          item.callback()
        end
      end

      UIManager.show = orig_show
    end
  )

  it(
    "should show warning when switching to hash and when leaving hash with hash files present",
    function()
      local shown_messages = {}
      local orig_show = UIManager.show
      UIManager.show = function(_, widget)
        table.insert(shown_messages, widget)
      end

      local sub_items =
        common_settings.document_metadata_location.sub_item_table
      local doc_item = sub_items[2]
      local dir_item = sub_items[3]
      local hash_item = sub_items[4]

      local orig_doc_meta_folder = G_named_settings.document_metadata_folder
      G_named_settings.document_metadata_folder = function()
        return G_reader_settings:read("document_metadata_folder") or "doc"
      end

      -- Switch to hash location
      G_reader_settings:save("document_metadata_folder", "doc")
      hash_item.callback()
      assert.are.equal(
        "hash",
        G_reader_settings:read("document_metadata_folder")
      )
      assert.are.equal(1, #shown_messages)
      assert.is_not_nil(
        shown_messages[1].text:find("calculating partial file hashes")
      )

      -- Switch from hash to doc when hash files exist
      local orig_isHashEnabled = DocSettings.isHashLocationEnabled
      DocSettings.isHashLocationEnabled = function()
        return true
      end
      shown_messages = {}
      doc_item.callback()
      assert.are.equal(
        "doc",
        G_reader_settings:read("document_metadata_folder")
      )
      assert.are.equal(1, #shown_messages)
      assert.is_not_nil(shown_messages[1].text:find("hash%-based metadata"))

      -- Switch from hash to dir when no hash files exist
      G_reader_settings:save("document_metadata_folder", "hash")
      DocSettings.isHashLocationEnabled = function()
        return false
      end
      shown_messages = {}
      dir_item.callback()
      assert.are.equal(
        "dir",
        G_reader_settings:read("document_metadata_folder")
      )
      assert.are.equal(0, #shown_messages)

      DocSettings.isHashLocationEnabled = orig_isHashEnabled
      G_named_settings.document_metadata_folder = orig_doc_meta_folder
      UIManager.show = orig_show
      G_reader_settings:delete("document_metadata_folder")
    end
  )

  it("should handle document auto save and end of document actions", function()
    assert.is_table(common_settings.document_auto_save)
    assert.is_string(common_settings.document_auto_save.help_text)
    G_reader_settings:save("auto_save_settings", true)
    assert.is_true(common_settings.document_auto_save.checked_func())
    common_settings.document_auto_save.callback()
    assert.is_false(common_settings.document_auto_save.checked_func())

    assert.is_table(common_settings.document_end_action)
    for _, item in ipairs(common_settings.document_end_action.sub_item_table) do
      if item.enabled_func then
        item.enabled_func()
      end
      item.callback()
      if item.checked_func then
        item.checked_func()
      end
    end
  end)

  it("should handle dimension units settings and callbacks", function()
    assert.is_table(common_settings.units)
    assert.is_string(common_settings.units.text_func())
    for _, item in ipairs(common_settings.units.sub_item_table) do
      if item.enabled_func then
        item.enabled_func()
      end
      item.callback()
      if item.checked_func then
        item.checked_func()
      end
    end
  end)

  it("should handle screenshot folder callback", function()
    assert.is_table(common_settings.screenshot)
    local Screenshoter = require("ui/widget/screenshoter")
    local orig_choose = Screenshoter.chooseFolder
    local called = false
    Screenshoter.chooseFolder = function()
      called = true
    end
    common_settings.screenshot.callback()
    assert.is_true(called)
    Screenshoter.chooseFolder = orig_choose
  end)

  it("omits network menu when Device:hasNetwork() is false", function()
    local orig_has_network = Device.hasNetwork
    local orig_loaded = package.loaded["ui/elements/common_settings_menu_table"]
    finally(function()
      Device.hasNetwork = orig_has_network
      package.loaded["ui/elements/common_settings_menu_table"] = orig_loaded
    end)

    Device.hasNetwork = function()
      return false
    end
    package.loaded["ui/elements/common_settings_menu_table"] = nil
    local no_net_settings = require("ui/elements/common_settings_menu_table")
    assert.is_nil(no_net_settings.network)
    assert.is_table(no_net_settings.screen)
  end)
end)
