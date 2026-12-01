describe("AnnotationSync Trash & Restore", function()
  local UIManager, SyncService
  local AnnotationSyncPlugin, test_utils, json
  local util
  local readerui, sync_instance
  local test_data_dir = require("datastorage"):getDataDir()
    .. "/test_sync_trash_tmp"
  local old_getDataDir

  setup(function()
    require("commonrequire")
    local plugin_path = "plugins/AnnotationSync.koplugin/?.lua"
    package.path = plugin_path .. ";" .. package.path

    test_utils = require("plugins/AnnotationSync.koplugin/test_utils")
    disable_plugins()
    UIManager = require("ui/uimanager")
    SyncService = require("apps/cloudstorage/syncservice")
    json = require("json")
    util = require("util")

    AnnotationSyncPlugin = require("plugins/AnnotationSync.koplugin/main")

    old_getDataDir = test_utils.setup_test_env(test_data_dir)
    _G.old_ImageViewer_new = test_utils.mock_image_viewer()

    G_reader_settings:save("cloud_download_dir", "mock")
    G_reader_settings:save("cloud_server_object", json.encode({ url = "mock" }))

    readerui, sync_instance = test_utils.init_integration_context(
      "spec/front/unit/data/juliet.epub",
      AnnotationSyncPlugin
    )
  end)

  teardown(function()
    if readerui then
      readerui:onClose()
    end
    test_utils.teardown_test_env(test_data_dir, old_getDataDir)
    require("ui/widget/imageviewer").new = _G.old_ImageViewer_new
    UIManager:quit()
    package.loaded["plugins/AnnotationSync.koplugin/main"] = nil
  end)

  before_each(function()
    readerui.annotation.annotations = {}
    os.remove(sync_instance.manager:changedDocumentsFile())
  end)

  it(
    "should correctly identify deleted annotations in the sync JSON",
    function()
      -- 1. Setup a sync JSON with one deleted item in persistent sync cache
      local sync_cache_path =
        sync_instance.manager:getSyncCachePath(readerui.document.file)

      local mock_data = {
        ["p1||p2"] = {
          drawer = "lighten",
          page = "1",
          pos0 = "p1",
          pos1 = "p2",
          text = "Active",
        },
        ["d1||d2"] = {
          drawer = "lighten",
          page = "2",
          pos0 = "d1",
          pos1 = "d2",
          text = "Deleted",
          deleted = true,
        },
      }

      local f = io.open(sync_cache_path, "w")
      if not f then
        error("Could not open " .. sync_cache_path)
      end
      f:write(json.encode(mock_data))
      f:close()

      -- 2. Check getDeletedAnnotations
      local deleted =
        sync_instance.manager:getDeletedAnnotations(readerui.document)
      assert.is_equal(1, #deleted)
      assert.is_equal("Deleted", deleted[1].text)
      assert.is_true(deleted[1].deleted)

      os.remove(sync_cache_path)
    end
  )

  it("should restore a deleted annotation and notify the system", function()
    readerui.annotation.annotations = {
      { drawer = "lighten", page = "1", pos0 = "p1", pos1 = "p2", text = "Existing" },
    }

    local trash_item = {
      drawer = "lighten",
      page = "2",
      pos0 = "d1",
      pos1 = "d2",
      text = "Restored",
      deleted = true,
      datetime_updated = "old",
    }

    -- Mock event broadcast tracking
    local event_received = false
    local old_event_new = require("ui/event").new
    require("ui/event").new = function(self_ev, name, ...)
      if name == "AnnotationsModified" then
        event_received = true
      end
      return old_event_new(self_ev, name, ...)
    end

    -- 1. Restore
    sync_instance:restoreAnnotation(trash_item)

    -- 2. Verify
    assert.is_false(trash_item.deleted)
    assert.is_not_equal("old", trash_item.datetime_updated)
    assert.is_equal(2, #readerui.annotation.annotations)
    assert.is_true(event_received)
    assert.is_true(sync_instance.manager:getPendingChangedDocuments() > 0)
    local count, changed_docs =
      sync_instance.manager:getPendingChangedDocuments()
    assert.is_equal(1, count)
    assert.truthy(util.arrayContains(changed_docs, readerui.document.file))

    -- Cleanup
    require("ui/event").new = old_event_new
  end)

  it("should restore all deleted annotations in bulk", function()
    readerui.annotation.annotations = {}
    local deleted_items = {
      { page = 1, pos0 = "p1", pos1 = "p2", text = "One", deleted = true },
      { page = 2, pos0 = "p3", pos1 = "p4", text = "Two", deleted = true },
    }

    -- Mock event broadcast tracking
    local event_count = 0
    local old_event_new = require("ui/event").new
    require("ui/event").new = function(self_ev, name, ...)
      if name == "AnnotationsModified" then
        event_count = event_count + 1
      end
      return old_event_new(self_ev, name, ...)
    end

    -- 1. Restore all
    sync_instance:restoreAnnotations(deleted_items, true) -- silent

    -- 2. Verify
    assert.is_equal(2, #readerui.annotation.annotations)
    for _, ann in ipairs(readerui.annotation.annotations) do
      assert.is_false(ann.deleted)
    end
    assert.is_equal(
      1,
      event_count,
      "AnnotationsModified event should only be broadcasted once"
    )
    assert.is_true(sync_instance.manager:getPendingChangedDocuments() > 0)
    local count, changed_docs =
      sync_instance.manager:getPendingChangedDocuments()
    assert.is_equal(1, count)
    assert.truthy(util.arrayContains(changed_docs, readerui.document.file))

    -- Cleanup
    require("ui/event").new = old_event_new
  end)

  it(
    "should clean all orphan sync and temp files from tmp directory",
    function()
      local tmp_dir = require("datastorage"):getTmpDir()
      local orphan_sync_1 = tmp_dir .. "/doc1.json.sync"
      local orphan_sync_2 = tmp_dir .. "/settings_sync.json.sync"
      local orphan_temp = tmp_dir .. "/doc1.json.temp"
      local unrelated_file = tmp_dir .. "/keep_me.txt"

      local f = io.open(orphan_sync_1, "w")
      f:write("{}")
      f:close()
      f = io.open(orphan_sync_2, "w")
      f:write("{}")
      f:close()
      f = io.open(orphan_temp, "w")
      f:write("{}")
      f:close()
      f = io.open(unrelated_file, "w")
      f:write("important")
      f:close()

      sync_instance.manager:cleanOrphanSyncFiles()

      -- All temporary sync and temp files removed
      local f1 = io.open(orphan_sync_1, "r")
      assert.is_nil(f1)
      local f2 = io.open(orphan_sync_2, "r")
      assert.is_nil(f2)
      local ft = io.open(orphan_temp, "r")
      assert.is_nil(ft)

      -- Unrelated file preserved
      local fu = io.open(unrelated_file, "r")
      assert.is_not_nil(fu)
      if fu then
        fu:close()
      end

      -- Cleanup
      os.remove(unrelated_file)
    end
  )

  it(
    "cleanOrphanSyncFiles returns safely when getTmpDir returns nil",
    function()
      local DataStorage = require("datastorage")
      local orig_getTmpDir = DataStorage.getTmpDir
      DataStorage.getTmpDir = function()
        return nil
      end
      finally(function()
        DataStorage.getTmpDir = orig_getTmpDir
      end)

      sync_instance.manager:cleanOrphanSyncFiles()
    end
  )

  it(
    "should not list restored annotations as deleted (menu ghosting prevention)",
    function()
      local sync_cache_path =
        sync_instance.manager:getSyncCachePath(readerui.document.file)
      local mock_data = {
        ["p1||p2"] = {
          drawer = "lighten",
          page = "1",
          pos0 = "p1",
          pos1 = "p2",
          text = "Restored Item",
          deleted = true,
        },
      }
      local f = io.open(sync_cache_path, "w")
      f:write(json.encode(mock_data))
      f:close()

      local deleted =
        sync_instance.manager:getDeletedAnnotations(readerui.document)
      assert.is_equal(1, #deleted)

      sync_instance:restoreAnnotation(deleted[1], true)

      local still_deleted =
        sync_instance.manager:getDeletedAnnotations(readerui.document)
      assert.is_equal(0, #still_deleted)

      os.remove(sync_cache_path)
    end
  )

  -- Writes one tombstone per text into the .sync base and opens Show Deleted.
  local function open_show_deleted(texts)
    local sync_cache_path =
      sync_instance.manager:getSyncCachePath(readerui.document.file)
    local tombstones = {}
    for i, text in ipairs(texts) do
      table.insert(tombstones, {
        drawer = "lighten",
        page = tostring(i),
        pos0 = "d" .. i,
        pos1 = "e" .. i,
        text = text,
        deleted = true,
      })
    end
    local f = io.open(sync_cache_path, "w")
    f:write(json.encode(tombstones))
    f:close()
    local shown = {}
    local old_show = UIManager.show
    UIManager.show = function(this, widget)
      table.insert(shown, widget)
      return old_show(this, widget)
    end
    local menu
    finally(function()
      UIManager.show = old_show
      UIManager:closeIfShown(menu)
      os.remove(sync_cache_path)
    end)

    sync_instance:showDeletedAnnotations()
    menu = shown[1]
    assert.is_equal("Deleted Annotations", menu.title)
    return menu, shown
  end

  -- Taps menu item `index` (a tap calls Menu:onMenuSelect) and confirms the
  -- ConfirmBox it opens.
  local function tap_and_confirm(menu, shown, index)
    menu:onMenuSelect(menu.item_table[index])
    assert.is_true(UIManager:isWindowWidget(menu))
    local confirm_box = shown[#shown]
    confirm_box.ok_callback()
    UIManager:close(confirm_box)
  end

  it("should keep Show Deleted open and drop restored annotations", function()
    local menu, shown = open_show_deleted({ "One", "Two" })

    -- Item 1 is Restore All.
    tap_and_confirm(menu, shown, 2)
    assert.is_equal(1, #readerui.annotation.annotations)
    assert.is_true(UIManager:isWindowWidget(menu))
    assert.is_equal(2, #menu.item_table)
    assert.is_equal("Two", menu.item_table[2].text)

    tap_and_confirm(menu, shown, 2)
    assert.is_equal(2, #readerui.annotation.annotations)
    assert.is_false(UIManager:isWindowWidget(menu))
  end)

  it(
    "should restore only the remaining annotations with Restore All",
    function()
      local menu, shown = open_show_deleted({ "One", "Two" })
      tap_and_confirm(menu, shown, 2)

      tap_and_confirm(menu, shown, 1)
      local texts = {}
      for _, ann in ipairs(readerui.annotation.annotations) do
        table.insert(texts, ann.text)
      end
      table.sort(texts)
      assert.are.same({ "One", "Two" }, texts)
      assert.is_false(UIManager:isWindowWidget(menu))
    end
  )

  it("should stay on the same page of Show Deleted after a restore", function()
    local texts = {}
    for i = 1, 40 do
      table.insert(texts, "Deleted " .. i)
    end
    local menu, shown = open_show_deleted(texts)
    assert.is_true(menu.page_num >= 2)
    menu:onNextPage()

    tap_and_confirm(menu, shown, menu.perpage + 1)
    assert.is_equal(2, menu.page)
  end)

  it(
    "should flush restored annotations into upload payload during next sync",
    function()
      local ann = {
        drawer = "lighten",
        page = "1",
        pos0 = "p1",
        pos1 = "p2",
        text = "Restored Note",
        deleted = true,
        datetime_updated = "2026-01-01 12:00:00",
      }
      local sync_cache_path =
        sync_instance.manager:getSyncCachePath(readerui.document.file)
      local f = io.open(sync_cache_path, "w")
      f:write(json.encode({ ann }))
      f:close()

      local deleted =
        sync_instance.manager:getDeletedAnnotations(readerui.document)
      assert.is_equal(1, #deleted)
      sync_instance:restoreAnnotation(deleted[1], true)

      local uploaded_content
      local old_sync = SyncService.sync
      SyncService.sync = function(
        server,
        local_path,
        callback,
        upload_only,
        finish_cb
      )
        local f_local = io.open(local_path, "r")
        uploaded_content = json.decode(f_local:read("*all"))
        f_local:close()
        if finish_cb then
          finish_cb(true)
        end
        return true
      end

      finally(test_utils.run_jobs_inline())
      sync_instance:manualSync()
      sync_instance.manager:dispatchNextSync()

      assert.is_not_nil(uploaded_content)
      assert.is_not_nil(uploaded_content[1])
      assert.is_false(uploaded_content[1].deleted)

      SyncService.sync = old_sync
      os.remove(sync_cache_path)
    end
  )
end)
