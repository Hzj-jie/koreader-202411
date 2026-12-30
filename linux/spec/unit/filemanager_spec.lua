describe("FileManager module", function()
  local FileManager, lfs, docsettings, UIManager, Screen, util, ffi
  setup(function()
    require("commonrequire")
    require("document/canvascontext"):init(require("device"))
    FileManager = require("apps/filemanager/filemanager")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
    docsettings = require("docsettings")
    lfs = require("libs/libkoreader-lfs")
    util = require("ffi/util")
    ffi = require("ffi")
  end)
  after_each(function()
    if FileManager.instance then
      pcall(function()
        FileManager.instance:onExit()
      end)
      FileManager.instance = nil
    end
    UIManager:quit()
  end)
  it("should show file manager", function()
    UIManager:quit()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    UIManager:scheduleIn(1, function()
      filemanager:onExit()
    end)
    UIManager:run()
  end)
  it("should show error on non-existent file", function()
    local BD = require("ui/bidi")
    local gettext = require("gettext")
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local old_show = UIManager.show
    local shown_widget
    finally(function()
      UIManager.show = old_show
      filemanager:onExit()
    end)
    local tmp_fn = "/abc/123/test/foo.bar.baz.tmp.epub.pdf"
    UIManager.show = function(self, w)
      shown_widget = w
    end
    assert.is_nil(lfs.attributes(tmp_fn))
    filemanager:showDeleteFileDialog(tmp_fn)
    assert.is_not_nil(shown_widget)
    assert.are.equal(
      util.template(gettext("File not found:\n%1"), BD.filepath(tmp_fn)),
      shown_widget.text
    )
  end)
  it("should not delete not empty sidecar folder", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    local tmp_fn = util.realpath("spec/unit/data")
      .. "/2col.test.tmp."
      .. tostring(ffi.C.getpid())
      .. ".foo"
    local tmp_sidecar = docsettings:open(tmp_fn).candidates[1].dir
    local tmp_sidecar_file = tmp_sidecar
      .. "/"
      .. docsettings.getSidecarFilename(tmp_fn)
    local tmp_sidecar_file_foo = tmp_sidecar_file .. ".foo" -- non-docsettings file
    local show_spy = spy.on(UIManager, "show")
    finally(function()
      show_spy:revert()
      filemanager:onExit()
      os.remove(tmp_sidecar_file)
      os.remove(tmp_sidecar_file_foo)
      os.remove(tmp_sidecar)
      os.remove(tmp_fn)
    end)

    util.copyFile("spec/unit/data/2col.pdf", tmp_fn)
    require("util").makePath(tmp_sidecar)
    local tmpsf = io.open(tmp_sidecar_file, "w")
    tmpsf:write("{}")
    tmpsf:close()
    util.copyFile(tmp_sidecar_file, tmp_sidecar_file_foo)

    -- make sure file exists
    assert.is_not_nil(lfs.attributes(tmp_fn))
    assert.is_not_nil(lfs.attributes(tmp_sidecar))
    assert.is_not_nil(lfs.attributes(tmp_sidecar_file))
    assert.is_not_nil(lfs.attributes(tmp_sidecar_file_foo))

    assert.is_true(filemanager:deleteFile(tmp_fn, true))
    assert.spy(show_spy).was_not_called()

    -- make sure sdr folder exists
    assert.is_nil(lfs.attributes(tmp_fn))
    assert.is_not_nil(lfs.attributes(tmp_sidecar))
  end)
  it("should delete document with its settings", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    local tmp_fn = util.realpath("spec/unit/data")
      .. "/2col.test.tmp."
      .. tostring(ffi.C.getpid())
      .. ".pdf"
    local tmp_sidecar = docsettings:open(tmp_fn).candidates[1].dir
    local tmp_sidecar_file = tmp_sidecar
      .. "/"
      .. docsettings.getSidecarFilename(tmp_fn)
    local tmp_history = docsettings:getHistoryPath(tmp_fn)
    local show_spy = spy.on(UIManager, "show")
    finally(function()
      show_spy:revert()
      filemanager:onExit()
      os.remove(tmp_sidecar_file)
      os.remove(tmp_sidecar)
      os.remove(tmp_history)
      os.remove(tmp_fn)
    end)

    util.copyFile("spec/unit/data/2col.pdf", tmp_fn)
    require("util").makePath(tmp_sidecar)
    local tmpsf = io.open(tmp_sidecar_file, "w")
    tmpsf:write("{}")
    tmpsf:close()
    lfs.mkdir(require("datastorage"):getHistoryDir())
    local tmpfp = io.open(tmp_history, "w")
    tmpfp:write("{}")
    tmpfp:close()

    -- make sure file exists
    assert.is_not_nil(lfs.attributes(tmp_fn))
    assert.is_not_nil(lfs.attributes(tmp_sidecar))
    assert.is_not_nil(lfs.attributes(tmp_history))

    assert.is_true(filemanager:deleteFile(tmp_fn, true))
    assert.spy(show_spy).was_not_called()

    assert.is_nil(lfs.attributes(tmp_fn))
    assert.is_nil(lfs.attributes(tmp_sidecar))
    assert.is_nil(lfs.attributes(tmp_history))
  end)

  it(
    "should handle pasteFileFromClipboard safely when clipboard is empty",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      local show_stub = stub(UIManager, "show")
      finally(function()
        show_stub:revert()
        filemanager:onExit()
      end)

      filemanager.clipboard = nil
      show_stub:clear()
      assert.is_nil(filemanager:pasteFileFromClipboard())
      assert.is_nil(filemanager.clipboard)
      assert.stub(show_stub).was_not_called()
    end
  )

  it(
    "should handle deleteSelectedFiles safely when selected_files is empty/nil",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      local show_stub = stub(UIManager, "show")
      finally(function()
        show_stub:revert()
        filemanager:onExit()
      end)

      filemanager.selected_files = nil
      show_stub:clear()
      assert.is_nil(filemanager:deleteSelectedFiles())
      assert.is_nil(filemanager.selected_files)
      assert.stub(show_stub).was_not_called()
    end
  )

  it(
    "should handle pasteSelectedFiles safely when selected_files is empty/nil",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      local show_stub = stub(UIManager, "show")
      finally(function()
        show_stub:revert()
        filemanager:onExit()
      end)

      filemanager.selected_files = nil
      show_stub:clear()
      assert.is_nil(filemanager:pasteSelectedFiles(true))
      assert.is_nil(filemanager.selected_files)
      assert.stub(show_stub).was_not_called()
    end
  )

  it(
    "should handle showSelectedFilesList safely when selected_files is empty/nil",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      local show_stub = stub(UIManager, "show")
      finally(function()
        show_stub:revert()
        filemanager:onExit()
      end)

      filemanager.selected_files = nil
      show_stub:clear()
      assert.is_nil(filemanager:showSelectedFilesList())
      assert.is_nil(filemanager.selected_files)
      assert.stub(show_stub).was_not_called()
    end
  )

  it("getRandomFile should be random even when called quickly", function()
    local filemanagerutil = require("apps/filemanager/filemanagerutil")
    local dir = "spec/unit/data"
    local match_func = function(file)
      return file:match("%.pdf$") ~= nil
    end

    local results = {}
    for i = 1, 10 do
      table.insert(results, filemanagerutil.getRandomFile(dir, match_func))
    end

    local file = results[1]
    local identical_count = 1
    for i = 2, 10 do
      if results[i] == file then
        identical_count = identical_count + 1
      end
    end

    -- If this fails, it means they were all identical (deterministic)
    assert.is_true(identical_count < 10)
  end)

  it("moveBookMetadata should not loop forever on circular symlinks", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    local temp_dir = "spec/unit/data/loop_test"
    local ffiutil = require("ffi/util")
    ffiutil.purgeDir(temp_dir) -- Clean up any leftovers from crashed runs

    lfs.mkdir(temp_dir)
    local target_dir = temp_dir .. "/dir"
    lfs.mkdir(target_dir)
    local link_path = target_dir .. "/link"
    -- Create circular symlink: dir/link -> dir
    -- We use relative link to make it work
    os.execute("ln -s . " .. link_path)

    local old_show = UIManager.show
    UIManager.show = function(self, w)
      if w.ok_callback then
        w.ok_callback()
      elseif w.close_callback then
        w.close_callback()
      end
    end

    local old_path = filemanager.file_chooser.path
    filemanager.file_chooser.path = ffiutil.realpath(temp_dir)

    -- This should not hang
    filemanager.bookinfo:moveBookMetadata()

    filemanager.file_chooser.path = old_path
    UIManager.show = old_show
    ffiutil.purgeDir(temp_dir)

    filemanager:onExit()
  end)

  it("should switch tabs on swipe left & right on FileManagerMenu", function()
    UIManager:quit()

    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    -- Close any initial loading info/notifications
    while #UIManager._window_stack > 1 do
      UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end

    -- Force UIManager to layout and paint all widgets so dimensions are set correctly
    UIManager:forceRepaint()

    -- Simulate tapping at the top of the screen to open the TouchMenu
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()

    UIManager:userInput(tap_event)

    assert.is.same(2, #UIManager._window_stack)

    local menu_container = UIManager._window_stack[2].widget
    local touch_menu = menu_container[1]
    assert.is_not_nil(touch_menu)

    local initial_tab = touch_menu.cur_tab
    assert.is_not_nil(initial_tab)
    local page_num = touch_menu.page_num

    -- Swipe left (west) page_num times to go to the next tab
    for i = 1, page_num do
      local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
      local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
      local swipe_left_event = Event:new("Gesture", {
        ges = "swipe",
        direction = "west",
        pos = Geom:new({ x = center_x, y = center_y }),
        time = require("ui/time").monotonic() + i * 1000,
      }):asUserInput()
      UIManager:userInput(swipe_left_event)
    end

    assert.is.same(2, #UIManager._window_stack)

    local next_tab = touch_menu.cur_tab

    -- Swipe right (east) once to go back to the previous tab (since page reset to 1 on tab switch)
    local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
    local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
    local swipe_right_event = Event:new("Gesture", {
      ges = "swipe",
      direction = "east",
      pos = Geom:new({ x = center_x, y = center_y }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(swipe_right_event)

    assert.is.same(2, #UIManager._window_stack)

    local final_tab = touch_menu.cur_tab

    assert.is_not.same(initial_tab, next_tab)
    assert.is.same(initial_tab, final_tab)

    filemanager:onExit()
  end)

  it("should close TouchMenu on swipe north", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
    })

    while #UIManager._window_stack > 1 do
      UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end
    UIManager:forceRepaint()

    -- Simulate tapping at the top of the screen to open the TouchMenu
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()

    UIManager:userInput(tap_event)

    assert.is.same(2, #UIManager._window_stack)
    local menu_container = UIManager._window_stack[2].widget
    local touch_menu = menu_container[1]
    assert.is_not_nil(touch_menu)

    -- Swipe north on TouchMenu
    local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
    local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
    local swipe_north_event = Event:new("Gesture", {
      ges = "swipe",
      direction = "north",
      pos = Geom:new({ x = center_x, y = center_y }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(swipe_north_event)

    -- Menu should be closed, so stack size should be back to 1 (only FileManager)
    assert.is.same(1, #UIManager._window_stack)

    filemanager:onExit()
  end)

  it("should close TouchMenu on tapping up button", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
    })

    while #UIManager._window_stack > 1 do
      UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end
    UIManager:forceRepaint()

    -- Simulate tapping at the top of the screen to open the TouchMenu
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()

    UIManager:userInput(tap_event)

    assert.is.same(2, #UIManager._window_stack)
    local menu_container = UIManager._window_stack[2].widget
    local touch_menu = menu_container[1]
    assert.is_not_nil(touch_menu)

    -- Force repaint to ensure positions are calculated
    UIManager:forceRepaint()

    -- Find up button
    local up_button = touch_menu.footer[1][1][1]
    assert.is_not_nil(up_button)

    -- Simulate tap on up button
    local pos = up_button.dimen
    local tap_up_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = pos.x + pos.w / 2, y = pos.y + pos.h / 2 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(tap_up_event)

    -- Menu should be closed
    assert.is.same(1, #UIManager._window_stack)

    filemanager:onExit()
  end)

  it(
    "should cycle through multiple tabs on successive swipe west gestures",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
      })

      while #UIManager._window_stack > 1 do
        UIManager:close(
          UIManager._window_stack[#UIManager._window_stack].widget
        )
      end
      UIManager:forceRepaint()

      -- Simulate tapping at the top of the screen to open the TouchMenu
      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local tap_event = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic(),
      }):asUserInput()

      UIManager:userInput(tap_event)

      assert.is.same(2, #UIManager._window_stack)
      local menu_container = UIManager._window_stack[2].widget
      local touch_menu = menu_container[1]
      assert.is_not_nil(touch_menu)

      local tabs_visited = {}
      local initial_tab = touch_menu.cur_tab
      tabs_visited[initial_tab] = true

      local current_tab = initial_tab
      -- We try to switch tab 3 times and expect to see 3 different tabs
      for step = 1, 3 do
        local limit = 10
        local count = 0
        local prev_tab = current_tab
        while touch_menu.cur_tab == prev_tab and count < limit do
          local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
          local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
          local swipe_left_event =
            Event:new("Gesture", {
              ges = "swipe",
              direction = "west",
              pos = Geom:new({ x = center_x, y = center_y }),
              time = require("ui/time").monotonic()
                + (step * 10 + count) * 1000,
            }):asUserInput()
          UIManager:userInput(swipe_left_event)
          count = count + 1
        end
        current_tab = touch_menu.cur_tab
        assert.is_not.same(prev_tab, current_tab)
        assert.is.same(2, #UIManager._window_stack)
        tabs_visited[current_tab] = true
      end

      local visited_count = 0
      for _ in pairs(tabs_visited) do
        visited_count = visited_count + 1
      end
      assert.is_true(visited_count > 1)

      filemanager:onExit()
    end
  )

  it("should return current directory or nil based on instance", function()
    assert.is_nil(FileManager:getCurrentDir())
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    assert.is_not_nil(FileManager:getCurrentDir())
    filemanager:onExit()
    assert.is_nil(FileManager:getCurrentDir())
  end)

  it("should set clipboard and cutfile flag correctly", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    filemanager:copyFileNameToClipboard("test.epub")
    assert.is.same("test.epub", filemanager.clipboard)
    assert.is_false(filemanager.cutfile)

    filemanager:cutFile("test2.epub")
    assert.is.same("test2.epub", filemanager.clipboard)
    assert.is_true(filemanager.cutfile)
    filemanager:onExit()
  end)

  it("should toggle selection mode", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    assert.is_nil(filemanager.selected_files)
    filemanager:onToggleSelectMode()
    assert.is_not_nil(filemanager.selected_files)

    filemanager:onToggleSelectMode()
    assert.is_nil(filemanager.selected_files)
    filemanager:onExit()
  end)

  it("should return display mode and sort by actions", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local names, texts = FileManager.getDisplayModeActions()
    assert.is_true(#names > 0)
    assert.is_true(#texts > 0)
    assert.is.same("classic", names[1])

    local sort_names, sort_texts = FileManager.getSortByActions()
    assert.is_true(#sort_names > 0)
    assert.is_true(#sort_texts > 0)
    filemanager:onExit()
  end)

  it("should handle reverse and mixed sorting settings", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    assert.is_true(filemanager:onSetReverseSorting(true))
    assert.is_true(G_reader_settings:isTrue("reverse_collate"))

    assert.is_true(filemanager:onSetMixedSorting(true))
    assert.is_true(G_reader_settings:isTrue("collate_mixed"))

    filemanager:onSetReverseSorting(false)
    filemanager:onSetMixedSorting(false)
    filemanager:onExit()
  end)

  it("should handle file copy/move helper functions", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local tmp_dir = "spec/unit/data/fm_test_tmp"
    local copy_dir = "spec/unit/data/fm_test_tmp_copy"
    util.purgeDir(tmp_dir)
    util.purgeDir(copy_dir)
    lfs.mkdir(tmp_dir)

    local src_file = "spec/unit/data/2col.pdf"
    local copy_file = tmp_dir .. "/copy.pdf"
    local move_file = tmp_dir .. "/move.pdf"

    assert.is_true(filemanager:copyFile(src_file, copy_file))
    assert.is_not_nil(lfs.attributes(copy_file))

    assert.is_true(filemanager:moveFile(copy_file, move_file))
    assert.is_nil(lfs.attributes(copy_file))
    assert.is_not_nil(lfs.attributes(move_file))

    assert.is_true(filemanager:copyRecursive(tmp_dir, copy_dir))
    assert.is_not_nil(lfs.attributes(copy_dir))

    filemanager:onExit()
    util.purgeDir(tmp_dir)
    util.purgeDir(copy_dir)
  end)

  it(
    "should return early when rename target matches original basename",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      local move_spy = spy.on(filemanager, "moveFile")
      local refresh_spy = spy.on(filemanager, "onRefresh")
      local show_spy = spy.on(filemanager, "showWidget")
      finally(function()
        move_spy:revert()
        refresh_spy:revert()
        show_spy:revert()
        filemanager:onExit()
      end)

      filemanager:renameFile("spec/unit/data/2col.pdf", "2col.pdf", true)
      assert.spy(move_spy).was_not_called()
      assert.spy(refresh_spy).was_not_called()
      assert.spy(show_spy).was_not_called()
      assert.is_not_nil(lfs.attributes("spec/unit/data/2col.pdf"))
    end
  )

  it("should trigger refresh and home handlers", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    assert.is_true(filemanager:onHome())
    filemanager:onRefreshContent()
    filemanager:onBookMetadataChanged()
    filemanager:onExit()
  end)

  it("should update title bar path correctly with shortcut status", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    filemanager:updateTitleBarPath("spec/unit/data")
    assert.is_not_nil(filemanager.title_bar.subtitle)
    filemanager:onExit()
  end)

  it("should open folder menu dialog on onShowFolderMenu", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end
    filemanager:onShowFolderMenu()
    UIManager.show = old_show
    assert.is_not_nil(shown_widget)
    filemanager:onExit()
  end)

  it("should open plus menu in normal mode and select mode", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end

    -- Normal mode
    filemanager:onShowPlusMenu()
    assert.is_not_nil(shown_widget)
    assert.is_nil(shown_widget.select_mode)

    -- Select mode
    filemanager:onToggleSelectMode()
    filemanager.selected_files["spec/unit/data/2col.pdf"] = true
    shown_widget = nil
    filemanager:onShowPlusMenu()
    assert.is_not_nil(shown_widget)
    assert.is_true(shown_widget.select_mode)

    UIManager.show = old_show
    filemanager:onExit()
  end)

  it("should refresh directory from plus menu and keep button order", function()
    local Device = require("device")
    local gettext = require("gettext")
    local tmp_dir = "spec/unit/data/plus_menu_refresh_test"
    util.purgeDir(tmp_dir)
    lfs.mkdir(tmp_dir)
    local real_dir = util.realpath(tmp_dir)
    local new_file = real_dir .. "/added.pdf"

    local old_show = UIManager.show
    local old_close = UIManager.close
    local old_has_sd = Device.hasExternalSD
    local old_can_import = Device.canImportFiles
    local old_is_valid = Device.isValidPath
    local filemanager
    local closed_widgets = {}

    finally(function()
      UIManager.show = old_show
      UIManager.close = old_close
      Device.hasExternalSD = old_has_sd
      Device.canImportFiles = old_can_import
      Device.isValidPath = old_is_valid
      if filemanager then
        filemanager:onExit()
      end
      util.purgeDir(tmp_dir)
    end)

    UIManager.show = function() end
    UIManager.close = function(self, w)
      closed_widgets[w] = true
    end
    Device.hasExternalSD = function()
      return true, real_dir
    end
    Device.canImportFiles = function()
      return true
    end
    Device.isValidPath = function()
      return true
    end

    filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = real_dir,
    })
    filemanager:onShowPlusMenu()

    local buttons = filemanager.file_dialog.buttons
    local function labelAt(row)
      local btn = buttons[row][1]
      return btn.text or (btn.text_func and btn.text_func())
    end
    assert.are.equal(gettext("Refresh"), labelAt(1))
    assert.are.equal(gettext("Paste"), labelAt(4))
    assert.are.equal(gettext("Import files here"), labelAt(5))
    assert.are.equal(gettext("Switch to SDCard"), labelAt(6))

    local f = assert(io.open(new_file, "w"))
    f:write("test")
    f:close()
    local expected_dialog = filemanager.file_dialog
    buttons[1][1].callback()
    assert.is_true(closed_widgets[expected_dialog])

    local found = false
    for _, item in ipairs(filemanager.file_chooser.item_table) do
      if item.path == new_file then
        found = true
        break
      end
    end
    assert.is_true(found)
  end)

  it("should handle onSetDisplayMode and onSetSortBy", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    assert.is_true(filemanager:onSetDisplayMode("classic"))
    assert.is_true(filemanager:onSetSortBy("filename"))
    filemanager:onExit()
  end)

  it("should open create folder input dialog", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end
    filemanager:createFolder()
    UIManager.show = old_show
    assert.is_not_nil(shown_widget)
    filemanager:onExit()
  end)

  it("should open rename file dialog for file and folder", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end

    filemanager:showRenameFileDialog("spec/unit/data/2col.pdf", true)
    assert.is_not_nil(shown_widget)

    shown_widget = nil
    filemanager:showRenameFileDialog("spec/unit/data", false)
    assert.is_not_nil(shown_widget)

    UIManager.show = old_show
    filemanager:onExit()
  end)

  it("should show copy and move selected files confirmation dialogs", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end

    filemanager.cutfile = false
    filemanager:showCopyMoveSelectedFilesDialog(function() end)
    assert.is_not_nil(shown_widget)

    shown_widget = nil
    filemanager.cutfile = true
    filemanager:showCopyMoveSelectedFilesDialog(function() end)
    assert.is_not_nil(shown_widget)

    UIManager.show = old_show
    filemanager:onExit()
  end)

  it("should show open with dialog and invoke openFile callbacks", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end

    filemanager:showOpenWithDialog("spec/unit/data/2col.pdf")
    assert.is_not_nil(shown_widget)
    UIManager.show = old_show

    local doc_cb_called = false
    local old_showReader = require("apps/reader/readerui").showReader
    require("apps/reader/readerui").showReader = function() end

    filemanager:openFile("spec/unit/data/2col.pdf", nil, function()
      doc_cb_called = true
    end)
    assert.is_true(doc_cb_called)

    require("apps/reader/readerui").showReader = old_showReader
    filemanager:onExit()
  end)

  it("should handle rotation mode and swipe gestures", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    filemanager:onSetRotationMode(Screen.DEVICE_ROTATED_UPRIGHT)

    local prev_called, next_called = false, false
    filemanager.file_chooser.onPrevPage = function()
      prev_called = true
    end
    filemanager.file_chooser.onNextPage = function()
      next_called = true
    end

    filemanager:onSwipeFM({ direction = "west" })
    assert.is_true(next_called)

    filemanager:onSwipeFM({ direction = "east" })
    assert.is_true(prev_called)

    filemanager:onExit()
  end)

  it("should handle setHome confirmation dialog", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end

    filemanager:setHome("spec/unit/data")
    assert.is_not_nil(shown_widget)

    UIManager.show = old_show
    filemanager:onExit()
  end)

  it("should handle renameFile conflict logic and dialogs", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    local tmp_dir = "spec/unit/data/tmp_existing_dir"
    lfs.mkdir(tmp_dir)

    local shown_widgets = {}
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      table.insert(shown_widgets, w)
    end

    -- Conflict: file to existing directory
    filemanager:renameFile("spec/unit/data/2col.pdf", "tmp_existing_dir", true)
    assert.is_true(#shown_widgets > 0)

    -- Conflict: directory to existing file
    shown_widgets = {}
    filemanager:renameFile(tmp_dir, "2col.pdf", false)
    assert.is_true(#shown_widgets > 0)

    -- Conflict: file to existing file (asks for overwrite)
    local tmp_fn1 = "spec/unit/data/tmp_rename1.pdf"
    local tmp_fn2 = "spec/unit/data/tmp_rename2.pdf"
    util.copyFile("spec/unit/data/2col.pdf", tmp_fn1)
    util.copyFile("spec/unit/data/2col.pdf", tmp_fn2)

    shown_widgets = {}
    filemanager:renameFile(tmp_fn1, "tmp_rename2.pdf", true)
    assert.is_true(#shown_widgets > 0)
    local confirm = shown_widgets[#shown_widgets]
    if confirm and confirm.ok_callback then
      confirm.ok_callback()
    end
    assert.is_nil(lfs.attributes(tmp_fn1))
    assert.is_not_nil(lfs.attributes(tmp_fn2))
    os.remove(tmp_fn2)
    lfs.rmdir(tmp_dir)

    UIManager.show = old_show
    filemanager:onExit()
  end)

  it("should handle showSelectedFilesList menu choices and holds", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    filemanager.selected_files = {
      ["spec/unit/data/2col.pdf"] = true,
    }

    local shown_menu
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_menu = w
    end

    filemanager:showSelectedFilesList()
    assert.is_not_nil(shown_menu)
    assert.is_not_nil(shown_menu.item_table)
    assert.are.equal(1, #shown_menu.item_table)

    -- Test select callback
    local changed_path
    filemanager.file_chooser.changeToPath = function(_self, p)
      changed_path = p
    end
    shown_menu.onMenuSelect(shown_menu, shown_menu.item_table[1])
    assert.is_not_nil(changed_path)

    UIManager.show = old_show
    filemanager:onExit()
  end)

  it("should handle showOpenWithDialog and file associations", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    local shown_widget
    local old_show = UIManager.show
    UIManager.show = function(self, w)
      shown_widget = w
    end

    filemanager:showOpenWithDialog("spec/unit/data/2col.pdf")
    assert.is_not_nil(shown_widget)

    -- Close dialog safely
    if shown_widget.buttons and shown_widget.buttons[#shown_widget.buttons] then
      local cancel_btn = shown_widget.buttons[#shown_widget.buttons][1]
      if cancel_btn and cancel_btn.callback then
        cancel_btn.callback()
      end
    end

    UIManager.show = old_show
    filemanager:onExit()
  end)

  describe(
    "pasteSelectedFiles, deleteSelectedFiles, createFolder, and deleteFile",
    function()
      local ReadHistory = require("readhistory")
      local ReadCollection = require("readcollection")
      local base_tmp

      before_each(function()
        local pid = tostring(ffi.C.getpid())
        base_tmp = util.realpath("spec/unit/data") .. "/tmp_fm_ops_" .. pid
        require("util").makePath(base_tmp)
      end)

      after_each(function()
        if base_tmp and lfs.attributes(base_tmp) then
          util.purgeDir(base_tmp)
        end
      end)

      it("should handle pasteSelectedFiles for copy and cut/move", function()
        local src_dir = base_tmp .. "/src"
        local dst_dir = base_tmp .. "/dst"
        require("util").makePath(src_dir)
        require("util").makePath(dst_dir)

        local f1 = src_dir .. "/f1.txt"
        local f2 = src_dir .. "/f2.txt"
        local dst_f2 = dst_dir .. "/f2.txt"
        local h1 = io.open(f1, "w")
        h1:write("f1")
        h1:close()
        local h2 = io.open(f2, "w")
        h2:write("f2")
        h2:close()
        local hd = io.open(dst_f2, "w")
        hd:write("dst f2")
        hd:close()

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        filemanager.file_chooser.path = dst_dir

        local shown_msg
        local old_show = UIManager.show
        UIManager.show = function(self, w)
          shown_msg = w
        end
        finally(function()
          UIManager.show = old_show
          filemanager:onExit()
        end)

        -- 1. Copy with overwrite = false: f1 copied, f2 skipped
        filemanager.cutfile = false
        filemanager.selected_files = {
          [f1] = true,
          [f2] = true,
        }
        filemanager:pasteSelectedFiles(false)

        assert.is_not_nil(lfs.attributes(dst_dir .. "/f1.txt"))
        assert.is_nil(filemanager.selected_files[f1])
        assert.is_true(filemanager.selected_files[f2])
        assert.is_not_nil(shown_msg)
        local gettext = require("gettext")
        assert.are.equal(
          gettext.T_N("1 file was not copied", "%1 files were not copied", 1),
          shown_msg.text
        )

        -- 2. Move (cutfile = true) with overwrite = true and self-paste
        local self_paste_file = dst_dir .. "/f1.txt"
        filemanager.selected_files = {
          [self_paste_file] = true,
          [f2] = true,
        }
        filemanager.cutfile = true

        local hist_spy = spy.on(ReadHistory, "updateItems")
        local coll_spy = spy.on(ReadCollection, "updateItems")

        filemanager:pasteSelectedFiles(true)

        assert.is_not_nil(lfs.attributes(self_paste_file))
        assert.is_nil(lfs.attributes(f2))
        assert.is_not_nil(lfs.attributes(dst_dir .. "/f2.txt"))
        assert.spy(hist_spy).was.called()
        assert.spy(coll_spy).was.called()
        assert.is_nil(filemanager.selected_files)

        hist_spy:revert()
        coll_spy:revert()
      end)

      it(
        "should handle deleteSelectedFiles for all succeed and partial failure",
        function()
          local d1 = base_tmp .. "/d1.txt"
          local d2 = base_tmp .. "/d2.txt"
          local h1 = io.open(d1, "w")
          h1:write("d1")
          h1:close()
          local h2 = io.open(d2, "w")
          h2:write("d2")
          h2:close()

          local filemanager = FileManager:new({
            dimen = Screen:getSize(),
            root_path = base_tmp,
          })

          local hist_spy = spy.on(ReadHistory, "removeItems")
          local coll_spy = spy.on(ReadCollection, "removeItems")
          local old_show = UIManager.show
          finally(function()
            UIManager.show = old_show
            hist_spy:revert()
            coll_spy:revert()
            filemanager:onExit()
          end)

          -- All succeed
          filemanager.selected_files = {
            [d1] = true,
            [d2] = true,
          }
          filemanager:deleteSelectedFiles()

          assert.is_nil(lfs.attributes(d1))
          assert.is_nil(lfs.attributes(d2))
          assert.spy(hist_spy).was.called()
          assert.spy(coll_spy).was.called()
          assert.is_nil(filemanager.selected_files)

          -- Partial failure
          local d3 = base_tmp .. "/d3.txt"
          local h3 = io.open(d3, "w")
          h3:write("d3")
          h3:close()
          local missing = base_tmp .. "/missing.txt"

          local shown_msg
          UIManager.show = function(self, w)
            shown_msg = w
          end

          filemanager.selected_files = {
            [d3] = true,
            [missing] = true,
          }
          filemanager:deleteSelectedFiles()

          assert.is_nil(lfs.attributes(d3))
          assert.is_true(filemanager.selected_files[missing])
          assert.is_not_nil(shown_msg)
          local gettext = require("gettext")
          assert.are.equal(
            gettext.T_N(
              "Failed to delete 1 file.",
              "Failed to delete %1 files.",
              1
            ),
            shown_msg.text
          )
        end
      )

      it("should handle createFolder with various input scenarios", function()
        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        filemanager.file_chooser.path = base_tmp

        local common_util = require("util")
        local old_makePath = common_util.makePath
        local shown_dialog
        local old_show = UIManager.show
        UIManager.show = function(self, w)
          shown_dialog = w
        end
        finally(function()
          common_util.makePath = old_makePath
          UIManager.show = old_show
          filemanager:onExit()
        end)

        -- 1. Empty input is no-op
        filemanager:createFolder()
        assert.is_not_nil(shown_dialog)
        local create_btn = shown_dialog.buttons[1][2]
        shown_dialog:setInputText("")
        local close_spy = spy.on(UIManager, "close")
        create_btn.callback()
        assert.spy(close_spy).was_not.called()
        close_spy:revert()

        -- 2. Normal creation with refreshPath
        local refresh_spy = spy.on(filemanager.file_chooser, "refreshPath")
        shown_dialog:setInputText("new_sub")
        create_btn.callback()
        assert.are.equal(
          "directory",
          lfs.attributes(base_tmp .. "/new_sub", "mode")
        )
        assert.spy(refresh_spy).was.called()
        refresh_spy:revert()

        -- 3. Enter folder after creation
        local change_spy = spy.on(filemanager.file_chooser, "changeToPath")
        filemanager:createFolder()
        assert.is_not_nil(shown_dialog)
        local check_btn
        local function find_check_button(node)
          if type(node) == "table" then
            if node.checked ~= nil and type(node.checked) == "boolean" then
              return node
            end
            for _, child in ipairs(node) do
              local found = find_check_button(child)
              if found then
                return found
              end
            end
          end
        end
        check_btn = find_check_button(shown_dialog.layout)
          or find_check_button(shown_dialog)
        assert.is_not_nil(check_btn)
        check_btn.checked = true
        create_btn = shown_dialog.buttons[1][2]
        shown_dialog:setInputText("new_sub_enter")
        create_btn.callback()
        assert.are.equal(
          "directory",
          lfs.attributes(base_tmp .. "/new_sub_enter", "mode")
        )
        assert.spy(change_spy).was.called()
        change_spy:revert()

        -- 4. Failure when makePath returns false
        common_util.makePath = function()
          return false
        end
        filemanager:createFolder()
        shown_dialog:setInputText("bad_sub")
        create_btn = shown_dialog.buttons[1][2]
        create_btn.callback()

        assert.is_not_nil(shown_dialog)
        local BD = require("ui/bidi")
        local gettext = require("gettext")
        assert.are.equal(
          util.template(
            gettext("Failed to create folder:\n%1"),
            BD.directory("bad_sub")
          ),
          shown_dialog.text
        )
      end)

      it("should handle deleteFile for folders and error handling", function()
        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })

        local shown_msg
        local old_show = UIManager.show
        UIManager.show = function(self, w)
          shown_msg = w
        end
        finally(function()
          UIManager.show = old_show
          filemanager:onExit()
        end)

        -- 1. Folder deletion
        local sub_dir = base_tmp .. "/sub_to_delete"
        require("util").makePath(sub_dir)
        local fh = io.open(sub_dir .. "/test.txt", "w")
        fh:write("x")
        fh:close()
        assert.are.equal("directory", lfs.attributes(sub_dir, "mode"))

        local ret = filemanager:deleteFile(sub_dir, false)
        assert.is_true(ret)
        assert.is_nil(lfs.attributes(sub_dir))

        -- 2. Failure path for nonexistent file
        local missing_file = base_tmp .. "/nonexistent_file.txt"
        local fail_ret = filemanager:deleteFile(missing_file, true)
        assert.is_nil(fail_ret)
        assert.is_not_nil(shown_msg)
        local BD = require("ui/bidi")
        local gettext = require("gettext")
        assert.are.equal(
          util.template(
            gettext("Failed to delete:\n%1"),
            BD.filepath(missing_file)
          ),
          shown_msg.text
        )
      end)
    end
  )
  it("should restart FileManager in place synchronously", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    assert.are.equal(filemanager, FileManager.instance)

    filemanager:restart()
    assert.is_not_nil(FileManager.instance)
    assert.are_not.equal(filemanager, FileManager.instance)
    FileManager.instance:onExit()
  end)

  it("should reject a second FileManager instance before showing it", function()
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })
    finally(function()
      if FileManager.instance == filemanager then
        filemanager:onExit()
      end
    end)

    local stack_size_before = #UIManager._window_stack
    assert.error_matches(function()
      FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
    end, "Multiple FileManager instances detected!")

    assert.are.equal(stack_size_before, #UIManager._window_stack)
    assert.are.equal(filemanager, FileManager.instance)
  end)

  it("should keep the focused file on restart", function()
    local focused_file = util.realpath("spec/unit/data") .. "/2col.pdf"
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
      focused_file = focused_file,
    })

    filemanager:restart()
    assert.are.equal(
      focused_file,
      FileManager.instance.file_chooser.prev_focused_path
    )
    FileManager.instance:onExit()
  end)

  it("should not double-execute onExit on Exit broadcast event", function()
    FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    local on_exit_count = 0
    local orig_on_exit = FileManager.onExit
    FileManager.onExit = function(self)
      on_exit_count = on_exit_count + 1
      return orig_on_exit(self)
    end

    UIManager:broadcastEvent(require("ui/event"):new("Exit"))
    FileManager.onExit = orig_on_exit

    assert.are.equal(1, on_exit_count)
  end)

  describe("FileChooser:onBack in monkey test mode", function()
    it("should ignore onBack exit when back_to_exit is 'always'", function()
      local core_util = require("util")
      local old_isMonkeyTest = core_util.isMonkeyTest
      local old_back_to_exit = G_named_settings.back_to_exit
      core_util.isMonkeyTest = function()
        return true
      end
      G_named_settings.back_to_exit = function()
        return "always"
      end

      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      local exit_called = false
      filemanager.file_chooser.onExit = function()
        exit_called = true
      end

      local ret = filemanager.file_chooser:onBack()

      core_util.isMonkeyTest = old_isMonkeyTest
      G_named_settings.back_to_exit = old_back_to_exit
      filemanager:onExit()

      assert.is_true(ret)
      assert.is_false(exit_called)
    end)

    it(
      "should show ConfirmBox but ignore OK callback when back_to_exit is 'prompt'",
      function()
        local core_util = require("util")
        local old_isMonkeyTest = core_util.isMonkeyTest
        local old_back_to_exit = G_named_settings.back_to_exit
        core_util.isMonkeyTest = function()
          return true
        end
        G_named_settings.back_to_exit = function()
          return "prompt"
        end

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = "spec/unit/data",
        })
        local exit_called = false
        filemanager.file_chooser.onExit = function()
          exit_called = true
        end

        local shown_widget
        filemanager.file_chooser.showWidget = function(self, w)
          shown_widget = w
        end

        local ret = filemanager.file_chooser:onBack()
        assert.is_true(ret)
        assert.is_not_nil(shown_widget)
        assert.is_not_nil(shown_widget.ok_callback)

        shown_widget.ok_callback()

        core_util.isMonkeyTest = old_isMonkeyTest
        G_named_settings.back_to_exit = old_back_to_exit
        filemanager:onExit()

        assert.is_false(exit_called)
      end
    )
  end)

  describe("FileManager file operations in monkey test mode", function()
    local ReadHistory = require("readhistory")
    local ReadCollection = require("readcollection")
    local BD = require("ui/bidi")
    local gettext = require("gettext")
    local T = util.template
    local base_tmp

    before_each(function()
      local pid = tostring(ffi.C.getpid())
      base_tmp = util.realpath("spec/unit/data") .. "/tmp_fm_monkey_" .. pid
      require("util").makePath(base_tmp)
    end)

    after_each(function()
      if base_tmp and lfs.attributes(base_tmp) then
        util.purgeDir(base_tmp)
      end
    end)

    it(
      "should reject moveFile, copyFile, and copyRecursive without modifying filesystem",
      function()
        local src_file = base_tmp .. "/source.txt"
        local dst_file = base_tmp .. "/dest.txt"
        local h = io.open(src_file, "w")
        h:write("hello")
        h:close()

        local src_dir = base_tmp .. "/src_dir"
        local dst_dir = base_tmp .. "/dst_dir"
        require("util").makePath(src_dir)
        local h_dir = io.open(src_dir .. "/sub.txt", "w")
        h_dir:write("sub")
        h_dir:close()

        local core_util = require("util")
        local old_isMonkeyTest = core_util.isMonkeyTest
        core_util.isMonkeyTest = function()
          return true
        end

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        finally(function()
          core_util.isMonkeyTest = old_isMonkeyTest
          filemanager:onExit()
        end)

        assert.is_false(filemanager:moveFile(src_file, dst_file))
        assert.is_not_nil(lfs.attributes(src_file))
        assert.is_nil(lfs.attributes(dst_file))

        assert.is_false(filemanager:copyFile(src_file, dst_file))
        assert.is_nil(lfs.attributes(dst_file))

        assert.is_false(filemanager:copyRecursive(src_dir, dst_dir))
        assert.is_nil(lfs.attributes(dst_dir))
      end
    )

    it(
      "should handle cut and pasteFileFromClipboard safely in monkey test mode",
      function()
        local src_dir = base_tmp .. "/src"
        local dst_dir = base_tmp .. "/dst"
        require("util").makePath(src_dir)
        require("util").makePath(dst_dir)

        local book_src = src_dir .. "/book.pdf"
        util.copyFile("spec/unit/data/2col.pdf", book_src)
        local book_sdr = docsettings:open(book_src).candidates[1].dir
        require("util").makePath(book_sdr)
        local sdr_file = book_sdr
          .. "/"
          .. docsettings.getSidecarFilename(book_src)
        local sf = io.open(sdr_file, "w")
        sf:write("{}")
        sf:close()

        local book_dst = dst_dir .. "/book.pdf"
        local book_dst_sdr = docsettings:open(book_dst).candidates[1].dir

        ReadCollection:addItem(book_src, "favorites")
        ReadHistory:addItem(book_src)
        assert.is_true(ReadCollection:isFileInCollection(book_src, "favorites"))
        assert.is_not_nil(ReadHistory:getIndexByFile(book_src))

        local core_util = require("util")
        local old_isMonkeyTest = core_util.isMonkeyTest
        core_util.isMonkeyTest = function()
          return true
        end

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        local shown_widget
        local old_show = UIManager.show
        UIManager.show = function(self, w)
          shown_widget = w
        end

        finally(function()
          core_util.isMonkeyTest = old_isMonkeyTest
          UIManager.show = old_show
          filemanager:onExit()
          ReadCollection:removeItem(book_src, "favorites", true)
          ReadHistory:removeItemByPath(book_src)
        end)

        filemanager:cutFile(book_src)
        filemanager:pasteFileFromClipboard(dst_dir)

        assert.is_not_nil(lfs.attributes(book_src))
        assert.is_not_nil(lfs.attributes(book_sdr))
        assert.is_nil(lfs.attributes(book_dst))
        assert.is_nil(lfs.attributes(book_dst_sdr))

        assert.is_true(ReadCollection:isFileInCollection(book_src, "favorites"))
        assert.is_false(
          ReadCollection:isFileInCollection(book_dst, "favorites")
        )
        assert.is_not_nil(ReadHistory:getIndexByFile(book_src))
        assert.is_nil(ReadHistory:getIndexByFile(book_dst))

        local orig_name = util.basename(book_src)
        local expected_msg = T(
          gettext("Failed to move:\n%1\nto:\n%2"),
          BD.filepath(orig_name),
          BD.dirpath(dst_dir)
        )
        assert.is_not_nil(shown_widget)
        assert.are.equal(expected_msg, shown_widget.text)
      end
    )
  end)

  describe("FileManager folder operations and SdrList integration", function()
    local SdrList = require("sdrlist")
    local core_util = require("util")
    local base_tmp
    local orig_doc_meta_folder

    local function hasSdrEntry(file)
      local target = util.realpath(file) or file
      for _, entry in ipairs(SdrList:getFiles()) do
        if entry == target then
          return true
        end
      end
      return false
    end

    local function createSidecar(book)
      local sdr_dir = docsettings:open(book).candidates[1].dir
      core_util.makePath(sdr_dir)
      local f = assert(
        io.open(sdr_dir .. "/" .. docsettings.getSidecarFilename(book), "w")
      )
      f:write("{}")
      f:close()
    end

    before_each(function()
      local pid = tostring(ffi.C.getpid())
      base_tmp = util.realpath("spec/unit/data") .. "/tmp_fm_sdr_" .. pid
      core_util.makePath(base_tmp)
      orig_doc_meta_folder = G_named_settings.document_metadata_folder
      G_named_settings.document_metadata_folder = function()
        return "doc"
      end
    end)

    after_each(function()
      G_named_settings.document_metadata_folder = orig_doc_meta_folder
      if base_tmp and lfs.attributes(base_tmp) then
        SdrList:removeItemsByPath(base_tmp)
        util.purgeDir(base_tmp)
      end
    end)

    it(
      "indexes copied sidecar-bearing books in SdrList on folder paste",
      function()
        local src_sub = base_tmp .. "/src/sub"
        local dst_parent = base_tmp .. "/dst"
        core_util.makePath(src_sub)
        core_util.makePath(dst_parent)

        local tracked_src = src_sub .. "/tracked.pdf"
        local no_sdr_src = src_sub .. "/plain.pdf"
        util.copyFile("spec/unit/data/2col.pdf", tracked_src)
        util.copyFile("spec/unit/data/2col.pdf", no_sdr_src)
        createSidecar(tracked_src)

        assert.is_true(SdrList:addItem(tracked_src))
        assert.is_true(SdrList:addItem(no_sdr_src))

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        finally(function()
          filemanager:onExit()
        end)

        filemanager:copyFileNameToClipboard(src_sub)
        filemanager:pasteFileFromClipboard(dst_parent)

        local tracked_dst = dst_parent .. "/sub/tracked.pdf"
        local no_sdr_dst = dst_parent .. "/sub/plain.pdf"
        assert.is_true(hasSdrEntry(tracked_src))
        assert.is_true(hasSdrEntry(tracked_dst))
        assert.is_false(hasSdrEntry(no_sdr_dst))
      end
    )

    it(
      "updates SdrList on folder move via cutFile and pasteFileFromClipboard",
      function()
        local src_sub = base_tmp .. "/src/sub"
        local sibling_sub = base_tmp .. "/src/sub2"
        local dst_parent = base_tmp .. "/dst"
        core_util.makePath(src_sub)
        core_util.makePath(sibling_sub)
        core_util.makePath(dst_parent)

        local moved_src = src_sub .. "/book.pdf"
        local no_sdr_src = src_sub .. "/plain.pdf"
        local sibling_book = sibling_sub .. "/keep.pdf"
        util.copyFile("spec/unit/data/2col.pdf", moved_src)
        util.copyFile("spec/unit/data/2col.pdf", no_sdr_src)
        util.copyFile("spec/unit/data/2col.pdf", sibling_book)
        createSidecar(moved_src)

        assert.is_true(SdrList:addItem(moved_src))
        assert.is_true(SdrList:addItem(no_sdr_src))
        assert.is_true(SdrList:addItem(sibling_book))

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        finally(function()
          filemanager:onExit()
        end)

        filemanager:cutFile(src_sub)
        filemanager:pasteFileFromClipboard(dst_parent)

        assert.is_false(hasSdrEntry(moved_src))
        assert.is_true(hasSdrEntry(dst_parent .. "/sub/book.pdf"))
        assert.is_false(hasSdrEntry(no_sdr_src))
        assert.is_false(hasSdrEntry(dst_parent .. "/sub/plain.pdf"))
        assert.is_true(hasSdrEntry(sibling_book))
      end
    )

    it("updates SdrList on folder rename via renameFile", function()
      local src_sub = base_tmp .. "/sub"
      local sibling_sub = base_tmp .. "/sub2"
      core_util.makePath(src_sub)
      core_util.makePath(sibling_sub)

      local orig_book = src_sub .. "/book.pdf"
      local no_sdr_book = src_sub .. "/plain.pdf"
      local sibling_book = sibling_sub .. "/keep.pdf"
      util.copyFile("spec/unit/data/2col.pdf", orig_book)
      util.copyFile("spec/unit/data/2col.pdf", no_sdr_book)
      util.copyFile("spec/unit/data/2col.pdf", sibling_book)
      createSidecar(orig_book)

      assert.is_true(SdrList:addItem(orig_book))
      assert.is_true(SdrList:addItem(no_sdr_book))
      assert.is_true(SdrList:addItem(sibling_book))

      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = base_tmp,
      })
      finally(function()
        filemanager:onExit()
      end)

      filemanager:renameFile(src_sub, "renamed", false)

      assert.is_false(hasSdrEntry(orig_book))
      assert.is_true(hasSdrEntry(base_tmp .. "/renamed/book.pdf"))
      assert.is_false(hasSdrEntry(no_sdr_book))
      assert.is_false(hasSdrEntry(base_tmp .. "/renamed/plain.pdf"))
      assert.is_true(hasSdrEntry(sibling_book))
    end)

    it(
      "removes folder entries from SdrList with a single index write on folder delete via deleteFile",
      function()
        local ReadHistory = require("readhistory")
        local src_sub = base_tmp .. "/sub"
        local sibling_sub = base_tmp .. "/sub2"
        core_util.makePath(src_sub)
        core_util.makePath(sibling_sub)

        local deleted_books = {
          src_sub .. "/book1.pdf",
          src_sub .. "/book2.pdf",
          src_sub .. "/book3.pdf",
        }
        local sibling_book = sibling_sub .. "/keep.pdf"
        util.copyFile("spec/unit/data/2col.pdf", sibling_book)
        assert.is_true(SdrList:addItem(sibling_book))

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = base_tmp,
        })
        local write_spy
        finally(function()
          if write_spy then
            write_spy:revert()
          end
          for _, book in ipairs(deleted_books) do
            ReadHistory:removeItemByPath(util.realpath(book) or book)
          end
          filemanager:onExit()
        end)

        for _, book in ipairs(deleted_books) do
          util.copyFile("spec/unit/data/2col.pdf", book)
          createSidecar(book)
          assert.is_true(SdrList:addItem(book))
          ReadHistory:addItem(book)
          assert.is_not_nil(ReadHistory:getIndexByFile(util.realpath(book)))
        end

        write_spy = spy.on(core_util, "writeToFile")
        assert.is_true(filemanager:deleteFile(src_sub, false))

        local sdr_list_writes = 0
        for _, call in ipairs(write_spy.calls) do
          if tostring(call.vals[2]):match("sdr_list%.lua$") then
            sdr_list_writes = sdr_list_writes + 1
          end
        end
        assert.are.equal(1, sdr_list_writes)
        for _, book in ipairs(deleted_books) do
          assert.is_false(hasSdrEntry(book))
        end
        assert.is_true(hasSdrEntry(sibling_book))
      end
    )
  end)

  describe("showFileDialog missing item handling", function()
    local test_root

    setup(function()
      local tmp = os.getenv("TMPDIR") or "/tmp"
      test_root = tmp .. "/fm_dialog_test_" .. os.time()
      lfs.mkdir(test_root)
    end)

    teardown(function()
      local function rm_rf(dir)
        for entry in lfs.dir(dir) do
          if entry ~= "." and entry ~= ".." then
            local p = dir .. "/" .. entry
            local mode = lfs.attributes(p, "mode")
            if mode == "directory" then
              rm_rf(p)
            else
              os.remove(p)
            end
          end
        end
        lfs.rmdir(dir)
      end
      rm_rf(test_root)
    end)

    it(
      "refreshes and climbs to existing ancestor on deleted parent folder",
      function()
        local x = test_root .. "/parent_climb"
        local a = x .. "/a"
        local b = a .. "/b"
        lfs.mkdir(x)
        lfs.mkdir(a)
        lfs.mkdir(b)
        local real_a = util.realpath(a)

        local filemanager = FileManager:new({
          dimen = Screen:getSize(),
          root_path = b,
        })
        local fc = filemanager.file_chooser

        -- Remove b on disk
        lfs.rmdir(b)

        local ret = fc:showFileDialog({ path = b .. "/..", is_go_up = true })
        assert.is_true(ret)
        assert.is_nil(fc.file_dialog)
        assert.are.equal(real_a, fc.path)

        filemanager:onExit()
      end
    )

    it("refreshes path and skips dialog when item is missing", function()
      local x = test_root .. "/missing_item"
      local child = x .. "/deleted_folder"
      lfs.mkdir(x)
      lfs.mkdir(child)
      local real_x = util.realpath(x)

      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = x,
      })
      local fc = filemanager.file_chooser
      assert.are.equal(real_x, fc.path)

      -- Verify deleted_folder is present in item_table
      local found = false
      for _, it in ipairs(fc.item_table) do
        if it.path == child or it.text == "deleted_folder/" then
          found = true
          break
        end
      end
      assert.is_true(found)

      -- Remove child on disk
      lfs.rmdir(child)

      local ret = fc:showFileDialog({ path = child, is_file = false })
      assert.is_true(ret)
      assert.is_nil(fc.file_dialog)
      assert.are.equal(real_x, fc.path)

      -- Child should be gone from refreshed item_table
      local still_found = false
      for _, it in ipairs(fc.item_table) do
        if it.path == child or it.text == "deleted_folder/" then
          still_found = true
          break
        end
      end
      assert.is_false(still_found)

      filemanager:onExit()
    end)

    it(
      "skips registering wikipedia and networklistener when Device:hasNetwork() is false",
      function()
        local Device = require("device")
        local orig_has_network = Device.hasNetwork
        local fm
        finally(function()
          Device.hasNetwork = orig_has_network
          if fm and FileManager.instance == fm then
            fm:onExit()
          end
        end)

        Device.hasNetwork = function()
          return false
        end
        fm = FileManager:new({
          dimen = Screen:getSize(),
          root_path = "spec/unit/data",
        })
        assert.is_nil(fm.wikipedia)
        assert.is_nil(fm.networklistener)
        assert.is_truthy(fm.dictionary)
      end
    )
  end)

  describe("class-level dialog entry points", function()
    it(
      "shows dialogs via UIManager without calling showWidget on classes",
      function()
        local UIManager = require("ui/uimanager")
        local BookInfo = require("apps/filemanager/filemanagerbookinfo")
        local FileManagerShortcuts =
          require("apps/filemanager/filemanagershortcuts")
        local shown = {}
        local orig_show = UIManager.show
        local orig_file_chooser = rawget(FileManager, "file_chooser")
        finally(function()
          UIManager.show = orig_show
          FileManager.file_chooser = orig_file_chooser
          FileManagerShortcuts.shortcuts_menu = nil
          BookInfo.kvp_widget = nil
        end)

        UIManager.show = function(_, widget)
          table.insert(shown, widget)
        end

        -- FileManager class-level calls
        FileManager:showDeleteFileDialog("/nonexistent_item1_test")
        FileManager:deleteFile("/nonexistent_item1_test", true)
        FileManager.file_chooser = {
          path = "/proc/koreader_no_such_dir",
          refreshPath = function() end,
          changeToPath = function() end,
        }
        FileManager:createFolder()
        local folder_dialog = shown[#shown]
        folder_dialog:setInputText("x")
        folder_dialog.buttons[1][2].callback()
        assert.are.equal(4, #shown)
        assert.is_nil(rawget(FileManager, "_shown_widgets"))

        -- BookInfo class-level calls
        local sample_pdf = "spec/unit/data/2col.pdf"
        local sample_props = BookInfo.getDocProps(sample_pdf)
        local before_bookinfo = #shown
        BookInfo:onShowBookDescription(nil, sample_pdf)
        BookInfo:onShowBookCover(sample_pdf)
        BookInfo:onShowBookCover("spec/unit/data/sample.txt")
        BookInfo:show(sample_pdf)
        BookInfo:showBookProp("title", "A title")
        assert.are.equal(before_bookinfo + 5, #shown)

        local before_cover = #shown
        BookInfo:setCustomCover(sample_pdf, sample_props)
        assert.is_true(#shown > before_cover)

        local before_custom = #shown
        BookInfo:showCustomEditDialog(sample_pdf, sample_props, "title")
        BookInfo:showCustomDialog(sample_pdf, sample_props, "title")
        shown[#shown].buttons[2][1].callback()
        BookInfo:editSummary(sample_pdf, sample_props)
        assert.are.equal(before_custom + 4, #shown)
        assert.is_nil(rawget(BookInfo, "_shown_widgets"))

        -- FileManagerShortcuts class-level call (PathChooser select_callback mode)
        local before_shortcuts = #shown
        FileManagerShortcuts:onShowFolderShortcutsDialog(function() end)
        assert.are.equal(before_shortcuts + 1, #shown)
        assert.is_nil(rawget(FileManagerShortcuts, "_shown_widgets"))
      end
    )
  end)

  describe("fileSelect script long-press menu default", function()
    it(
      "opens hold dialog instead of opening file on single tap for executable scripts, while honoring multi-select and canExecuteScript",
      function()
        local Device = require("device")
        local DocumentRegistry = require("document/documentregistry")
        local gettext = require("gettext")
        local tmp_dir = require("datastorage"):getFullDataDir()
          .. "/fm_script_tap_test"
        lfs.mkdir(tmp_dir)
        local sh_path = tmp_dir .. "/run.sh"
        local upper_sh_path = tmp_dir .. "/UPPER.SH"
        local py_path = tmp_dir .. "/tool.py"
        local epub_path = tmp_dir .. "/book.epub"
        for _, p in ipairs({ sh_path, upper_sh_path, py_path, epub_path }) do
          local f = assert(io.open(p, "wb"))
          f:write("stub\n")
          f:close()
        end

        local fm
        local orig_can_exec = Device.canExecuteScript
        finally(function()
          DocumentRegistry:setProvider(sh_path, nil, true)
          Device.canExecuteScript = orig_can_exec
          if fm and fm.file_chooser and fm.file_chooser.file_dialog then
            UIManager:close(fm.file_chooser.file_dialog)
          end
          if fm and FileManager.instance == fm then
            fm:onExit()
          end
          util.purgeDir(tmp_dir)
        end)

        fm = FileManager:new({
          dimen = Screen:getSize(),
          root_path = tmp_dir,
        })
        local opened = {}
        fm.openFile = function(_, path)
          table.insert(opened, path)
        end

        local function find_button(dlg, label)
          for _, row in ipairs(dlg.buttons) do
            for _, btn in ipairs(row) do
              if btn.text == label then
                return btn
              end
            end
          end
        end

        -- 1. Single-tapping .sh, .SH, and .py opens hold dialog instead of openFile and creates no .sdr
        for _, case in ipairs({
          { path = sh_path, script_type = "shell" },
          { path = upper_sh_path, script_type = "shell" },
          { path = py_path, script_type = "python" },
        }) do
          fm.file_chooser.file_dialog = nil
          fm.file_chooser:onMenuSelect({ path = case.path, is_file = true })
          assert.are.same({}, opened)
          local dlg = fm.file_chooser.file_dialog
          assert.is_table(dlg)
          assert.is_not_nil(
            find_button(
              dlg,
              util.template(gettext("Execute %1 script"), case.script_type)
            )
          )
          assert.is_false(docsettings:hasSidecarFile(case.path))
          UIManager:close(dlg)
          fm.file_chooser.file_dialog = nil
        end

        -- 2. Explicit associated provider still opens hold dialog on tap (Option B, compatible with #578 Open)
        DocumentRegistry:setProvider(
          sh_path,
          DocumentRegistry:getProviderFromKey("textviewer"),
          true
        )
        fm.file_chooser:onMenuSelect({ path = sh_path, is_file = true })
        assert.are.same({}, opened)
        assert.is_table(fm.file_chooser.file_dialog)
        UIManager:close(fm.file_chooser.file_dialog)
        fm.file_chooser.file_dialog = nil

        -- 3. Regular file still calls openFile without opening hold dialog
        fm.file_chooser:onMenuSelect({ path = epub_path, is_file = true })
        assert.is_nil(fm.file_chooser.file_dialog)
        assert.are.same({ epub_path }, opened)

        -- 4. Multi-select mode toggles selection on .sh instead of opening dialog or openFile
        fm.selected_files = {}
        local sh_item = { path = sh_path, is_file = true }
        fm.file_chooser:onMenuSelect(sh_item)
        assert.is_true(sh_item.dim)
        assert.is_true(fm.selected_files[sh_path])
        assert.is_nil(fm.file_chooser.file_dialog)
        assert.are.same({ epub_path }, opened)
        fm.selected_files = nil

        -- 5. When Device:canExecuteScript returns nil (e.g., F-Droid Android), single tap falls back to openFile
        Device.canExecuteScript = function()
          return nil
        end
        fm.file_chooser:onMenuSelect({ path = sh_path, is_file = true })
        assert.is_nil(fm.file_chooser.file_dialog)
        assert.are.same({ epub_path, sh_path }, opened)
      end
    )
  end)

  it(
    "preserves FileManager.menu identity and registered_widgets across reinit()",
    function()
      local filemanager = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      finally(function()
        filemanager:onExit()
        UIManager:clearRenderStack()
      end)

      local orig_menu = filemanager.menu
      assert.are.equal(orig_menu, filemanager[2])
      assert.are.equal("filemanagermenu", orig_menu.name)
      local base_count = #orig_menu.registered_widgets
      assert.is_true(base_count > 0)

      local sentinel = { addToMainMenu = function() end }
      orig_menu:registerToMainMenu(sentinel)
      assert.are.equal(base_count + 1, #orig_menu.registered_widgets)

      filemanager:reinit()

      assert.are.equal(orig_menu, filemanager.menu)
      assert.are.equal(filemanager.menu, filemanager[2])
      assert.are.equal("filemanagermenu", filemanager.menu.name)
      assert.are.equal(base_count + 1, #filemanager.menu.registered_widgets)
      assert.are.equal(
        sentinel,
        filemanager.menu.registered_widgets[#filemanager.menu.registered_widgets]
      )
    end
  )

  it(
    "sets close_menu on file manager menu items that leave the menu",
    function()
      local Device = require("device")
      local orig_can_toggle_ms = Device.canToggleMassStorage
      local fm
      finally(function()
        Device.canToggleMassStorage = orig_can_toggle_ms
        package.loaded["ui/elements/common_settings_menu_table"] = nil
        if fm then
          fm:onExit()
        end
        UIManager:clearRenderStack()
      end)

      Device.canToggleMassStorage = function()
        return true
      end
      package.loaded["ui/elements/common_settings_menu_table"] = nil

      fm = FileManager:new({
        dimen = Screen:getSize(),
        root_path = "spec/unit/data",
      })
      fm.menu:setUpdateItemTable()
      local items = fm.menu.menu_items

      for _, key in ipairs({
        "history",
        "favorites",
        "collections",
        "open_previous_document",
        "file_search",
        "file_search_results",
        "cloud_storage",
        "mass_storage_actions",
      }) do
        assert.is_table(items[key], key .. " should be present")
        assert.is_true(items[key].close_menu, key .. " should close menu")
      end
    end
  )
end)
