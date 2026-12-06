describe("assistant.koplugin FileManager long-press integration", function()
  local Assistant, ButtonDialog, DataStorage, FileManager, FileManagerCollection, FileManagerHistory, FileSearcher, NetworkMgr, Request, Settings, T, UIManager, WidgetContainer, ffiUtil, gettext, lfs
  local keys_dir, settings_file, tmp_dir, sub_dir, book_path, titleless_pdf_path, missing_book_path, other_file_path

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
    FileManager.instance = nil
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
    ButtonDialog = require("ui/widget/buttondialog")
    DataStorage = require("datastorage")
    FileManager = require("apps/filemanager/filemanager")
    FileManagerCollection =
      require("apps/filemanager/filemanagercollection")
    FileManagerHistory = require("apps/filemanager/filemanagerhistory")
    FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    NetworkMgr = require("ui/network/manager")
    Request = require("plugins/assistant.koplugin/request")
    Settings = require("plugins/assistant.koplugin/settings")
    T = require("ffi/util").template
    UIManager = require("ui/uimanager")
    WidgetContainer = require("ui/widget/container/widgetcontainer")
    ffiUtil = require("ffi/util")
    gettext = require("gettext")
    lfs = require("libs/libkoreader-lfs")

    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
    keys_dir = DataStorage:getFullDataDir() .. "/assistant_keys"
    tmp_dir = os.tmpname()
    os.remove(tmp_dir)
    sub_dir = tmp_dir .. "/folder"
    book_path = tmp_dir .. "/pg1513-images.epub"
    titleless_pdf_path = tmp_dir .. "/scan-notes.pdf"
    missing_book_path = tmp_dir .. "/Deleted Book.epub"
    other_file_path = tmp_dir .. "/notes.bin"
    assert(lfs.mkdir(tmp_dir))
    assert(lfs.mkdir(sub_dir))
    ffiUtil.copyFile("spec/front/unit/data/juliet.epub", book_path)
    ffiUtil.copyFile("spec/front/unit/data/sample.pdf", titleless_pdf_path)
    local f = assert(io.open(other_file_path, "wb"))
    f:write("binary")
    f:close()
  end)

  teardown(function()
    close_all_widgets()
    os.remove(settings_file)
    clean_keys_dir()
    os.remove(book_path)
    os.remove(titleless_pdf_path)
    os.remove(other_file_path)
    lfs.rmdir(sub_dir)
    lfs.rmdir(tmp_dir)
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
    "shows Ask <Provider> only for existing supported books when configured, resolves BookInfo lazily with dot call, and opens book ResultViewer",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local sent_reqs = {}
      local finish_cb
      local json = require("rapidjson")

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
        local fm = FileManager:new({
          dimen = require("device").screen:getSize(),
          root_path = tmp_dir,
        })
        fm.coverbrowser = nil
        local plugin = Assistant:new({ ui = fm })
        fm:registerModule("assistant", plugin)

        -- Track that a second listener after Assistant still receives the event.
        local second_listener_fired
        local SecondListener = WidgetContainer:extend({})
        function SecondListener:onFileDialogButtonsReady()
          second_listener_fired = true
        end
        fm:registerModule("after_assistant", SecondListener:new({}))

        -- 1. No provider configured -> button hidden.
        fm.file_chooser:showFileDialog({ path = book_path, is_file = true })
        assert.is_nil(
          find_button(fm.file_chooser.file_dialog, T(gettext("Ask %1"), "OpenAI"))
        )
        UIManager:close(fm.file_chooser.file_dialog)

        -- Configure an active provider (without a key file yet).
        local s = Settings:new()
        assert(s:saveProvider({
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          model = "gpt-5-mini",
        }))
        s:flush()
        plugin._settings = nil

        -- Without a key file, tapping Ask <Provider> closes the file dialog and shows InfoMessage instead of ResultViewer.
        fm.file_chooser:showFileDialog({ path = book_path, is_file = true })
        find_button(
          fm.file_chooser.file_dialog,
          T(gettext("Ask %1"), "OpenAI")
        ).callback()
        local missing_msg = UIManager:getTopmostVisibleWidget()
        assert.is_nil(missing_msg.title)
        assert.are.equal(
          T(
            gettext(
              "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant settings -> Providers, otherwise Ask will not work."
            ),
            Settings.getKeyFilePath("OpenAI")
          ),
          missing_msg.text
        )
        UIManager:close(missing_msg)

        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-1"))

        -- 2. Folder -> button hidden.
        fm.file_chooser:showFileDialog({ path = sub_dir, is_file = false })
        assert.is_nil(
          find_button(fm.file_chooser.file_dialog, T(gettext("Ask %1"), "OpenAI"))
        )
        UIManager:close(fm.file_chooser.file_dialog)

        -- 3. Unsupported binary file -> button hidden.
        fm.file_chooser:showFileDialog({ path = other_file_path, is_file = true })
        assert.is_nil(
          find_button(fm.file_chooser.file_dialog, T(gettext("Ask %1"), "OpenAI"))
        )
        UIManager:close(fm.file_chooser.file_dialog)

        -- 4. Deleted/dimmed History entry (is_file = true, missing on disk) -> button hidden.
        local hist_menu = WidgetContainer:new({ ui = fm, _manager = fm.history })
        fm.history.hist_menu = { close_callback = function() end }
        FileManagerHistory.onMenuHold(hist_menu, {
          file = missing_book_path,
          text = "Deleted Book.epub",
          dim = true,
          idx = 1,
        })
        assert.is_nil(
          find_button(hist_menu.histfile_dialog, T(gettext("Ask %1"), "OpenAI"))
        )
        UIManager:close(hist_menu.histfile_dialog)

        -- 5. Unopened book with nil book_props: BookInfo.getDocProps called lazily with dot syntax (no no_open_document flag)
        --    and resolves real EPUB title & author metadata rather than the opaque filename.
        local get_doc_props_calls = {}
        local orig_get_doc_props = fm.bookinfo.getDocProps
        fm.bookinfo.getDocProps = function(a, b, c)
          table.insert(get_doc_props_calls, { a = a, b = b, c = c })
          return orig_get_doc_props(a, b, c)
        end

        second_listener_fired = false
        fm.file_chooser:showFileDialog({ path = book_path, is_file = true })
        assert.is_true(second_listener_fired)
        assert.are.equal(0, #get_doc_props_calls)

        local dialog = fm.file_chooser.file_dialog
        local ask_btn = find_button(dialog, T(gettext("Ask %1"), "OpenAI"))
        assert.is_not_nil(ask_btn)

        ask_btn.callback()
        assert.are.equal(1, #get_doc_props_calls)
        assert.are.equal(book_path, get_doc_props_calls[1].a)
        assert.is_nil(get_doc_props_calls[1].b)
        assert.is_nil(get_doc_props_calls[1].c)

        -- Opening the viewer immediately auto-sends the first book quick prompt (About) with resolved metadata and key.
        local viewer = UIManager:getTopmostVisibleWidget()
        assert.are.equal("OpenAI (gpt-5-mini)", viewer.title)
        assert.is_nil(viewer.provider.api_key)
        assert.are.equal(
          gettext("About"),
          viewer.button_table:getButtonById("quick_1").text
        )
        assert.are.equal(
          gettext("Themes"),
          viewer.button_table:getButtonById("quick_2").text
        )
        assert.is_true(viewer.in_flight)
        assert.is_truthy(
          viewer.scroll_html.html_body:find("Romeo and Juliet", 1, true)
        )
        assert.is_truthy(
          viewer.scroll_html.html_body:find("William Shakespeare", 1, true)
        )
        assert.is_truthy(
          viewer.scroll_html.html_body:find(gettext("Thinking…"), 1, true)
        )
        assert.are.equal(1, #sent_reqs)
        assert.are.equal("Bearer sk-1", sent_reqs[1].headers["Authorization"])
        local body = json.decode(sent_reqs[1].body)
        assert.is_truthy(
          body.messages[1].content:find(
            'Book: "Romeo and Juliet" by William Shakespeare',
            1,
            true
          )
        )
        assert.is_truthy(
          body.messages[1].content:find("Language: en", 1, true)
        )
        assert.are.equal(
          s:getBookPrompts()[1].prompt,
          body.messages[2].content
        )

        -- After the auto-sent reply completes, tapping another book quick prompt sends its prompt body.
        finish_cb(
          200,
          json.encode({
            choices = { { message = { content = "Overview of the play." } } },
          })
        )
        assert.is_false(viewer.in_flight)
        viewer.button_table:getButtonById("quick_2").callback()
        assert.are.equal(2, #sent_reqs)
        assert.are.equal(
          s:getBookPrompts()[2].prompt,
          json.decode(sent_reqs[2].body).messages[4].content
        )
        UIManager:close(viewer)

        -- 6. Titleless PDF uses BookInfo display_title (filename stem), omits Language, and auto-sends About.
        fm.file_chooser:showFileDialog({
          path = titleless_pdf_path,
          is_file = true,
        })
        find_button(
          fm.file_chooser.file_dialog,
          T(gettext("Ask %1"), "OpenAI")
        ).callback()
        local pdf_viewer = UIManager:getTopmostVisibleWidget()
        assert.is_true(pdf_viewer.in_flight)
        assert.are.equal(3, #sent_reqs)
        assert.is_truthy(
          pdf_viewer.scroll_html.html_body:find("scan-notes", 1, true)
        )
        assert.is_nil(
          json
            .decode(sent_reqs[3].body).messages[1].content
            :find("Language:", 1, true)
        )
        UIManager:close(pdf_viewer)

        -- 7. Empty book_prompts opens idle without sending a request.
        s:setBookPrompts({})
        s:flush()
        plugin._settings = nil
        fm.file_chooser:showFileDialog({ path = book_path, is_file = true })
        find_button(
          fm.file_chooser.file_dialog,
          T(gettext("Ask %1"), "OpenAI")
        ).callback()
        local empty_viewer = UIManager:getTopmostVisibleWidget()
        assert.are.equal(3, #sent_reqs)
        assert.is_false(empty_viewer.in_flight)
        assert.are.equal(0, #empty_viewer.quick_prompts)
        assert.is_nil(
          empty_viewer.scroll_html.html_body:find(gettext("Thinking…"), 1, true)
        )
        UIManager:close(empty_viewer)

        fm.bookinfo.getDocProps = orig_get_doc_props
        UIManager:close(fm)
      end)

      NetworkMgr.runWhenOnline = orig_run
      Request.send = orig_send
      assert.is_true(ok, err)
    end
  )

  it(
    "attaches Ask <Provider> with book metadata in History, Collections, and FileSearcher dialogs",
    function()
      local orig_run = NetworkMgr.runWhenOnline
      local orig_send = Request.send
      local sent_reqs = {}
      local json = require("rapidjson")

      finally(function()
        NetworkMgr.runWhenOnline = orig_run
        Request.send = orig_send
      end)

      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
        return true
      end
      Request.send = function(req)
        table.insert(sent_reqs, req)
        return { cancel = function() end }
      end

      assert.is_true(Settings.writeKeyFile("Gemini", "AIza-1"))
      local s = Settings:new()
      assert(s:saveProvider({
        name = "Gemini",
        protocol = "gemini",
        base_url = "https://generativelanguage.googleapis.com/v1beta/models",
        model = "gemini-2.5-flash",
      }))
      s:flush()
      local about_prompt = s:getBookPrompts()[1].prompt

      local fm = FileManager:new({
        dimen = require("device").screen:getSize(),
        root_path = tmp_dir,
      })
      fm.coverbrowser = {
        getBookInfo = function()
          return {
            title = "Custom Indexed Title",
            authors = "Custom Author",
            language = "ja",
          }
        end,
      }
      fm:registerModule("assistant", Assistant:new({ ui = fm }))
      local ask_label = T(gettext("Ask %1"), "Gemini")

      -- 1. History (uses distinct book_props from CoverBrowser rather than re-reading raw EPUB metadata)
      local hist_menu = WidgetContainer:new({ ui = fm, _manager = fm.history })
      fm.history.hist_menu = { close_callback = function() end }
      FileManagerHistory.onMenuHold(hist_menu, {
        file = book_path,
        text = "pg1513-images.epub",
        idx = 1,
      })
      local hist_btn = find_button(hist_menu.histfile_dialog, ask_label)
      assert.is_not_nil(hist_btn)
      hist_btn.callback()
      local viewer = UIManager:getTopmostVisibleWidget()
      assert.are.equal("Gemini (gemini-2.5-flash)", viewer.title)
      assert.is_true(viewer.in_flight)
      assert.are.equal(1, #sent_reqs)
      local hist_body = json.decode(sent_reqs[1].body)
      assert.are.equal(about_prompt, hist_body.contents[1].parts[1].text)
      assert.is_truthy(
        hist_body.system_instruction.parts[1].text:find(
          "Custom Indexed Title",
          1,
          true
        )
      )
      assert.is_truthy(
        hist_body.system_instruction.parts[1].text:find("Custom Author", 1, true)
      )
      assert.is_truthy(
        hist_body.system_instruction.parts[1].text:find("Language: ja", 1, true)
      )
      UIManager:close(viewer)

      -- 2. Collections
      local coll_menu =
        WidgetContainer:new({ ui = fm, _manager = fm.collections })
      fm.collections.coll_menu = { close_callback = function() end }
      FileManagerCollection.onMenuHold(coll_menu, {
        file = book_path,
        text = "My Sample Book.epub",
      })
      local coll_btn = find_button(coll_menu.collfile_dialog, ask_label)
      assert.is_not_nil(coll_btn)
      coll_btn.callback()
      viewer = UIManager:getTopmostVisibleWidget()
      assert.are.equal("Gemini (gemini-2.5-flash)", viewer.title)
      assert.is_true(viewer.in_flight)
      assert.are.equal(2, #sent_reqs)
      assert.are.equal(
        about_prompt,
        json.decode(sent_reqs[2].body).contents[1].parts[1].text
      )
      UIManager:close(viewer)

      -- 3. FileSearcher
      local shown_search_dialog
      local orig_new = ButtonDialog.new
      ButtonDialog.new = function(cls, o)
        local d = orig_new(cls, o)
        shown_search_dialog = d
        return d
      end
      local ok, err = pcall(function()
        fm.filesearcher.search_menu = { close_callback = function() end }
        FileSearcher.showFileDialog(fm.filesearcher, {
          path = book_path,
          is_file = true,
          idx = 1,
        })
      end)
      ButtonDialog.new = orig_new
      assert.is_true(ok, err)

      local search_btn = find_button(shown_search_dialog, ask_label)
      assert.is_not_nil(search_btn)
      search_btn.callback()
      viewer = UIManager:getTopmostVisibleWidget()
      assert.are.equal("Gemini (gemini-2.5-flash)", viewer.title)
      assert.is_true(viewer.in_flight)
      assert.are.equal(3, #sent_reqs)
      assert.are.equal(
        about_prompt,
        json.decode(sent_reqs[3].body).contents[1].parts[1].text
      )
      UIManager:close(viewer)

      UIManager:close(fm)
    end
  )
end)
