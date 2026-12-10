describe("ReaderZooming module", function()
  local ReaderZooming

  setup(function()
    require("commonrequire")
    ReaderZooming = require("apps/reader/modules/readerzooming")
  end)

  it("should convert zoom modes and combos correctly", function()
    local mock_ui = {}
    local zooming = ReaderZooming:new({
      ui = mock_ui,
    })

    assert.is_not_nil(zooming)

    -- Test mode_to_combo
    local genus, ztype = zooming:mode_to_combo("pagewidth")
    assert.is_not_nil(genus)
    assert.is_not_nil(ztype)

    -- Test combo_to_mode
    local mode = zooming:combo_to_mode(genus, ztype)
    assert.are.equal("pagewidth", mode)
  end)
end)

describe("ReaderZooming module", function()
  local ReaderZooming, DocumentRegistry, ReaderUI, Screen, Event

  setup(function()
    require("commonrequire")
    ReaderZooming = require("apps/reader/modules/readerzooming")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    Event = require("ui/event")
  end)

  it("should have correct available zoom modes and mapping tables", function()
    assert.is_table(ReaderZooming.available_zoom_modes)
    assert.are.equal("page", ReaderZooming.zoom_genus_to_mode[4])
    assert.are.equal(4, ReaderZooming.zoom_mode_to_genus["page"])
  end)

  it("should set zoom modes and convert zoom mode combos", function()
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    local zooming = readerui.zooming
    zooming:setZoomMode("page")
    assert.are.equal("page", zooming.zoom_mode)

    zooming:setZoomMode("contentwidth")
    assert.are.equal("contentwidth", zooming.zoom_mode)

    local genus, z_type = zooming:mode_to_combo("page")
    assert.is_number(genus)
    assert.is_number(z_type)
    local recovered_mode = zooming:combo_to_mode(genus, z_type)
    assert.are.equal("page", recovered_mode)

    readerui:onExit()
    readerui:onClose()
  end)

  it("should calculate zoom and configure columns and rows", function()
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    local zooming = readerui.zooming
    local zoom_val = zooming:getZoom(1)
    assert.is_number(zoom_val)
    assert.truthy(zoom_val > 0)

    local cols = zooming:setNumberOf("columns", 2, nil)
    assert.is_number(cols)
    assert.is_number(zooming:getNumberOf("columns", false))
    local rows = zooming:setNumberOf("rows", 3, 10)
    assert.is_number(rows)
    assert.is_number(zooming:getNumberOf("rows", true))

    readerui:onExit()
    readerui:onClose()
  end)

  it("should handle pinch, spread, zoom in/out, and zoom callbacks", function()
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    local zooming = readerui.zooming
    zooming:onPinch(nil, { scale = 0.8 })
    zooming:onSpread(nil, { scale = 1.2 })

    zooming:onZoom("in")
    zooming:onZoom("out")

    local actions = zooming:getZoomModeActions()
    assert.is_table(actions)

    local modes = {
      "contentwidth",
      "contentheight",
      "content",
      "page",
      "pagewidth",
      "pageheight",
      "free",
      "columns",
      "rows",
    }
    for _, m in ipairs(modes) do
      local cb = zooming:genSetZoomModeCallBack(m)
      assert.is_function(cb)
      cb()
    end

    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "should handle free zoom, rotation updates, define zoom, and settings persistence",
    function()
      local sample_pdf = "spec/front/unit/data/sample.pdf"
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      local zooming = readerui.zooming
      zooming:setZoomMode("page")
      zooming:onToggleFreeZoom(nil, { pos = { x = 200, y = 200 } })
      zooming:onToggleFreeZoom(nil, { pos = { x = 200, y = 200 } })

      zooming:onRotationUpdate(90)
      zooming:onRotationUpdate(0)

      zooming:onDefineZoom("columns")
      zooming:onDefineZoom("rows")
      zooming:onDefineZoom("manual")
      zooming:onDefineZoom("set_zoom_overlap_h")
      zooming:onDefineZoom("set_zoom_overlap_v")

      zooming:onSaveSettings()
      zooming:onReadSettings(readerui.doc_settings)

      -- Test oversized bbox triggering onBBoxUpdate(nil)
      local bbox_updated = false
      readerui.view.onBBoxUpdate = function(self, bbox)
        if bbox == nil then
          bbox_updated = true
        end
      end
      local orig_getUsedBBox = readerui.document.getUsedBBoxDimensions
      readerui.document.getUsedBBoxDimensions = function()
        return { x = 0, y = 0, w = 99999, h = 99999 }
      end
      zooming:setZoomMode("contentwidth")
      zooming:getZoom(1)
      assert.is_true(bbox_updated)
      readerui.document.getUsedBBoxDimensions = orig_getUsedBBox

      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "preserves configurable zoom_factor when legacy zoom_factor is corrupted",
    function()
      local LuaSettings = require("luasettings")
      local sample_pdf = "spec/front/unit/data/sample.pdf"
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      finally(function()
        readerui:onExit()
        readerui:onClose()
      end)

      local zooming = readerui.zooming
      readerui.document.configurable.zoom_factor = 1.25
      local conf = LuaSettings:extend({
        data = { zoom_factor = "bad" },
        flush = function() end,
      })

      zooming:onReadSettings(conf)

      assert.are.equal(1.25, readerui.document.configurable.zoom_factor)
      assert.is_nil(conf.data["kopt_zoom_factor"])
      assert.is_nil(conf.data["zoom_factor"])
    end
  )

  it(
    "handles flipping-mode spread, pinch, and double_tap via ReaderUI touch zones across resize and exit",
    function()
      local Device = require("device")
      local Geom = require("ui/geometry")
      local sample_pdf = "spec/front/unit/data/sample.pdf"
      local orig_is_touch = Device.isTouchDevice
      local orig_disable_dtap = Device.input.disable_double_tap
      local readerui

      Device.isTouchDevice = function()
        return true
      end
      finally(function()
        Device.isTouchDevice = orig_is_touch
        Device.input.disable_double_tap = orig_disable_dtap
        if readerui and ReaderUI.instance == readerui then
          if readerui.document then
            readerui:onExit()
          end
          readerui:onClose()
        end
      end)

      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      local zooming = readerui.zooming

      -- Lower-priority conflicting zones matching gestures.koplugin priorities (10 and 0)
      local fallback_calls = 0
      readerui:registerTouchZones({
        {
          id = "test_corner_double_tap",
          ges = "double_tap",
          priority = 10,
          screen_zone = {
            ratio_x = 0,
            ratio_y = 0,
            ratio_w = 0.25,
            ratio_h = 0.25,
          },
          handler = function()
            fallback_calls = fallback_calls + 1
            return true
          end,
        },
        {
          id = "test_spread_fallback",
          ges = "spread",
          priority = 0,
          screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
          handler = function()
            fallback_calls = fallback_calls + 1
            return true
          end,
        },
        {
          id = "test_pinch_fallback",
          ges = "pinch",
          priority = 0,
          screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
          handler = function()
            fallback_calls = fallback_calls + 1
            return true
          end,
        },
      })

      assert.is_nil(readerui._zones.readerzooming_flipping_spread)
      assert.is_nil(readerui._zones.readerzooming_flipping_pinch)
      assert.is_nil(readerui._zones.readerzooming_flipping_toggle_free_zoom)

      readerui.paging:enterFlippingMode()
      assert.are.same({}, zooming.ges_events)
      assert.are.equal(
        20,
        readerui._zones.readerzooming_flipping_spread.priority
      )
      assert.are.equal(
        20,
        readerui._zones.readerzooming_flipping_pinch.priority
      )
      assert.are.equal(
        20,
        readerui._zones.readerzooming_flipping_toggle_free_zoom.priority
      )

      local corner_pos = Geom:new({ x = 5, y = 5 })
      assert.is_true(readerui:handleEvent(Event:new("Gesture", {
        ges = "spread",
        direction = "horizontal",
        pos = corner_pos,
      }):asUserInput()))
      assert.are.equal("contentwidth", zooming.zoom_mode)
      assert.are.equal(0, fallback_calls)

      assert.is_true(readerui:handleEvent(Event:new("Gesture", {
        ges = "pinch",
        direction = "diagonal",
        pos = corner_pos,
      }):asUserInput()))
      assert.are.equal("page", zooming.zoom_mode)
      assert.are.equal(0, fallback_calls)

      -- double_tap toggles free zoom and consumes without falling through to priority-10 corner zone
      assert.is_true(readerui:handleEvent(Event:new("Gesture", {
        ges = "double_tap",
        pos = corner_pos,
      }):asUserInput()))
      assert.are.equal("free", zooming.zoom_mode)
      assert.are.equal(0, fallback_calls)

      assert.is_true(readerui:handleEvent(Event:new("Gesture", {
        ges = "double_tap",
        pos = corner_pos,
      }):asUserInput()))
      assert.are.equal("page", zooming.zoom_mode)
      assert.are.equal(0, fallback_calls)

      -- Screen resize updates registered flipping touch-zone bounds
      local bigger = Geom:new({
        x = 0,
        y = 0,
        w = Screen:getWidth() + 200,
        h = Screen:getHeight() + 200,
      })
      readerui:onScreenResize(bigger)
      assert.is_true(readerui:handleEvent(Event:new("Gesture", {
        ges = "spread",
        direction = "vertical",
        pos = Geom:new({ x = bigger.w - 10, y = bigger.h - 10 }),
      }):asUserInput()))
      assert.are.equal("contentheight", zooming.zoom_mode)
      assert.are.equal(0, fallback_calls)

      -- Exiting flipping mode unregisters all three zones and restores priority-10 fallback
      readerui.paging:exitFlippingMode()
      assert.is_nil(readerui._zones.readerzooming_flipping_spread)
      assert.is_nil(readerui._zones.readerzooming_flipping_pinch)
      assert.is_nil(readerui._zones.readerzooming_flipping_toggle_free_zoom)

      assert.is_true(readerui:handleEvent(Event:new("Gesture", {
        ges = "double_tap",
        pos = corner_pos,
      }):asUserInput()))
      assert.are.equal(1, fallback_calls)
    end
  )
end)
