describe("Readerui module", function()
  local DocumentRegistry, ReaderUI, DocSettings, UIManager, Screen
  local sample_epub = "spec/front/unit/data/leaves.epub"
  local readerui
  setup(function()
    require("commonrequire")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    DocSettings = require("docsettings")
    UIManager = require("ui/uimanager")
    Screen = require("device").screen
    sample_epub = "spec/front/unit/data/readerui_leaves.epub"
    require("ffi/util").copyFile(
      "spec/front/unit/data/leaves.epub",
      sample_epub
    )

    readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
  end)

  teardown(function()
    DocSettings:open(sample_epub):purge()
    os.remove(sample_epub)
  end)
  it("should save settings", function()
    -- remove history settings and sidecar settings
    DocSettings:open(sample_epub):purge()
    local doc_settings = DocSettings:open(sample_epub)
    assert.are.same(doc_settings.data, { doc_path = sample_epub })
    readerui:saveSettings()
    assert.are_not.same(readerui.doc_settings.data, { doc_path = sample_epub })
    doc_settings = DocSettings:open(sample_epub)
    assert.truthy(doc_settings.data.last_xpointer)
    assert.are.same(
      doc_settings.data.last_xpointer,
      readerui.doc_settings.data.last_xpointer
    )
  end)
  it("should show reader", function()
    UIManager:quit()
    UIManager:show(readerui)
    UIManager:scheduleIn(1, function()
      UIManager:close(readerui)
      -- We haven't torn it down yet
      ReaderUI.instance = readerui
    end)
    UIManager:run()
  end)
  it("should close document", function()
    readerui:onExit()
    assert(readerui.document == nil)
    readerui:onClose()
  end)
  it("should not allow creating a second instance", function()
    ReaderUI:_doShowReader(sample_epub) -- spins up a new, sane instance
    local new_readerui = ReaderUI.instance
    assert.is.truthy(new_readerui.document)

    -- Trying to create a second instance should fail due to assertion in init
    local doc
    assert.has.errors(function()
      doc = DocumentRegistry:openDocument(sample_epub)
      ReaderUI:new({
        dimen = Screen:getSize(),
        document = doc,
      })
    end)
    if doc then
      doc:close()
    end

    -- Cleanup partially initialized ReaderUI from UIManager
    local old_instance = ReaderUI.instance
    for i = #UIManager._window_stack, 1, -1 do
      local w = UIManager._window_stack[i].widget
      if w.name == "ReaderUI" and w ~= new_readerui then
        ReaderUI.instance = w -- trick onClose to pass the assert
        UIManager:close(w)
      end
    end
    ReaderUI.instance = old_instance

    new_readerui:onExit()
    new_readerui:onClose()
  end)

  it(
    "should safely return to File Manager via onHome when document is nil",
    function()
      -- Since the previous test has already closed the global readerui, its document is nil
      assert.is_nil(readerui.document)

      local show_filemanager_called = false
      local original_showFileManager = readerui.showFileManager
      readerui.showFileManager = function(self, f)
        show_filemanager_called = true
        assert.is_nil(f)
      end

      local success = readerui:onHome()
      assert.is_true(success)
      assert.is_true(show_filemanager_called)

      -- Restore original function
      readerui.showFileManager = original_showFileManager
    end
  )

  it("should open and close picture documents cleanly", function()
    local sample_gif = "tools/eink_cmap.gif"
    local doc = DocumentRegistry:openDocument(sample_gif)
    assert.is_truthy(doc)
    assert.is_true(doc.is_pic)

    ReaderUI:_doShowReader(sample_gif)
    local pic_readerui = ReaderUI.instance
    assert.is_truthy(pic_readerui)

    pic_readerui:onExit()
    assert.is_nil(pic_readerui.document)
    pic_readerui:onClose()
  end)

  it("shows missing-file error via class-level ReaderUI:showReader without asserting", function()
    local UIManager = require("ui/uimanager")
    local shown = {}
    local orig_show = UIManager.show
    finally(function()
      UIManager.show = orig_show
    end)

    UIManager.show = function(_, widget)
      table.insert(shown, widget)
    end

    ReaderUI:showReader("/nonexistent_item1_readerui_test.epub")
    assert.are.equal(1, #shown)
    assert.is_nil(rawget(ReaderUI, "_shown_widgets"))
  end)
end)
