describe("assistant.koplugin ResultViewer and highlight integration", function()
  local Assistant, Conversation, DataStorage, DocumentRegistry, NetworkMgr, Notification, ReaderUI, Request, ResultViewer, Screen, Settings, T, UIManager, ffiUtil, gettext, json, lfs, logger
  local keys_dir, settings_file, sample_epub

  local function clean_keys_dir()
    if lfs.attributes(keys_dir, "mode") == "directory" then
      for entry in lfs.dir(keys_dir) do
        if entry ~= "." and entry ~= ".." then
          os.remove(keys_dir .. "/" .. entry)
        end
      end
      lfs.rmdir(keys_dir)
    end
  end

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

  local function count_buttons(dialog)
    local n = 0
    for _, row in ipairs(dialog.buttons) do
      for _, btn in ipairs(row) do
        assert.is_true(type(btn.text) == "string" and btn.text ~= "")
        n = n + 1
      end
    end
    return n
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
    lfs = require("libs/libkoreader-lfs")
    logger = require("logger")

    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
    keys_dir = DataStorage:getFullDataDir() .. "/assistant_keys"
    local base = os.tmpname()
    os.remove(base)
    sample_epub = base .. ".epub"
    ffiUtil.copyFile("spec/front/unit/data/juliet.epub", sample_epub)
  end)

  teardown(function()
    close_all_widgets()
    os.remove(settings_file)
    clean_keys_dir()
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
    clean_keys_dir()
  end)

  after_each(function()
    close_all_widgets()
    os.remove(settings_file)
    clean_keys_dir()
  end)

  it(
    "sends quick prompt body, stays on Thinking page for multi-page answers, handles Ask follow-ups and errors cleanly",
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
        assert.has_error(function()
          ResultViewer:new({
            provider = { name = "OpenAI", model = "gpt-5-mini" },
            conversation = conv,
          })
        end)

        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-1"))
        local viewer = ResultViewer:new({
          provider = {
            name = "OpenAI",
            protocol = "openai",
            base_url = "https://api.openai.com/v1",
            model = "gpt-5-mini",
          },
          conversation = conv,
          quick_prompts = {
            { text = gettext("Explain"), prompt = "Explain the quote in full." },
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

        -- Tap quick button -> sends entry.prompt (not entry.text), resolves key from file, disables send buttons, keeps Close enabled.
        quick1.callback()
        assert.are.equal(1, #sent_reqs)
        assert.are.equal("Bearer sk-1", sent_reqs[1].headers["Authorization"])
        local body1 = json.decode(sent_reqs[1].body)
        assert.are.equal("Explain the quote in full.", body1.messages[2].content)
        assert.is_true(viewer.in_flight)
        assert.is_false(quick1.enabled)
        assert.is_false(quick2.enabled)
        assert.is_false(ask_btn.enabled)
        assert.is_true(close_btn.enabled)
        assert.is_truthy(
          viewer.scroll_html.html_body:find(gettext("Thinking…"), 1, true)
        )
        assert.are.equal(1, viewer.scroll_html.htmlbox_widget.page_number)

        -- Multi-page reply stays on page 1 (where Thinking… was shown) instead of jumping to the last page.
        local long_paragraphs = {}
        for i = 1, 40 do
          table.insert(
            long_paragraphs,
            string.format(
              "Paragraph %d with **bold** detail and enough prose to span multiple pages on a 600x800 reader screen.",
              i
            )
          )
        end
        finish_cb(
          200,
          json.encode({
            choices = {
              { message = { content = table.concat(long_paragraphs, "\n\n") } },
            },
          })
        )
        assert.is_false(viewer.in_flight)
        assert.is_true(quick1.enabled)
        assert.is_true(ask_btn.enabled)
        assert.is_true(conv:hasAnswer())
        assert.is_true(viewer.scroll_html.htmlbox_widget.page_count >= 3)
        assert.are.equal(1, viewer.scroll_html.htmlbox_widget.page_number)
        assert.is_truthy(
          viewer.scroll_html.html_body:find("<strong>bold</strong>", 1, true)
        )

        -- Open Ask… dialog, verify proportional height leaving answer visible above keyboard, blank Send notice, then send follow-up.
        ask_btn.callback()
        local ask_dialog = top_titled_widget()
        assert.are.equal(gettext("Ask"), ask_dialog.title)
        assert.is_false(ask_dialog.use_available_height)
        assert.is_true(ask_dialog:isKeyboardVisible())
        assert.are.equal(
          math.floor(Screen:getHeight() * 0.2),
          ask_dialog.text_height
        )
        assert.is_true(
          ask_dialog.dialog_frame:getSize().h
            < Screen:getHeight() - ask_dialog._input_widget:getKeyboardDimen().h
        )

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
        local round2_thinking_page = viewer.scroll_html.htmlbox_widget.page_number
        assert.is_true(round2_thinking_page > 1)

        -- Multi-page Round 2 reply stays at round2_thinking_page rather than jumping to the very end.
        finish_cb(
          200,
          json.encode({
            choices = {
              { message = { content = table.concat(long_paragraphs, "\n\n") } },
            },
          })
        )
        assert.is_true(
          viewer.scroll_html.htmlbox_widget.page_count > round2_thinking_page
        )
        assert.are.equal(
          round2_thinking_page,
          viewer.scroll_html.htmlbox_widget.page_number
        )

        -- Failed follow-up renders error at its Thinking page, re-enables buttons, and keeps prior history untouched.
        quick2.callback()
        assert.is_nil(viewer._queued_token)
        local err_thinking_page = viewer.scroll_html.htmlbox_widget.page_number
        assert.is_true(err_thinking_page > 1)
        finish_cb(429, json.encode({ error = { message = "Rate limited" } }))
        assert.is_false(viewer.in_flight)
        assert.is_true(ask_btn.enabled)
        assert.are.equal(4, #conv.turns)
        assert.are.equal(
          err_thinking_page,
          viewer.scroll_html.htmlbox_widget.page_number
        )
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
    "cancels in-flight request on early close and handles offline queuing, superseding, and Ask preemption in any callback order",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local sent_reqs = {}
      local cancel_count = 0
      local queued_cbs = {}

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req)
        table.insert(sent_reqs, req)
        return {
          cancel = function()
            cancel_count = cancel_count + 1
          end,
        }
      end

      assert.is_true(Settings.writeKeyFile("Anthropic", "sk-ant"))
      local provider = {
        name = "Anthropic",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1",
        model = "claude-sonnet-4-5",
      }
      local function make_book_viewer()
        return ResultViewer:new({
          provider = provider,
          conversation = Conversation:new({
            mode = "book",
            system_prompt = "Brief.",
            title = "Dune",
          }),
          quick_prompts = {
            { text = gettext("About"), prompt = "Prompt about Dune." },
            { text = gettext("Themes"), prompt = "Prompt themes of Dune." },
          },
        })
      end

      local ok, err = pcall(function()
        -- 1. Close during in-flight request cancels once and hides annotate button in book mode.
        local viewer = make_book_viewer()
        UIManager:show(viewer)
        assert.is_nil(viewer.button_table:getButtonById("annotate"))
        viewer.button_table:getButtonById("quick_1").callback()
        assert.are.equal(1, #sent_reqs)
        assert.is_true(viewer.in_flight)

        viewer.button_table:getButtonById("close").callback()
        assert.are.equal(1, cancel_count)
        assert.is_true(viewer.closed)
        assert.is_nil(UIManager:getTopmostVisibleWidget())

        -- 2. Offline: shows "Waiting for network…", keeps buttons enabled, and early close skips callback.
        NetworkMgr.runWhenOnline = function(_, cb)
          table.insert(queued_cbs, cb)
          return false
        end
        local offline_viewer = make_book_viewer()
        UIManager:show(offline_viewer)
        offline_viewer.button_table:getButtonById("quick_1").callback()
        assert.are.equal(1, #sent_reqs)
        assert.is_false(offline_viewer.in_flight)
        assert.is_true(
          offline_viewer.button_table:getButtonById("quick_1").enabled
        )
        assert.is_truthy(
          offline_viewer.scroll_html.html_body:find(
            gettext("Waiting for network…"),
            1,
            true
          )
        )
        offline_viewer.button_table:getButtonById("close").callback()
        queued_cbs[1]()
        assert.are.equal(1, #sent_reqs)

        -- 3. Offline tap on a multi-page conversation scrolls to bottom for "Waiting for network…",
        --    and Ask… -> Cancel drops the queued prompt without jumping back to page 1.
        queued_cbs = {}
        local cancel_ask_viewer = make_book_viewer()
        local many_lines = {}
        for i = 1, 40 do
          table.insert(
            many_lines,
            string.format(
              "Existing paragraph %d with enough text to span multiple pages in the viewer.",
              i
            )
          )
        end
        cancel_ask_viewer.conversation:addExchange(
          "Earlier question",
          table.concat(many_lines, "\n\n")
        )
        UIManager:show(cancel_ask_viewer)
        cancel_ask_viewer.button_table:getButtonById("quick_1").callback()
        assert.is_truthy(
          cancel_ask_viewer.scroll_html.html_body:find(
            gettext("Waiting for network…"),
            1,
            true
          )
        )
        local waiting_page =
          cancel_ask_viewer.scroll_html.htmlbox_widget.page_number
        assert.is_true(waiting_page > 1)
        assert.are.equal(
          cancel_ask_viewer.scroll_html.htmlbox_widget.page_count,
          waiting_page
        )
        cancel_ask_viewer.button_table:getButtonById("ask").callback()
        local ask_dialog = top_titled_widget()
        assert.is_nil(
          cancel_ask_viewer.scroll_html.html_body:find(
            gettext("Waiting for network…"),
            1,
            true
          )
        )
        find_button(ask_dialog, gettext("Cancel")).callback()
        assert.are.equal(
          cancel_ask_viewer.scroll_html.htmlbox_widget.page_count,
          cancel_ask_viewer.scroll_html.htmlbox_widget.page_number
        )
        assert.is_true(
          cancel_ask_viewer.scroll_html.htmlbox_widget.page_number > 1
        )
        queued_cbs[1]()
        assert.are.equal(1, #sent_reqs)
        UIManager:close(cancel_ask_viewer)

        -- 4. Offline quick tap -> Ask… -> offline typed Send: fire both callbacks in BOTH orders;
        --    unique table tokens ensure ONLY the typed question is sent.
        for _, reverse_order in ipairs({ false, true }) do
          queued_cbs = {}
          local count_before = #sent_reqs
          local v = make_book_viewer()
          UIManager:show(v)
          v.button_table:getButtonById("quick_1").callback()
          v.button_table:getButtonById("ask").callback()
          local d = top_titled_widget()
          d:setInputText("Typed question")
          find_button(d, gettext("Send")).callback()
          assert.are.equal(2, #queued_cbs)
          assert.are.equal(count_before, #sent_reqs)

          if reverse_order then
            queued_cbs[2]()
            queued_cbs[1]()
          else
            queued_cbs[1]()
            queued_cbs[2]()
          end
          assert.are.equal(count_before + 1, #sent_reqs)
          local sent_body = json.decode(sent_reqs[#sent_reqs].body)
          assert.are.equal("Typed question", sent_body.messages[1].content)
          assert.is_truthy(
            v.scroll_html.html_body:find(gettext("Thinking…"), 1, true)
          )
          UIManager:close(v)
        end

        -- 5. Two offline quick taps (quick_1 then quick_2): fire in both orders; only quick_2 sends.
        for _, reverse_order in ipairs({ false, true }) do
          queued_cbs = {}
          local count_before = #sent_reqs
          local v = make_book_viewer()
          UIManager:show(v)
          v.button_table:getButtonById("quick_1").callback()
          v.button_table:getButtonById("quick_2").callback()
          assert.are.equal(2, #queued_cbs)
          if reverse_order then
            queued_cbs[2]()
            queued_cbs[1]()
          else
            queued_cbs[1]()
            queued_cbs[2]()
          end
          assert.are.equal(count_before + 1, #sent_reqs)
          local sent_body = json.decode(sent_reqs[#sent_reqs].body)
          assert.are.equal(
            "Prompt themes of Dune.",
            sent_body.messages[1].content
          )
          UIManager:close(v)
        end
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "shows Ask <Provider> in ReaderHighlight only when configured, cleans passage text, and preserves selection",
    function()
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.status.enabled = false

      local ok, err = pcall(function()
        local plugin = Assistant:new({ ui = readerui })
        local Geom = require("ui/geometry")
        local xp = readerui.document:getPageXPointer(10)
        local raw_passage = "  Two   households,  \n  both alike in dignity  "

        -- Without a configured provider, 14_assistant must be hidden (no empty-label button).
        readerui.highlight.selected_text = {
          text = raw_passage,
          pos0 = xp,
          pos1 = xp,
          sboxes = { Geom:new({ x = 10, y = 10, w = 50, h = 20 }) },
        }
        readerui.highlight:onShowHighlightMenu()
        local count_without_provider =
          count_buttons(readerui.highlight.highlight_dialog)
        assert.is_nil(
          find_button(
            readerui.highlight.highlight_dialog,
            T(gettext("Ask %1"), "Claude")
          )
        )
        readerui.highlight:onExit()

        -- Configure an active provider without a key file first and reopen highlight menu.
        local s = Settings:new()
        assert(s:saveProvider({
          name = "Claude",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          model = "claude-sonnet-4-5",
        }))
        s:flush()
        plugin._settings = nil

        readerui.highlight.selected_text = {
          text = raw_passage,
          pos0 = xp,
          pos1 = xp,
          sboxes = { Geom:new({ x = 10, y = 10, w = 50, h = 20 }) },
        }
        readerui.highlight:onShowHighlightMenu()
        assert.are.equal(
          count_without_provider + 1,
          count_buttons(readerui.highlight.highlight_dialog)
        )
        local ask_btn = find_button(
          readerui.highlight.highlight_dialog,
          T(gettext("Ask %1"), "Claude")
        )
        assert.is_not_nil(ask_btn)

        -- Without a key file, tapping Ask <Provider> shows InfoMessage naming the file and preserves selection.
        ask_btn.callback()
        local missing_msg = UIManager:getTopmostVisibleWidget()
        assert.is_nil(missing_msg.title)
        assert.are.equal(
          T(
            gettext(
              "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant -> Providers, otherwise Ask will not work."
            ),
            Settings.getKeyFilePath("Claude")
          ),
          missing_msg.text
        )
        assert.is_not_nil(readerui.highlight.selected_text)
        UIManager:close(missing_msg)

        -- Once the key file exists, tapping Ask <Provider> opens ResultViewer with cleaned passage, book language, TOC hierarchy, and keeps selection.
        assert.is_true(Settings.writeKeyFile("Claude", "sk-ant"))
        ask_btn.callback()
        local viewer = top_titled_widget()
        assert.are.equal("Claude (claude-sonnet-4-5)", viewer.title)
        assert.is_nil(viewer.provider.api_key)
        assert.is_not_nil(readerui.highlight.selected_text)
        local viewer_ctx = viewer.conversation:buildContextText()
        assert.is_truthy(viewer_ctx:find("Language: en", 1, true))
        assert.is_truthy(
          viewer_ctx:find(
            "Chapter: Act I > SCENE I. Verona. A public place.",
            1,
            true
          )
        )
        assert.is_truthy(
          viewer.scroll_html.html_body:find(
            "Two households,<br/>both alike in dignity",
            1,
            true
          )
        )
        assert.is_nil(
          viewer.scroll_html.html_body:find("Two   households", 1, true)
        )
        UIManager:close(viewer)

        -- Titleless document uses doc_props.display_title and omits Language when doc_props.language is absent.
        local orig_props = readerui.doc_props
        readerui.doc_props = { display_title = "untitled-scan" }
        ask_btn.callback()
        local titleless_viewer = top_titled_widget()
        assert.is_truthy(
          titleless_viewer.scroll_html.html_body:find("untitled-scan", 1, true)
        )
        assert.is_nil(
          titleless_viewer.conversation
            :buildContextText()
            :find("Language:", 1, true)
        )
        UIManager:close(titleless_viewer)

        -- Non-English doc_props.language is forwarded into the highlight system prompt.
        readerui.doc_props = {
          display_title = "三体",
          language = "zh-CN",
        }
        ask_btn.callback()
        local zh_viewer = top_titled_widget()
        assert.is_truthy(
          zh_viewer.conversation
            :buildMessages("Explain.")[1].content
            :find("Language: zh-CN", 1, true)
        )
        UIManager:close(zh_viewer)
        readerui.doc_props = orig_props
        readerui.highlight:onExit()
      end)

      readerui:onExit()
      assert.is_true(ok, err)

      -- Paging document passes numeric pos0.page (not the pos0 table) to ReaderToc:getFullTocTitleByPage.
      local pdf_base = os.tmpname()
      os.remove(pdf_base)
      local sample_pdf = pdf_base .. ".pdf"
      ffiUtil.copyFile("spec/front/unit/data/sample.pdf", sample_pdf)
      local pdf_ui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      pdf_ui.status.enabled = false
      local pdf_ok, pdf_err = pcall(function()
        assert.is_not_nil(pdf_ui.paging)
        local pdf_plugin = Assistant:new({ ui = pdf_ui })
        local toc_arg
        local orig_full_toc = pdf_ui.toc.getFullTocTitleByPage
        pdf_ui.toc.getFullTocTitleByPage = function(self_toc, pn_or_xp)
          toc_arg = pn_or_xp
          orig_full_toc(self_toc, pn_or_xp)
          return { "Volume 2", "Chapter 4" }
        end
        pdf_ui.highlight.selected_text = {
          text = "PDF excerpt",
          pos0 = { x = 10, y = 10, page = 2 },
          pos1 = { x = 50, y = 20, page = 2 },
          sboxes = {
            require("ui/geometry"):new({ x = 10, y = 10, w = 50, h = 20 }),
          },
        }
        local pdf_viewer = pdf_plugin:openHighlightViewer(pdf_ui.highlight, nil)
        assert.are.equal(2, toc_arg)
        assert.is_truthy(
          pdf_viewer.conversation
            :buildContextText()
            :find("Chapter: Volume 2 > Chapter 4", 1, true)
        )
        UIManager:close(pdf_viewer)
      end)
      pdf_ui:onExit()
      require("docsettings"):open(sample_pdf):purge()
      os.remove(sample_pdf)
      assert.is_true(pdf_ok, pdf_err)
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

      assert.is_true(Settings.writeKeyFile("OpenAI", "sk-1"))
      local s = Settings:new()
      assert(s:saveProvider({
        name = "OpenAI",
        protocol = "openai",
        base_url = "https://api.openai.com/v1",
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
        assert.is_true(viewer.in_flight)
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
            choices = {
              { message = { content = "Introduces the Montague-Capulet feud." } },
            },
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

  it(
    "resolves API key lazily inside runWhenOnline for both removed and newly created key files",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local sent_reqs = {}
      local queued_cb

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req)
        table.insert(sent_reqs, req)
        return { cancel = function() end }
      end

      local ok, err = pcall(function()
        local provider = {
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          model = "gpt-5-mini",
        }
        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-initial"))
        local conv = Conversation:new({
          mode = "book",
          system_prompt = "Brief.",
          title = "Dune",
        })
        local viewer = ResultViewer:new({
          provider = provider,
          conversation = conv,
          quick_prompts = {
            { text = gettext("About"), prompt = "About Dune." },
          },
        })
        UIManager:show(viewer)

        -- 1. Key file removed while viewer is open: renders error in-place without sending or mutating history.
        os.remove((Settings.getKeyFilePath("OpenAI")))
        viewer.button_table:getButtonById("quick_1").callback()
        assert.are.equal(0, #sent_reqs)
        assert.is_false(viewer.in_flight)
        assert.is_true(viewer.button_table:getButtonById("quick_1").enabled)
        assert.are.equal(0, #conv.turns)
        assert.is_truthy(
          viewer.scroll_html.html_body:find(
            (require("util").htmlEscape(Settings.getKeyFilePath("OpenAI"))),
            1,
            true
          )
        )
        assert.is_truthy(
          viewer.scroll_html.html_body:find("<br/><br/>", 1, true)
        )

        -- 2. Queued offline without key file, then key file created before NetworkOnline fires: sends new key.
        NetworkMgr.runWhenOnline = function(_, cb)
          queued_cb = cb
          return false
        end
        viewer.button_table:getButtonById("quick_1").callback()
        assert.are.equal(0, #sent_reqs)
        assert.is_truthy(
          viewer.scroll_html.html_body:find(
            gettext("Waiting for network…"),
            1,
            true
          )
        )
        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-late-key"))
        queued_cb()
        assert.are.equal(1, #sent_reqs)
        assert.are.equal(
          "Bearer sk-late-key",
          sent_reqs[1].headers["Authorization"]
        )
        UIManager:close(viewer)
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "opens book-mode ResultViewer from ReaderUI AI Assistant menu with doc_props, book prompts, and current TOC hierarchy",
    function()
      local s = Settings:new()
      assert(s:saveProvider({
        name = "Claude",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1",
        model = "claude-sonnet-4-5",
      }))
      s:flush()
      assert.is_true(Settings.writeKeyFile("Claude", "sk-ant"))

      -- 1. Reflowable EPUB: uses current XPointer TOC hierarchy and doc_props.
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      readerui.status.enabled = false
      local ok, err = pcall(function()
        readerui.rolling:onGotoPage(10)
        local plugin = Assistant:new({ ui = readerui })
        local menu_items = {}
        plugin:addToMainMenu(menu_items)
        local sub = menu_items.ai_assistant.sub_item_table_func()
        assert.are.equal(
          T(gettext("Ask %1 about this book"), "Claude"),
          sub[1].text
        )
        assert.is_true(sub[1].separator)
        assert.are.equal(gettext("Providers"), sub[2].text)

        sub[1].callback()
        local viewer = top_titled_widget()
        assert.are.equal("Claude (claude-sonnet-4-5)", viewer.title)
        assert.are.equal("book", viewer.conversation.mode)
        assert.is_nil(viewer.on_annotate)
        assert.are.equal(gettext("About"), viewer.quick_prompts[1].text)
        assert.are.equal(gettext("Themes"), viewer.quick_prompts[2].text)
        local ctx = viewer.conversation:buildContextText()
        assert.is_truthy(ctx:find(readerui.doc_props.display_title, 1, true))
        assert.is_truthy(ctx:find("Language: en", 1, true))
        assert.is_truthy(
          ctx:find(
            "Chapter: Act I > SCENE I. Verona. A public place.",
            1,
            true
          )
        )
        UIManager:close(viewer)
      end)
      readerui:onExit()
      assert.is_true(ok, err)

      -- 2. Page-based DjVu: uses current page TOC hierarchy with accurate ancestors on page 3.
      local djvu_copy = DataStorage:getDataDir() .. "/assistant_djvu3spec.djvu"
      ffiUtil.copyFile("spec/front/unit/data/djvu3spec.djvu", djvu_copy)
      local djvu_ui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(djvu_copy),
      })
      djvu_ui.status.enabled = false
      local djvu_ok, djvu_err = pcall(function()
        djvu_ui.paging:onGotoPage(3)
        local plugin = Assistant:new({ ui = djvu_ui })
        local menu_items = {}
        plugin:addToMainMenu(menu_items)
        local sub = menu_items.ai_assistant.sub_item_table_func()
        assert.are.equal(
          T(gettext("Ask %1 about this book"), "Claude"),
          sub[1].text
        )
        sub[1].callback()
        local viewer = top_titled_widget()
        assert.are.equal("book", viewer.conversation.mode)
        local ctx = viewer.conversation:buildContextText()
        assert.is_truthy(
          ctx:find(
            "Chapter: 3 Overview > 3.2 DjVu Documents > 3.2.2 Indirect multi-page documents",
            1,
            true
          )
        )
        UIManager:close(viewer)
      end)
      djvu_ui:onExit()
      os.remove(djvu_copy)
      os.execute("rm -rf " .. djvu_copy:gsub("%.djvu$", ".sdr"))
      assert.is_true(djvu_ok, djvu_err)

      -- 3. Reflowable EPUB page where document:getXPointer() is empty still resolves chapter via current page.
      local leaves_copy = DataStorage:getDataDir() .. "/assistant_leaves.epub"
      ffiUtil.copyFile("spec/front/unit/data/leaves.epub", leaves_copy)
      local leaves_ui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(leaves_copy),
      })
      leaves_ui.status.enabled = false
      local leaves_ok, leaves_err = pcall(function()
        leaves_ui.rolling:onGotoPage(540)
        assert.are.equal("", leaves_ui.document:getXPointer())
        local plugin = Assistant:new({ ui = leaves_ui })
        local menu_items = {}
        plugin:addToMainMenu(menu_items)
        menu_items.ai_assistant.sub_item_table_func()[1].callback()
        local viewer = top_titled_widget()
        assert.is_truthy(
          viewer.conversation
            :buildContextText()
            :find("Chapter: A Hand-Mirror", 1, true)
        )
        UIManager:close(viewer)
      end)
      leaves_ui:onExit()
      os.remove(leaves_copy)
      os.execute("rm -rf " .. leaves_copy:gsub("%.epub$", ".sdr"))
      assert.is_true(leaves_ok, leaves_err)
    end
  )
end)
