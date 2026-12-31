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

  it(
    "keeps ReaderUI open on switchDocument to missing or unsupported file",
    function()
      local BD = require("ui/bidi")
      local ffiUtil = require("ffi/util")
      local filemanagerutil = require("apps/filemanager/filemanagerutil")
      local gettext = require("gettext")
      local unsupported_file = "spec/front/unit/data/readerui_unsupported.xyz"
      local f = assert(io.open(unsupported_file, "w"))
      f:write("not a supported ebook")
      f:close()
      local real_unsupported = ffiUtil.realpath(unsupported_file)
      assert.is_false(DocumentRegistry:hasProvider(real_unsupported))

      local orig_show = UIManager.show
      local orig_show_fm = ReaderUI.showFileManager
      local shown
      local fm_called = false
      local ui
      finally(function()
        UIManager.show = orig_show
        ReaderUI.showFileManager = orig_show_fm
        os.remove(unsupported_file)
        if ReaderUI.instance then
          ReaderUI.instance:onExit()
          if ReaderUI.instance then
            ReaderUI.instance:onClose()
          end
        end
      end)

      ReaderUI:_doShowReader(sample_epub)
      ui = assert(ReaderUI.instance)

      UIManager.show = function(self, widget)
        shown = widget
        if widget.name == "ReaderUI" then
          return orig_show(self, widget)
        end
      end
      ReaderUI.showFileManager = function()
        fm_called = true
      end

      local missing = "/nonexistent_switch_readerui_test.epub"
      ui:switchDocument(missing)
      assert.are.equal(ui, ReaderUI.instance)
      assert.is_not_nil(ui.document)
      assert.is_not_nil(shown)
      assert.are.equal(
        ffiUtil.template(
          gettext("File '%1' does not exist."),
          BD.filepath(filemanagerutil.abbreviate(missing))
        ),
        shown.text
      )
      if shown.dismiss_callback then
        shown.dismiss_callback()
      end
      assert.is_false(fm_called)

      shown = nil
      ui:switchDocument(unsupported_file)
      assert.are.equal(ui, ReaderUI.instance)
      assert.is_not_nil(ui.document)
      assert.is_not_nil(shown)
      assert.are.equal(
        ffiUtil.template(
          gettext("File '%1' is not supported."),
          BD.filepath(filemanagerutil.abbreviate(real_unsupported))
        ),
        shown.text
      )
      if shown.dismiss_callback then
        shown.dismiss_callback()
      end
      assert.is_false(fm_called)
    end
  )

  it(
    "preserves session and forwards seamless only when reloadDocument succeeds",
    function()
      local ffiUtil = require("ffi/util")
      local tmp_epub = "spec/front/unit/data/readerui_reload_leaves.epub"
      ffiUtil.copyFile("spec/front/unit/data/leaves.epub", tmp_epub)

      local orig_show = UIManager.show
      local orig_broadcast = UIManager.broadcastEvent
      local orig_show_fm = ReaderUI.showFileManager
      local orig_on_exit = ReaderUI.onExit
      local events = {}
      local exit_seamless
      local shown
      local fm_called = false
      local ui
      finally(function()
        UIManager.show = orig_show
        UIManager.broadcastEvent = orig_broadcast
        ReaderUI.showFileManager = orig_show_fm
        ReaderUI.onExit = orig_on_exit
        if ReaderUI.instance then
          ReaderUI.instance:onExit()
          if ReaderUI.instance then
            ReaderUI.instance:onClose()
          end
        end
        DocSettings:open(tmp_epub):purge()
        os.remove(tmp_epub)
      end)

      ReaderUI:_doShowReader(tmp_epub)
      ui = assert(ReaderUI.instance)

      UIManager.show = function(self, widget)
        shown = widget
        if widget.name == "ReaderUI" then
          return orig_show(self, widget)
        end
      end
      UIManager.broadcastEvent = function(self, event)
        table.insert(events, { handler = event.handler, args = event.args })
        return orig_broadcast(self, event)
      end
      ReaderUI.showFileManager = function()
        fm_called = true
      end
      ReaderUI.onExit = function(self, seamless)
        exit_seamless = seamless
        return orig_on_exit(self, seamless)
      end

      os.remove(tmp_epub)
      ui:reloadDocument(true)
      assert.are.equal(ui, ReaderUI.instance)
      assert.is_not_nil(ui.document)
      assert.is_not_nil(shown)
      for _, ev in ipairs(events) do
        assert.are_not.equal("onPreserveCurrentSession", ev.handler)
      end
      if shown.dismiss_callback then
        shown.dismiss_callback()
      end
      assert.is_false(fm_called)

      events = {}
      exit_seamless = nil
      ffiUtil.copyFile("spec/front/unit/data/leaves.epub", tmp_epub)
      ui:reloadDocument(true)
      assert.are.equal(true, exit_seamless)
      local preserve_idx, showing_idx, showing_arg
      for i, ev in ipairs(events) do
        if ev.handler == "onPreserveCurrentSession" then
          preserve_idx = i
        elseif ev.handler == "onShowingReader" then
          showing_idx = i
          showing_arg = ev.args[1]
        end
      end
      assert.is_not_nil(preserve_idx)
      assert.is_not_nil(showing_idx)
      assert.is_true(preserve_idx < showing_idx)
      assert.are.equal(true, showing_arg)
    end
  )

  it(
    "opens FileManager on dismiss only when ReaderUI:showReader misses with no active instance",
    function()
      local FileManager = require("apps/filemanager/filemanager")
      assert.is_nil(ReaderUI.instance)
      assert.is_nil(FileManager.instance)

      local orig_show = UIManager.show
      local orig_show_fm = ReaderUI.showFileManager
      local shown
      local fm_file
      local fm
      local function captureShow(_, widget)
        shown = widget
      end
      finally(function()
        UIManager.show = orig_show
        ReaderUI.showFileManager = orig_show_fm
        if fm and FileManager.instance == fm then
          fm:onExit()
        end
      end)

      UIManager.show = captureShow
      ReaderUI.showFileManager = function(_, file)
        fm_file = file
      end

      local missing = "/nonexistent_empty_stack_test.epub"
      ReaderUI:showReader(missing)
      assert.is_not_nil(shown)
      assert.is_function(shown.dismiss_callback)
      shown.dismiss_callback()
      assert.are.equal(missing, fm_file)

      UIManager.show = orig_show
      fm = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      assert.are.equal(fm, FileManager.instance)

      shown = nil
      fm_file = nil
      UIManager.show = captureShow
      ReaderUI:showReader(missing)
      assert.is_not_nil(shown)
      assert.is_function(shown.dismiss_callback)
      shown.dismiss_callback()
      assert.is_nil(fm_file)
    end
  )
end)
