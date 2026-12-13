describe("ReaderKoptListener module", function()
  local ReaderKoptListener

  setup(function()
    require("commonrequire")
    ReaderKoptListener = require("apps/reader/modules/readerkoptlistener")
  end)

  it("should save settings using self.ui.doc_settings", function()
    local saved_key, saved_val
    local mock_ui = {
      doc_settings = {
        save = function(_self_ds, key, val)
          saved_key = key
          saved_val = val
        end,
      },
    }

    local listener = ReaderKoptListener:new({
      ui = mock_ui,
      normal_zoom_mode = "page",
    })

    assert.is_not_nil(listener)
    listener:onSaveSettings()
    assert.are.equal("normal_zoom_mode", saved_key)
    assert.are.equal("page", saved_val)
  end)
end)

describe("ReaderKoptListener module", function()
  local ReaderKoptListener, DocumentRegistry, ReaderUI, Screen

  setup(function()
    require("commonrequire")
    ReaderKoptListener = require("apps/reader/modules/readerkoptlistener")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
  end)

  it("should initialize kopt listener module and handle events", function()
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    local readerkoptlistener = readerui.koptlistener
      or ReaderKoptListener:new({
        ui = readerui,
        document = readerui.document,
        view = readerui.view,
      })
    assert.is_table(readerkoptlistener)

    -- Zoom mode handling
    readerkoptlistener:setZoomMode("contentwidth")
    readerkoptlistener:onSetZoomMode("page", "external")
    assert.are.equal("page", readerkoptlistener.normal_zoom_mode)
    readerkoptlistener:onRestoreZoomMode()

    -- Font size fine tuning
    local orig_font_size = readerui.document.configurable.font_size or 1.0
    readerkoptlistener:onFineTuningFontSize(0.1)
    assert.is_near(
      orig_font_size + 0.1,
      readerui.document.configurable.font_size,
      0.001
    )

    -- Zoom update
    readerkoptlistener:onZoomUpdate(1.5)

    -- Doc lang update
    readerkoptlistener:onDocLangUpdate("chi_sim")
    readerkoptlistener:onDocLangUpdate("eng")

    -- Config change
    readerkoptlistener:onConfigChange("contrast", 1.2)
    assert.are.equal(1.2, readerui.document.configurable.contrast)

    -- Settings persistence
    readerkoptlistener:onSaveSettings()
    readerkoptlistener:onReadSettings(readerui.doc_settings)

    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "ignores foreign and type-mismatched ConfigChange values before ConfigDialog opens",
    function()
      local UIManager = require("ui/uimanager")
      local base = os.tmpname()
      os.remove(base)
      local pdf_copy = base .. ".pdf"
      require("ffi/util").copyFile("spec/front/unit/data/sample.pdf", pdf_copy)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(pdf_copy),
      })
      local broadcast_spy =
        require("luassert.spy").on(UIManager, "broadcastEvent")
      finally(function()
        broadcast_spy:revert()
        if UIManager:isWindowWidget(readerui) then
          readerui:onExit()
        end
        require("docsettings"):open(pdf_copy):purge()
        os.remove(pdf_copy)
      end)

      local orig_word_spacing = readerui.document.configurable.word_spacing
      assert.is_number(orig_word_spacing)

      broadcast_spy:clear()
      assert.is_nil(
        readerui.koptlistener:onConfigChange("word_spacing", { 95, 75 })
      )
      assert.is_nil(readerui.koptlistener:onConfigChange("view_mode", 0))
      assert.is_nil(readerui.koptlistener:onConfigChange("contrast", "1.2"))
      assert.is_nil(readerui.koptlistener:onConfigChange("font_size", "1.5"))
      assert.are.equal(
        orig_word_spacing,
        readerui.document.configurable.word_spacing
      )
      assert.are.equal(
        readerui.document.configurable.defaults.font_size,
        readerui.document.configurable.font_size
      )
      assert.is_nil(readerui.document.configurable.view_mode)
      for _, call in ipairs(broadcast_spy.calls) do
        assert.are_not.equal(
          "onStartActivityIndicator",
          call.vals[2] and call.vals[2].handler
        )
      end

      assert.is_true(
        readerui.koptlistener:onConfigChange("word_spacing", 0.375)
      )
      assert.are.equal(0.375, readerui.document.configurable.word_spacing)
      local saw_indicator = false
      for _, call in ipairs(broadcast_spy.calls) do
        if
          call.vals[2] and call.vals[2].handler == "onStartActivityIndicator"
        then
          saw_indicator = true
          break
        end
      end
      assert.is_true(saw_indicator)

      assert.is_true(readerui.config:onShowConfigMenu())
      for i = 1, #readerui.config.options do
        assert.is_true(readerui.config.config_dialog:showConfigPanel(i))
      end
    end
  )
end)
