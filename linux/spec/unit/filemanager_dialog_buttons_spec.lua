describe("FileDialogButtonsReady event across FileManager dialogs", function()
  local ButtonDialog, FileManager, FileManagerCollection, FileManagerHistory, FileSearcher, UIManager, WidgetContainer, gettext, lfs
  local tmp_dir, book_path, sub_dir

  local function create_listener(label, recorded)
    local Listener = WidgetContainer:extend({})
    function Listener:onFileDialogButtonsReady(
      buttons,
      file,
      is_file,
      book_props,
      close_dialog_callback
    )
      table.insert(recorded, {
        label = label,
        file = file,
        is_file = is_file,
        book_props = book_props,
        close_dialog_callback = close_dialog_callback,
      })
      table.insert(buttons, {
        {
          text = label,
          callback = close_dialog_callback,
        },
      })
    end
    return Listener:new({})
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

    ButtonDialog = require("ui/widget/buttondialog")
    FileManager = require("apps/filemanager/filemanager")
    FileManagerCollection = require("apps/filemanager/filemanagercollection")
    FileManagerHistory = require("apps/filemanager/filemanagerhistory")
    FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    UIManager = require("ui/uimanager")
    WidgetContainer = require("ui/widget/container/widgetcontainer")
    gettext = require("gettext")
    lfs = require("libs/libkoreader-lfs")

    tmp_dir = os.tmpname()
    os.remove(tmp_dir)
    sub_dir = tmp_dir .. "/folder"
    book_path = tmp_dir .. "/sample.epub"
    assert(lfs.mkdir(tmp_dir))
    assert(lfs.mkdir(sub_dir))
    local f = assert(io.open(book_path, "wb"))
    f:write("stub")
    f:close()
  end)

  teardown(function()
    os.remove(book_path)
    lfs.rmdir(sub_dir)
    lfs.rmdir(tmp_dir)
    UIManager:quit()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    UIManager:quit()
    FileManager.instance = nil
  end)

  after_each(function()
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
  end)

  it(
    "broadcasts FileDialogButtonsReady from FileManager to all listeners and clears stale book_props on folders",
    function()
      local fm = FileManager:new({
        dimen = require("device").screen:getSize(),
        root_path = tmp_dir,
      })
      local props = { title = "Sample Book", authors = "Author" }
      fm.coverbrowser = {
        getBookInfo = function()
          return props
        end,
      }
      local recorded = {}
      fm:registerModule("listener_a", create_listener("Plugin A", recorded))
      fm:registerModule("listener_b", create_listener("Plugin B", recorded))

      fm.file_chooser:showFileDialog({ path = book_path, is_file = true })
      assert.are.equal(2, #recorded)
      assert.are.equal(book_path, recorded[1].file)
      assert.is_true(recorded[1].is_file)
      assert.are.equal(props, recorded[1].book_props)
      assert.are.equal("Plugin A", recorded[1].label)
      assert.are.equal("Plugin B", recorded[2].label)

      local dialog = fm.file_chooser.file_dialog
      assert.is_table(dialog)
      assert.are.equal(dialog, UIManager:getTopmostVisibleWidget())
      local btn_a = find_button(dialog, "Plugin A")
      local btn_b = find_button(dialog, "Plugin B")
      assert.is_not_nil(btn_a)
      assert.is_not_nil(btn_b)

      btn_a.callback()
      assert.are_not.equal(dialog, UIManager:getTopmostVisibleWidget())

      -- Long-pressing a folder after a file must not leak previous file's book_props.
      recorded = {}
      fm:registerModule("listener_c", create_listener("Plugin C", recorded))
      fm.file_chooser:showFileDialog({ path = sub_dir, is_file = false })
      assert.are.equal(1, #recorded)
      assert.are.equal(sub_dir, recorded[1].file)
      assert.is_false(recorded[1].is_file)
      assert.is_nil(recorded[1].book_props)
      assert.is_not_nil(find_button(fm.file_chooser.file_dialog, "Plugin C"))
      UIManager:close(fm.file_chooser.file_dialog)
      UIManager:close(fm)
    end
  )

  it(
    "fires FileDialogButtonsReady from FileManagerHistory, FileManagerCollection, and FileSearcher",
    function()
      local fm = FileManager:new({
        dimen = require("device").screen:getSize(),
        root_path = tmp_dir,
      })
      local props = { title = "History Book", authors = "Writer" }
      fm.coverbrowser = {
        getBookInfo = function()
          return props
        end,
      }
      local recorded = {}
      fm:registerModule("listener_a", create_listener("Ask AI", recorded))

      -- 1. FileManagerHistory
      local hist_menu = WidgetContainer:new({
        ui = fm,
        _manager = fm.history,
      })
      fm.history.hist_menu = { close_callback = function() end }
      FileManagerHistory.onMenuHold(hist_menu, {
        file = book_path,
        text = "sample.epub",
        idx = 1,
      })
      assert.are.equal(1, #recorded)
      assert.are.equal(book_path, recorded[1].file)
      assert.is_true(recorded[1].is_file)
      assert.are.equal(props, recorded[1].book_props)
      local hist_btn = find_button(hist_menu.histfile_dialog, "Ask AI")
      assert.is_not_nil(hist_btn)
      assert.are.equal(
        hist_menu.histfile_dialog,
        UIManager:getTopmostVisibleWidget()
      )
      hist_btn.callback()
      assert.are_not.equal(
        hist_menu.histfile_dialog,
        UIManager:getTopmostVisibleWidget()
      )

      -- 2. FileManagerCollection
      local coll_menu = WidgetContainer:new({
        ui = fm,
        _manager = fm.collections,
      })
      fm.collections.coll_menu = { close_callback = function() end }
      FileManagerCollection.onMenuHold(coll_menu, {
        file = book_path,
        text = "sample.epub",
      })
      assert.are.equal(2, #recorded)
      assert.are.equal(book_path, recorded[2].file)
      assert.is_true(recorded[2].is_file)
      assert.are.equal(props, recorded[2].book_props)
      local coll_btn = find_button(coll_menu.collfile_dialog, "Ask AI")
      assert.is_not_nil(coll_btn)
      assert.are.equal(
        coll_menu.collfile_dialog,
        UIManager:getTopmostVisibleWidget()
      )
      coll_btn.callback()
      assert.are_not.equal(
        coll_menu.collfile_dialog,
        UIManager:getTopmostVisibleWidget()
      )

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
      assert.are.equal(3, #recorded)
      assert.are.equal(book_path, recorded[3].file)
      assert.is_true(recorded[3].is_file)
      assert.are.equal(props, recorded[3].book_props)
      local search_btn = find_button(shown_search_dialog, "Ask AI")
      assert.is_not_nil(search_btn)
      assert.are.equal(shown_search_dialog, UIManager:getTopmostVisibleWidget())
      search_btn.callback()
      assert.are_not.equal(
        shown_search_dialog,
        UIManager:getTopmostVisibleWidget()
      )

      UIManager:close(fm)
    end
  )

  it(
    "does not show Convert button in FileManager hold dialog for Markdown files",
    function()
      local md_path = tmp_dir .. "/sample.md"
      local fm, dialog
      finally(function()
        if dialog then
          UIManager:close(dialog)
        end
        if fm then
          UIManager:close(fm)
        end
        os.remove(md_path)
      end)

      local f = assert(io.open(md_path, "wb"))
      f:write("# Sample\n")
      f:close()

      fm = FileManager:new({
        dimen = require("device").screen:getSize(),
        root_path = tmp_dir,
      })
      fm.file_chooser:showFileDialog({ path = md_path, is_file = true })
      dialog = fm.file_chooser.file_dialog
      assert.is_table(dialog)
      assert.is_nil(find_button(dialog, gettext("Convert")))
    end
  )

  it(
    "shows Open paired with Execute script in FileManager hold dialog only for executable scripts and omits it for non-scripts",
    function()
      local Device = require("device")
      local DocumentRegistry = require("document/documentregistry")
      local T = require("ffi/util").template
      local sh_path = tmp_dir .. "/sample.sh"
      local orig_can_exec = Device.canExecuteScript
      local orig_has_provider = DocumentRegistry.hasProvider
      local fm, dialog
      finally(function()
        Device.canExecuteScript = orig_can_exec
        DocumentRegistry.hasProvider = orig_has_provider
        if dialog then
          UIManager:close(dialog)
        end
        if fm then
          UIManager:close(fm)
        end
        os.remove(sh_path)
      end)

      local f = assert(io.open(sh_path, "wb"))
      f:write("echo hi\n")
      f:close()

      fm = FileManager:new({
        dimen = require("device").screen:getSize(),
        root_path = tmp_dir,
      })

      local function find_row_index(dlg, label)
        for idx, row in ipairs(dlg.buttons) do
          for _, btn in ipairs(row) do
            if btn.text == label then
              return idx, btn
            end
          end
        end
      end

      -- Regular book (.epub): keeps { Open with…, Book information } row with no Open button
      fm.file_chooser:showFileDialog({ path = book_path, is_file = true })
      dialog = fm.file_chooser.file_dialog
      local epub_open_with_row = find_row_index(dialog, gettext("Open with…"))
      local epub_info_row = find_row_index(dialog, gettext("Book information"))
      assert.is_nil(find_button(dialog, gettext("Open")))
      assert.are.equal(epub_open_with_row, epub_info_row)
      assert.are.equal(2, #dialog.buttons[epub_open_with_row])
      UIManager:close(dialog)
      dialog = nil

      -- Executable script (.sh): Open pairs with Execute script in the same 2-button row
      fm.file_chooser:showFileDialog({ path = sh_path, is_file = true })
      dialog = fm.file_chooser.file_dialog
      local exec_row =
        find_row_index(dialog, T(gettext("Execute %1 script"), "shell"))
      local open_row, open_btn = find_row_index(dialog, gettext("Open"))
      assert.is_not_nil(open_btn)
      assert.is_true(open_btn.enabled)
      assert.are.equal(exec_row, open_row)
      assert.are.equal(2, #dialog.buttons[exec_row])

      -- Clicking Open closes file_dialog before calling FileManager:openFile(file)
      local opened
      local orig_open_file = fm.openFile
      fm.openFile = function(self, path)
        opened = {
          self = self,
          path = path,
          top_before_open = UIManager:getTopmostVisibleWidget(),
        }
      end
      open_btn.callback()
      dialog = nil
      fm.openFile = orig_open_file
      assert.are.same({
        self = fm,
        path = sh_path,
        top_before_open = fm,
      }, opened)

      -- Open respects DocumentRegistry:hasProvider(file, nil, true) including auxiliary-only providers
      DocumentRegistry.hasProvider = function(_, _, _, include_aux)
        return include_aux == true
      end
      fm.file_chooser:showFileDialog({ path = sh_path, is_file = true })
      dialog = fm.file_chooser.file_dialog
      local aux_open = find_button(dialog, gettext("Open"))
      assert.is_not_nil(aux_open)
      assert.is_true(aux_open.enabled)
      assert.is_nil(find_button(dialog, gettext("Book cover")))
      UIManager:close(dialog)
      dialog = nil

      DocumentRegistry.hasProvider = function()
        return false
      end
      fm.file_chooser:showFileDialog({ path = sh_path, is_file = true })
      dialog = fm.file_chooser.file_dialog
      local disabled_open = find_button(dialog, gettext("Open"))
      assert.is_not_nil(disabled_open)
      assert.is_false(disabled_open.enabled)
      UIManager:close(dialog)
      dialog = nil
      DocumentRegistry.hasProvider = orig_has_provider

      -- When Device:canExecuteScript returns false (e.g., F-Droid Android), Open is omitted
      Device.canExecuteScript = function()
        return nil
      end
      fm.file_chooser:showFileDialog({ path = sh_path, is_file = true })
      dialog = fm.file_chooser.file_dialog
      assert.is_nil(find_button(dialog, gettext("Open")))
      UIManager:close(dialog)
      dialog = nil

      -- Folder: no Open button
      fm.file_chooser:showFileDialog({ path = sub_dir, is_file = false })
      dialog = fm.file_chooser.file_dialog
      assert.is_nil(find_button(dialog, gettext("Open")))
    end
  )
end)
