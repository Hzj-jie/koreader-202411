describe("assistant.koplugin ResultViewer and highlight integration", function()
  local Assistant, Conversation, DataStorage, DocumentRegistry, NetworkMgr, Notification, ReaderUI, Request, ResultViewer, Screen, Settings, T, UIManager, ffiUtil, gettext, json, logger
  local settings_file, sample_epub

  local function close_all_widgets()
    local top = UIManager:getTopmostVisibleWidget()
    while top do
      UIManager:close(top)
      local next_top = UIManager:getTopmostVisibleWidget()
      if next_top == top then
        break
      end
      top = next_top
    end
    UIManager:quit()
  end

  local function top_titled_widget()
    for i = #UIManager._window_stack, 1, -1 do
      local w = UIManager._window_stack[i].widget
      if w.title ~= nil then
        return w
      end
    end
  end

  local function find_button(dialog, label)
    for _, row in ipairs(dialog.buttons) do
      for _, btn in ipairs(row) do
        if btn.text == label then
          return btn
        end
      end
    end
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Assistant = require("plugins/assistant.koplugin/main")
    Conversation = require("plugins/assistant.koplugin/conversation")
    DataStorage = require("datastorage")
    DocumentRegistry = require("document/documentregistry")
    NetworkMgr = require("ui/network/manager")
    Notification = require("ui/widget/notification")
    ReaderUI = require("apps/reader/readerui")
    Request = require("plugins/assistant.koplugin/request")
    ResultViewer = require("plugins/assistant.koplugin/resultviewer")
    Screen = require("device").screen
    Settings = require("plugins/assistant.koplugin/settings")
    T = require("ffi/util").template
    UIManager = require("ui/uimanager")
    ffiUtil = require("ffi/util")
    gettext = require("gettext")
    json = require("rapidjson")
    logger = require("logger")

    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
    local base = os.tmpname()
    os.remove(base)
    sample_epub = base .. ".epub"
    ffiUtil.copyFile("spec/front/unit/data/juliet.epub", sample_epub)
  end)

  teardown(function()
    close_all_widgets()
    os.remove(settings_file)
    if sample_epub then
      require("docsettings"):open(sample_epub):purge()
      os.remove(sample_epub)
    end
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    close_all_widgets()
    os.remove(settings_file)
  end)

  after_each(function()
    close_all_widgets()
    os.remove(settings_file)
  end)

  it(
    "streams Thinking -> Markdown answer -> Ask follow-up -> error recovery and toggles button states cleanly",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local warn_spy = spy.on(logger, "warn")
      local notify_spy = spy.on(Notification, "notify")
      local sent_reqs = {}
      local finish_cb

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req, cb)
        table.insert(sent_reqs, req)
        finish_cb = cb
        return { cancel = function() end }
      end

      local ok, err = pcall(function()
        local conv = Conversation:new({
          mode = "highlight",
          system_prompt = "Plain prose.",
          title = "Test Book",
          authors = "Author",
          highlighted_text = "Sample quote",
        })
        local viewer = ResultViewer:new({
          provider = {
            name = "OpenAI",
            protocol = "openai",
            base_url = "https://api.openai.com/v1",
            api_key = "sk-1",
            model = "gpt-5-mini",
          },
          conversation = conv,
          quick_prompts = {
            { text = gettext("Explain"), prompt = "Explain the quote." },
            { text = gettext("Summarize"), prompt = "Summarize it." },
          },
        })
        UIManager:show(viewer)
        assert.are.equal("OpenAI (gpt-5-mini)", viewer.title)

        local quick1 = viewer.button_table:getButtonById("quick_1")
        local quick2 = viewer.button_table:getButtonById("quick_2")
        local ask_btn = viewer.button_table:getButtonById("ask")
        local close_btn = viewer.button_table:getButtonById("close")
        assert.is_true(quick1.enabled)
        assert.is_true(ask_btn.enabled)
        assert.is_true(close_btn.enabled)

        -- Tap quick button -> Thinking… in place, send buttons disabled, Close stays enabled.
        quick1.callback()
        assert.are.equal(1, #sent_reqs)
        assert.is_true(viewer:isBusy())
        assert.is_false(quick1.enabled)
        assert.is_false(quick2.enabled)
        assert.is_false(ask_btn.enabled)
        assert.is_true(close_btn.enabled)
        assert.is_truthy(
          viewer.scroll_html.html_body:find(gettext("Thinking…"), 1, true)
        )

        -- Reply updates viewer in place and re-enables buttons.
        finish_cb(
          200,
          json.encode({
            choices = { { message = { content = "Clear **explanation**." } } },
          })
        )
        assert.is_false(viewer:isBusy())
        assert.is_true(quick1.enabled)
        assert.is_true(ask_btn.enabled)
        assert.is_true(conv:hasAnswer())
        assert.is_truthy(
          viewer.scroll_html.html_body:find("<strong>explanation</strong>", 1, true)
        )

        -- Open Ask… dialog, verify blank Send notifies and keeps dialog, then send follow-up.
        ask_btn.callback()
        local ask_dialog = top_titled_widget()
        assert.are.equal(gettext("Ask"), ask_dialog.title)
        assert.is_true(ask_dialog:isKeyboardVisible())

        ask_dialog:setInputText("   ")
        find_button(ask_dialog, gettext("Send")).callback()
        assert.are.equal(ask_dialog, top_titled_widget())
        assert.spy(notify_spy).was.called(1)
        assert.are.equal(
          gettext("Please enter a question."),
          notify_spy.calls[1].vals[2]
        )

        ask_dialog:setInputText("Give one example.")
        find_button(ask_dialog, gettext("Send")).callback()
        assert.are.equal(viewer, top_titled_widget())
        assert.are.equal(2, #sent_reqs)
        local body2 = json.decode(sent_reqs[2].body)
        assert.are.equal(4, #body2.messages)
        assert.are.equal("Give one example.", body2.messages[4].content)

        -- Failed follow-up renders error, re-enables buttons, and keeps prior history untouched.
        finish_cb(429, json.encode({ error = { message = "Rate limited" } }))
        assert.is_false(viewer:isBusy())
        assert.is_true(ask_btn.enabled)
        assert.are.equal(2, #conv.turns)
        assert.is_truthy(
          viewer.scroll_html.html_body:find(
            T(gettext("Error: %1"), "[429] Rate limited"),
            1,
            true
          )
        )

        -- Close button closes cleanly without double-close warnings.
        close_btn.callback()
        assert.is_true(viewer.closed)
        assert.is_nil(top_titled_widget())
      end)

      local logged_double_close = false
      for _, call in ipairs(warn_spy.calls) do
        if
          type(call.vals[1]) == "string"
          and call.vals[1]:find("has been closed already")
        then
          logged_double_close = true
        end
      end
      notify_spy:revert()
      warn_spy:revert()
      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
      assert.is_false(logged_double_close)
    end
  )

  it(
    "cancels in-flight request on early close and handles offline runWhenOnline cleanly",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local send_count = 0
      local cancel_count = 0
      local pending_online_cb

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function()
        send_count = send_count + 1
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end

      local ok, err = pcall(function()
        local provider = {
          name = "Anthropic",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-ant",
          model = "claude-sonnet-4-5",
        }
        local viewer = ResultViewer:new({
          provider = provider,
          conversation = Conversation:new({
            mode = "book",
            system_prompt = "Brief.",
            title = "Dune",
          }),
          quick_prompts = { { text = gettext("About"), prompt = "Overview." } },
        })
        UIManager:show(viewer)
        assert.is_nil(viewer.button_table:getButtonById("annotate"))
        viewer.button_table:getButtonById("quick_1").callback()
        assert.are.equal(1, send_count)
        assert.is_true(viewer:isBusy())

        viewer.button_table:getButtonById("close").callback()
        assert.are.equal(1, cancel_count)
        assert.is_true(viewer.closed)
        assert.is_nil(UIManager:getTopmostVisibleWidget())

        -- Offline: viewer stays usable if user declines Wi-Fi, and early close skips NetworkOnline.
        NetworkMgr.runWhenOnline = function(_, cb)
          pending_online_cb = cb
          return false
        end
        local offline_viewer = ResultViewer:new({
          provider = provider,
          conversation = Conversation:new({
            mode = "book",
            system_prompt = "Brief.",
            title = "Dune",
          }),
          quick_prompts = { { text = gettext("About"), prompt = "Overview." } },
        })
        UIManager:show(offline_viewer)
        offline_viewer.button_table:getButtonById("quick_1").callback()
        assert.are.equal(1, send_count)
        assert.is_false(offline_viewer:isBusy())
        assert.is_true(
          offline_viewer.button_table:getButtonById("quick_1").enabled
        )

        offline_viewer.button_table:getButtonById("close").callback()
        pending_online_cb()
        assert.are.equal(1, send_count)

        -- Offline -> stays open -> NetworkOnline starts Request.send and shows Thinking….
        local online_later = ResultViewer:new({
          provider = provider,
          conversation = Conversation:new({
            mode = "book",
            system_prompt = "Brief.",
            title = "Dune",
          }),
          quick_prompts = { { text = gettext("About"), prompt = "Overview." } },
        })
        UIManager:show(online_later)
        online_later.button_table:getButtonById("quick_1").callback()
        assert.are.equal(1, send_count)
        pending_online_cb()
        assert.are.equal(2, send_count)
        assert.is_true(online_later:isBusy())
        assert.is_truthy(
          online_later.scroll_html.html_body:find(gettext("Thinking…"), 1, true)
        )
        UIManager:close(online_later)
        assert.are.equal(2, cancel_count)
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "shows Ask <Provider> in ReaderHighlight only when configured and preserves selection",
    function()
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.status.enabled = false

      local ok, err = pcall(function()
        local plugin = Assistant:new({ ui = readerui })
        readerui.highlight.selected_text = {
          text = "  Romeo and\nJuliet  ",
          pos0 = readerui.document:getPageXPointer(1),
          pos1 = readerui.document:getPageXPointer(1),
          sboxes = { require("ui/geometry"):new({ x = 10, y = 10, w = 50, h = 20 }) },
        }

        -- Without a configured provider, no Ask button appears.
        readerui.highlight:onShowHighlightMenu()
        assert.is_nil(find_button(readerui.highlight.highlight_dialog, T(gettext("Ask %1"), "Claude")))
        readerui.highlight:onExit()

        -- Configure an active provider and reopen highlight menu.
        local s = Settings:new()
        assert(s:saveProvider({
          name = "Claude",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-ant",
          model = "claude-sonnet-4-5",
        }))
        s:flush()
        plugin._settings = nil

        readerui.highlight.selected_text = {
          text = "  Romeo and\nJuliet  ",
          pos0 = readerui.document:getPageXPointer(1),
          pos1 = readerui.document:getPageXPointer(1),
          sboxes = { require("ui/geometry"):new({ x = 10, y = 10, w = 50, h = 20 }) },
        }
        readerui.highlight:onShowHighlightMenu()
        local ask_btn = find_button(
          readerui.highlight.highlight_dialog,
          T(gettext("Ask %1"), "Claude")
        )
        assert.is_not_nil(ask_btn)

        -- Tapping Ask <Provider> opens ResultViewer and keeps selected_text alive underneath.
        ask_btn.callback()
        local viewer = top_titled_widget()
        assert.are.equal("Claude (claude-sonnet-4-5)", viewer.title)
        assert.is_not_nil(readerui.highlight.selected_text)
        assert.is_truthy(
          viewer.scroll_html.html_body:find("Romeo and Juliet", 1, true)
        )
        UIManager:close(viewer)
        readerui.highlight:onExit()
      end)

      readerui:onExit()
      assert.is_true(ok, err)
    end
  )

  it(
    "summarizes and annotates new selections and existing notes, and keeps state clean on error or early close",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local orig_broadcast = UIManager.broadcastEvent
      local notify_spy = spy.on(Notification, "notify")
      local sent_reqs = {}
      local finish_cb
      local cancel_count = 0
      local mod_events = {}

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req, cb)
        table.insert(sent_reqs, req)
        finish_cb = cb
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end
      UIManager.broadcastEvent = function(self_u, ev)
        if
          type(ev) == "table"
          and ev.handler == "onAnnotationsModified"
          and ev.args
        then
          table.insert(mod_events, ev.args[1])
        end
        return orig_broadcast(self_u, ev)
      end

      local s = Settings:new()
      assert(s:saveProvider({
        name = "OpenAI",
        protocol = "openai",
        base_url = "https://api.openai.com/v1",
        api_key = "sk-1",
        model = "gpt-5-mini",
      }))
      s:flush()

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.status.enabled = false

      local ok, err = pcall(function()
        Assistant:new({ ui = readerui })
        local Geom = require("ui/geometry")
        readerui.rolling:onGotoPage(10)

        -- 1. Fresh real selection via onHold/onHoldPan/onHoldRelease: Summarize and annotate creates highlight + note and closes.
        readerui.highlight:onHold(nil, { pos = Geom:new({ x = 260, y = 60 }) })
        readerui.highlight:onHoldPan(
          nil,
          { pos = Geom:new({ x = 260, y = 90 }) }
        )
        readerui.highlight:onHoldRelease()
        assert.is_not_nil(readerui.highlight.highlight_dialog)
        find_button(
          readerui.highlight.highlight_dialog,
          T(gettext("Ask %1"), "OpenAI")
        ).callback()

        local viewer = top_titled_widget()
        local annotate_btn = viewer.button_table:getButtonById("annotate")
        assert.is_not_nil(annotate_btn)
        assert.are.equal(gettext("Summarize and annotate"), annotate_btn.text)
        assert.is_false(annotate_btn.enabled)

        viewer.button_table:getButtonById("quick_1").callback()
        finish_cb(
          200,
          json.encode({
            choices = {
              { message = { content = "Opens the play by introducing the feud." } },
            },
          })
        )
        assert.is_true(annotate_btn.enabled)

        -- Error during summarize leaves viewer open, writes nothing, and keeps conversation clean.
        local count_before_err = #readerui.annotation.annotations
        annotate_btn.callback()
        assert.is_true(viewer:isBusy())
        assert.is_false(annotate_btn.enabled)
        local body_ann = json.decode(sent_reqs[#sent_reqs].body)
        assert.are.equal(
          s:getAnnotatePrompt(),
          body_ann.messages[#body_ann.messages].content
        )

        finish_cb(500, json.encode({ error = { message = "Server error" } }))
        assert.is_false(viewer.closed)
        assert.is_true(annotate_btn.enabled)
        assert.are.equal(count_before_err, #readerui.annotation.annotations)
        assert.are.equal(2, #viewer.conversation.turns)
        assert.is_truthy(
          viewer.scroll_html.html_body:find(
            T(gettext("Error: %1"), "[500] Server error"),
            1,
            true
          )
        )

        -- Retry summarize succeeds: saves highlight + note, closes viewer, exits highlight, notifies.
        mod_events = {}
        annotate_btn.callback()
        finish_cb(
          200,
          json.encode({
            choices = { { message = { content = "Introduces the Montague-Capulet feud." } } },
          })
        )
        assert.is_true(viewer.closed)
        assert.is_nil(readerui.highlight.highlight_dialog)
        assert.is_nil(readerui.highlight.selected_text)
        assert.are.equal(count_before_err + 1, #readerui.annotation.annotations)
        local created =
          readerui.annotation.annotations[#readerui.annotation.annotations]
        assert.are.equal("Introduces the Montague-Capulet feud.", created.note)
        assert.is_not_nil(created.datetime_updated)
        -- saveHighlight (+1 highlight) then saveBookmarkNote (-1 highlight, +1 note)
        assert.are.equal(2, #mod_events)
        assert.are.equal(1, mod_events[1].nb_highlights_added)
        assert.are.equal(-1, mod_events[2].nb_highlights_added)
        assert.are.equal(1, mod_events[2].nb_notes_added)
        assert.are.equal(
          gettext("Annotation saved."),
          notify_spy.calls[#notify_spy.calls].vals[2]
        )

        -- 2. Existing highlight with an existing note: appends after blank line, note->note counters.
        local existing_idx = #readerui.annotation.annotations
        created.note = "Existing note."
        readerui.highlight.selected_text = require("util").tableDeepCopy(created)
        readerui.highlight:onShowHighlightMenu(existing_idx)
        find_button(
          readerui.highlight.highlight_dialog,
          T(gettext("Ask %1"), "OpenAI")
        ).callback()

        local viewer2 = top_titled_widget()
        assert.is_true(readerui.annotation._changing_widgets >= 2)
        viewer2.button_table:getButtonById("quick_1").callback()
        finish_cb(
          200,
          json.encode({
            choices = { { message = { content = "Detailed reply." } } },
          })
        )

        mod_events = {}
        viewer2.button_table:getButtonById("annotate").callback()
        finish_cb(
          200,
          json.encode({
            choices = { { message = { content = "Concise AI summary." } } },
          })
        )
        assert.is_true(viewer2.closed)
        assert.is_nil(readerui.highlight.highlight_dialog)
        assert.are.equal("Existing note.\n\nConcise AI summary.", created.note)
        assert.are.equal(1, #mod_events)
        assert.is_nil(mod_events[1].nb_highlights_added)
        assert.is_nil(mod_events[1].nb_notes_added)
        assert.are.equal(0, readerui.annotation._changing_widgets)

        -- 3. Early close during summarize cancels request and writes nothing.
        local note_before_cancel = created.note
        readerui.highlight.selected_text = require("util").tableDeepCopy(created)
        readerui.highlight:onShowHighlightMenu(existing_idx)
        find_button(
          readerui.highlight.highlight_dialog,
          T(gettext("Ask %1"), "OpenAI")
        ).callback()
        local viewer3 = top_titled_widget()
        viewer3.button_table:getButtonById("quick_1").callback()
        finish_cb(
          200,
          json.encode({
            choices = { { message = { content = "Another reply." } } },
          })
        )
        viewer3.button_table:getButtonById("annotate").callback()
        viewer3.button_table:getButtonById("close").callback()
        assert.are.equal(1, cancel_count)
        assert.are.equal(note_before_cancel, created.note)
        readerui.highlight:onExit()
      end)

      readerui:onExit()
      notify_spy:revert()
      UIManager.broadcastEvent = orig_broadcast
      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )
end)
