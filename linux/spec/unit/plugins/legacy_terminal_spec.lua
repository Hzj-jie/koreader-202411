describe("Legacy Terminal plugin main module", function()
  local Terminal

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Terminal = require("plugins/legacy_terminal.koplugin/main")
  end)

  it("should initialize Legacy Terminal plugin instance", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    Terminal.ui = mock_ui
    Terminal:init()

    assert.is_table(Terminal)
    assert.is_string(Terminal.command)
    assert.is_table(Terminal.shortcuts)
  end)

  it("should format commands with trailing newline", function()
    assert.are.equal(
      "ls -la\n",
      Terminal:ensureWhitelineAfterCommands("ls -la")
    )
    assert.are.equal("pwd\n", Terminal:ensureWhitelineAfterCommands("pwd\n"))
  end)

  it(
    "should manage shortcuts and generate items table with page actions",
    function()
      local UIManager = require("ui/uimanager")
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      local shown_widgets = {}
      UIManager.show = function(self_uim, w)
        table.insert(shown_widgets, w)
      end
      UIManager.close = function() end

      Terminal.shortcuts = {
        { text = "Bravo", commands = "echo b" },
        { text = "Alpha", commands = "echo a" },
      }
      Terminal.items_per_page = 4

      Terminal:manageShortcuts()
      assert.are.equal("Alpha", Terminal.shortcuts[1].text)
      assert.are.equal("Bravo", Terminal.shortcuts[2].text)
      assert.is_table(Terminal.shortcuts_dialog)
      assert.is_table(Terminal.shortcuts_menu)

      -- Test close_callback
      if Terminal.shortcuts_menu.close_callback then
        Terminal.shortcuts_menu.close_callback()
      end

      -- Test empty shortcuts list
      Terminal.shortcuts = {}
      Terminal:manageShortcuts()

      UIManager.show = orig_show
      UIManager.close = orig_close
    end
  )

  it(
    "should handle hold menu on shortcut items: edit name, edit commands, copy, delete",
    function()
      local UIManager = require("ui/uimanager")
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      local shown_widgets = {}
      UIManager.show = function(self_uim, w)
        table.insert(shown_widgets, w)
      end
      UIManager.close = function() end

      Terminal.shortcuts = {
        { text = "Test Cmd", commands = "ls -la" },
      }
      Terminal.shortcuts_dialog = { name = "dialog" }

      local item = {
        nr = 1,
        text = "Test Cmd",
        commands = "ls -la",
        editable = true,
        deletable = true,
      }
      local dummy_menu = { _manager = Terminal }

      local handled = Terminal.onMenuHoldShortcuts(dummy_menu, item)
      assert.is_true(handled)

      local btn_dialog = shown_widgets[#shown_widgets]
      assert.is_table(btn_dialog)

      -- 1. Test Edit name callback
      btn_dialog.buttons[1][1].callback()
      local edit_name_dialog = shown_widgets[#shown_widgets]
      assert.is_table(edit_name_dialog)
      if edit_name_dialog.buttons then
        edit_name_dialog.getInputText = function()
          return "Renamed Cmd"
        end
        edit_name_dialog.buttons[1][2].callback()
        item.text = "Renamed Cmd"
        assert.are.equal("Renamed Cmd", Terminal.shortcuts[1].text)
      end

      -- 2. Test Edit commands callback
      btn_dialog.buttons[1][2].callback()
      local edit_cmd_dialog = shown_widgets[#shown_widgets]
      assert.is_table(edit_cmd_dialog)
      if edit_cmd_dialog.buttons then
        edit_cmd_dialog.getInputText = function()
          return "echo updated"
        end
        edit_cmd_dialog.buttons[1][2].callback()
        item.commands = "echo updated"
        assert.are.equal("echo updated", Terminal.shortcuts[1].commands)
      end

      -- 3. Test Copy callback
      btn_dialog.buttons[2][1].callback()
      assert.are.equal(2, #Terminal.shortcuts)

      -- 4. Test Delete callback
      btn_dialog.buttons[2][2].callback()
      assert.are.equal(1, #Terminal.shortcuts)

      UIManager.show = orig_show
      UIManager.close = orig_close
    end
  )

  it(
    "should handle terminal input dialog, save to shortcut, and execution",
    function()
      local UIManager = require("ui/uimanager")
      local Trapper = require("ui/trapper")
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      local orig_popen = Trapper.dismissablePopen
      local shown_widgets = {}
      UIManager.show = function(self_uim, w)
        table.insert(shown_widgets, w)
      end
      UIManager.close = function() end

      -- Successful execution mock
      Trapper.dismissablePopen = function(self_trapper, cmd, wait_msg)
        return true, "Execution Output Line 1\nOutput Line 2"
      end

      Terminal.shortcuts = {}
      assert.is_true(Terminal:onTerminalStart()) -- Should call terminal() when shortcuts is empty

      local term_dialog = Terminal.input
      assert.is_table(term_dialog)

      -- Test Shortcuts button
      term_dialog.buttons[1][2].callback()

      -- Test Save button (prompt for name)
      term_dialog.getInputText = function()
        return "pwd"
      end
      term_dialog.buttons[1][3].callback()
      local name_prompt = shown_widgets[#shown_widgets]
      assert.is_table(name_prompt)
      if name_prompt.buttons then
        name_prompt.buttons[1][1].callback() -- Cancel
        name_prompt.getInputText = function()
          return "Current Dir"
        end
        name_prompt.buttons[1][2].callback() -- Save
        assert.are.equal(1, #Terminal.shortcuts)
        assert.are.equal("Current Dir", Terminal.shortcuts[1].text)
      end

      -- Test Execute button (from terminal source)
      Terminal.source = "terminal"
      term_dialog.getInputText = function()
        return "echo test"
      end
      term_dialog.buttons[1][4].callback()
      local text_viewer = shown_widgets[#shown_widgets]
      assert.is_table(text_viewer)
      if text_viewer.buttons_table then
        local row = text_viewer.buttons_table[1]
        row[1].callback() -- Back
        row[2].callback() -- Shortcuts
        row[3].callback() -- Close
      end

      -- Test Execute from shortcut source with canceled execution
      Terminal.source = "shortcut"
      Terminal.command = "sleep 10"
      Trapper.dismissablePopen = function()
        return false, nil
      end
      Terminal:execute()
      text_viewer = shown_widgets[#shown_widgets]
      assert.is_table(text_viewer)
      if text_viewer.buttons_table then
        local row = text_viewer.buttons_table[1]
        row[1].callback() -- Back
        row[2].callback() -- Terminal
        row[3].callback() -- Close
      end

      -- Test Cancel button
      term_dialog.buttons[1][1].callback()

      UIManager.show = orig_show
      UIManager.close = orig_close
      Trapper.dismissablePopen = orig_popen
    end
  )

  it("should dump entries to file and handle invalid dump paths", function()
    local tmp = os.tmpname()
    Terminal.dump_file = tmp
    Terminal:dump({ "command: echo hello", "hello" })

    local f = io.open(tmp, "r")
    assert.is_not_nil(f)
    local content = f:read("*a")
    f:close()
    assert.is_true(content:find("hello") ~= nil)
    os.remove(tmp)

    -- Invalid dump path handling
    Terminal.dump_file = "/non/existent/directory/12345/dump.txt"
    Terminal:dump({ "failed dump" })
  end)

  it("should build main menu item structure", function()
    local menu_items = {}
    Terminal:addToMainMenu(menu_items)
    assert.is_table(menu_items.legacy_terminal)
    assert.is_function(menu_items.legacy_terminal.callback)
    menu_items.legacy_terminal.callback()
  end)

  it(
    "closes and restores terminal keyboard when saving a shortcut via real UIManager",
    function()
      local UIManager = require("ui/uimanager")
      local gettext = require("gettext")
      local function clearStack()
        while #UIManager._window_stack > 0 do
          UIManager:close(
            UIManager._window_stack[#UIManager._window_stack].widget
          )
        end
      end
      local function findDialogByTitle(title)
        for i = #UIManager._window_stack, 1, -1 do
          local w = UIManager._window_stack[i].widget
          if w.title == title then
            return w
          end
        end
      end
      finally(clearStack)
      clearStack()

      Terminal.command = "echo hi"
      Terminal.shortcuts = {}
      Terminal:terminal()

      local editor = Terminal.input
      assert.is_table(editor)
      assert.is_true(UIManager:isWindowWidget(editor))
      assert.is_true(editor:isKeyboardVisible())

      local save_btn = editor.buttons[1][3]
      assert.are.equal(gettext("Save"), save_btn.text)

      -- 1. Cancel restores keyboard
      save_btn.callback()
      local prompt = findDialogByTitle(gettext("Name"))
      assert.is_table(prompt)
      assert.is_falsy(editor:isKeyboardVisible())
      assert.is_true(prompt:isKeyboardVisible())
      prompt.buttons[1][1].callback()
      assert.is_nil(findDialogByTitle(gettext("Name")))
      assert.is_true(UIManager:isWindowWidget(editor))
      assert.is_true(editor:isKeyboardVisible())
      assert.are.equal(0, #Terminal.shortcuts)

      -- 2. Back / Dismiss key closes only the Name prompt and restores keyboard
      save_btn.callback()
      prompt = findDialogByTitle(gettext("Name"))
      assert.is_table(prompt)
      assert.is_true(prompt:onCloseDialog())
      assert.is_nil(findDialogByTitle(gettext("Name")))
      assert.is_true(UIManager:isWindowWidget(editor))
      assert.is_true(editor:isKeyboardVisible())
      assert.are.equal(0, #Terminal.shortcuts)

      -- 3. Save stores shortcut and restores keyboard
      save_btn.callback()
      prompt = findDialogByTitle(gettext("Name"))
      assert.is_table(prompt)
      prompt._input_widget:setText("Say Hi")
      prompt.buttons[1][2].callback()
      assert.is_nil(findDialogByTitle(gettext("Name")))
      assert.is_true(UIManager:isWindowWidget(editor))
      assert.is_true(editor:isKeyboardVisible())
      assert.are.equal(1, #Terminal.shortcuts)
      assert.are.equal("Say Hi", Terminal.shortcuts[1].text)
      assert.are.equal("echo hi", Terminal.shortcuts[1].commands)

      -- 4. Keyboard hidden beforehand stays hidden after prompt closes
      editor:closeKeyboard()
      assert.is_falsy(editor:isKeyboardVisible())
      save_btn.callback()
      prompt = findDialogByTitle(gettext("Name"))
      assert.is_table(prompt)
      assert.is_true(prompt:isKeyboardVisible())
      prompt.buttons[1][1].callback()
      assert.is_nil(findDialogByTitle(gettext("Name")))
      assert.is_falsy(editor:isKeyboardVisible())
    end
  )

  it(
    "does not re-open when legacy terminal input or shortcuts dialog is already open",
    function()
      local UIManager = require("ui/uimanager")
      local orig_terminal = Terminal.terminal
      local orig_manage = Terminal.manageShortcuts
      local orig_shortcuts = Terminal.shortcuts
      local function clearStack()
        while #UIManager._window_stack > 0 do
          UIManager:close(
            UIManager._window_stack[#UIManager._window_stack].widget
          )
        end
      end
      finally(function()
        Terminal.terminal = orig_terminal
        Terminal.manageShortcuts = orig_manage
        Terminal.shortcuts = orig_shortcuts
        clearStack()
      end)
      clearStack()

      local terminal_calls, manage_calls = 0, 0
      Terminal.terminal = function(self, ...)
        terminal_calls = terminal_calls + 1
        return orig_terminal(self, ...)
      end
      Terminal.manageShortcuts = function(self, ...)
        manage_calls = manage_calls + 1
        return orig_manage(self, ...)
      end

      -- Branch 1: no shortcuts -> opens input, second call is ignored
      Terminal.shortcuts = {}
      assert.is_true(Terminal:onTerminalStart())
      assert.are.equal(1, terminal_calls)
      assert.are.equal(0, manage_calls)
      assert.is_true(UIManager:isWindowWidget(Terminal.input))
      assert.is_true(Terminal:onTerminalStart())
      assert.are.equal(1, terminal_calls)
      assert.are.equal(0, manage_calls)

      -- Branch 2: shortcuts present -> opens shortcuts_dialog, second call is ignored
      clearStack()
      Terminal.shortcuts = { { text = "Say Hi", commands = "echo hi" } }
      assert.is_true(Terminal:onTerminalStart())
      assert.are.equal(1, terminal_calls)
      assert.are.equal(1, manage_calls)
      assert.is_true(UIManager:isWindowWidget(Terminal.shortcuts_dialog))
      assert.is_true(Terminal:onTerminalStart())
      assert.are.equal(1, terminal_calls)
      assert.are.equal(1, manage_calls)

      -- Event dispatch via WidgetContainer consumes TerminalStart and stops propagation
      clearStack()
      local Event = require("ui/event")
      local WidgetContainer = require("ui/widget/container/widgetcontainer")
      local downstream_calls = 0
      local container = WidgetContainer:new({
        Terminal,
        WidgetContainer:new({
          onTerminalStart = function()
            downstream_calls = downstream_calls + 1
          end,
        }),
      })
      Terminal.shortcuts = {}
      assert.is_true(
        container:handleEvent(Event:new("TerminalStart"):asUserInput())
      )
      assert.are.equal(2, terminal_calls)
      assert.are.equal(0, downstream_calls)
      assert.is_true(UIManager:isWindowWidget(Terminal.input))
      assert.is_true(
        container:handleEvent(Event:new("TerminalStart"):asUserInput())
      )
      assert.are.equal(2, terminal_calls)
      assert.are.equal(0, downstream_calls)
    end
  )
end)
