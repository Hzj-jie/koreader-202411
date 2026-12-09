describe("ReaderConfig module", function()
  local ReaderConfig
  local Configurable
  local CreOptions
  local Device
  local Event
  local KoptOptions
  local UIManager

  setup(function()
    require("commonrequire")
    ReaderConfig = require("apps/reader/modules/readerconfig")
    Configurable = require("configurable")
    CreOptions = require("ui/data/creoptions")
    Device = require("device")
    Event = require("ui/event")
    KoptOptions = require("ui/data/koptoptions")
    UIManager = require("ui/uimanager")
  end)

  local function createMockUI()
    local touch_zones = {}
    local doc_settings_data = {}
    return {
      touch_zones = touch_zones,
      registerTouchZones = function(_self, zones)
        for _, z in ipairs(zones) do
          table.insert(touch_zones, z)
        end
      end,
      doc_settings = {
        save = function(_self, key, val)
          doc_settings_data[key] = val
        end,
        read = function(_self, key)
          return doc_settings_data[key]
        end,
        data = doc_settings_data,
      },
    }
  end

  describe("Initialization & Options Selection", function()
    it("should select CreOptions when document has no koptinterface", function()
      local mock_ui = createMockUI()
      local mock_doc = { koptinterface = nil }
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = mock_doc,
        configurable = Configurable:new(),
      })

      assert.are.equal(CreOptions, rc.options)
      assert.is_nil(rc.ges_events)
      assert.are.equal(1, rc.last_panel_index)
      assert.is_not_nil(rc.activation_menu)
    end)

    it("should select KoptOptions when document has koptinterface", function()
      local mock_ui = createMockUI()
      local mock_doc = { koptinterface = {} }
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = mock_doc,
        configurable = Configurable:new(),
      })

      assert.are.equal(KoptOptions, rc.options)
    end)
  end)

  describe("Key Events & Touch Listeners", function()
    it("should register key events when device has keys", function()
      local old_has_keys = Device.hasKeys
      Device.hasKeys = function()
        return true
      end

      local mock_ui = createMockUI()
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = { koptinterface = nil },
        configurable = Configurable:new(),
      })

      assert.is_table(rc.key_events.ShowConfigMenu)

      Device.hasKeys = old_has_keys
    end)

    it("should register touch zones when device is touch-capable", function()
      local old_is_touch = Device.isTouchDevice
      Device.isTouchDevice = function()
        return true
      end

      local mock_ui = createMockUI()
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = { koptinterface = nil },
        configurable = Configurable:new(),
      })

      assert.is_true(#mock_ui.touch_zones >= 6)
      local ids = {}
      for _, z in ipairs(mock_ui.touch_zones) do
        ids[z.id] = z
      end
      assert.is_not_nil(ids["readerconfigmenu_tap"])
      assert.is_not_nil(ids["readerconfigmenu_ext_tap"])
      assert.is_not_nil(ids["readerconfigmenu_swipe"])
      assert.is_not_nil(ids["readerconfigmenu_ext_swipe"])
      assert.is_not_nil(ids["readerconfigmenu_pan"])
      assert.is_not_nil(ids["readerconfigmenu_ext_pan"])

      Device.isTouchDevice = old_is_touch
    end)
  end)

  describe("Menu Activation & Gestures", function()
    it(
      "should handle onTapShowConfigMenu based on activation_menu setting",
      function()
        local mock_ui = createMockUI()
        local rc = ReaderConfig:new({
          ui = mock_ui,
          document = { koptinterface = nil },
          configurable = Configurable:new(),
        })

        local shown = 0
        rc.onShowConfigMenu = function()
          shown = shown + 1
          return true
        end

        rc.activation_menu = "tap"
        assert.is_true(rc:onTapShowConfigMenu())
        assert.are.equal(1, shown)

        rc.activation_menu = "all"
        assert.is_true(rc:onTapShowConfigMenu())
        assert.are.equal(2, shown)

        rc.activation_menu = "swipe"
        assert.is_nil(rc:onTapShowConfigMenu())
        assert.are.equal(2, shown)
      end
    )

    it(
      "should handle onSwipeShowConfigMenu based on direction and activation setting",
      function()
        local mock_ui = createMockUI()
        local rc = ReaderConfig:new({
          ui = mock_ui,
          document = { koptinterface = nil },
          configurable = Configurable:new(),
        })

        local shown = 0
        rc.onShowConfigMenu = function()
          shown = shown + 1
          return true
        end

        rc.activation_menu = "swipe"
        assert.is_true(rc:onSwipeShowConfigMenu({ direction = "north" }))
        assert.are.equal(1, shown)

        -- wrong direction
        assert.is_nil(rc:onSwipeShowConfigMenu({ direction = "south" }))
        assert.are.equal(1, shown)

        -- tap only mode
        rc.activation_menu = "tap"
        assert.is_nil(rc:onSwipeShowConfigMenu({ direction = "north" }))
        assert.are.equal(1, shown)
      end
    )
  end)

  describe("Dialog Lifecycle & Dimension Changes", function()
    it(
      "should handle onSetDimensions by delegating to active dialog",
      function()
        local mock_ui = createMockUI()
        local rc = ReaderConfig:new({
          ui = mock_ui,
          document = { koptinterface = nil },
          configurable = Configurable:new(),
        })

        local inited = 0
        rc.config_dialog = {
          init = function()
            inited = inited + 1
          end,
        }

        rc:onSetDimensions()
        assert.are.equal(1, inited)

        rc.config_dialog = nil
        assert.has_no_errors(function()
          rc:onSetDimensions()
        end)
      end
    )

    it("should handle onCloseConfigMenu and _closeCallback cleanly", function()
      local mock_ui = createMockUI()
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = { koptinterface = nil },
        configurable = Configurable:new(),
      })

      local closed = 0
      local broadcasted = {}
      local old_broadcast = UIManager.broadcastEvent
      UIManager.broadcastEvent = function(_self, ev)
        table.insert(broadcasted, ev.handler or ev.name or ev[1])
      end

      rc.config_dialog = {
        panel_index = 3,
        closeDialog = function()
          closed = closed + 1
        end,
      }

      rc:onCloseConfigMenu()
      assert.are.equal(1, closed)

      rc:_closeCallback()
      assert.are.equal(3, rc.last_panel_index)
      assert.is_nil(rc.config_dialog)
      assert.is_true(broadcasted[#broadcasted] == "onRestoreHinting")

      UIManager.broadcastEvent = old_broadcast
    end)
  end)

  describe("Settings Persistence", function()
    it("should read and clamp panel index on onReadSettings", function()
      local mock_ui = createMockUI()
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = { koptinterface = nil },
        configurable = Configurable:new(),
      })

      local mock_config = {
        has = function(_self, _key)
          return false
        end,
        read = function(_self, key)
          if key == "config_panel_index" then
            return 999
          end
        end,
        readSetting = function() end,
      }

      rc:onReadSettings(mock_config)
      assert.are.equal(#rc.options, rc.last_panel_index)

      local mock_config_default = {
        has = function(_self, _key)
          return false
        end,
        read = function(_self, key)
          if key == "config_panel_index" then
            return nil
          end
        end,
        readSetting = function() end,
      }
      rc:onReadSettings(mock_config_default)
      assert.are.equal(1, rc.last_panel_index)
    end)

    it("should save panel index on onSaveSettings", function()
      local mock_ui = createMockUI()
      local rc = ReaderConfig:new({
        ui = mock_ui,
        document = { koptinterface = nil },
        configurable = Configurable:new(),
      })

      rc.last_panel_index = 2
      rc:onSaveSettings()
      assert.are.equal(2, mock_ui.doc_settings:read("config_panel_index"))
    end)
  end)
end)

describe("ReaderConfig touch-zone priorities", function()
  local DataStorage, DocSettings, DocumentRegistry, Event, Geom, ReaderUI, Screen, UIManager, time

  setup(function()
    require("commonrequire")
    require("document/canvascontext"):init(require("device"))
    DataStorage = require("datastorage")
    DocSettings = require("docsettings")
    DocumentRegistry = require("document/documentregistry")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
    time = require("ui/time")
  end)

  local function closeOverlays(rui)
    while
      UIManager:getTopmostVisibleWidget()
      and UIManager:getTopmostVisibleWidget() ~= rui
    do
      UIManager:close(UIManager:getTopmostVisibleWidget())
    end
  end

  local function openConfigBook(tag)
    local book = DataStorage:getDataDir()
      .. "/readerconfig_priority_"
      .. tag
      .. ".html"
    local f = assert(io.open(book, "w"))
    local filler = {}
    for i = 1, 200 do
      table.insert(
        filler,
        "<p>Filler paragraph number "
          .. i
          .. " with enough text to span multiple pages.</p>"
      )
    end
    f:write(
      "<html><head><title>Config Priority</title></head><body>"
        .. table.concat(filler)
        .. "</body></html>"
    )
    f:close()
    local rui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(book),
    })
    closeOverlays(rui)
    rui:handleEvent(Event:new("GotoPage", 1))
    return rui, book
  end

  local function cleanupConfigBook(rui, book)
    if rui then
      if rui.config then
        rui.config:onCloseConfigMenu()
      end
      closeOverlays(rui)
      if rui.document then
        rui:onExit(true)
      else
        UIManager:close(rui)
      end
    end
    UIManager:quit()
    UIManager._exit_code = nil
    if book then
      DocSettings:open(book):purge()
      os.remove(DocSettings:getHistoryPath(book))
      os.remove(book)
    end
  end

  local function getPriorityPoints(rui)
    local zone = G_defaults:read("DTAP_ZONE_CONFIG")
    local ext = G_defaults:read("DTAP_ZONE_CONFIG_EXT")
    local w, h = Screen:getWidth(), Screen:getHeight()
    local base_x = math.floor(w * 0.8)
    local footer = rui._zones.readerfooter_tap.gs_range.range
    local base_y
    for yy = math.floor(h * (zone.y + zone.h)) - 1, math.floor(h * zone.y), -1 do
      if not footer:contains(Geom:new({ x = base_x, y = yy })) then
        base_y = yy
        break
      end
    end
    assert.is_not_nil(base_y)
    local ext_x = math.floor(w / 2)
    local ext_y = math.floor(h * (ext.y + zone.y) / 2)
    return base_x, base_y, ext_x, ext_y
  end

  local function dispatchGesture(ges, x, y, extra)
    local payload = {
      ges = ges,
      pos = Geom:new({ x = x, y = y }),
      time = time.monotonic(),
    }
    for k, v in pairs(extra or {}) do
      payload[k] = v
    end
    return UIManager:userInput(Event:new("Gesture", payload):asUserInput())
  end

  it(
    "prioritizes readerconfigmenu_tap and readerconfigmenu_ext_tap over tap_forward above the footer",
    function()
      local rui, book
      finally(function()
        cleanupConfigBook(rui, book)
      end)

      rui, book = openConfigBook("tap")
      local base_x, base_y, ext_x, ext_y = getPriorityPoints(rui)

      assert.are.equal(1, rui.document:getCurrentPage())
      dispatchGesture("tap", base_x, base_y)
      assert.is_not_nil(rui.config.config_dialog)
      assert.are.equal(1, rui.document:getCurrentPage())

      rui.config:onCloseConfigMenu()
      closeOverlays(rui)
      assert.is_nil(rui.config.config_dialog)

      dispatchGesture("tap", ext_x, ext_y)
      assert.is_not_nil(rui.config.config_dialog)
      assert.are.equal(1, rui.document:getCurrentPage())
    end
  )

  it(
    "prioritizes readerconfigmenu_pan and readerconfigmenu_ext_pan over rolling_pan on north pan in scroll mode",
    function()
      local rui, book
      finally(function()
        cleanupConfigBook(rui, book)
      end)

      rui, book = openConfigBook("pan")
      rui:handleEvent(Event:new("SetViewMode", "scroll"))
      local base_x, base_y, ext_x, ext_y = getPriorityPoints(rui)
      local pos = rui.document:getCurrentPos()
      local north_pan = {
        direction = "north",
        distance = 100,
        relative = { x = 0, y = -100 },
      }

      dispatchGesture("pan", base_x, base_y, north_pan)
      assert.is_not_nil(rui.config.config_dialog)
      assert.are.equal(pos, rui.document:getCurrentPos())

      rui.config:onCloseConfigMenu()
      closeOverlays(rui)
      assert.is_nil(rui.config.config_dialog)

      dispatchGesture("pan", ext_x, ext_y, north_pan)
      assert.is_not_nil(rui.config.config_dialog)
      assert.are.equal(pos, rui.document:getCurrentPos())
    end
  )
end)
