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
    assert.is_nil(readerui.doc_settings:readStr("partial_md5_checksum"))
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
    assert.is_true(readerui:ready())
    assert.is_false(ReaderUI.ready({}))
  end)
  it("should close document", function()
    readerui:onExit()
    assert(readerui.document == nil)
    assert.is_false(readerui:ready())
    readerui:onClose()
  end)
  it("should not allow creating a second instance", function()
    local Device = require("device")
    ReaderUI:_doShowReader(sample_epub) -- spins up a new, sane instance
    local new_readerui = ReaderUI.instance
    assert.is.truthy(new_readerui.document)

    local doc
    local ignore_input_spy = spy.on(Device, "setIgnoreInput")
    finally(function()
      ignore_input_spy:revert()
      if doc then
        doc:close()
      end
      if new_readerui and new_readerui.document then
        new_readerui:onExit()
        new_readerui:onClose()
      end
    end)

    local stack_size_before = #UIManager._window_stack
    -- Trying to create a second instance must fail immediately at the start of init
    assert.error_matches(function()
      doc = DocumentRegistry:openDocument(sample_epub)
      ReaderUI:new({
        dimen = Screen:getSize(),
        document = doc,
      })
    end, "Multiple ReaderUI instances detected!")

    assert.are.equal(stack_size_before, #UIManager._window_stack)
    assert.are.equal(new_readerui, ReaderUI.instance)
    assert.spy(ignore_input_spy).was_not_called()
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

  it("should calculate size via getSize and support module access", function()
    local size = readerui:getSize()
    assert.is_not_nil(size)
    assert.is_true(size.w > 0)
    assert.is_true(size.h > 0)
  end)

  it(
    "should error directly when dealWithLoadDocumentFailure is called outside a coroutine",
    function()
      assert.has_error(
        function()
          readerui:dealWithLoadDocumentFailure()
        end,
        "crengine failed recognizing or parsing this file: unsupported or invalid document"
      )
    end
  )

  it(
    "asserts with traceback on coroutine failure when resuming password dialog",
    function()
      local dead_co = coroutine.create(function()
        error("simulated coroutine boom")
      end)
      coroutine.resume(dead_co)

      readerui._coroutine = dead_co
      local document = {}
      readerui:unlockDocumentWithPassword(document)

      local cancel_btn = readerui.password_dialog.buttons[1][1]
      assert.has_error(function()
        cancel_btn.callback()
      end)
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

  it(
    "skips registering wikipedia and networklistener when Device:hasNetwork() is false",
    function()
      local Device = require("device")
      local orig_has_network = Device.hasNetwork
      local no_net_ui
      finally(function()
        Device.hasNetwork = orig_has_network
        if no_net_ui and ReaderUI.instance == no_net_ui then
          if no_net_ui.document then
            no_net_ui:onExit()
          end
          no_net_ui:onClose()
        end
        DocSettings:open(sample_epub):purge()
      end)

      Device.hasNetwork = function()
        return false
      end
      no_net_ui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      assert.is_nil(no_net_ui.wikipedia)
      assert.is_nil(no_net_ui.networklistener)
      assert.is_truthy(no_net_ui.dictionary)
    end
  )

  it(
    "shows error and password dialogs via class-level ReaderUI helpers without asserting",
    function()
      local UIManager = require("ui/uimanager")
      local shown = {}
      local orig_show = UIManager.show
      local orig_show_fm = ReaderUI.showFileManager
      local orig_do_show = ReaderUI._doShowReader
      local orig_open = DocumentRegistry.openDocument
      local tmp_base = os.tmpname()
      os.remove(tmp_base)
      local unknown_file = tmp_base .. ".koreader_unknown_ext"
      local fh = assert(io.open(unknown_file, "w"))
      fh:close()
      finally(function()
        os.remove(unknown_file)
        UIManager.show = orig_show
        ReaderUI.showFileManager = orig_show_fm
        ReaderUI._doShowReader = orig_do_show
        DocumentRegistry.openDocument = orig_open
        ReaderUI.password_dialog = nil
      end)

      UIManager.show = function(_, widget)
        table.insert(shown, widget)
      end
      ReaderUI.showFileManager = function() end

      local sample_pdf = "spec/unit/data/2col.pdf"
      ReaderUI:showReader(unknown_file)
      assert.are.equal(1, #shown)

      ReaderUI:showReader(sample_pdf, {})
      assert.are.equal(2, #shown)

      ReaderUI._doShowReader = function()
        error("simulated open failure")
      end
      ReaderUI:_showReaderCoroutine(sample_pdf, {}, true)
      ReaderUI._doShowReader = orig_do_show
      assert.are.equal(3, #shown)

      DocumentRegistry.openDocument = function()
        return nil
      end
      ReaderUI:_doShowReader(sample_pdf, {})
      DocumentRegistry.openDocument = orig_open
      assert.are.equal(4, #shown)

      ReaderUI:unlockDocumentWithPassword({})
      assert.are.equal(5, #shown)
      assert.is_nil(rawget(ReaderUI, "_shown_widgets"))
    end
  )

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
    "shows missing-file error via class-level ReaderUI:showReader without asserting",
    function()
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
    end
  )

  it(
    "skips child traversal for Gesture while propagating other events and honoring ignoreTouchInput",
    function()
      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local GestureRange = require("ui/gesturerange")
      local InputContainer = require("ui/widget/container/inputcontainer")
      local Key = require("device/key")

      local orig_on_gesture = InputContainer.onGesture
      local gesture_targets = {}
      local ui
      local ui_zone_calls = 0

      InputContainer.onGesture = function(widget, ev)
        table.insert(gesture_targets, widget)
        return orig_on_gesture(widget, ev)
      end

      finally(function()
        InputContainer:setIgnoreTouchInput(false)
        InputContainer.onGesture = orig_on_gesture
        if ui and ReaderUI.instance == ui then
          if ui.document then
            ui:onExit()
          end
          ui:onClose()
        end
        DocSettings:open(sample_epub):purge()
      end)

      ui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })

      local child_ges_calls = 0
      local child_key_calls = 0
      local child_custom_calls = 0
      local probe = InputContainer:new({
        ges_events = {
          ProbeTap = {
            GestureRange:new({
              ges = "tap",
              range = Geom:new({ x = 0, y = 0, w = 200, h = 200 }),
            }),
          },
        },
        key_events = {
          ProbeKey = { { "F12" } },
        },
        onProbeTap = function()
          child_ges_calls = child_ges_calls + 1
          return true
        end,
        onProbeKey = function()
          child_key_calls = child_key_calls + 1
          return true
        end,
        onTestChildBroadcast = function()
          child_custom_calls = child_custom_calls + 1
          return true
        end,
      })
      ui:registerModule("probe", probe)

      ui:registerTouchZones({
        {
          id = "readerui_spec_probe_tap",
          ges = "tap",
          priority = 100,
          screen_zone = {
            ratio_x = 0,
            ratio_y = 0,
            ratio_w = 1,
            ratio_h = 1,
          },
          handler = function()
            ui_zone_calls = ui_zone_calls + 1
            return true
          end,
        },
      })

      local tap_ev = Event:new(
        "Gesture",
        { ges = "tap", pos = Geom:new({ x = 50, y = 50 }) }
      ):asUserInput()
      assert.is_false(ui:propagateEvent(tap_ev))
      assert.are.same({}, gesture_targets)

      assert.is_true(ui:handleEvent(tap_ev))
      assert.are.equal(1, ui_zone_calls)
      assert.are.equal(0, child_ges_calls)
      assert.are.same({ ui }, gesture_targets)

      -- Standalone child InputContainer modules without NOP onGesture must not be invoked via ReaderUI
      assert.is_nil(rawget(getmetatable(ui.bookmark), "onGesture"))
      assert.is_nil(rawget(getmetatable(ui.dictionary), "onGesture"))
      assert.is_nil(rawget(getmetatable(ui.menu), "onGesture"))

      -- KeyPress and custom events still propagate through child modules
      assert.is_true(
        ui:handleEvent(Event:new("KeyPress", Key:new("F12", {})):asUserInput())
      )
      assert.are.equal(1, child_key_calls)
      assert.is_true(ui:propagateEvent(Event:new("TestChildBroadcast")))
      assert.are.equal(1, child_custom_calls)

      -- setIgnoreTouchInput filters ReaderUI touch zones cleanly
      assert.is_true(InputContainer:setIgnoreTouchInput(true))
      assert.is_false(ui:handleEvent(tap_ev))
      assert.are.equal(1, ui_zone_calls)

      assert.is_true(InputContainer:setIgnoreTouchInput(false))
      assert.is_true(ui:handleEvent(tap_ev))
      assert.are.equal(2, ui_zone_calls)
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

  it(
    "discards half-initialized ReaderUI and closes document when init errors in a plugin",
    function()
      local Device = require("device")
      local PluginLoader = require("pluginloader")
      assert.is_nil(ReaderUI.instance)

      local orig_load_plugins = PluginLoader.loadPlugins
      local orig_open_doc = DocumentRegistry.openDocument
      local ignore_input_spy = spy.on(Device, "setIgnoreInput")
      local reader_ref
      local broadcast_spy
      local doc_close_called = false

      finally(function()
        PluginLoader.loadPlugins = orig_load_plugins
        DocumentRegistry.openDocument = orig_open_doc
        ignore_input_spy:revert()
        if broadcast_spy then
          broadcast_spy:revert()
        end
        if ReaderUI.instance and ReaderUI.instance.document then
          ReaderUI.instance:onExit()
          ReaderUI.instance:onClose()
        end
      end)

      DocumentRegistry.openDocument = function(self_arg, file, provider)
        local doc = orig_open_doc(self_arg, file, provider)
        assert.is_not_nil(doc)
        local orig_close = doc.close
        doc.close = function(d, ...)
          doc_close_called = true
          return orig_close(d, ...)
        end
        return doc
      end

      PluginLoader.loadPlugins = function()
        return {
          {
            name = "failing_probe",
            path = "plugins/failing_probe.koplugin",
            new = function(_, opts)
              reader_ref = opts.ui
              assert.is_true(UIManager:isWindowWidget(reader_ref))
              assert.is_not_nil(reader_ref.view)
              broadcast_spy = spy.on(reader_ref, "broadcastEvent")
              error("boom during plugin init")
            end,
          },
        }
      end

      assert.error_matches(function()
        ReaderUI:_doShowReader(sample_epub)
      end, "boom during plugin init")

      assert.is_not_nil(reader_ref)
      assert.is_false(UIManager:isWindowWidget(reader_ref))
      assert.is_nil(ReaderUI.instance)
      assert.spy(broadcast_spy).was_not_called()
      assert.is_true(doc_close_called)
      assert.spy(ignore_input_spy).was_called_with(Device, false)
      assert.has_no_errors(function()
        UIManager:forceRepaint()
      end)
    end
  )
end)
