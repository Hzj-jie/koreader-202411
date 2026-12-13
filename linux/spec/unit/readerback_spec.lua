describe("ReaderBack module", function()
  local ReaderBack, DocumentRegistry, ReaderUI, Screen

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    ReaderBack = require("apps/reader/modules/readerback")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
  end)

  it(
    "should initialize back navigation module and reset location stack",
    function()
      local sample_epub = "spec/front/unit/data/leaves.epub"
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })

      local readerback = readerui.back or ReaderBack:new({ ui = readerui })
      assert.is_table(readerback)

      readerback:onReadSettings()
      assert.is_table(readerback.location_stack)
      assert.are.equal(0, #readerback.location_stack)

      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should compare locations for scrollable and paged documents", function()
    local mock_ui_scroll = {
      document = { info = { has_pages = false } },
      key_events = {},
    }
    local back_scroll = ReaderBack:new({ ui = mock_ui_scroll })
    assert.is_true(
      back_scroll:_areLocationsSimilar({ xpointer = "p1" }, { xpointer = "p1" })
    )
    assert.is_false(
      back_scroll:_areLocationsSimilar({ xpointer = "p1" }, { xpointer = "p2" })
    )
  end)

  it("should handle back navigation actions when stack has history", function()
    local mock_ui = {
      document = { info = { has_pages = true } },
      paging = {
        getBookLocation = function()
          return { { page = 1 } }
        end,
      },
      link = {
        onGoBackLink = function()
          return true
        end,
      },
      handleEvent = function() end,
      showWidget = function() end,
      key_events = {},
    }

    local readerback = ReaderBack:new({ ui = mock_ui })
    readerback:onReadSettings()

    table.insert(readerback.location_stack, { { page = 1 } })
    assert.is_true(readerback:onBack())
  end)

  it("should test different back_in_reader and back_to_exit options", function()
    local mock_ui = {
      document = { info = { has_pages = false } },
      rolling = {
        getBookLocation = function()
          return "/1/2"
        end,
      },
      link = {
        onGoBackLink = function(notify)
          return false
        end,
      },
      showWidget = function() end,
      key_events = {},
    }
    local readerback = ReaderBack:new({
      ui = mock_ui,
    })
    readerback:onReadSettings()
    finally(function()
      G_reader_settings:delete("back_in_reader")
      G_reader_settings:delete("back_to_exit")
    end)

    -- Test _addPreviousLocationToStack and stack capping
    readerback.cur_location = { xpointer = "/1/1" }
    readerback:_addPreviousLocationToStack()
    assert.is.same(1, #readerback.location_stack)

    -- Test adding same location (should be ignored)
    readerback:_addPreviousLocationToStack()
    assert.is.same(1, #readerback.location_stack)

    -- Test event hooks
    readerback:onReaderReady()
    readerback:onPageUpdate()
    readerback:onPosUpdate()
    readerback:onViewRecalculate()
    readerback:onPagePositionUpdated()

    -- Test back_in_reader == "previous_location"
    G_reader_settings:save("back_in_reader", "previous_location")
    G_reader_settings:save("back_to_exit", "disable")
    assert.is_true(readerback:onBack())

    -- Test back_in_reader == "filebrowser"
    G_reader_settings:save("back_in_reader", "filebrowser")
    assert.is_true(readerback:onBack())

    -- Test back_to_exit == "prompt"
    G_reader_settings:save("back_in_reader", "default")
    G_reader_settings:save("back_to_exit", "prompt")
    assert.is_true(readerback:onBack())

    -- Test back_to_exit == "always"
    G_reader_settings:save("back_to_exit", "always")
    assert.is_true(readerback:onBack())
  end)

  it(
    "broadcasts Exit event on back_to_exit always and prompt ok_callback",
    function()
      local UIManager = require("ui/uimanager")
      local broadcast_events = {}
      stub(UIManager, "broadcastEvent", function(self, event)
        table.insert(broadcast_events, event.handler)
      end)
      finally(function()
        G_reader_settings:delete("back_in_reader")
        G_reader_settings:delete("back_to_exit")
        UIManager.broadcastEvent:revert()
      end)

      local shown_widget
      local mock_ui = {
        document = { info = { has_pages = false } },
        rolling = {
          getBookLocation = function()
            return "/1/2"
          end,
        },
        link = {
          onGoBackLink = function()
            return false
          end,
        },
        showWidget = function(self, widget)
          shown_widget = widget
        end,
        key_events = {},
      }
      local readerback = ReaderBack:new({
        ui = mock_ui,
      })
      readerback:onReadSettings()

      G_reader_settings:save("back_in_reader", "default")
      G_reader_settings:save("back_to_exit", "always")
      assert.is_true(readerback:onBack())
      assert.are.equal("onExit", broadcast_events[#broadcast_events])

      G_reader_settings:save("back_to_exit", "prompt")
      assert.is_true(readerback:onBack())
      assert.is_not_nil(shown_widget)
      assert.is_function(shown_widget.ok_callback)
      shown_widget.ok_callback()
      assert.are.equal("onExit", broadcast_events[#broadcast_events])
    end
  )

  it(
    "ignores Exit broadcast in monkey test mode on back_to_exit always and prompt ok_callback",
    function()
      local core_util = require("util")
      local old_isMonkeyTest = core_util.isMonkeyTest
      local UIManager = require("ui/uimanager")
      local broadcast_events = {}
      stub(UIManager, "broadcastEvent", function(self, event)
        table.insert(broadcast_events, event.handler)
      end)

      local shown_widget
      local mock_ui = {
        document = { info = { has_pages = false } },
        rolling = {
          getBookLocation = function()
            return "/1/2"
          end,
        },
        link = {
          onGoBackLink = function()
            return false
          end,
        },
        showWidget = function(self, widget)
          shown_widget = widget
        end,
        key_events = {},
      }
      local readerback = ReaderBack:new({
        ui = mock_ui,
      })
      readerback:onReadSettings()

      core_util.isMonkeyTest = function()
        return true
      end

      finally(function()
        core_util.isMonkeyTest = old_isMonkeyTest
        G_reader_settings:delete("back_in_reader")
        G_reader_settings:delete("back_to_exit")
        UIManager.broadcastEvent:revert()
      end)

      G_reader_settings:save("back_in_reader", "default")
      G_reader_settings:save("back_to_exit", "always")
      assert.is_true(readerback:onBack())
      assert.are.equal(0, #broadcast_events)

      G_reader_settings:save("back_to_exit", "prompt")
      assert.is_true(readerback:onBack())
      assert.is_not_nil(shown_widget)
      assert.is_function(shown_widget.ok_callback)
      shown_widget.ok_callback()
      assert.are.equal(0, #broadcast_events)
    end
  )

  it(
    "shows empty-history notification and exit confirm box through ReaderUI and cleans them up on exit",
    function()
      local UIManager = require("ui/uimanager")
      local gettext = require("gettext")
      local base = os.tmpname()
      os.remove(base)
      local epub_copy = base .. ".epub"
      require("ffi/util").copyFile("spec/front/unit/data/leaves.epub", epub_copy)

      local orig_back_in_reader = G_reader_settings:read("back_in_reader")
      local orig_back_to_exit = G_reader_settings:read("back_to_exit")

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(epub_copy),
      })
      local notif, confirm
      finally(function()
        if confirm then
          UIManager:closeIfShown(confirm)
        end
        if notif then
          UIManager:closeIfShown(notif)
        end
        if UIManager:isWindowWidget(readerui) then
          readerui:onExit()
        end
        G_reader_settings:save("back_in_reader", orig_back_in_reader)
        G_reader_settings:save("back_to_exit", orig_back_to_exit)
        require("docsettings"):open(epub_copy):purge()
        os.remove(epub_copy)
      end)

      assert.is_table(readerui.back)
      readerui.back:onReadSettings()
      G_reader_settings:save("back_in_reader", "previous_read_page")
      G_reader_settings:save("back_to_exit", "prompt")

      assert.is_true(readerui.back:onBack())
      notif = UIManager:getTopmostVisibleWidget()
      assert.is_table(notif)
      assert.are.equal(gettext("Location history is empty."), notif.text)
      assert.is_true(UIManager:isWindowWidget(notif))

      assert.is_true(readerui.back:onBack())
      confirm = UIManager:getTopmostVisibleWidget()
      assert.is_table(confirm)
      assert.are.equal(gettext("Exit KOReader?"), confirm.text)
      assert.is_true(UIManager:isWindowWidget(confirm))

      readerui:onExit()
      assert.is_false(UIManager:isWindowWidget(notif))
      assert.is_false(UIManager:isWindowWidget(confirm))
    end
  )

  it(
    "unschedules pending stack update on CloseDocument from EndOfBook exit",
    function()
      local UIManager = require("ui/uimanager")
      local Event = require("ui/event")
      local base = os.tmpname()
      os.remove(base)
      local pdf_copy = base .. ".pdf"
      require("ffi/util").copyFile("spec/front/unit/data/sample.pdf", pdf_copy)

      local orig_back_in_reader = G_reader_settings:read("back_in_reader")
      local orig_end_doc_action = G_reader_settings:read("end_document_action")
      G_reader_settings:save("back_in_reader", "previous_read_page")
      G_reader_settings:save("end_document_action", "file_browser")

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(pdf_copy),
      })
      readerui.showFileManager = function() end
      finally(function()
        UIManager:unschedule(readerui.back._addPreviousLocationToStackCallback)
        if UIManager:isWindowWidget(readerui) then
          readerui:onExit()
        end
        G_reader_settings:save("back_in_reader", orig_back_in_reader)
        G_reader_settings:save("end_document_action", orig_end_doc_action)
        require("docsettings"):open(pdf_copy):purge()
        os.remove(pdf_copy)
      end)

      readerui.back:onReadSettings()
      readerui:handleEvent(Event:new("SetScrollMode", false))
      readerui:handleEvent(Event:new("SetZoomMode", "page"))
      readerui:handleEvent(Event:new("GotoViewRel", 100))
      UIManager:_checkTasks()
      assert.is_nil(readerui.document)
    end
  )

  it("unschedules queued onBack stack update when ReaderUI exits", function()
    local UIManager = require("ui/uimanager")
    local base = os.tmpname()
    os.remove(base)
    local pdf_copy = base .. ".pdf"
    require("ffi/util").copyFile("spec/front/unit/data/sample.pdf", pdf_copy)

    local orig_back_in_reader = G_reader_settings:read("back_in_reader")
    G_reader_settings:save("back_in_reader", "previous_read_page")

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(pdf_copy),
    })
    finally(function()
      UIManager:unschedule(readerui.back._addPreviousLocationToStackCallback)
      if UIManager:isWindowWidget(readerui) then
        readerui:onExit()
      end
      G_reader_settings:save("back_in_reader", orig_back_in_reader)
      require("docsettings"):open(pdf_copy):purge()
      os.remove(pdf_copy)
    end)

    readerui.back:onReadSettings()
    table.insert(readerui.back.location_stack, { { page = 1 } })
    assert.is_true(readerui.back:onBack())
    readerui:onExit()
    UIManager:_checkTasks()
    assert.is_nil(readerui.document)
  end)
end)
