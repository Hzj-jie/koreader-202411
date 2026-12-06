describe("CoverBrowser plugin main module", function()
  local CoverBrowser, BookInfoManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    BookInfoManager = require("plugins/coverbrowser.koplugin/bookinfomanager")
    BookInfoManager:init()
    CoverBrowser = require("plugins/coverbrowser.koplugin/main")
  end)

  describe("Initialization & Main Menu", function()
    local FileChooser = require("ui/widget/filechooser")
    local FileManager = require("apps/filemanager/filemanager")
    local FileManagerHistory = require("apps/filemanager/filemanagerhistory")
    local FileManagerCollection = require("apps/filemanager/filemanagercollection")
    local UIManager = require("ui/uimanager")
    local BOOKINFO_SETTING_KEYS = {
      "filemanager_display_mode",
      "history_display_mode",
      "collection_display_mode",
      "unified_display_mode",
      "nb_cols_portrait",
      "nb_rows_portrait",
      "nb_cols_landscape",
      "nb_rows_landscape",
      "files_per_page",
      "show_progress_in_mosaic",
      "hide_page_info",
      "show_pages_read_as_progress",
      "show_pages_left_in_progress",
      "no_hint_description",
      "history_hint_opened",
      "collections_hint_opened",
      "series_mode",
      "hide_file_info",
    }

    local function snapshotState()
      local saved_settings = {}
      for _, key in ipairs(BOOKINFO_SETTING_KEYS) do
        saved_settings[key] = BookInfoManager:getSetting(key)
      end
      return {
        setup_done = G_reader_settings:read("coverbrowser_initial_default_setup_done"),
        settings = saved_settings,
        fc_updateItems = FileChooser.updateItems,
        fc_onClose = FileChooser.onClose,
        fc_recalc = FileChooser._recalculateDimen,
        fc_updateCache = FileChooser.updateCache,
        fc_buildUI = FileChooser._updateItemsBuildUI,
        fc_mode_type = FileChooser.display_mode_type,
        fc_cols_p = FileChooser.nb_cols_portrait,
        fc_rows_p = FileChooser.nb_rows_portrait,
        fc_cols_l = FileChooser.nb_cols_landscape,
        fc_rows_l = FileChooser.nb_rows_landscape,
        fc_fpp = FileChooser.files_per_page,
        fm_tapPlus = FileManager.tapPlus,
        hist_update = FileManagerHistory.updateItemTable,
        hist_mode = FileManagerHistory.display_mode,
        coll_update = FileManagerCollection.updateItemTable,
        coll_mode = FileManagerCollection.display_mode,
      }
    end

    local function restoreState(saved)
      while #UIManager._task_queue > 0 do
        table.remove(UIManager._task_queue, 1)
      end
      while #UIManager._window_stack > 0 do
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        UIManager:close(top)
      end
      for _, key in ipairs(BOOKINFO_SETTING_KEYS) do
        BookInfoManager:save(key, saved.settings[key])
      end
      G_reader_settings:save("coverbrowser_initial_default_setup_done", saved.setup_done)
      FileChooser.updateItems = saved.fc_updateItems
      FileChooser.onClose = saved.fc_onClose
      FileChooser._recalculateDimen = saved.fc_recalc
      FileChooser.updateCache = saved.fc_updateCache
      FileChooser._updateItemsBuildUI = saved.fc_buildUI
      FileChooser.display_mode_type = saved.fc_mode_type
      FileChooser.nb_cols_portrait = saved.fc_cols_p
      FileChooser.nb_rows_portrait = saved.fc_rows_p
      FileChooser.nb_cols_landscape = saved.fc_cols_l
      FileChooser.nb_rows_landscape = saved.fc_rows_l
      FileChooser.files_per_page = saved.fc_fpp
      FileManager.tapPlus = saved.fm_tapPlus
      FileManagerHistory.updateItemTable = saved.hist_update
      FileManagerHistory.display_mode = saved.hist_mode
      FileManagerCollection.updateItemTable = saved.coll_update
      FileManagerCollection.display_mode = saved.coll_mode
    end

    it(
      "should initialize CoverBrowser plugin instance and register to menu",
      function()
        local saved = snapshotState()
        finally(function()
          restoreState(saved)
        end)

        local register_calls = 0
        local mock_ui = {
          file_chooser = {
            nb_cols_portrait = 3,
            nb_rows_portrait = 3,
            nb_cols_landscape = 4,
            nb_rows_landscape = 2,
            files_per_page = 10,
            updateItems = function() end,
            _recalculateDimen = function() end,
            changeToPath = function() end,
            updateCache = function() end,
          },
          menu = {
            registerToMainMenu = function(self_menu, plugin)
              register_calls = register_calls + 1
            end,
          },
        }
        local cb = CoverBrowser:new({
          ui = mock_ui,
        })
        assert.is_table(cb)
        assert.are.equal(1, register_calls)
      end
    )

    it("should expose modes list", function()
      local mock_ui = {
        file_chooser = {},
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local cb = CoverBrowser:new({
        ui = mock_ui,
      })
      assert.is_table(cb.modes)
      assert.is_true(#cb.modes >= 5)
    end)

    it(
      "should handle main menu population and execute all callbacks",
      function()
        local saved = snapshotState()
        local orig_show = UIManager.show
        finally(function()
          UIManager.show = orig_show
          restoreState(saved)
        end)

        local mock_fc = {
          nb_cols_portrait = 3,
          nb_rows_portrait = 3,
          nb_cols_landscape = 4,
          nb_rows_landscape = 2,
          files_per_page = 10,
          display_mode_type = "mosaic",
          portrait_mode = true,
          updateItems = function() end,
          _recalculateDimen = function() end,
          changeToPath = function() end,
          updateCache = function() end,
        }
        local mock_ui = {
          file_chooser = mock_fc,
          menu = { registerToMainMenu = function() end },
        }
        local cb = CoverBrowser:new({ ui = mock_ui })

        local menu_items = {
          filebrowser_settings = {
            sub_item_table = { {}, {}, {}, {}, {} },
          },
        }
        cb:addToMainMenu(menu_items)
        assert.is_table(menu_items.filemanager_display_mode)
        assert.is_table(menu_items.filemanager_display_mode.sub_item_table)

        local shown_widgets = {}
        UIManager.show = function(self_uim, widget)
          table.insert(shown_widgets, widget)
        end

        -- Exercise mode callbacks
        local mode_callbacks = 0
        for i, item in
          ipairs(menu_items.filemanager_display_mode.sub_item_table)
        do
          if item.checked_func then
            local checked = item.checked_func()
            assert.is_true(
              checked == nil or checked == "Y" or type(checked) == "boolean"
            )
          end
          if item.enabled_func then
            assert.is_boolean(item.enabled_func())
          end
          if item.callback then
            item.callback()
            mode_callbacks = mode_callbacks + 1
            if i <= #cb.modes then
              assert.are.equal(
                cb.modes[i][2],
                BookInfoManager:getSetting("filemanager_display_mode")
              )
              assert.is_true(item.checked_func())
            end
          end
          if item.sub_item_table then
            for _, sub_item in ipairs(item.sub_item_table) do
              if sub_item.checked_func then
                assert.is_boolean(sub_item.checked_func())
              end
              if sub_item.enabled_func then
                assert.is_boolean(sub_item.enabled_func())
              end
              if sub_item.callback then
                sub_item.callback()
                assert.is_true(sub_item.checked_func())
              end
            end
          end
        end
        assert.is_true(mode_callbacks >= #cb.modes + 1)
        assert.are.equal("Y", BookInfoManager:getSetting("unified_display_mode"))

        -- Exercise filebrowser settings submenu callbacks
        local settings_callbacks = 0
        for _, settings_item in
          ipairs(menu_items.filebrowser_settings.sub_item_table)
        do
          if settings_item.sub_item_table then
            for _, sub in ipairs(settings_item.sub_item_table) do
              if sub.text_func then
                local label = sub.text_func()
                assert.is_string(label)
                assert.is_true(#label > 0)
              end
              if sub.checked_func then
                local checked = sub.checked_func()
                assert.is_true(
                  checked == nil or checked == "Y" or type(checked) == "boolean"
                )
              end
              if sub.callback then
                sub.callback()
                settings_callbacks = settings_callbacks + 1
              end
              if sub.sub_item_table then
                for _, nested in ipairs(sub.sub_item_table) do
                  if nested.text_func then
                    local label = nested.text_func()
                    assert.is_string(label)
                    assert.is_true(#label > 0)
                  end
                  if nested.checked_func then
                    local checked = nested.checked_func()
                    assert.is_true(
                      checked == nil
                        or checked == "Y"
                        or type(checked) == "boolean"
                    )
                  end
                  if nested.enabled_func then
                    assert.is_boolean(nested.enabled_func())
                  end
                  if nested.callback then
                    nested.callback()
                    settings_callbacks = settings_callbacks + 1
                  end
                end
              end
            end
          end
        end
        assert.is_true(settings_callbacks >= 10)
        assert.are.equal(6, #shown_widgets)
        assert.are.equal("Y", BookInfoManager:getSetting("show_progress_in_mosaic"))
        assert.are.equal("Y", BookInfoManager:getSetting("hide_file_info"))
      end
    )

    it("should handle display mode setters and switching", function()
      local saved = snapshotState()
      finally(function()
        restoreState(saved)
      end)

      local mock_fc = {
        nb_cols_portrait = 3,
        nb_rows_portrait = 3,
        nb_cols_landscape = 4,
        nb_rows_landscape = 2,
        files_per_page = 10,
        updateItems = function() end,
        _recalculateDimen = function() end,
        changeToPath = function() end,
      }
      local mock_ui = {
        file_chooser = mock_fc,
        menu = { registerToMainMenu = function() end },
      }
      local cb = CoverBrowser:new({ ui = mock_ui })

      cb:setDisplayMode("mosaic_image")
      assert.are.equal(
        "mosaic_image",
        BookInfoManager:getSetting("filemanager_display_mode")
      )
      assert.are.equal("mosaic", FileChooser.display_mode_type)
      assert.is_true(FileChooser._do_cover_images)

      cb:setupFileManagerDisplayMode("mosaic_text")
      assert.are.equal(
        "mosaic_text",
        BookInfoManager:getSetting("filemanager_display_mode")
      )
      assert.is_false(FileChooser._do_cover_images)

      cb:setupFileManagerDisplayMode("list_image_meta")
      assert.are.equal("list", FileChooser.display_mode_type)
      assert.is_true(FileChooser._do_cover_images)
      assert.is_false(FileChooser._do_filename_only)

      cb:setupFileManagerDisplayMode("list_only_meta")
      assert.is_false(FileChooser._do_cover_images)

      cb:setupFileManagerDisplayMode("list_image_filename")
      assert.is_true(FileChooser._do_filename_only)

      cb:setupFileManagerDisplayMode(nil) -- classic
      assert.is_nil(BookInfoManager:getSetting("filemanager_display_mode"))
      assert.is_nil(FileChooser.display_mode_type)
      assert.is_nil(FileChooser.updateCache)

      cb:setupHistoryDisplayMode("mosaic_image")
      assert.are.equal("mosaic_image", FileManagerHistory.display_mode)
      cb:setupHistoryDisplayMode("list_image_meta")
      assert.are.equal("list_image_meta", FileManagerHistory.display_mode)
      cb:setupHistoryDisplayMode(nil)
      assert.is_nil(FileManagerHistory.display_mode)

      cb:setupCollectionDisplayMode("mosaic_image")
      assert.are.equal("mosaic_image", FileManagerCollection.display_mode)
      cb:setupCollectionDisplayMode("list_image_meta")
      assert.are.equal("list_image_meta", FileManagerCollection.display_mode)
      cb:setupCollectionDisplayMode(nil)
      assert.is_nil(FileManagerCollection.display_mode)
    end)

    it(
      "should handle event hooks like onDocSettingsItemsChanged and onInvalidateMetadataCache",
      function()
        local mock_fc = {
          updateCache = function() end,
          _recalculateDimen = function() end,
          changeToPath = function() end,
        }
        local mock_ui = {
          file_chooser = mock_fc,
          history = { hist_menu = { updateCache = function() end } },
          collections = { coll_menu = { updateCache = function() end } },
          menu = { registerToMainMenu = function() end },
        }
        local cb = CoverBrowser:new({ ui = mock_ui })

        cb:onInvalidateMetadataCache("/tmp/test.epub")
        cb:onDocSettingsItemsChanged(
          "/tmp/test.epub",
          { summary = { status = "reading" } }
        )
        cb:onDocSettingsItemsChanged("/tmp/test.epub", nil)

        local info = cb:getBookInfo("/tmp")
        assert.is_table(info)
      end
    )

    it(
      "should handle grid/list size configuration dialogs and db maintenance actions",
      function()
        local saved = snapshotState()
        local orig_show = UIManager.show
        finally(function()
          UIManager.show = orig_show
          restoreState(saved)
        end)

        local shown_widgets = {}
        local db_deleted = false
        UIManager.show = function(self_uim, widget)
          table.insert(shown_widgets, widget)
          if not widget.callback and not widget.ok_callback then
            orig_show(self_uim, widget)
            return
          end
          if widget.callback then
            -- Test DoubleSpinWidget or SpinWidget callback
            if widget.left_value and widget.right_value then
              widget.callback(4, 5)
            elseif widget.value then
              widget.callback({ value = 12 })
            end
          end
          if widget.close_callback then
            widget.close_callback()
          end
          if widget.ok_callback then
            widget.ok_callback()
            if not BookInfoManager.db_created then
              db_deleted = true
            end
          end
        end

        local mock_fc = {
          nb_cols_portrait = 3,
          nb_rows_portrait = 3,
          nb_cols_landscape = 4,
          nb_rows_landscape = 2,
          files_per_page = 10,
          display_mode_type = "mosaic",
          portrait_mode = true,
          updateItems = function() end,
          _recalculateDimen = function() end,
          changeToPath = function() end,
          updateCache = function() end,
          path = "/tmp",
          showFileDialog_orig = function() end,
        }
        local mock_ui = {
          file_chooser = mock_fc,
          menu = { registerToMainMenu = function() end },
        }
        local cb = CoverBrowser:new({ ui = mock_ui })

        local menu_items = {
          filebrowser_settings = { sub_item_table = { {}, {}, {}, {}, {} } },
        }
        cb:addToMainMenu(menu_items)

        -- Exercise filebrowser settings submenu callbacks that open Spin/Confirm dialogs
        for _, settings_item in
          ipairs(menu_items.filebrowser_settings.sub_item_table)
        do
          if settings_item.sub_item_table then
            for _, sub in ipairs(settings_item.sub_item_table) do
              if sub.callback then
                sub.callback()
              end
              if sub.sub_item_table then
                for _, nested in ipairs(sub.sub_item_table) do
                  if nested.callback then
                    nested.callback()
                  end
                end
              end
            end
          end
        end

        -- Drain any tasks scheduled in nextTick from db operations
        local drained_tasks = 0
        while #UIManager._task_queue > 0 do
          local task = table.remove(UIManager._task_queue, 1)
          if task and task.action then
            drained_tasks = drained_tasks + 1
            task.action(unpack(task.args, 1, task.args.n or 0))
          end
        end

        assert.are.equal(4, mock_fc.nb_cols_portrait)
        assert.are.equal(5, mock_fc.nb_rows_portrait)
        assert.are.equal(4, mock_fc.nb_cols_landscape)
        assert.are.equal(5, mock_fc.nb_rows_landscape)
        assert.are.equal(12, mock_fc.files_per_page)
        assert.is_true(db_deleted)
        assert.is_true(drained_tasks >= 2)
        assert.is_true(#shown_widgets >= 8)

        cb:refreshFileManagerInstance()

        -- Test initGrid
        local mock_menu_grid = {}
        CoverBrowser.initGrid(mock_menu_grid, "mosaic_image")
        assert.are_equal("mosaic", mock_menu_grid.display_mode_type)
        assert.is_number(mock_menu_grid.nb_cols_portrait)

        CoverBrowser.initGrid(mock_menu_grid, "list_only_meta")
        assert.are_equal("list", mock_menu_grid.display_mode_type)

        CoverBrowser.initGrid(nil, "mosaic_image") -- nil safe
      end
    )

    it(
      "does not close nil file_dialog or log FixMe in book info cache menu callbacks",
      function()
        local gettext = require("gettext")
        local logger = require("logger")
        local saved = snapshotState()
        local orig_show = UIManager.show
        local orig_close = UIManager.close
        local orig_warn = logger.warn
        local shown = {}
        local close_args = {}
        local fixme_warnings = {}
        finally(function()
          for i = #shown, 1, -1 do
            UIManager:closeIfShown(shown[i])
          end
          logger.warn = orig_warn
          UIManager.close = orig_close
          UIManager.show = orig_show
          restoreState(saved)
        end)

        logger.warn = function(...)
          local msg_str = table.concat({ ... })
          if msg_str:find("FixMe", 1, true) then
            table.insert(fixme_warnings, msg_str)
          end
          return orig_warn(...)
        end
        UIManager.show = function(uim, widget)
          table.insert(shown, widget)
          return orig_show(uim, widget)
        end
        UIManager.close = function(uim, widget, ...)
          table.insert(close_args, widget == nil and false or widget)
          return orig_close(uim, widget, ...)
        end

        local cb = CoverBrowser:new({
          ui = {
            file_chooser = {
              updateItems = function() end,
              _recalculateDimen = function() end,
              changeToPath = function() end,
            },
            menu = { registerToMainMenu = function() end },
          },
        })
        local menu_items = {
          filebrowser_settings = { sub_item_table = { {}, {}, {}, {}, {} } },
        }
        cb:addToMainMenu(menu_items)

        local function findMenuItem(items, label)
          for _, item in ipairs(items or {}) do
            if item.text == label then
              return item
            end
            local found = findMenuItem(item.sub_item_table, label)
            if found then
              return found
            end
          end
        end
        local cache_menu = findMenuItem(
          menu_items.filebrowser_settings.sub_item_table,
          gettext("Book info cache management")
        )
        assert.is_table(cache_menu)
        assert.is_table(cache_menu.sub_item_table)

        local targets = {
          [gettext("Prune cache of removed books")] = true,
          [gettext("Compact cache database")] = true,
          [gettext("Delete cache database")] = true,
        }
        local invoked = 0
        for _, entry in ipairs(cache_menu.sub_item_table) do
          if targets[entry.text] then
            invoked = invoked + 1
            entry.callback()
          end
        end
        assert.are.equal(3, invoked)
        assert.are.equal(3, #shown)
        assert.are.same({}, close_args)
        assert.are.same({}, fixme_warnings)
      end
    )
  end)
end)
