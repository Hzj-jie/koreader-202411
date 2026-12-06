describe("Background Sync Behavior", function()
  local UIManager, SyncService
  local AnnotationSyncPlugin, remote, json, test_utils, util, utils, DataStorage, dump
  local readerui, plugin_instance, sync_manager, real_sync
  local test_data_dir = require("datastorage"):getDataDir()
    .. "/test_bg_sync_tmp"
  local old_getDataDir

  setup(function()
    require("commonrequire")
    local plugin_path = "plugins/AnnotationSync.koplugin/?.lua"
    package.path = plugin_path .. ";" .. package.path

    test_utils = require("plugins/AnnotationSync.koplugin/test_utils")
    disable_plugins()
    UIManager = require("ui/uimanager")
    SyncService = require("apps/cloudstorage/syncservice")
    real_sync = SyncService.sync
    json = require("json")
    util = require("util")
    DataStorage = require("datastorage")
    dump = require("dump")

    AnnotationSyncPlugin = require("plugins/AnnotationSync.koplugin/main")
    remote = require("plugins/AnnotationSync.koplugin/remote")
    utils = require("plugins/AnnotationSync.koplugin/utils")

    old_getDataDir = test_utils.setup_test_env(test_data_dir)
    _G.old_ImageViewer_new = test_utils.mock_image_viewer()

    G_reader_settings:save("cloud_download_dir", "http://mock-server")
    G_reader_settings:save(
      "cloud_server_object",
      json.encode({ url = "http://mock-server", type = "webdav" })
    )

    local Device = require("device")
    local old_hasWifiToggle = Device.hasWifiToggle
    Device.hasWifiToggle = function()
      return true
    end
    package.loaded["ui/network/networklistener"] = nil
    local NetworkListener = require("ui/network/networklistener")
    Device.hasWifiToggle = old_hasWifiToggle

    readerui, plugin_instance = test_utils.init_integration_context(
      "spec/front/unit/data/juliet.epub",
      AnnotationSyncPlugin
    )
    readerui:registerModule(
      "networklistener",
      NetworkListener:new({
        document = readerui.document,
        view = readerui.view,
        ui = readerui,
      })
    )
    sync_manager = plugin_instance.manager
  end)

  teardown(function()
    if readerui then
      readerui:onClose()
    end
    test_utils.teardown_test_env(test_data_dir, old_getDataDir)
    require("ui/widget/imageviewer").new = _G.old_ImageViewer_new
    UIManager:quit()
    package.loaded["plugins/AnnotationSync.koplugin/main"] = nil
    package.loaded["plugins/AnnotationSync.koplugin/manager"] = nil
    package.loaded["plugins/AnnotationSync.koplugin/remote"] = nil
  end)

  before_each(function()
    os.remove(sync_manager:changedDocumentsFile())
    UIManager:show(readerui)
    fastforward_ui_events()
    readerui.annotation.annotations = {}
    test_utils.mock_sync_service(SyncService)
    require("background_jobs").clearKeys()
    local jobs = require("pluginshare").backgroundJobs
    for k in pairs(jobs) do
      jobs[k] = nil
    end
    plugin_instance.settings.network_auto_sync = true
    sync_manager.running = nil
    sync_manager.requested = {}
    sync_manager.last_sync_time = {}
  end)

  after_each(function()
    os.remove(sync_manager:changedDocumentsFile())
    local jobs = require("pluginshare").backgroundJobs
    for k in pairs(jobs) do
      jobs[k] = nil
    end
    require("background_jobs").clearKeys()
    sync_manager.running = nil
    sync_manager.requested = {}
    sync_manager.last_sync_time = {}
  end)

  describe("Main thread preparation and validation", function()
    it(
      "defers background sync via NetworkListener without notification when network is offline (Issue #492)",
      function()
        local NetworkMgr = require("ui/network/manager")
        local NetworkListener = require("ui/network/networklistener")
        local Notification = require("ui/widget/notification")
        local old_isConn = NetworkMgr.isConnected
        local old_isOnline = NetworkMgr.isOnline
        local old_runOnline = NetworkMgr.runWhenOnline
        local old_notify = Notification.notify

        local notify_called = false
        Notification.notify = function()
          notify_called = true
        end

        local run_online_called = false
        NetworkMgr.runWhenOnline = function()
          run_online_called = true
        end

        NetworkMgr.isConnected = function()
          return false
        end
        NetworkMgr.isOnline = function()
          return false
        end

        local ok, err = pcall(function()
          sync_manager:addToChangedDocumentsFile(readerui.document.file)
          local jobs = require("pluginshare").backgroundJobs
          local initial_count = #jobs

          -- Whisper sync must NOT call runWhenOnline or trigger notification popup
          assert.is_false(run_online_called)
          assert.is_false(notify_called)

          -- No background runner job queued directly while offline
          assert.is_equal(initial_count, #jobs)

          -- In Issue #518, periodic onTimesChange_1M checks isOnline directly without popups
          plugin_instance:onTimesChange_1M()
          assert.is_false(run_online_called)
          assert.is_false(notify_called)
          assert.is_equal(initial_count, #jobs)
        end)

        NetworkMgr.isConnected = old_isConn
        NetworkMgr.isOnline = old_isOnline
        NetworkMgr.runWhenOnline = old_runOnline
        Notification.notify = old_notify

        if not ok then
          error(err)
        end
      end
    )

    it("skips background sync when changed_documents is empty", function()
      local jobs = require("pluginshare").backgroundJobs
      local initial_count = #jobs

      sync_manager:dispatchNextSync()

      assert.is_equal(initial_count, #jobs)
    end)

    it("prunes missing files on disk immediately in main thread", function()
      local jobs = require("pluginshare").backgroundJobs
      local initial_count = #jobs

      local missing_file = "/nonexistent/path/missing_book.epub"
      sync_manager:addToChangedDocumentsFile(missing_file)
      sync_manager:addToChangedDocumentsFile(readerui.document.file)

      -- First dispatch cleans up missing file
      sync_manager:dispatchNextSync()
      local _, changed = sync_manager:getPendingChangedDocuments()
      assert.falsy(util.arrayContains(changed, missing_file))
      assert.truthy(util.arrayContains(changed, readerui.document.file))

      -- Second dispatch queues active file
      sync_manager:dispatchNextSync()
      assert.is_equal(initial_count + 1, #jobs)
    end)

    it(
      "does not insert background job when all pending files are missing",
      function()
        local missing_file = "/nonexistent/path/missing_book.epub"
        sync_manager:addToChangedDocumentsFile(missing_file)

        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        sync_manager:dispatchNextSync()

        local total, _ = sync_manager:getPendingChangedDocuments()
        assert.is_equal(0, total)
        assert.is_equal(initial_count, #jobs)
      end
    )

    it(
      "does not broadcast FlushSettings during background sync to avoid loop",
      function()
        local flush_broadcasted = false
        local old_broadcast = UIManager.broadcastEvent
        UIManager.broadcastEvent = function(self, event, ...)
          local ev_name = type(event) == "string" and event
            or (event and event.name)
          if ev_name == "FlushSettings" then
            flush_broadcasted = true
          end
          return old_broadcast(self, event, ...)
        end

        sync_manager:addToChangedDocumentsFile(readerui.document.file)

        assert.is_false(flush_broadcasted)
        UIManager.broadcastEvent = old_broadcast
      end
    )

    it("does not broadcast FlushSettings during a manual sync", function()
      local flush_broadcasted = false
      local old_broadcast = UIManager.broadcastEvent
      UIManager.broadcastEvent = function(self, event, ...)
        local ev_name = type(event) == "string" and event
          or (event and event.name)
        if ev_name == "FlushSettings" then
          flush_broadcasted = true
        end
        return old_broadcast(self, event, ...)
      end
      local restore_jobs = test_utils.run_jobs_inline()

      plugin_instance:manualSync()
      sync_manager:dispatchNextSync()

      assert.is_false(flush_broadcasted)
      assert.is_equal(0, (sync_manager:getPendingChangedDocuments()))
      restore_jobs()
      UIManager.broadcastEvent = old_broadcast
    end)
  end)

  describe("BackgroundJobs fork dispatching and execution", function()
    -- Records the file of each _startSync call. Call the returned restore
    -- function from the test's finally: a test keeps only its last finally,
    -- so one registered here would replace the test's or be replaced by it.
    local function track_dispatched_file()
      local dispatched = {}
      local old_startSync = sync_manager._startSync
      sync_manager._startSync = function(self_m, file, ...)
        dispatched.file = file
        return old_startSync(self_m, file, ...)
      end
      return dispatched,
        function()
          sync_manager._startSync = old_startSync
        end
    end

    it(
      "registers an asap fork job in pluginshare.backgroundJobs via insertKeyed",
      function()
        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()

        assert.is_equal(initial_count + 1, #jobs)
        local job = jobs[#jobs]
        assert.is_equal("asap", job.when)
        assert.is_equal("fork", job.executable)
        assert.is_function(job.action)
        assert.is_function(job.callback)
      end
    )

    it(
      "deduplicates concurrent sync requests while a background job is in-flight",
      function()
        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()
        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()

        -- Only 1 job is inserted thanks to sync queue dedup
        assert.is_equal(initial_count + 1, #jobs)
      end
    )

    it(
      "deduplicates queued background sync requests for the same pending book",
      function()
        local doc = readerui.document.file
        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:dispatchNextSync()

        -- Job 1 is forked
        assert.is_equal(initial_count + 1, #jobs)
        local job1 = jobs[#jobs]

        -- Trigger background sync twice more while job 1 is in-flight
        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:dispatchNextSync()

        -- Still only 1 job has been forked
        assert.is_equal(initial_count + 1, #jobs)

        -- Completing job 1 as failure leaves book pending and pauses queue
        job1.result = { file = doc, success = false }
        job1.callback(job1)
        assert.is_equal(initial_count + 1, #jobs)

        -- Triggering next sync pass forks job 2 (retry)
        sync_manager.last_sync_time[doc] = nil
        sync_manager:dispatchNextSync()
        assert.is_equal(initial_count + 2, #jobs)
        local job2 = jobs[#jobs]

        -- Completing job 2 as failure pauses queue
        job2.result = { file = doc, success = false }
        job2.callback(job2)
        assert.is_equal(initial_count + 2, #jobs)
      end
    )

    it(
      "enforces a single in-flight background job for a book when triggered open and closed",
      function()
        local doc = readerui.document.file
        local BackgroundJobs = require("background_jobs")
        BackgroundJobs.clearKeys()
        local inserted_jobs = {}
        local orig_insert = BackgroundJobs.insert
        BackgroundJobs.insert = function(job)
          table.insert(inserted_jobs, job)
        end
        local orig_ui = plugin_instance.ui

        finally(function()
          BackgroundJobs.insert = orig_insert
          plugin_instance.ui = orig_ui
          BackgroundJobs.clearKeys()
        end)

        sync_manager:addToChangedDocumentsFile(doc)

        plugin_instance.ui = { document = { file = doc } }
        sync_manager:dispatchNextSync()

        plugin_instance.ui = nil
        sync_manager:dispatchNextSync()

        assert.is_equal(1, #inserted_jobs)
      end
    )

    it(
      "returns boolean indicating dispatch status and manages running state",
      function()
        local doc = readerui.document.file
        local NetworkMgr = require("ui/network/manager")
        local old_isOnline = NetworkMgr.isOnline
        NetworkMgr.isOnline = function()
          return true
        end

        finally(function()
          NetworkMgr.isOnline = old_isOnline
          sync_manager.running = nil
          plugin_instance.settings.network_auto_sync = true
          os.remove(sync_manager:changedDocumentsFile())
        end)

        -- 1. A sync is already running (running set) -> returns false
        sync_manager.running = true
        assert.is_false(sync_manager:dispatchNextSync())
        sync_manager.running = nil

        -- 2. network_auto_sync is off and the queue has a book -> returns false, running stays nil
        plugin_instance.settings.network_auto_sync = false
        sync_manager:_writeChangedDocumentsFile({ doc })
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_nil(sync_manager.running)

        -- 3. auto sync is on and the queue is empty -> returns false
        plugin_instance.settings.network_auto_sync = true
        os.remove(sync_manager:changedDocumentsFile())
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_nil(sync_manager.running)

        -- 4. auto sync is on, a book is queued, nothing is running -> returns true, running is set
        sync_manager:_writeChangedDocumentsFile({ doc })
        assert.is_true(sync_manager:dispatchNextSync())
        assert.are.equal(doc, sync_manager.running)
      end
    )

    it(
      "dispatches background sync sequentially for multiple changed documents",
      function()
        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc2.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        finally(function()
          os.remove(doc2)
        end)
        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        sync_manager:addToChangedDocumentsFile(doc1)
        sync_manager:addToChangedDocumentsFile(doc2)
        sync_manager:dispatchNextSync()

        -- Only 1 job is in flight initially
        assert.is_equal(initial_count + 1, #jobs)

        -- Completing the first job with success dispatches the next queued document on next dispatch
        local job1 = jobs[#jobs]
        local tmp_json = DataStorage:getTmpDir() .. "/test_seq1.json"
        util.writeToFile("[]", tmp_json .. ".snapshot")
        job1.result = { file = doc1, json_path = tmp_json, success = true }
        job1.callback(job1)

        sync_manager:dispatchNextSync()
        assert.is_equal(initial_count + 2, #jobs)
      end
    )

    it(
      "pauses queue and moves document to back when child job fails",
      function()
        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc_fail.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        local dispatched, restore_start_sync = track_dispatched_file()
        finally(function()
          restore_start_sync()
          os.remove(doc2)
        end)

        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        local track_path = sync_manager:changedDocumentsFile()
        util.writeToFile(dump({ doc1, doc2 }), track_path, true)

        sync_manager:dispatchNextSync()

        -- Job 1 (doc1) is forked
        assert.is_equal(initial_count + 1, #jobs)
        local job1 = jobs[#jobs]

        -- Job 1 fails
        job1.result = { file = doc1, success = false }
        job1.callback(job1)

        -- Queue paused: job 2 is NOT forked immediately
        assert.is_equal(initial_count + 1, #jobs)

        -- doc1 was moved to back: pending list is {doc2, doc1}
        local total, pending = sync_manager:getPendingChangedDocuments()
        assert.is_equal(2, total)
        assert.are.same({ doc2, doc1 }, pending)

        -- On next trigger, doc2 is dispatched because it is now at the front
        sync_manager:dispatchNextSync()
        assert.is_equal(initial_count + 2, #jobs)
        assert.is_equal(doc2, dispatched.file)
      end
    )

    it(
      "pauses queue and moves document to back when child job crashes with invalid result",
      function()
        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc_crash.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        local dispatched, restore_start_sync = track_dispatched_file()
        finally(function()
          restore_start_sync()
          os.remove(doc2)
        end)

        for _, invalid_res in ipairs({ false, 222, 255 }) do
          os.remove(sync_manager:changedDocumentsFile())
          require("background_jobs").clearKeys()
          local jobs = require("pluginshare").backgroundJobs
          for k in pairs(jobs) do
            jobs[k] = nil
          end
          sync_manager.running = nil
          sync_manager.last_sync_time = {}

          local track_path = sync_manager:changedDocumentsFile()
          util.writeToFile(dump({ doc1, doc2 }), track_path, true)

          local count_before = #jobs

          sync_manager:dispatchNextSync()
          assert.is_equal(count_before + 1, #jobs)

          -- Child crashed: CommandRunner returns false, 222, or 255 (timeout)
          local job1 = jobs[#jobs]
          job1.result = invalid_res
          job1.callback(job1)

          -- Crashed book remains pending and moved to back: {doc2, doc1}
          local total, pending = sync_manager:getPendingChangedDocuments()
          assert.is_equal(2, total)
          assert.are.same({ doc2, doc1 }, pending)

          -- Queue paused: next queued document was NOT dispatched immediately
          assert.is_equal(count_before + 1, #jobs)

          -- On next trigger, doc2 dispatches
          sync_manager:dispatchNextSync()
          assert.is_equal(count_before + 2, #jobs)
          assert.is_equal(doc2, dispatched.file)
        end
      end
    )

    it("dispatches pending documents in queue order (FIFO)", function()
      local doc1 = readerui.document.file
      local doc2 = test_data_dir .. "/doc_fifo.epub"
      require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
      local dispatched, restore_start_sync = track_dispatched_file()
      finally(function()
        restore_start_sync()
        os.remove(doc2)
      end)

      local track_path = sync_manager:changedDocumentsFile()
      util.writeToFile(dump({ doc2, doc1 }), track_path, true)

      local jobs = require("pluginshare").backgroundJobs
      local initial_count = #jobs

      sync_manager:dispatchNextSync()

      assert.is_equal(initial_count + 1, #jobs)
      assert.is_equal(doc2, dispatched.file)
    end)

    it(
      "loads legacy map format into an array and appends newly added documents to the back",
      function()
        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc_legacy2.epub"
        local doc3 = test_data_dir .. "/doc_legacy3.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc3)
        finally(function()
          os.remove(doc2)
          os.remove(doc3)
        end)

        local track_path = sync_manager:changedDocumentsFile()
        util.writeToFile(
          dump({
            [doc1] = true,
            [doc2] = true,
          }),
          track_path,
          true
        )

        local total, pending = sync_manager:getPendingChangedDocuments()
        assert.is_equal(2, total)
        assert.truthy(util.arrayContains(pending, doc1))
        assert.truthy(util.arrayContains(pending, doc2))

        -- Adding doc3 appends it as the third item in the array
        plugin_instance.settings.network_auto_sync = false
        sync_manager:addToChangedDocumentsFile(doc3)
        plugin_instance.settings.network_auto_sync = true

        total, pending = sync_manager:getPendingChangedDocuments()
        assert.is_equal(3, total)
        assert.is_equal(doc3, pending[3])

        -- Verify the written file on disk is an array
        local on_disk = dofile(track_path)
        assert.is_not_nil(on_disk[1])
        assert.is_equal(doc3, on_disk[3])
      end
    )

    it(
      "re-adding an existing pending document preserves its queued position",
      function()
        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc_keep_pos.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        finally(function()
          os.remove(doc2)
        end)

        local track_path = sync_manager:changedDocumentsFile()
        util.writeToFile(dump({ doc1, doc2 }), track_path, true)

        -- Re-add doc1
        sync_manager:addToChangedDocumentsFile(doc1)

        local total, pending = sync_manager:getPendingChangedDocuments()
        assert.is_equal(2, total)
        assert.are.same({ doc1, doc2 }, pending)
      end
    )

    it(
      "failure does not re-add a document that was removed from pending during the job",
      function()
        local doc1 = readerui.document.file
        sync_manager:addToChangedDocumentsFile(doc1)
        sync_manager:dispatchNextSync()

        local jobs = require("pluginshare").backgroundJobs
        local job1 = jobs[#jobs]

        -- Document was removed (e.g. by manual sync or deletion) while job ran
        sync_manager:removeFromChangedDocumentsFileByPath(doc1)

        -- Job finishes with failure
        job1.result = { file = doc1, success = false }
        job1.callback(job1)

        local total, pending = sync_manager:getPendingChangedDocuments()
        assert.is_equal(0, total)
        assert.falsy(util.arrayContains(pending, doc1))
      end
    )

    it(
      "document edited during sync remains pending, moves to back, and next document dispatches",
      function()
        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc_mid_edit.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        local dispatched, restore_start_sync = track_dispatched_file()
        finally(function()
          restore_start_sync()
          os.remove(doc2)
        end)

        local track_path = sync_manager:changedDocumentsFile()
        util.writeToFile(dump({ doc1, doc2 }), track_path, true)

        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        sync_manager:dispatchNextSync()
        assert.is_equal(initial_count + 1, #jobs)
        assert.is_equal(doc1, dispatched.file)
        local job1 = jobs[#jobs]

        -- During job, user adds an annotation so local_list ~= base_list
        local new_ann = { text = "Edited mid sync", page = 1 }
        table.insert(readerui.annotation.annotations, new_ann)

        local tmp_json = DataStorage:getTmpDir() .. "/test_mid_edit.json"
        util.writeToFile("[]", tmp_json .. ".snapshot")
        job1.result = { file = doc1, json_path = tmp_json, success = true }
        job1.callback(job1)

        -- doc1 remains pending and moved to back: {doc2, doc1}
        local total, pending = sync_manager:getPendingChangedDocuments()
        assert.is_equal(2, total)
        assert.are.same({ doc2, doc1 }, pending)

        -- Next document (doc2) is dispatched on next dispatch pass
        sync_manager:dispatchNextSync()
        assert.is_equal(initial_count + 2, #jobs)
        assert.is_equal(doc2, dispatched.file)
      end
    )

    it(
      "child process fails fast without sleeping or writing JSON when offline",
      function()
        local doc = readerui.document.file
        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:dispatchNextSync()

        local jobs = require("pluginshare").backgroundJobs
        local job = jobs[#jobs]

        local NetworkMgr = require("ui/network/manager")
        local old_isOnline = NetworkMgr.isOnline
        local old_query = NetworkMgr.queryOnlineState
        local ffi_util = require("ffi/util")
        local old_sleep = ffi_util.sleep

        local query_calls = 0
        local sleep_calls = {}
        local json_written = false

        NetworkMgr.isOnline = function()
          return false
        end

        NetworkMgr.queryOnlineState = function()
          query_calls = query_calls + 1
        end

        ffi_util.sleep = function(sec)
          table.insert(sleep_calls, sec)
          if #sleep_calls > 2 then
            error("Loop exceeded max sleep calls")
          end
        end

        local old_writeJSON = sync_manager._writeAnnotationsJSON
        sync_manager._writeAnnotationsJSON = function(self_m, d)
          json_written = true
          return old_writeJSON(self_m, d)
        end

        finally(function()
          NetworkMgr.isOnline = old_isOnline
          NetworkMgr.queryOnlineState = old_query
          ffi_util.sleep = old_sleep
          sync_manager._writeAnnotationsJSON = old_writeJSON
        end)

        local action_res = job.action()
        assert.are.same({ file = doc, success = false }, action_res)
        assert.is_false(json_written)
        assert.are.equal(1, query_calls)
        assert.are.equal(0, #sleep_calls)
      end
    )

    it(
      "child process queries online state before checking isOnline to avoid stale cached online state",
      function()
        local doc = readerui.document.file
        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:dispatchNextSync()

        local jobs = require("pluginshare").backgroundJobs
        local job = jobs[#jobs]

        local NetworkMgr = require("ui/network/manager")
        local old_isOnline = NetworkMgr.isOnline
        local old_query = NetworkMgr.queryOnlineState
        local ffi_util = require("ffi/util")
        local old_sleep = ffi_util.sleep

        local online = true
        local query_calls = 0
        local sleep_calls = {}
        local json_written = false

        NetworkMgr.isOnline = function()
          return online
        end

        NetworkMgr.queryOnlineState = function()
          query_calls = query_calls + 1
          online = false
        end

        ffi_util.sleep = function(sec)
          table.insert(sleep_calls, sec)
          if #sleep_calls > 2 then
            error("Loop exceeded max sleep calls")
          end
        end

        local old_writeJSON = sync_manager._writeAnnotationsJSON
        sync_manager._writeAnnotationsJSON = function(self_m, d)
          json_written = true
          return old_writeJSON(self_m, d)
        end

        finally(function()
          NetworkMgr.isOnline = old_isOnline
          NetworkMgr.queryOnlineState = old_query
          ffi_util.sleep = old_sleep
          sync_manager._writeAnnotationsJSON = old_writeJSON
        end)

        local action_res = job.action()
        assert.are.same({ file = doc, success = false }, action_res)
        assert.is_false(json_written)
        assert.are.equal(1, query_calls)
        assert.are.equal(0, #sleep_calls)
      end
    )

    it(
      "dispatchNextSync skips reading changed documents when network_auto_sync is off and nothing is requested",
      function()
        plugin_instance.settings.network_auto_sync = false
        sync_manager.requested = {}

        local load_calls = 0
        local old_load = sync_manager._loadChangedDocuments
        sync_manager._loadChangedDocuments = function(self_m)
          load_calls = load_calls + 1
          return old_load(self_m)
        end
        finally(function()
          sync_manager._loadChangedDocuments = old_load
        end)

        assert.is_false(sync_manager:dispatchNextSync())
        plugin_instance:onTimesChange_1M()
        assert.are.equal(0, load_calls)
      end
    )

    it(
      "turning network_auto_sync off does not cancel an in-flight background job",
      function()
        local doc = readerui.document.file
        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:dispatchNextSync()

        local jobs = require("pluginshare").backgroundJobs
        local job = jobs[#jobs]

        assert.are.equal(doc, sync_manager.running)

        plugin_instance.settings.network_auto_sync = false

        local tmp_json = DataStorage:getTmpDir() .. "/test_turn_off.json"
        util.writeToFile("[]", tmp_json .. ".snapshot")
        job.result = { file = doc, json_path = tmp_json, success = true }
        job.callback(job)

        assert.is_nil(sync_manager.running)
      end
    )

    it(
      "waits for network connectivity between queued background sync jobs",
      function()
        local NetworkMgr = require("ui/network/manager")
        local NetworkListener = require("ui/network/networklistener")
        local old_isOnline = NetworkMgr.isOnline

        local doc1 = readerui.document.file
        local doc2 = test_data_dir .. "/doc_net_drop.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        finally(function()
          NetworkMgr.isOnline = old_isOnline
          os.remove(doc2)
        end)

        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        NetworkMgr.isOnline = function()
          return true
        end

        sync_manager:addToChangedDocumentsFile(doc1)
        sync_manager:addToChangedDocumentsFile(doc2)

        -- Job 1 is forked
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 1, #jobs)
        local job1 = jobs[#jobs]

        -- Network drops while job 1 is in flight
        NetworkMgr.isOnline = function()
          return false
        end

        -- Finish job 1 callback as success, which attempts to dispatch next document (doc2)
        local tmp_json = DataStorage:getTmpDir() .. "/test_net_drop.json"
        util.writeToFile("[]", tmp_json .. ".snapshot")
        job1.result = { file = doc1, json_path = tmp_json, success = true }
        job1.callback(job1)

        -- Next queued job must NOT be forked while offline
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 1, #jobs)

        -- Network comes back online
        NetworkMgr.isOnline = function()
          return true
        end

        -- The next queued document is now forked
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 2, #jobs)
        local job2 = jobs[#jobs]
        job2.result = { success = false }
        job2.callback(job2)
      end
    )

    it(
      "prunes deleted book and dispatches next queued document after waiting for network",
      function()
        local NetworkMgr = require("ui/network/manager")
        local old_isOnline = NetworkMgr.isOnline

        local doc1 = test_data_dir .. "/doc_del_wait.epub"
        local doc2 = test_data_dir .. "/doc_next_after_del.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc1)
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        finally(function()
          NetworkMgr.isOnline = old_isOnline
          os.remove(doc1)
          os.remove(doc2)
        end)

        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        -- Network is offline when sync is initiated
        NetworkMgr.isOnline = function()
          return false
        end

        sync_manager:addToChangedDocumentsFile(doc1)
        sync_manager:addToChangedDocumentsFile(doc2)

        -- Nothing forked directly while offline
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count, #jobs)

        -- While doc1 waits for network, doc1 file is deleted from disk
        os.remove(doc1)

        -- Network comes back online
        NetworkMgr.isOnline = function()
          return true
        end

        -- First dispatch pass prunes deleted doc1
        sync_manager:dispatchNextSync()
        local _, pending = sync_manager:getPendingChangedDocuments()
        assert.falsy(util.arrayContains(pending, doc1))
        assert.truthy(util.arrayContains(pending, doc2))

        -- Second dispatch pass forks doc2
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 1, #jobs)

        local job2 = jobs[#jobs]
        job2.result = { file = doc2, success = false }
        job2.callback(job2)
      end
    )

    it(
      "dispatches next queued document when held-back book is removed from sync queue while waiting for network",
      function()
        local NetworkMgr = require("ui/network/manager")
        local old_isOnline = NetworkMgr.isOnline

        local doc1 = test_data_dir .. "/doc_rem_wait.epub"
        local doc2 = test_data_dir .. "/doc_next_after_rem.epub"
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc1)
        require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc2)
        local dispatched, restore_start_sync = track_dispatched_file()
        finally(function()
          restore_start_sync()
          NetworkMgr.isOnline = old_isOnline
          os.remove(doc1)
          os.remove(doc2)
        end)

        local jobs = require("pluginshare").backgroundJobs
        local initial_count = #jobs

        -- Network is offline when sync is initiated
        NetworkMgr.isOnline = function()
          return false
        end

        sync_manager:addToChangedDocumentsFile(doc1)
        sync_manager:addToChangedDocumentsFile(doc2)

        -- Nothing forked directly while offline, doc1 is held waiting for network
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count, #jobs)

        -- While doc1 waits for network, doc1 is removed from queue but stays on disk
        sync_manager:removeFromChangedDocumentsFileByPath(doc1)
        assert.truthy(util.fileExists(doc1))

        -- Network comes back online
        NetworkMgr.isOnline = function()
          return true
        end

        -- doc2 is dispatched and forked
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 1, #jobs)
        assert.is_equal(doc2, dispatched.file)

        local _, pending = sync_manager:getPendingChangedDocuments()
        assert.are.same({ doc2 }, pending)

        local job2 = jobs[#jobs]
        job2.result = { file = doc2, success = false }
        job2.callback(job2)
      end
    )

    it(
      "executes remote sync inside action without showing UI modals in silent mode",
      function()
        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()

        local sync_called_silent = nil
        SyncService.sync = function(
          server,
          local_path,
          callback,
          is_silent,
          finish_cb
        )
          sync_called_silent = is_silent
          local res = callback(local_path, local_path, local_path)
          if finish_cb then
            finish_cb(res)
          end
          return res
        end

        local old_show = UIManager.show
        local show_called = false
        UIManager.show = function(self_ui, widget)
          show_called = true
        end

        local job = require("pluginshare").backgroundJobs[#require(
          "pluginshare"
        ).backgroundJobs]

        local action_res = job.action()

        assert.is_true(sync_called_silent)
        assert.is_false(show_called)
        assert.is_table(action_res)
        assert.is_equal(readerui.document.file, action_res.file)
        assert.is_true(action_res.success)

        UIManager.show = old_show
      end
    )

    it(
      "handles remote sync failure or crash inside action gracefully",
      function()
        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()

        SyncService.sync = function(server, local_path, callback, is_silent)
          error("Simulated network crash during background sync")
        end

        local job = require("pluginshare").backgroundJobs[#require(
          "pluginshare"
        ).backgroundJobs]

        local action_res = job.action()
        assert.is_table(action_res)
        assert.is_equal(readerui.document.file, action_res.file)
        assert.is_false(action_res.success)
      end
    )
  end)

  describe("Main thread callback processing", function()
    it(
      "removes successfully synced documents from changed_documents and updates sync timestamp",
      function()
        plugin_instance.settings.last_sync = "Never"
        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()

        local job = require("pluginshare").backgroundJobs[#require(
          "pluginshare"
        ).backgroundJobs]

        local tmp_json = DataStorage:getTmpDir() .. "/test_bg_sync1.json"
        util.writeToFile("[]", tmp_json .. ".snapshot")
        util.writeToFile("[]", tmp_json .. ".uploaded")
        job.callback({
          result = {
            file = readerui.document.file,
            json_path = tmp_json,
            success = true,
            uploaded = true,
          },
        })

        local total, _ = sync_manager:getPendingChangedDocuments()
        assert.is_equal(0, total)
        assert.truthy(
          plugin_instance.settings.last_sync:match(
            "^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$"
          )
        )
      end
    )

    it("applies synced annotations to active ReaderUI document", function()
      sync_manager:addToChangedDocumentsFile(readerui.document.file)
      sync_manager:dispatchNextSync()

      local job =
        require("pluginshare").backgroundJobs[#require("pluginshare").backgroundJobs]
      local tmp_json = DataStorage:getTmpDir() .. "/test_bg_sync2.json"
      util.writeToFile("[]", tmp_json .. ".snapshot")
      util.writeToFile(
        json.encode({
          { text = "Background Synced Annotation", page = "/1/4/2/4" },
        }),
        tmp_json .. ".uploaded"
      )

      job.callback({
        result = {
          file = readerui.document.file,
          json_path = tmp_json,
          success = true,
          uploaded = true,
        },
      })

      assert.is_equal(1, #readerui.annotation.annotations)
      assert.is_equal(
        "Background Synced Annotation",
        readerui.annotation.annotations[1].text
      )
    end)

    it(
      "applies both local edit to A and remote update to B when unchanged is false",
      function()
        local file = readerui.document.file

        local A_base = {
          datetime = "2026-01-01 10:00:00",
          datetime_updated = "2026-01-01 10:00:00",
          page = "/1/4/2/4",
          pos0 = { page = "/1/4/2/4", x = 10, y = 10 },
          pos1 = { page = "/1/4/2/4", x = 20, y = 20 },
          text = "Annotation A original",
        }
        local B_base = {
          datetime = "2026-01-01 10:00:00",
          datetime_updated = "2026-01-01 10:00:00",
          page = "/1/4/2/6",
          pos0 = { page = "/1/4/2/6", x = 10, y = 10 },
          pos1 = { page = "/1/4/2/6", x = 20, y = 20 },
          text = "Annotation B original",
        }

        local A_local = {
          datetime = "2026-01-01 10:00:00",
          datetime_updated = "2026-01-02 12:00:00",
          notes = "Local note on A",
          page = "/1/4/2/4",
          pos0 = { page = "/1/4/2/4", x = 10, y = 10 },
          pos1 = { page = "/1/4/2/4", x = 20, y = 20 },
          text = "Annotation A original",
        }
        local B_local = {
          datetime = "2026-01-01 10:00:00",
          datetime_updated = "2026-01-01 10:00:00",
          page = "/1/4/2/6",
          pos0 = { page = "/1/4/2/6", x = 10, y = 10 },
          pos1 = { page = "/1/4/2/6", x = 20, y = 20 },
          text = "Annotation B original",
        }
        readerui.annotation.annotations = { A_local, B_local }

        local A_remote = {
          datetime = "2026-01-01 10:00:00",
          datetime_updated = "2026-01-01 10:00:00",
          page = "/1/4/2/4",
          pos0 = { page = "/1/4/2/4", x = 10, y = 10 },
          pos1 = { page = "/1/4/2/4", x = 20, y = 20 },
          text = "Annotation A original",
        }
        local B_remote = {
          datetime = "2026-01-01 10:00:00",
          datetime_updated = "2026-01-02 13:00:00",
          notes = "Remote note on B",
          page = "/1/4/2/6",
          pos0 = { page = "/1/4/2/6", x = 10, y = 10 },
          pos1 = { page = "/1/4/2/6", x = 20, y = 20 },
          text = "Annotation B original",
        }

        local applied_annotations = nil
        local orig_apply = plugin_instance.applySyncedAnnotations
        plugin_instance.applySyncedAnnotations = function(
          self_plugin,
          doc,
          active
        )
          applied_annotations = active
          return orig_apply(self_plugin, doc, active)
        end
        finally(function()
          plugin_instance.applySyncedAnnotations = orig_apply
        end)

        local snapshot_json = json.encode({ A_base, B_base })
        local uploaded_json = json.encode({ A_remote, B_remote })

        sync_manager:_applyBackgroundSync(file, snapshot_json, uploaded_json)

        assert.is_not_nil(applied_annotations)
        assert.are.equal(2, #applied_annotations)

        local merged_A, merged_B
        for _, ann in ipairs(applied_annotations) do
          if ann.page == "/1/4/2/4" then
            merged_A = ann
          elseif ann.page == "/1/4/2/6" then
            merged_B = ann
          end
        end

        assert.is_not_nil(merged_A)
        assert.are.equal("Local note on A", merged_A.notes)
        assert.are.equal("2026-01-02 12:00:00", merged_A.datetime_updated)

        assert.is_not_nil(merged_B)
        assert.are.equal("Remote note on B", merged_B.notes)
        assert.are.equal("2026-01-02 13:00:00", merged_B.datetime_updated)
      end
    )

    it(
      "does not alter active ReaderUI annotations for unrelated inactive synced documents, but updates inactive sidecar",
      function()
        local inactive_doc = test_data_dir .. "/doc2.epub"
        require("ffi/util").copyFile(
          "spec/front/unit/data/juliet.epub",
          inactive_doc
        )
        sync_manager:addToChangedDocumentsFile(inactive_doc)
        sync_manager:dispatchNextSync()

        local job = require("pluginshare").backgroundJobs[#require(
          "pluginshare"
        ).backgroundJobs]
        local dummy_ann =
          { { text = "Annotation for Leaves", page = "/1/4/2/4" } }
        local tmp_json = DataStorage:getTmpDir() .. "/test_bg_sync3.json"
        util.writeToFile("[]", tmp_json .. ".snapshot")
        util.writeToFile(json.encode(dummy_ann), tmp_json .. ".uploaded")

        job.callback({
          result = {
            file = inactive_doc,
            json_path = tmp_json,
            success = true,
            uploaded = true,
          },
        })

        assert.is_equal(0, #readerui.annotation.annotations)
        local total, _ = sync_manager:getPendingChangedDocuments()
        assert.is_equal(0, total)

        local sidecar = require("docsettings"):open(inactive_doc)
        local loaded =
          require("apps/reader/modules/readerannotation").loadFromSettings(
            sidecar
          )
        assert.is_equal(1, #loaded)
        assert.is_equal("Annotation for Leaves", loaded[1].text)
      end
    )

    it("safely handles nil or malformed job result in callback", function()
      sync_manager:addToChangedDocumentsFile(readerui.document.file)
      sync_manager:dispatchNextSync()

      local jobs = require("pluginshare").backgroundJobs
      local job1 = jobs[#jobs]

      -- Malformed results should not throw errors
      job1.callback({ result = nil })

      sync_manager.last_sync_time[readerui.document.file] = nil
      sync_manager:dispatchNextSync()
      local job2 = jobs[#jobs]
      job2.callback({ result = "invalid_string" })

      -- The changed document remains pending
      local total, _ = sync_manager:getPendingChangedDocuments()
      assert.is_equal(1, total)
    end)
  end)

  describe("Silent remote sync warnings", function()
    it(
      "suppresses InfoMessage when cloud destination server is missing in silent mode",
      function()
        local old_show = UIManager.show
        local show_called = false
        UIManager.show = function(self_ui, widget)
          show_called = true
        end

        local mock_w = {
          settings = {},
        }

        local dummy_json = test_data_dir .. "/test_silent_dest.json"
        remote.sync_annotations(mock_w, dummy_json, function() end)

        assert.is_false(show_called)
        UIManager.show = old_show
      end
    )
  end)

  describe("Remote sync completion and perform_sync lifecycle", function()
    local annotations = require("plugins/AnnotationSync.koplugin/annotations")
    local old_sync, old_sync_cb

    before_each(function()
      old_sync = SyncService.sync
      old_sync_cb = annotations.sync_callback
    end)

    after_each(function()
      SyncService.sync = old_sync
      annotations.sync_callback = old_sync_cb
    end)

    it(
      "calls on_complete strictly after sync finishes, passing captured merged_list",
      function()
        local order = {}
        SyncService.sync = function(
          server,
          local_path,
          callback,
          silent,
          finish_cb
        )
          table.insert(order, "sync_start")
          local cb_res = callback(local_path, local_path, local_path, 200)
          table.insert(order, "upload")
          if finish_cb then
            finish_cb(true)
          end
          return true
        end

        local dummy_merged = { { page = 1, text = "test" } }
        annotations.sync_callback = function()
          table.insert(order, "sync_cb")
          return true, dummy_merged
        end

        local mock_w = {
          ui = {},
          settings = { sync_server = { url = "http://mock", type = "dropbox" } },
          manager = {
            getSyncCachePath = function()
              return nil
            end,
          },
        }

        local dummy_json = test_data_dir .. "/test_on_complete_order.json"
        util.writeToFile("[]", dummy_json)

        local on_complete_success = nil
        local on_complete_merged = nil
        remote.sync_annotations(
          mock_w,
          dummy_json,
          function(success, merged_list)
            table.insert(order, "on_complete")
            on_complete_success = success
            on_complete_merged = merged_list
          end
        )

        assert.are.same(
          { "sync_start", "sync_cb", "upload", "on_complete" },
          order
        )
        assert.is_true(on_complete_success)
        assert.are.same(dummy_merged, on_complete_merged)
      end
    )

    it(
      "calls on_complete(false) if sync execution fails after sync_cb",
      function()
        SyncService.sync = function(
          server,
          local_path,
          callback,
          silent,
          finish_cb
        )
          local cb_res = callback(local_path, local_path, local_path, 200)
          if finish_cb then
            finish_cb(false)
          end
          return false
        end

        annotations.sync_callback = function()
          return true, { { page = 1 } }
        end

        local mock_w = {
          ui = {},
          settings = { sync_server = { url = "http://mock", type = "dropbox" } },
          manager = {
            getSyncCachePath = function()
              return nil
            end,
          },
        }

        local dummy_json = test_data_dir .. "/test_on_complete_fail.json"
        util.writeToFile("[]", dummy_json)

        local on_complete_success = nil
        remote.sync_annotations(mock_w, dummy_json, function(success)
          on_complete_success = success
        end)

        assert.is_false(on_complete_success)
      end
    )

    it(
      "passes sdr cached_path to sync_callback and passes uploaded_json to on_complete without mutating sdr directly",
      function()
        local received_cached_file = nil
        SyncService.sync = function(
          server,
          local_path,
          callback,
          silent,
          finish_cb
        )
          local tmp_cached = local_path .. ".sync"
          util.writeToFile('{"version":1,"cached":true}', tmp_cached)
          local cb_res = callback(local_path, tmp_cached, local_path, 200)
          if finish_cb then
            finish_cb(true)
          end
          return true
        end

        annotations.sync_callback = function(local_f, cached_f, inc_f, code)
          received_cached_file = cached_f
          util.writeToFile('{"uploaded":true}', local_f)
          return true, {}
        end

        local mock_w = {
          ui = {},
          settings = { sync_server = { url = "http://mock", type = "dropbox" } },
        }

        local dummy_json = test_data_dir .. "/test_tmp_cache.json"
        local sdr_cache = test_data_dir .. "/test_book.sdr/annotations.sync"
        util.makePath(test_data_dir .. "/test_book.sdr")
        util.writeToFile('{"initial":true}', sdr_cache)
        util.writeToFile("[]", dummy_json)

        local on_complete_uploaded = nil
        remote.sync_annotations(
          mock_w,
          dummy_json,
          function(success, merged, uploaded_json)
            on_complete_uploaded = uploaded_json
          end,
          sdr_cache
        )

        -- 1. sync_callback should receive the real sdr_cache path, not /tmp cache path
        assert.are.equal(sdr_cache, received_cached_file)

        -- 2. post-sync, sdr_cache must remain untouched (caller promotes after apply)
        local f = io.open(sdr_cache, "r")
        local content = f and f:read("*all")
        if f then
          f:close()
        end
        assert.are.equal('{"initial":true}', content)
        assert.are.equal('{"uploaded":true}', on_complete_uploaded)
      end
    )

    it("does not overwrite sdr cached_path if sync fails", function()
      SyncService.sync = function(
        server,
        local_path,
        callback,
        silent,
        finish_cb
      )
        local tmp_cached = local_path .. ".sync"
        util.writeToFile('{"corrupted":true}', tmp_cached)
        callback(local_path, tmp_cached, local_path, 200)
        if finish_cb then
          finish_cb(false)
        end
        return false
      end

      annotations.sync_callback = function()
        return true, {}
      end

      local mock_w = {
        ui = {},
        settings = { sync_server = { url = "http://mock", type = "dropbox" } },
      }

      local dummy_json = test_data_dir .. "/test_fail_cache.json"
      local sdr_cache = test_data_dir .. "/test_book.sdr/annotations_fail.sync"
      util.makePath(test_data_dir .. "/test_book.sdr")
      util.writeToFile('{"initial":true}', sdr_cache)
      util.writeToFile("[]", dummy_json)

      remote.sync_annotations(mock_w, dummy_json, function() end, sdr_cache)

      -- sdr_cache should remain unchanged
      local f = io.open(sdr_cache, "r")
      local content = f and f:read("*all")
      if f then
        f:close()
      end
      assert.are.equal('{"initial":true}', content)
      -- tmp cache should be cleaned up
      assert.is_false(util.fileExists(dummy_json .. ".sync"))
    end)
  end)

  describe("remote.sync_annotations finish_cb contract", function()
    local annotations = require("plugins/AnnotationSync.koplugin/annotations")
    local old_sync, old_sync_cb, old_show
    local dummy_json, sdr_cache
    local mock_w

    before_each(function()
      old_sync = SyncService.sync
      old_sync_cb = annotations.sync_callback
      old_show = UIManager.show

      mock_w = {
        ui = {},
        settings = { sync_server = { url = "http://mock", type = "dropbox" } },
        manager = {
          getSyncCachePath = function()
            return nil
          end,
        },
      }
      dummy_json = test_data_dir .. "/test_n5_dummy.json"
      sdr_cache = test_data_dir .. "/test_n5_book.sdr/annotations.sync"
      util.makePath(test_data_dir .. "/test_n5_book.sdr")
      util.writeToFile('{"initial":true}', sdr_cache)
      util.writeToFile("[]", dummy_json)
    end)

    after_each(function()
      SyncService.sync = old_sync
      annotations.sync_callback = old_sync_cb
      UIManager.show = old_show
      os.remove(dummy_json)
      os.remove(dummy_json .. ".temp")
      os.remove(dummy_json .. ".sync")
      os.remove(sdr_cache)
    end)

    it(
      "sync_annotations, finish_cb(true) -> on_complete(true, merged, uploaded_json), sdr_cache untouched",
      function()
        local dummy_merged = { { page = 1, text = "merged_item" } }
        SyncService.sync = function(
          server,
          local_path,
          callback,
          is_silent,
          finish_cb
        )
          local tmp_sync = local_path .. ".sync"
          util.writeToFile('{"uploaded":true}', tmp_sync)
          callback(local_path, tmp_sync, local_path, 200)
          if finish_cb then
            finish_cb(true)
          end
          return true
        end
        annotations.sync_callback = function(local_f)
          util.writeToFile('{"uploaded":true}', local_f)
          return true, dummy_merged
        end

        local comp_res, comp_data, comp_uploaded
        remote.sync_annotations(
          mock_w,
          dummy_json,
          function(success, merged, uploaded_json)
            comp_res = success
            comp_data = merged
            comp_uploaded = uploaded_json
          end,
          sdr_cache
        )

        assert.is_true(comp_res)
        assert.are.same(dummy_merged, comp_data)
        assert.are.equal('{"uploaded":true}', comp_uploaded)

        local f = io.open(sdr_cache, "r")
        local content = f and f:read("*a")
        if f then
          f:close()
        end
        assert.are.equal('{"initial":true}', content)
        assert.is_false(util.fileExists(dummy_json .. ".sync"))
        assert.is_false(util.fileExists(dummy_json))
      end
    )

    it(
      "finish_cb(nil) (both sides empty) -> on_complete(true, ...), cached_path not replaced",
      function()
        SyncService.sync = function(
          server,
          local_path,
          callback,
          is_silent,
          finish_cb
        )
          callback(local_path, local_path .. ".sync", local_path, 200)
          if finish_cb then
            finish_cb(nil)
          end
          return nil
        end
        annotations.sync_callback = function()
          return true, {}
        end

        local comp_res, comp_data
        remote.sync_annotations(mock_w, dummy_json, function(success, merged)
          comp_res = success
          comp_data = merged
        end, sdr_cache)

        assert.is_true(comp_res)
        assert.are.same({}, comp_data)

        local f = io.open(sdr_cache, "r")
        local content = f and f:read("*a")
        if f then
          f:close()
        end
        assert.are.equal('{"initial":true}', content)
        assert.is_false(util.fileExists(dummy_json))
      end
    )

    it(
      "finish_cb(false) -> on_complete(false, ...), cached_path not replaced",
      function()
        SyncService.sync = function(
          server,
          local_path,
          callback,
          is_silent,
          finish_cb
        )
          local tmp_sync = local_path .. ".sync"
          util.writeToFile('{"fail":true}', tmp_sync)
          callback(local_path, tmp_sync, local_path, 200)
          if finish_cb then
            finish_cb(false)
          end
          return false
        end
        annotations.sync_callback = function()
          return false, nil
        end

        local comp_res, comp_data
        remote.sync_annotations(mock_w, dummy_json, function(success, merged)
          comp_res = success
          comp_data = merged
        end, sdr_cache)

        assert.is_false(comp_res)

        local f = io.open(sdr_cache, "r")
        local content = f and f:read("*a")
        if f then
          f:close()
        end
        assert.are.equal('{"initial":true}', content)
        assert.is_false(util.fileExists(dummy_json .. ".sync"))
        assert.is_false(util.fileExists(dummy_json))
      end
    )

    it(
      "SyncService postpones (mock never calls finish_cb) -> assert fires, on_complete(false), error rethrown, tmp cleaned",
      function()
        local tmp_temp = dummy_json .. ".temp"
        local tmp_sync = dummy_json .. ".sync"
        util.writeToFile("temp_data", tmp_temp)
        util.writeToFile("sync_data", tmp_sync)

        SyncService.sync = function(
          server,
          local_path,
          callback,
          is_silent,
          finish_cb
        )
          return nil
        end

        local comp_called = false
        local comp_res = nil
        local on_complete = function(success)
          comp_called = true
          comp_res = success
        end

        local ok, err = pcall(function()
          remote.sync_annotations(mock_w, dummy_json, on_complete, sdr_cache)
        end)

        assert.is_false(ok)
        assert.is_not_nil(
          err:find("AnnotationSync: SyncService postponed the sync")
        )
        assert.is_true(comp_called)
        assert.is_false(comp_res)

        assert.is_false(util.fileExists(dummy_json))
        assert.is_false(util.fileExists(tmp_temp))
        assert.is_false(util.fileExists(tmp_sync))
      end
    )

    it(
      "No sync_server -> on_complete(false) and a log line, no message",
      function()
        local no_server_w = {
          ui = {},
          settings = { sync_server = nil },
        }

        local shown_widget = nil
        UIManager.show = function(self, widget)
          shown_widget = widget
        end
        local logger = require("logger")
        local old_warn = logger.warn
        finally(function()
          logger.warn = old_warn
        end)
        local warned_msg = nil
        logger.warn = function(fmt, ...)
          warned_msg = string.format(fmt, ...)
        end

        local comp_res = nil
        remote.sync_annotations(no_server_w, dummy_json, function(res)
          comp_res = res
        end, sdr_cache)

        assert.is_false(comp_res)
        assert.is_nil(shown_widget)
        assert.is_not_nil(warned_msg)
        assert.is_not_nil(
          warned_msg:find("No cloud destination set in settings")
        )
      end
    )

    it(
      "skips remote sync and cleans tmp when network is connected but not online",
      function()
        local NetworkMgr = require("ui/network/manager")
        local old_isConnected = NetworkMgr.isConnected
        local old_isOnline = NetworkMgr.isOnline
        local old_sync = SyncService.sync
        -- One finally: busted keeps only the last one an `it` registers.
        finally(function()
          NetworkMgr.isConnected = old_isConnected
          NetworkMgr.isOnline = old_isOnline
          SyncService.sync = old_sync
        end)
        NetworkMgr.isConnected = function()
          return true
        end
        NetworkMgr.isOnline = function()
          return false
        end

        local dummy_json = test_data_dir .. "/n2_connected_not_online.json"
        util.writeToFile("[]", dummy_json)
        local sync_called = false
        SyncService.sync = function()
          sync_called = true
        end

        local comp_called, comp_res = false, nil
        remote.sync_annotations(mock_w, dummy_json, function(res)
          comp_called = true
          comp_res = res
        end, sdr_cache)

        assert.is_false(sync_called)
        assert.is_true(comp_called)
        assert.is_false(comp_res)
        assert.is_false(util.fileExists(dummy_json))
      end
    )
  end)

  describe("End-to-end background 3-way merge integration", function()
    local BackgroundJobs, ffiutil, DocSettings, NetworkMgr
    local remote_store = {}
    local old_insertKeyed, old_sync, old_server, old_isOnline

    local function basename(p)
      return p:match("([^/]+)$")
    end

    local function texts(list)
      local out = {}
      for _, v in pairs(list or {}) do
        local t = v.text
        if v.note then
          t = t .. "[" .. v.note .. "]"
        end
        table.insert(out, t .. (v.deleted and "(DELETED)" or ""))
      end
      table.sort(out)
      return table.concat(out, ", ")
    end

    local function new_doc(tag)
      local doc = test_data_dir .. "/" .. tag .. ".epub"
      ffiutil.copyFile("spec/front/unit/data/juliet.epub", doc)
      return doc, sync_manager:_getAnnotationFilename(doc)
    end

    local function is_pending(file)
      local _, docs = sync_manager:getPendingChangedDocuments()
      return not not (docs and util.arrayContains(docs, file))
    end

    local function encode(list)
      return json.encode(list)
    end

    local function copy(t)
      return util.tableDeepCopy(t)
    end

    local last_child_res
    local function fork_like(during, skip_callback)
      local in_job = false
      BackgroundJobs.insertKeyed = function(job)
        if in_job then
          return true
        end
        in_job = true
        local res = false
        local ok, ret = pcall(job.action)
        if ok then
          res = ret
        end
        last_child_res = res
        if during then
          during()
        end
        if not skip_callback then
          job.result = res
          job.callback(job)
        end
        in_job = false
        return true
      end
    end

    local function hl(doc, p, text, ts)
      return {
        page = doc:getPageXPointer(p),
        pos0 = doc:getPageXPointer(p),
        pos1 = doc:getPageXPointer(p + 1),
        text = text,
        datetime = ts,
        drawer = "lighten",
        color = "yellow",
      }
    end

    local function mk(n, text, ts)
      local p0 = "/body/DocFragment[3]/body/p[" .. n .. "]/text().0"
      return {
        page = p0,
        pos0 = p0,
        pos1 = (p0:gsub("%.0$", ".20")),
        text = text,
        datetime = ts or "2026-01-01 10:00:00",
        drawer = "lighten",
      }
    end

    local function remove_item(list, text)
      for i, v in ipairs(list) do
        if v.text == text then
          return table.remove(list, i)
        end
      end
    end

    local function find_item(list, text)
      for _, v in ipairs(list) do
        if v.text == text then
          return v
        end
      end
    end

    local old_show, old_addToChanged

    before_each(function()
      last_child_res = nil
      NetworkMgr = require("ui/network/manager")
      old_isOnline = NetworkMgr.isOnline
      NetworkMgr.isOnline = function()
        return true
      end

      BackgroundJobs = require("background_jobs")
      old_insertKeyed = BackgroundJobs.insertKeyed
      ffiutil = require("ffi/util")
      DocSettings = require("frontend/docsettings")

      old_sync = SyncService.sync
      SyncService.sync = real_sync

      old_show = UIManager.show
      UIManager.show = function(self, w, ...)
        if type(w) == "table" and type(w.text) == "string" then
          return
        end
        return old_show(self, w, ...)
      end

      old_addToChanged = sync_manager.addToChangedDocumentsFile
      sync_manager.addToChangedDocumentsFile = function(mgr, file)
        old_addToChanged(mgr, file)
        mgr:dispatchNextSync()
      end

      package.loaded["apps/cloudstorage/dropboxapi"] = {
        downloadFile = function(_, url, _token, dest)
          local content = remote_store[basename(url)]
          if not content then
            return 409
          end
          util.writeToFile(content, dest)
          return 200, "etag-1"
        end,
        uploadFile = function(
          _,
          _url_base,
          _token,
          file_path,
          _etag,
          _overwrite
        )
          local f = io.open(file_path, "r")
          remote_store[basename(file_path)] = f:read("*a")
          f:close()
          return 200
        end,
      }

      old_server = plugin_instance.settings.sync_server
      rawset(plugin_instance.settings, "sync_server", {
        type = "dropbox",
        url = "/koreader",
        password = "token",
        address = "",
      })

      remote_store = {}
      readerui.annotation.annotations = {}
      os.remove(sync_manager:changedDocumentsFile())
    end)

    after_each(function()
      sync_manager.addToChangedDocumentsFile = old_addToChanged
      NetworkMgr.isOnline = old_isOnline
      BackgroundJobs.insertKeyed = old_insertKeyed
      SyncService.sync = old_sync
      UIManager.show = old_show
      package.loaded["apps/cloudstorage/dropboxapi"] = nil
      plugin_instance.settings.sync_server = old_server
      readerui.annotation.annotations = {}
    end)

    it(
      "inactive doc gains remote additions, advances .sync, next sync preserves them",
      function()
        local doc, name = new_doc("inactive_doc")
        local L = mk(1, "L_local", "2026-01-01 10:00:00")
        local R = mk(2, "R_remote", "2026-01-02 10:00:00")

        local ds = DocSettings:open(doc)
        ds:save("annotations", { L })
        ds:flush()
        remote_store[name] = encode({ R })

        fork_like()
        sync_manager:addToChangedDocumentsFile(doc)

        -- Sidecar must contain both L and R
        local side1 = DocSettings:open(doc):readTable("annotations")
        assert.are.equal(2, #side1)
        local texts1 = { side1[1].text, side1[2].text }
        table.sort(texts1)
        assert.are.same({ "L_local", "R_remote" }, texts1)

        -- .sync merge base must contain both L and R
        local cache1 = utils.read_json(sync_manager:getSyncCachePath(doc))
        assert.are.equal(2, #cache1)

        -- Document is no longer pending
        assert.is_false(is_pending(doc))

        -- Next sync: add L2 locally, ensure R is NOT tombstoned
        local L2 = mk(3, "L2_local_later", "2026-01-03 10:00:00")
        table.insert(side1, L2)
        ds = DocSettings:open(doc)
        ds:save("annotations", side1)
        ds:flush()

        sync_manager.last_sync_time[doc] = nil
        sync_manager:addToChangedDocumentsFile(doc)

        local remote_after = json.decode(remote_store[name])
        assert.are.equal(3, #remote_after)
        for _, item in ipairs(remote_after) do
          assert.is_nil(item.deleted)
        end
      end
    )

    it(
      "preserves restored annotations during background sync of inactive document",
      function()
        local doc, name = new_doc("restore_inactive_doc")
        local function mk(n, text, ts, deleted, ts_updated)
          local p0 = "/body/DocFragment[3]/body/p[" .. n .. "]/text().0"
          return {
            page = p0,
            pos0 = p0,
            pos1 = (p0:gsub("%.0$", ".20")),
            text = text,
            datetime = ts,
            datetime_updated = ts_updated or ts,
            deleted = deleted,
            drawer = "lighten",
          }
        end

        local H = mk(1, "H_keep", "2026-01-01 10:00:00")
        local A_tomb = mk(
          2,
          "A_restored",
          "2026-01-01 10:00:00",
          true,
          "2026-01-02 10:00:00"
        )
        local B_tomb = mk(
          3,
          "B_restored",
          "2026-01-01 10:00:00",
          true,
          "2026-01-02 10:00:00"
        )

        local A_restored = mk(
          2,
          "A_restored",
          "2026-01-01 10:00:00",
          false,
          "2026-01-03 10:00:00"
        )
        local B_restored = mk(
          3,
          "B_restored",
          "2026-01-01 10:00:00",
          false,
          "2026-01-03 10:00:00"
        )

        local ds = DocSettings:open(doc)
        ds:save("annotations", { H })
        ds:flush()

        util.writeToFile(
          encode({ A_tomb, B_tomb, H }),
          sync_manager:getSyncCachePath(doc)
        )
        remote_store[name] = encode({ A_restored, B_restored, H })

        fork_like()
        sync_manager:addToChangedDocumentsFile(doc)

        -- Sidecar must contain A, B, and H with no deleted == true
        local side = DocSettings:open(doc):readTable("annotations")
        assert.are.equal(3, #side)
        local side_texts = {}
        for _, item in ipairs(side) do
          table.insert(side_texts, item.text)
          assert.are_not.equal(true, item.deleted)
        end
        table.sort(side_texts)
        assert.are.same({ "A_restored", "B_restored", "H_keep" }, side_texts)

        -- Remote must contain A, B, and H with no deleted == true
        local remote = json.decode(remote_store[name])
        assert.are.equal(3, #remote)
        local remote_texts = {}
        for _, item in ipairs(remote) do
          table.insert(remote_texts, item.text)
          assert.are_not.equal(true, item.deleted)
        end
        table.sort(remote_texts)
        assert.are.same({ "A_restored", "B_restored", "H_keep" }, remote_texts)

        -- .sync cache must contain A, B, and H with no deleted == true
        local cache = utils.read_json(sync_manager:getSyncCachePath(doc))
        assert.are.equal(3, #cache)
        local cache_texts = {}
        for _, item in ipairs(cache) do
          table.insert(cache_texts, item.text)
          assert.are_not.equal(true, item.deleted)
        end
        table.sort(cache_texts)
        assert.are.same({ "A_restored", "B_restored", "H_keep" }, cache_texts)
      end
    )

    it(
      "open book edits made during background sync survive and stay pending",
      function()
        local doc = readerui.document
        local file = doc.file
        local name = sync_manager:_getAnnotationFilename(file)
        local T0, T1 = "2026-01-01 10:00:00", "2026-01-03 10:00:00"
        local K = hl(doc, 3, "K_keep", T0)
        local A = hl(doc, 5, "A_deleted_remotely", T0)
        local A_tomb = copy(A)
        A_tomb.deleted = true
        A_tomb.datetime_updated = "2026-01-05 10:00:00"
        local D = hl(doc, 7, "D_deleted_during_job", T0)
        local X = hl(doc, 9, "X_edit", T0)
        local P = hl(doc, 11, "P_added_before_fork", T1)
        local Q = hl(doc, 13, "Q_added_before_fork_deleted_during_job", T1)
        local R = hl(doc, 15, "R_remote", "2026-01-04 10:00:00")

        util.writeToFile(
          encode({ K, A, D, X }),
          sync_manager:getSyncCachePath(file)
        )
        remote_store[name] = encode({ K, A_tomb, D, X, R })
        readerui.annotation.annotations = copy({ K, A, D, X, P, Q })
        readerui.annotation:updatePageNumbers(true)

        -- During the job, user edits X's note, removes D and Q, adds H
        fork_like(function()
          local live = readerui.annotation.annotations
          local d = remove_item(live, "D_deleted_during_job")
          local q = remove_item(live, "Q_added_before_fork_deleted_during_job")
          find_item(live, "X_edit").note = "new_note"
          local H = hl(doc, 17, "H_during", "2026-01-04 12:00:00")
          readerui.annotation:addItem(H)
          plugin_instance:onAnnotationsModified({ d, q, H })
        end)

        sync_manager:addToChangedDocumentsFile(file)

        -- Live UI must have K_keep, P_added_before_fork, R_remote, H_during, and X_edit with new_note
        local live = readerui.annotation.annotations
        assert.are.equal(5, #live)
        local notes_or_texts = {}
        for _, ann in ipairs(live) do
          table.insert(notes_or_texts, ann.note or ann.text)
        end
        table.sort(notes_or_texts)
        assert.are.same({
          "H_during",
          "K_keep",
          "P_added_before_fork",
          "R_remote",
          "new_note",
        }, notes_or_texts)

        -- Document must remain pending in changed_documents!
        assert.is_true(is_pending(file))

        -- Next sync: performs normal sync and uploads H and X with new_note, plus tombstones for A, D, Q
        -- fork_like dropped the job the callback queued; run it.
        sync_manager.running = nil
        sync_manager.last_sync_time[file] = nil
        fork_like()
        sync_manager:dispatchNextSync()

        local remote_after = json.decode(remote_store[name])
        local active_remote = {}
        for _, ann in ipairs(remote_after) do
          if not ann.deleted then
            table.insert(active_remote, ann.note or ann.text)
          end
        end
        table.sort(active_remote)
        assert.are.same({
          "H_during",
          "K_keep",
          "P_added_before_fork",
          "R_remote",
          "new_note",
        }, active_remote)
      end
    )

    it(
      "lost callback does not promote .sync base and subsequent sync keeps remote additions",
      function()
        local doc, name = new_doc("lost_callback")
        local L0 = {
          page = "/body/DocFragment[3]/body/p[1]/text().0",
          pos0 = "/body/DocFragment[3]/body/p[1]/text().0",
          pos1 = "/body/DocFragment[3]/body/p[1]/text().20",
          text = "L0_base",
          drawer = "lighten",
          datetime = "2026-01-01 10:00:00",
        }
        local R = copy(L0)
        R.page = "/body/DocFragment[3]/body/p[2]/text().0"
        R.pos0, R.pos1 = R.page, "/body/DocFragment[3]/body/p[2]/text().20"
        R.text, R.datetime = "R_remote", "2026-01-02 10:00:00"

        local ds = DocSettings:open(doc)
        ds:save("annotations", { L0 })
        ds:flush()
        util.writeToFile(encode({ L0 }), sync_manager:getSyncCachePath(doc))
        remote_store[name] = encode({ L0, R })

        -- Callback is lost / skipped (simulating child finished but parent died/dropped)
        fork_like(nil, true)
        sync_manager:addToChangedDocumentsFile(doc)

        -- Child itself must have succeeded and reported uploaded
        assert.is_table(last_child_res)
        assert.is_true(last_child_res.success)
        assert.is_true(last_child_res.uploaded)
        assert.is_not_nil(last_child_res.json_path)
        assert.is_nil(last_child_res.snapshot_json)
        assert.is_nil(last_child_res.uploaded_json)

        -- .sync file must not have been promoted (remains L0)
        local cache_content =
          utils.read_json(sync_manager:getSyncCachePath(doc))
        assert.are.equal(1, #cache_content)
        assert.are.equal("L0_base", cache_content[1].text)

        -- Document remains pending
        assert.is_true(is_pending(doc))

        -- Next sync runs to completion: R must survive. A restart forgets
        -- the job whose callback was lost.
        sync_manager.running = nil
        fork_like()
        sync_manager:dispatchNextSync()

        local remote_after = json.decode(remote_store[name])
        assert.are.equal(2, #remote_after)
        for _, ann in ipairs(remote_after) do
          assert.is_nil(ann.deleted)
        end
        local side_after = DocSettings:open(doc):readTable("annotations")
        assert.are.equal(2, #side_after)
      end
    )

    it(
      "highlight added during no-op background sync survives and remains pending",
      function()
        local doc = readerui.document
        local file = doc.file
        os.remove(sync_manager:getSyncCachePath(file))

        fork_like(function()
          local H = hl(doc, 19, "H_during_noop")
          readerui.annotation:addItem(H)
          plugin_instance:onAnnotationsModified({ H })
        end)

        sync_manager:addToChangedDocumentsFile(file)

        assert.are.equal(1, #readerui.annotation.annotations)
        assert.are.equal(
          "H_during_noop",
          readerui.annotation.annotations[1].text
        )
        assert.is_true(is_pending(file))
      end
    )

    it("book reopened in a new ReaderUI while its job runs", function()
      local old_register = readerui.menu.registerToMainMenu
      readerui.menu.registerToMainMenu = function() end
      finally(function()
        plugin_instance:init()
        readerui.menu.registerToMainMenu = old_register
      end)

      local doc = readerui.document
      local file = doc.file
      local name = sync_manager:_getAnnotationFilename(file)
      local A = hl(doc, 21, "A_existing", "2026-01-01 10:00:00")
      local R = hl(doc, 23, "R_from_other_device", "2026-01-02 10:00:00")

      local fm_ui = { menu = { registerToMainMenu = function() end } }
      local fm_plugin = AnnotationSyncPlugin:new({
        ui = fm_ui,
        plugin_id = plugin_instance.plugin_id,
        path = "plugins/AnnotationSync.koplugin",
      })
      fm_plugin:init()

      local ds = DocSettings:open(file)
      ds:save("annotations", { A })
      ds:flush()
      readerui.annotation.annotations = copy({ A })
      readerui.annotation:updatePageNumbers(true)
      util.writeToFile(encode({ A }), sync_manager:getSyncCachePath(file))
      remote_store[name] = encode({ A, R })

      fork_like(function()
        plugin_instance:init()
        local H = hl(doc, 25, "H_added_during_job")
        readerui.annotation:addItem(H)
        plugin_instance:onAnnotationsModified({ H })
      end)

      sync_manager:addToChangedDocumentsFile(file)

      assert.are.equal(3, #readerui.annotation.annotations)
      assert.are.equal(
        "A_existing, H_added_during_job, R_from_other_device",
        texts(readerui.annotation.annotations)
      )
      assert.are.equal(
        "A_existing, H_added_during_job, R_from_other_device",
        texts(DocSettings:open(file):readTable("annotations"))
      )
      assert.is_true(is_pending(file))
    end)

    it(
      "offline-queued sync uses the book opened before the network came back",
      function()
        local NetworkListener = require("ui/network/networklistener")
        local NetworkMgr = require("ui/network/manager")
        local old_register = readerui.menu.registerToMainMenu
        readerui.menu.registerToMainMenu = function() end
        finally(function()
          plugin_instance:init()
          readerui.menu.registerToMainMenu = old_register
        end)

        local doc = readerui.document
        local file = doc.file
        local name = sync_manager:_getAnnotationFilename(file)
        local A = hl(doc, 21, "A_existing", "2026-01-01 10:00:00")
        local R = hl(doc, 23, "R_from_other_device", "2026-01-02 10:00:00")

        local fm_ui = { menu = { registerToMainMenu = function() end } }
        local fm_plugin = AnnotationSyncPlugin:new({
          ui = fm_ui,
          plugin_id = plugin_instance.plugin_id,
          path = "plugins/AnnotationSync.koplugin",
        })
        fm_plugin:init()

        local ds = DocSettings:open(file)
        ds:save("annotations", { A })
        ds:flush()
        readerui.annotation.annotations = copy({ A })
        readerui.annotation:updatePageNumbers(true)
        util.writeToFile(encode({ A }), sync_manager:getSyncCachePath(file))
        remote_store[name] = encode({ A, R })

        NetworkMgr.isOnline = function()
          return false
        end

        sync_manager:addToChangedDocumentsFile(file)
        assert.is_false(sync_manager:dispatchNextSync())

        plugin_instance:init()

        local H = hl(doc, 25, "H_added_offline")
        readerui.annotation:addItem(H)
        plugin_instance:onAnnotationsModified({ H })

        NetworkMgr.isOnline = function()
          return true
        end

        fork_like()
        sync_manager:dispatchNextSync()

        assert.are.equal(3, #readerui.annotation.annotations)
        assert.are.equal(
          "A_existing, H_added_offline, R_from_other_device",
          texts(readerui.annotation.annotations)
        )
        assert.are.equal(
          "A_existing, H_added_offline, R_from_other_device",
          texts(DocSettings:open(file):readTable("annotations"))
        )
        local remote_after = json.decode(remote_store[name])
        assert.are.equal(3, #remote_after)
        assert.are.equal(
          "A_existing, H_added_offline, R_from_other_device",
          texts(remote_after)
        )
        assert.is_false(is_pending(file))
      end
    )

    it(
      "foreground/background sync of open book flushes to disk so disk has remote additions without manual save",
      function()
        local doc = readerui.document
        local file = doc.file
        local name = sync_manager:_getAnnotationFilename(file)
        local A = hl(doc, 27, "A_flush", "2026-01-01 10:00:00")
        local R = hl(doc, 29, "R_flush_remote", "2026-01-02 10:00:00")

        local ds = DocSettings:open(file)
        ds:save("annotations", { A })
        ds:flush()
        readerui.annotation.annotations = copy({ A })
        readerui.annotation:updatePageNumbers(true)
        util.writeToFile(encode({ A }), sync_manager:getSyncCachePath(file))
        remote_store[name] = encode({ A, R })

        fork_like()
        sync_manager:addToChangedDocumentsFile(file)

        -- Without calling readerui:saveSettings() or readerui:onClose(),
        -- a fresh DocSettings:open reads directly from disk.
        -- Flushing in applySyncedAnnotations ensures R is already on disk.
        local fresh_ds = DocSettings:open(file)
        local disk_anns = fresh_ds:readTable("annotations")
        assert.are.equal(2, #disk_anns)
        local disk_texts = { disk_anns[1].text, disk_anns[2].text }
        table.sort(disk_texts)
        assert.are.same({ "A_flush", "R_flush_remote" }, disk_texts)

        -- .sync cache is also promoted
        local cached = utils.read_json(sync_manager:getSyncCachePath(file))
        assert.are.equal(2, #cached)
      end
    )

    it(
      "skips apply and cleans pending when book was deleted during background job",
      function()
        local doc, name = new_doc("deleted_during_job")
        local L = mk(1, "L_del", "2026-01-01 10:00:00")
        local R = mk(2, "R_del", "2026-01-02 10:00:00")

        local ds = DocSettings:open(doc)
        ds:save("annotations", { L })
        ds:flush()
        remote_store[name] = encode({ L, R })

        local lfs = require("libs/libkoreader-lfs")
        local sdr_dir = DocSettings:open(doc).candidates[1].dir

        fork_like(function()
          -- Simulate user deleting book and its sidecar directory while child runs
          os.remove(doc)
          os.execute("rm -rf " .. sdr_dir)
        end)

        sync_manager:addToChangedDocumentsFile(doc)

        -- .sdr directory must not have been recreated
        assert.is_nil(lfs.attributes(sdr_dir, "mode"))

        -- Document is pruned from changed documents
        assert.is_false(is_pending(doc))
      end
    )

    it(
      "child result carries only status and tmp location without annotation text, preserving tmp files for callback",
      function()
        local doc, name = new_doc("child_result_shape")
        local H = mk(1, "H_child_shape")
        local ds = DocSettings:open(doc)
        ds:save("annotations", { H })
        ds:flush()

        local during_snapshot_exists = false
        local during_uploaded_exists = false
        fork_like(function()
          if last_child_res and last_child_res.json_path then
            during_snapshot_exists =
              util.fileExists(last_child_res.json_path .. ".snapshot")
            during_uploaded_exists =
              util.fileExists(last_child_res.json_path .. ".uploaded")
          end
        end)

        sync_manager:addToChangedDocumentsFile(doc)

        assert.is_table(last_child_res)
        assert.are.equal(doc, last_child_res.file)
        assert.is_not_nil(last_child_res.json_path)
        assert.is_true(last_child_res.success)
        assert.is_true(last_child_res.uploaded)
        assert.is_nil(last_child_res.snapshot_json)
        assert.is_nil(last_child_res.uploaded_json)

        assert.is_true(during_snapshot_exists)
        assert.is_true(during_uploaded_exists)

        assert.is_false(
          util.fileExists(last_child_res.json_path .. ".snapshot")
        )
        assert.is_false(
          util.fileExists(last_child_res.json_path .. ".uploaded")
        )
      end
    )

    it(
      "cleans all child tmp files after callback when sync uploads changes",
      function()
        local doc, name = new_doc("cleanup_upload")
        local H = mk(1, "H_upload")
        local ds = DocSettings:open(doc)
        ds:save("annotations", { H })
        ds:flush()

        local json_path
        fork_like(function()
          json_path = last_child_res.json_path
        end)
        sync_manager:addToChangedDocumentsFile(doc)

        assert.is_string(json_path)
        assert.is_false(util.fileExists(json_path .. ".snapshot"))
        assert.is_false(util.fileExists(json_path .. ".uploaded"))
      end
    )

    it(
      "cleans all child tmp files after callback when sync has nothing to upload",
      function()
        local doc, name = new_doc("cleanup_noop")

        local json_path
        fork_like(function()
          json_path = last_child_res.json_path
        end)
        sync_manager:addToChangedDocumentsFile(doc)

        assert.is_string(json_path)
        assert.is_false(util.fileExists(json_path .. ".snapshot"))
        assert.is_false(util.fileExists(json_path .. ".uploaded"))
      end
    )

    it("cleans all child tmp files after callback when sync fails", function()
      local doc, name = new_doc("cleanup_failed")
      local H = mk(1, "H_fail")
      local ds = DocSettings:open(doc)
      ds:save("annotations", { H })
      ds:flush()

      SyncService.sync = function(server, path, sync_cb, is_silent, finish_cb)
        if finish_cb then
          finish_cb(false)
        end
      end

      local json_path
      fork_like(function()
        json_path = last_child_res.json_path
      end)
      sync_manager:addToChangedDocumentsFile(doc)

      assert.is_string(json_path)
      assert.is_false(util.fileExists(json_path .. ".snapshot"))
      assert.is_false(util.fileExists(json_path .. ".uploaded"))
    end)

    it(
      "cleans all child tmp files after callback when book is deleted during job",
      function()
        local doc, name = new_doc("cleanup_deleted_book")
        local H = mk(1, "H_del_clean")
        local ds = DocSettings:open(doc)
        ds:save("annotations", { H })
        ds:flush()

        local json_path
        fork_like(function()
          json_path = last_child_res.json_path
          os.remove(doc)
          local sdr_dir = DocSettings:open(doc).candidates[1].dir
          os.execute("rm -rf " .. sdr_dir)
        end)
        sync_manager:addToChangedDocumentsFile(doc)

        assert.is_string(json_path)
        assert.is_false(util.fileExists(json_path .. ".snapshot"))
        assert.is_false(util.fileExists(json_path .. ".uploaded"))
      end
    )

    it("logs the error when the background sync throws", function()
      local doc, name = new_doc("sync_throws")
      local H = mk(1, "H_throws")
      local ds = DocSettings:open(doc)
      ds:save("annotations", { H })
      ds:flush()

      local logger = require("logger")
      local old_err = logger.err
      local logged_errors = {}
      logger.err = function(...)
        local args = { ... }
        local parts = {}
        for i = 1, select("#", ...) do
          table.insert(parts, tostring(args[i]))
        end
        table.insert(logged_errors, table.concat(parts, " "))
      end
      finally(function()
        logger.err = old_err
      end)

      SyncService.sync = function()
        error("simulated sync failure")
      end

      fork_like()
      sync_manager:addToChangedDocumentsFile(doc)

      assert.is_table(last_child_res)
      assert.is_false(last_child_res.success)

      local found_log = false
      for _, err_msg in ipairs(logged_errors) do
        if
          err_msg:find(doc, 1, true)
          and err_msg:find("simulated sync failure", 1, true)
        then
          found_log = true
          break
        end
      end
      assert.is_true(found_log)
      assert.is_true(is_pending(doc))
    end)

    it(
      "re-forks background sync after callback when book is edited during an in-flight job",
      function()
        local file, name = new_doc("doc_retrigger_edited")
        local old_file = readerui.document.file
        finally(function()
          readerui.document.file = old_file
          os.remove(file)
        end)

        local K = mk(1, "K_keep", "2026-01-01 10:00:00")
        util.writeToFile(encode({ K }), sync_manager:getSyncCachePath(file))
        remote_store[name] = encode({ K })
        readerui.document.file = file
        readerui.annotation.annotations = copy({ K })

        local jobs_dispatched = 0
        local during_triggered = false
        local first_callback_started = false
        local second_job_dispatched_after_first_callback = false

        BackgroundJobs.insertKeyed = function(job)
          jobs_dispatched = jobs_dispatched + 1
          if jobs_dispatched == 2 then
            second_job_dispatched_after_first_callback = first_callback_started
          end
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          last_child_res = res
          if not during_triggered then
            during_triggered = true
            local H = mk(2, "H_during", "2026-01-01 12:00:00")
            readerui.annotation:addItem(H)
            plugin_instance:onAnnotationsModified({ H })
            assert.is_equal(1, jobs_dispatched)
          end
          first_callback_started = true
          job.result = res
          job.callback(job)
          return true
        end

        sync_manager:addToChangedDocumentsFile(file)

        assert.is_equal(1, jobs_dispatched)
        assert.is_true(is_pending(file))

        -- After cooldown expires, dispatchNextSync dispatches job 2
        sync_manager.last_sync_time[file].time = os.time() - 300
        sync_manager:dispatchNextSync()

        assert.is_equal(2, jobs_dispatched)
        assert.is_true(second_job_dispatched_after_first_callback)
        assert.is_false(is_pending(file))
      end
    )

    it(
      "does not re-fork background sync if book was not edited during an in-flight job",
      function()
        local file, name = new_doc("doc_retrigger_not_edited")
        local old_file = readerui.document.file
        finally(function()
          readerui.document.file = old_file
          os.remove(file)
        end)

        local K = mk(1, "K_keep", "2026-01-01 10:00:00")
        util.writeToFile(encode({ K }), sync_manager:getSyncCachePath(file))
        remote_store[name] = encode({ K })
        readerui.document.file = file
        readerui.annotation.annotations = copy({ K })

        local jobs_dispatched = 0
        local during_triggered = false

        BackgroundJobs.insertKeyed = function(job)
          jobs_dispatched = jobs_dispatched + 1
          local res = false
          local ok, ret = pcall(job.action)
          if ok then
            res = ret
          end
          last_child_res = res
          if not during_triggered then
            during_triggered = true
          end
          job.result = res
          job.callback(job)
          return true
        end

        sync_manager:addToChangedDocumentsFile(file)

        assert.is_equal(1, jobs_dispatched)
        assert.is_false(is_pending(file))
      end
    )

    it(
      "returns sync cache path in fallback directory when preferred sidecar dir is not writable",
      function()
        local DocSettings = require("docsettings")
        local doc = new_doc("sync_cache_readonly_fallback")
        local preferred_sdr = DocSettings:open(doc).candidates[1].dir
        local orig_isDirRW = util.isDirRW
        local fallback_cand
        finally(function()
          util.isDirRW = orig_isDirRW
          os.remove(doc)
          DocSettings.removeSidecarDir(preferred_sdr)
          if fallback_cand then
            DocSettings.removeSidecarDir(fallback_cand.dir)
          end
        end)

        assert.are.equal(
          preferred_sdr
            .. "/"
            .. sync_manager:_getAnnotationFilename(doc)
            .. ".sync",
          sync_manager:getSyncCachePath(doc)
        )

        util.isDirRW = function(dir, create)
          if dir == preferred_sdr then
            return false
          end
          return orig_isDirRW(dir, create)
        end

        fallback_cand = DocSettings:getCustomLocationCandidate(doc)
        assert.is_table(fallback_cand)
        assert.are_not.equal(preferred_sdr, fallback_cand.dir)
        assert.are.equal(
          fallback_cand.dir
            .. "/"
            .. sync_manager:_getAnnotationFilename(doc)
            .. ".sync",
          sync_manager:getSyncCachePath(doc)
        )
      end
    )

    describe("a book with no annotations while the cloud has some", function()
      local ConfirmBox, Notification
      local A, B, C, D_tomb
      local boxes, toasts, old_notify, old_use_filename

      -- A closed book that synced A and B, then lost them (e.g. a Reset),
      -- while another device added C. D was trashed before.
      local function emptied_book(tag)
        local doc, name = new_doc(tag)
        util.writeToFile(
          encode({ A, B, D_tomb }),
          sync_manager:getSyncCachePath(doc)
        )
        remote_store[name] = encode({ A, B, C, D_tomb })
        return doc, name
      end

      local function book(doc)
        return texts(DocSettings:open(doc):readTable("annotations"))
      end

      local function base(file)
        return texts(utils.read_json(sync_manager:getSyncCachePath(file)))
      end

      local function cloud(name)
        return texts(json.decode(remote_store[name]))
      end

      -- The box names the book and the number of annotations on the cloud.
      local function assert_asks(box, file, n)
        assert.truthy(box.text:find(basename(file), 1, true))
        assert.truthy(box.text:find("%f[%w]" .. n .. "%f[%W]"))
      end

      -- Taps the button labelled label.
      local function tap(box, label)
        for _, row in ipairs(box[1][1][1][1][3].buttons) do
          for _, button in ipairs(row) do
            if button.text == label then
              return button.callback()
            end
          end
        end
        error("no button " .. label)
      end

      -- Counts the jobs started from now on.
      local function count_jobs()
        local n = 0
        local insert = BackgroundJobs.insertKeyed
        BackgroundJobs.insertKeyed = function(job)
          n = n + 1
          return insert(job)
        end
        return function()
          return n
        end
      end

      before_each(function()
        ConfirmBox = require("ui/widget/confirmbox")
        Notification = require("ui/widget/notification")
        -- Every copy of juliet.epub has the same partial MD5: name the cloud
        -- files after the books.
        old_use_filename = plugin_instance.settings.use_filename
        plugin_instance.settings.use_filename = true
        A = mk(1, "A")
        B = mk(2, "B")
        C = mk(3, "C", "2026-01-02 10:00:00")
        D_tomb = mk(4, "D")
        D_tomb.deleted = true
        D_tomb.datetime_updated = "2026-01-02 10:00:00"
        boxes, toasts = {}, {}
        -- Show the boxes for real; the outer after_each restores show.
        local show = UIManager.show
        UIManager.show = function(self, w, ...)
          if getmetatable(w) == ConfirmBox then
            table.insert(boxes, w)
            return old_show(self, w, ...)
          end
          return show(self, w, ...)
        end
        old_notify = Notification.notify
        Notification.notify = function(_, text)
          table.insert(toasts, text)
        end
        fork_like()
      end)

      after_each(function()
        -- A failed test can leave its box up.
        for _, box in ipairs(boxes) do
          if UIManager:isWindowWidget(box) then
            UIManager:close(box)
          end
        end
        Notification.notify = old_notify
        plugin_instance.settings.use_filename = old_use_filename
      end)

      it(
        "an automatic sync asks before changing anything, and Restore restores them",
        function()
          local doc, name = emptied_book("asks_on_auto_sync")

          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)
          assert.are.equal("", book(doc))
          assert.are.equal("A, B, D(DELETED)", base(doc))
          assert.is_true(is_pending(doc))

          tap(boxes[1], "Restore")

          assert.are.equal("A, B, C", book(doc))
          assert.are.equal("A, B, C, D(DELETED)", base(doc))
          assert.are.equal("A, B, C, D(DELETED)", cloud(name))
          assert.is_false(is_pending(doc))
          assert.are.equal(1, #boxes)
          assert.are.same({}, toasts)
        end
      )

      it(
        "Sync all pending books asks the same, and dismissing the box restores them",
        function()
          plugin_instance.settings.network_auto_sync = false
          local doc = emptied_book("asks_on_sync_all")
          sync_manager:addToChangedDocumentsFile(doc)

          sync_manager:syncAllChangedDocuments()
          sync_manager:dispatchNextSync()

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)
          assert.are.equal("", book(doc))

          boxes[1]:onExit()

          assert.are.equal("A, B, C", book(doc))
          assert.are.equal("A, B, C, D(DELETED)", base(doc))
          assert.is_false(is_pending(doc))
        end
      )

      it(
        "Sync in the pending books list asks the same, and Move to trash trashes them everywhere",
        function()
          local doc, name = emptied_book("asks_on_sync_now")
          local jobs = count_jobs()

          sync_manager:syncNow(doc)
          sync_manager:dispatchNextSync()

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)
          assert.are.equal("", book(doc))
          assert.are.equal("A, B, D(DELETED)", base(doc))
          assert.are.same(
            { "Syncing asks_on_sync_now.epub in the background" },
            toasts
          )

          tap(boxes[1], "Move to trash")

          -- One more job uploads the tombstones.
          assert.are.equal(2, jobs())
          assert.are.equal(1, #boxes)
          assert.are.equal("", book(doc))
          local trashed = "A(DELETED), B(DELETED), C(DELETED), D(DELETED)"
          assert.are.equal(trashed, cloud(name))
          assert.are.equal(trashed, base(doc))
          assert.are.equal(
            trashed,
            texts(sync_manager:getDeletedAnnotations({ file = doc }))
          )
          assert.is_false(is_pending(doc))
          assert.are.same({
            "Syncing asks_on_sync_now.epub in the background",
            "Synced: asks_on_sync_now.epub",
          }, toasts)

          -- The book stays empty and doesn't ask again.
          sync_manager.last_sync_time[doc] = nil
          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(1, #boxes)
          assert.are.equal("", book(doc))
        end
      )

      it(
        "a tap during an auto sync is answered when Move to trash succeeds",
        function()
          local doc, name = emptied_book("tap_during_sync_success")
          local tapped = false
          fork_like(function()
            if tapped then
              return
            end
            tapped = true
            sync_manager:syncNow(doc)
            sync_manager:dispatchNextSync()
          end)

          local jobs = count_jobs()
          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)

          tap(boxes[1], "Move to trash")

          -- Exactly 2 jobs total (the first sync + the trash sync)
          assert.are.equal(2, jobs())
          assert.are.equal(1, #boxes)
          assert.is_false(is_pending(doc))
          assert.are.same({ "Current book is being synchronized" }, toasts)
        end
      )

      it(
        "a tap during an auto sync gets a message box and stops retrying if Move to trash fails",
        function()
          local doc, name = emptied_book("tap_during_sync_fail")
          local msg_boxes = {}
          local old_show_msg = utils.show_msg
          finally(function()
            utils.show_msg = old_show_msg
          end)
          utils.show_msg = function(text)
            table.insert(msg_boxes, text)
          end

          local jobs_started = 0
          BackgroundJobs.insertKeyed = function(job)
            jobs_started = jobs_started + 1
            if jobs_started == 1 then
              -- First sync succeeds, user taps syncNow during it
              local res = job.action()
              sync_manager:syncNow(doc)
              sync_manager:dispatchNextSync()
              job.result = res
              job.callback(job)
            elseif jobs_started == 2 then
              -- Second sync (Move to trash) fails
              job.result = { file = doc, success = false }
              job.callback(job)
            else
              -- Any further job
              local res = job.action()
              job.result = res
              job.callback(job)
            end
            return true
          end

          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)

          tap(boxes[1], "Move to trash")

          -- Exactly 2 jobs total (the first sync + the failing trash sync)
          assert.are.equal(2, jobs_started)
          assert.are.equal(1, #boxes)
          assert.are.same({}, msg_boxes)
        end
      )

      it(
        "Move to trash trashes what it counted, even if edited meanwhile, and keeps an annotation added meanwhile",
        function()
          local doc, name = emptied_book("cloud_changed_meanwhile")
          local C_edited = copy(C)
          C_edited.datetime_updated = "2026-05-01 10:00:00"
          local E = mk(5, "E", "2026-05-01 10:00:00")

          sync_manager:syncNow(doc)
          sync_manager:dispatchNextSync()
          -- Another device edits C and adds E while the box is up.
          remote_store[name] = encode({ A, B, C_edited, D_tomb, E })
          tap(boxes[1], "Move to trash")

          assert.are.equal(1, #boxes)
          assert.are.equal("E", book(doc))
          assert.are.equal(
            "A(DELETED), B(DELETED), C(DELETED), D(DELETED), E",
            cloud(name)
          )
          assert.is_false(is_pending(doc))
        end
      )

      it(
        "Sync current book now after deleting its last highlight, then Move to trash, trashes it everywhere",
        function()
          plugin_instance.settings.network_auto_sync = false
          local doc = readerui.document
          local file = doc.file
          local name = sync_manager:_getAnnotationFilename(file)
          local X = hl(doc, 3, "X_last", "2026-01-01 10:00:00")
          util.writeToFile(encode({ X }), sync_manager:getSyncCachePath(file))
          remote_store[name] = encode({ X })
          readerui.annotation.annotations = copy({ X })
          local x = remove_item(readerui.annotation.annotations, "X_last")
          plugin_instance:onAnnotationsModified({ x })

          plugin_instance:manualSync()
          sync_manager:dispatchNextSync()

          assert.are.equal(1, #boxes)
          assert.are.same({}, readerui.annotation.annotations)

          tap(boxes[1], "Move to trash")

          assert.are.same({}, readerui.annotation.annotations)
          assert.are.equal("X_last(DELETED)", cloud(name))
          assert.are.equal("X_last(DELETED)", base(file))
          assert.is_false(is_pending(file))
        end
      )

      it(
        "a book emptied while its sync runs: with auto sync off, Restore removes it from pending",
        function()
          plugin_instance.settings.network_auto_sync = false
          local doc, name = emptied_book("emptied_during_sync_off")
          local ds = DocSettings:open(doc)
          ds:save("annotations", { A, B })
          ds:flush()
          local emptied = false
          fork_like(function()
            if emptied then
              return
            end
            emptied = true
            local during = DocSettings:open(doc)
            during:save("annotations", {})
            during:flush()
          end)

          sync_manager:addToChangedDocumentsFile(doc)
          sync_manager:syncAllChangedDocuments()
          sync_manager:dispatchNextSync()
          sync_manager:dispatchNextSync()

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)
          assert.are.equal("", book(doc))

          tap(boxes[1], "Restore")

          assert.are.equal(1, #boxes)
          assert.are.equal("A, B, C", book(doc))
          assert.are.equal("A, B, C, D(DELETED)", cloud(name))
          assert.is_false(is_pending(doc))
        end
      )

      it(
        "a book emptied while its sync runs: with auto sync on, Restore runs no second sync job",
        function()
          plugin_instance.settings.network_auto_sync = true
          local doc, name = emptied_book("emptied_during_sync_on")
          local ds = DocSettings:open(doc)
          ds:save("annotations", { A, B })
          ds:flush()
          local emptied = false
          fork_like(function()
            if emptied then
              return
            end
            emptied = true
            local during = DocSettings:open(doc)
            during:save("annotations", {})
            during:flush()
          end)

          local jobs = count_jobs()
          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(1, #boxes)
          assert_asks(boxes[1], doc, 3)
          assert.are.equal("", book(doc))

          tap(boxes[1], "Restore")

          assert.are.equal(1, #boxes)
          assert.are.equal("A, B, C", book(doc))
          assert.are.equal("A, B, C, D(DELETED)", cloud(name))
          assert.is_false(is_pending(doc))
          assert.are.equal(1, jobs())
        end
      )

      it(
        "a book never synced on this device restores without asking",
        function()
          local doc, name = new_doc("never_synced_here")
          remote_store[name] = encode({ A, B })

          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(0, #boxes)
          assert.are.equal("A, B", book(doc))
          assert.are.equal("A, B", base(doc))
          assert.is_false(is_pending(doc))
        end
      )

      it(
        "a book that synced only tombstones here restores without asking",
        function()
          local doc, name = new_doc("only_tombstones_here")
          local A_tomb = copy(A)
          A_tomb.deleted = true
          A_tomb.datetime_updated = "2026-01-02 10:00:00"
          local A_restored = copy(A)
          A_restored.datetime_updated = "2026-01-03 10:00:00"
          util.writeToFile(
            encode({ A_tomb }),
            sync_manager:getSyncCachePath(doc)
          )
          remote_store[name] = encode({ A_restored })

          sync_manager:addToChangedDocumentsFile(doc)

          assert.are.equal(0, #boxes)
          assert.are.equal("A", book(doc))
        end
      )

      it("other books wait until the box is answered", function()
        local doc = emptied_book("waits_first")
        local other, other_name = new_doc("waits_second")
        local ds = DocSettings:open(other)
        ds:save("annotations", { A })
        ds:flush()
        local jobs = count_jobs()

        sync_manager:addToChangedDocumentsFile(doc)
        sync_manager:addToChangedDocumentsFile(other)

        assert.are.equal(1, #boxes)
        assert.are.equal(1, jobs())
        assert.is_true(is_pending(other))

        tap(boxes[1], "Restore")
        sync_manager:dispatchNextSync()

        assert.are.equal(2, jobs())
        assert.is_false(is_pending(other))
        assert.are.equal("A", cloud(other_name))
      end)

      it("the Synced notification shows once, after the answer", function()
        local doc = emptied_book("synced_after_answer")

        sync_manager:syncNow(doc)
        sync_manager:dispatchNextSync()

        assert.are.equal(1, #boxes)
        assert.are.same(
          { "Syncing synced_after_answer.epub in the background" },
          toasts
        )

        tap(boxes[1], "Restore")

        assert.are.same({
          "Syncing synced_after_answer.epub in the background",
          "Synced: synced_after_answer.epub",
        }, toasts)
      end)
    end)

    it(
      "skips non-table and invalid entries in .sync base when checking ask prompt",
      function()
        local doc = new_doc("corrupt_sync_base_ask")
        local cache_path = sync_manager:getSyncCachePath(doc)
        finally(function()
          os.remove(cache_path)
          DocSettings:open(doc):purge()
          os.remove(doc)
        end)

        util.writeToFile(
          encode({ 123, { text = "missing page and pos0" } }),
          cache_path
        )
        assert.is_nil(
          sync_manager:_applyBackgroundSync(
            doc,
            encode({}),
            encode({ mk(1, "Cloud") }),
            true
          )
        )

        local ds = DocSettings:open(doc)
        ds:save("annotations", {})
        ds:flush()
        util.writeToFile(
          encode({ 123, { text = "invalid" }, mk(1, "ValidBase") }),
          cache_path
        )
        assert.are.equal(
          1,
          sync_manager:_applyBackgroundSync(
            doc,
            encode({}),
            encode({ mk(1, "Cloud") }),
            true
          )
        )
      end
    )
  end)

  describe("Manual Sync, Sync now and Sync All", function()
    local restore_jobs, old_sync_annotations, old_use_filename
    local old_notify, old_show_msg
    -- synced: the books each job synced. during[name] runs
    -- once inside the book's job, failing[name] fails its jobs.
    local synced, failing, during
    -- toasts and boxes: the texts of the notifications and message boxes.
    local toasts, boxes

    local function new_doc(tag)
      local doc = test_data_dir .. "/" .. tag .. ".epub"
      require("ffi/util").copyFile("spec/front/unit/data/juliet.epub", doc)
      return doc
    end

    local function is_pending(file)
      local _, docs = sync_manager:getPendingChangedDocuments()
      return not not util.arrayContains(docs, file)
    end

    before_each(function()
      restore_jobs = test_utils.run_jobs_inline()
      plugin_instance.settings.network_auto_sync = false
      old_use_filename = plugin_instance.settings.use_filename
      plugin_instance.settings.use_filename = true
      synced, failing, during = {}, {}, {}
      old_sync_annotations = remote.sync_annotations
      remote.sync_annotations = function(
        widget,
        json_path,
        on_complete,
        cached_path
      )
        local name = json_path:match("([^/]+)%.json$")
        table.insert(synced, name)
        local fn = during[name]
        during[name] = nil
        if fn then
          fn()
        end
        if failing[name] then
          return on_complete(false)
        end
        return old_sync_annotations(widget, json_path, on_complete, cached_path)
      end
      toasts, boxes = {}, {}
      local Notification = require("ui/widget/notification")
      old_notify = Notification.notify
      Notification.notify = function(_, text)
        table.insert(toasts, text)
      end
      old_show_msg = utils.show_msg
      utils.show_msg = function(text)
        table.insert(boxes, text)
      end
    end)

    after_each(function()
      restore_jobs()
      remote.sync_annotations = old_sync_annotations
      plugin_instance.settings.use_filename = old_use_filename
      require("ui/widget/notification").notify = old_notify
      utils.show_msg = old_show_msg
    end)

    it(
      "Manual Sync queues the book and syncs only it, with auto sync off",
      function()
        local juliet = readerui.document.file
        local a = new_doc("a")
        sync_manager:addToChangedDocumentsFile(a)
        local queued
        during["juliet.epub"] = function()
          queued = is_pending(juliet)
        end

        plugin_instance:manualSync()
        sync_manager:dispatchNextSync()

        assert.is_true(queued)
        assert.are.same({ "juliet.epub" }, synced)
        assert.is_false(is_pending(juliet))
        assert.is_true(is_pending(a))
      end
    )

    it(
      "Sync All syncs every pending book once and goes on after a failure",
      function()
        local a = new_doc("a")
        local b = new_doc("b")
        sync_manager:addToChangedDocumentsFile(a)
        sync_manager:addToChangedDocumentsFile(b)
        failing["a.epub"] = true

        sync_manager:syncAllChangedDocuments()
        while sync_manager:dispatchNextSync() do
        end

        assert.are.same({ "a.epub", "b.epub" }, synced)
        assert.is_true(is_pending(a))
        assert.is_false(is_pending(b))
      end
    )

    it("Manual Sync goes before the books Sync All requested", function()
      sync_manager:addToChangedDocumentsFile(new_doc("a"))
      sync_manager:addToChangedDocumentsFile(new_doc("b"))
      sync_manager:addToChangedDocumentsFile(readerui.document.file)
      during["a.epub"] = function()
        plugin_instance:manualSync()
        -- Another Sync All doesn't take the manual request's place.
        sync_manager:syncAllChangedDocuments()
      end

      sync_manager:syncAllChangedDocuments()
      while sync_manager:dispatchNextSync() do
      end

      assert.are.same({ "a.epub", "juliet.epub", "b.epub" }, synced)
    end)

    it("a request ends when its book leaves the queue", function()
      local juliet = readerui.document.file
      -- A second tap while the book syncs; the job leaves the book synced.
      during["juliet.epub"] = function()
        plugin_instance:manualSync()
      end
      plugin_instance:manualSync()
      sync_manager:dispatchNextSync()
      assert.are.same({ "juliet.epub" }, synced)
      assert.is_false(is_pending(juliet))

      -- Edited later, the book waits: auto sync is off and nobody asked.
      sync_manager:addToChangedDocumentsFile(juliet)

      assert.are.same({ "juliet.epub" }, synced)
      assert.is_true(is_pending(juliet))
    end)

    it("a tap during a failing sync is ignored while running", function()
      local juliet = readerui.document.file
      sync_manager:addToChangedDocumentsFile(new_doc("a"))
      failing["juliet.epub"] = true
      during["juliet.epub"] = function()
        plugin_instance:manualSync()
      end

      plugin_instance:manualSync()
      sync_manager:dispatchNextSync()

      assert.are.same({ "juliet.epub" }, synced)
      assert.is_true(is_pending(juliet))
    end)

    it(
      "a crashed job counts as a failure and the next requested book runs",
      function()
        local a = new_doc("a")
        local b = new_doc("b")
        sync_manager:addToChangedDocumentsFile(a)
        sync_manager:addToChangedDocumentsFile(b)
        local old_write = sync_manager._writeAnnotationsJSON
        finally(function()
          sync_manager._writeAnnotationsJSON = old_write
        end)
        sync_manager._writeAnnotationsJSON = function(self, doc)
          if (type(doc) == "table" and doc.file or doc) == a then
            error("crash")
          end
          return old_write(self, doc)
        end

        sync_manager:syncAllChangedDocuments()
        while sync_manager:dispatchNextSync() do
        end

        assert.are.same({ "b.epub" }, synced)
        assert.is_true(is_pending(a))
        assert.is_false(is_pending(b))
      end
    )

    it(
      "Manual Sync shows a notification at the tap and when the book is synced",
      function()
        plugin_instance:manualSync()
        sync_manager:dispatchNextSync()

        assert.are.same({ "juliet.epub" }, synced)
        assert.are.same(
          { "Syncing juliet.epub in the background", "Synced: juliet.epub" },
          toasts
        )
        assert.are.same({}, boxes)
      end
    )

    it("a failed Manual Sync shows a message box", function()
      failing["juliet.epub"] = true

      plugin_instance:manualSync()
      sync_manager:dispatchNextSync()

      assert.are.same({ "juliet.epub" }, synced)
      assert.are.same({ "Syncing juliet.epub in the background" }, toasts)
      assert.are.same({ "Failed to sync juliet.epub." }, boxes)
    end)

    it(
      "Sync All shows one notification at the tap and nothing per book",
      function()
        local a = new_doc("a")
        sync_manager:addToChangedDocumentsFile(a)
        sync_manager:addToChangedDocumentsFile(new_doc("b"))
        failing["a.epub"] = true

        sync_manager:syncAllChangedDocuments()
        while sync_manager:dispatchNextSync() do
        end

        assert.are.same({ "a.epub", "b.epub" }, synced)
        assert.are.same(
          { "Syncing 2 books one by one in the background" },
          toasts
        )
        assert.are.same({}, boxes)

        -- The failed book is still pending.
        failing["a.epub"] = nil
        toasts = {}
        sync_manager:syncAllChangedDocuments()
        while sync_manager:dispatchNextSync() do
        end

        assert.are.same({ "a.epub", "b.epub", "a.epub" }, synced)
        assert.are.same({ "Syncing 1 book in the background" }, toasts)
        assert.is_false(is_pending(a))
      end
    )

    it(
      "a Manual Sync tapped while the book's auto sync runs is ignored while running",
      function()
        plugin_instance.settings.network_auto_sync = true
        during["juliet.epub"] = function()
          plugin_instance:manualSync()
        end

        sync_manager:addToChangedDocumentsFile(readerui.document.file)
        sync_manager:dispatchNextSync()

        assert.are.same({ "juliet.epub" }, synced)
        assert.are.same({ "Current book is being synchronized" }, toasts)
      end
    )

    it(
      "if the book changed during that sync, mid-flight tap is ignored",
      function()
        plugin_instance.settings.network_auto_sync = true
        local doc = readerui.document
        during["juliet.epub"] = function()
          table.insert(readerui.annotation.annotations, {
            page = doc:getPageXPointer(5),
            pos0 = doc:getPageXPointer(5),
            pos1 = doc:getPageXPointer(6),
            text = "added during the sync",
            datetime = "2026-01-01 10:00:00",
            drawer = "lighten",
            color = "yellow",
          })
          plugin_instance:manualSync()
        end

        sync_manager:addToChangedDocumentsFile(doc.file)
        sync_manager:dispatchNextSync()

        assert.are.same({ "juliet.epub" }, synced)
        assert.are.same({ "Current book is being synchronized" }, toasts)
      end
    )

    it(
      "a tap during a failing sync gets one message box, mid-flight tap is ignored",
      function()
        failing["juliet.epub"] = true
        during["juliet.epub"] = function()
          plugin_instance:manualSync()
        end

        plugin_instance:manualSync()
        sync_manager:dispatchNextSync()

        assert.are.same({ "juliet.epub" }, synced)
        assert.are.same({
          "Syncing juliet.epub in the background",
          "Current book is being synchronized",
        }, toasts)
        assert.are.same({ "Failed to sync juliet.epub." }, boxes)
      end
    )

    it(
      "a Sync All tapped during a Manual Sync leaves it its notification",
      function()
        local doc = readerui.document
        during["juliet.epub"] = function()
          table.insert(readerui.annotation.annotations, {
            page = doc:getPageXPointer(5),
            pos0 = doc:getPageXPointer(5),
            pos1 = doc:getPageXPointer(6),
            text = "added during the sync",
            datetime = "2026-01-01 10:00:00",
            drawer = "lighten",
            color = "yellow",
          })
          sync_manager:syncAllChangedDocuments()
          sync_manager:dispatchNextSync()
        end

        plugin_instance:manualSync()
        sync_manager:dispatchNextSync()

        assert.are.same({ "juliet.epub" }, synced)
        assert.are.same({
          "Syncing juliet.epub in the background",
          "Syncing 1 book in the background",
          "Synced: juliet.epub",
        }, toasts)
      end
    )

    it(
      "a tap withdrawn while its sync waits for the network gets no notification",
      function()
        local NetworkMgr = require("ui/network/manager")
        local old_isOnline = NetworkMgr.isOnline
        finally(function()
          NetworkMgr.isOnline = old_isOnline
        end)
        local juliet = readerui.document.file
        plugin_instance.settings.network_auto_sync = true
        NetworkMgr.isOnline = function()
          return false
        end

        -- Offline: the tap waits for the network.
        plugin_instance:manualSync()
        -- The user takes juliet off the list, then edits it again.
        sync_manager:removeFromChangedDocumentsFileByPath(juliet)
        sync_manager:addToChangedDocumentsFile(juliet)

        NetworkMgr.isOnline = function()
          return true
        end
        local NetworkListener = require("ui/network/networklistener")
        NetworkListener:onNetworkOnline()
        fastforward_ui_events()
        sync_manager:dispatchNextSync()

        assert.are.same({ "juliet.epub" }, synced)
        assert.are.same({ "Syncing juliet.epub in the background" }, toasts)
        assert.are.same({}, boxes)
      end
    )

    -- Makes util.partialMD5 fail for one book, as it does for a book that
    -- can't be opened. Call the returned function from the test's finally.
    local function unreadable(file)
      local old_partialMD5 = util.partialMD5
      util.partialMD5 = function(path)
        if path == file then
          return nil
        end
        return old_partialMD5(path)
      end
      return function()
        util.partialMD5 = old_partialMD5
      end
    end

    it("a tap on a book that can't be read skips it and says so", function()
      local juliet = readerui.document.file
      plugin_instance.settings.use_filename = false
      finally(unreadable(juliet))

      plugin_instance:manualSync()
      sync_manager:dispatchNextSync()

      assert.are.same({}, synced)
      assert.is_true(is_pending(juliet))
      assert.are.same({ "Syncing juliet.epub in the background" }, toasts)
      assert.are.same({ "Cannot read juliet.epub. Skipped syncing it." }, boxes)
    end)

    it(
      "an automatic sync of a book that can't be read fails without a message",
      function()
        local juliet = readerui.document.file
        plugin_instance.settings.use_filename = false
        plugin_instance.settings.network_auto_sync = true
        finally(unreadable(juliet))

        sync_manager:addToChangedDocumentsFile(juliet)
        sync_manager:dispatchNextSync()

        assert.are.same({}, synced)
        assert.is_true(is_pending(juliet))
        assert.are.same({}, toasts)
        assert.are.same({}, boxes)
      end
    )

    it("with file names, a book that can't be read still syncs", function()
      local juliet = readerui.document.file
      finally(unreadable(juliet))

      plugin_instance:manualSync()
      sync_manager:dispatchNextSync()

      assert.are.same({ "juliet.epub" }, synced)
      assert.are.same(
        { "Syncing juliet.epub in the background", "Synced: juliet.epub" },
        toasts
      )
      assert.are.same({}, boxes)
    end)
  end)

  describe("Sync cooldown behavior (Issue #517)", function()
    local ffiutil = require("ffi/util")
    local function new_doc(tag)
      local doc = test_data_dir .. "/" .. tag .. ".epub"
      ffiutil.copyFile("spec/front/unit/data/juliet.epub", doc)
      return doc
    end

    local function is_pending(file)
      local _, docs = sync_manager:getPendingChangedDocuments()
      return not not (docs and util.arrayContains(docs, file))
    end

    local function finish_job_success(job, file)
      local tmp_json = DataStorage:getTmpDir()
        .. "/"
        .. sync_manager:_getAnnotationFilename(file)
      util.writeToFile("[]", tmp_json .. ".snapshot")
      job.result = { file = file, json_path = tmp_json, success = true }
      job.callback(job)
    end

    it(
      "runs first automatic sync; subsequent automatic sync within 5 minutes enters cooldown and dispatches when cooldown expires",
      function()
        local jobs = require("pluginshare").backgroundJobs
        local doc = new_doc("cooldown_first_then_wait")
        finally(function()
          os.remove(doc)
        end)

        local initial_count = #jobs
        sync_manager:addToChangedDocumentsFile(doc)
        assert.is_true(sync_manager:dispatchNextSync())

        -- First sync dispatched
        assert.is_equal(initial_count + 1, #jobs)
        local job1 = jobs[#jobs]
        finish_job_success(job1, doc)

        -- Book is no longer pending, but last_sync_time is recorded
        assert.is_false(is_pending(doc))
        assert.is_not_nil(sync_manager.last_sync_time[doc])
        assert.is_true(sync_manager:getRemainingCooldown(doc) > 0)

        -- A new annotation is added to doc within 5 minutes
        sync_manager:addToChangedDocumentsFile(doc)

        -- Subsequent automatic sync is in cooldown, dispatch returns false
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 1, #jobs)
        assert.is_true(is_pending(doc))

        -- When cooldown expires, dispatch succeeds and runs job
        sync_manager.last_sync_time[doc].time = os.time() - 300
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 2, #jobs)
        local job2 = jobs[#jobs]
        finish_job_success(job2, doc)
        assert.is_false(is_pending(doc))
      end
    )

    it("failed automatic sync also enters 5-minute cooldown", function()
      local jobs = require("pluginshare").backgroundJobs
      local doc = new_doc("cooldown_failed_sync")
      finally(function()
        os.remove(doc)
      end)

      local initial_count = #jobs
      sync_manager:addToChangedDocumentsFile(doc)
      assert.is_true(sync_manager:dispatchNextSync())
      assert.is_equal(initial_count + 1, #jobs)

      local job1 = jobs[#jobs]
      job1.result = { file = doc, success = false }
      job1.callback(job1)

      -- Failed sync stays pending, but enters cooldown
      assert.is_true(is_pending(doc))
      assert.is_not_nil(sync_manager.last_sync_time[doc])
      local rem, failed = sync_manager:getRemainingCooldown(doc)
      assert.is_true(rem > 0)
      assert.is_true(failed)

      -- Another dispatch attempt while cooling down does not fork a new job
      assert.is_false(sync_manager:dispatchNextSync())
      assert.is_equal(initial_count + 1, #jobs)
    end)

    it("while book A is in cooldown, book B dispatches immediately", function()
      local jobs = require("pluginshare").backgroundJobs
      local doc_a = new_doc("cooldown_book_a")
      local doc_b = new_doc("cooldown_book_b")

      local orig_startSync = sync_manager._startSync
      local dispatched_file = nil
      sync_manager._startSync = function(mgr, file, ...)
        dispatched_file = file
        return orig_startSync(mgr, file, ...)
      end
      finally(function()
        sync_manager._startSync = orig_startSync
        os.remove(doc_a)
        os.remove(doc_b)
      end)

      local initial_count = #jobs
      sync_manager:addToChangedDocumentsFile(doc_a)
      assert.is_true(sync_manager:dispatchNextSync())
      assert.is_equal(initial_count + 1, #jobs)

      -- Complete sync for doc_a so it enters cooldown
      local job_a = jobs[#jobs]
      finish_job_success(job_a, doc_a)
      assert.is_true(sync_manager:getRemainingCooldown(doc_a) > 0)

      -- Re-add doc_a to pending queue
      sync_manager:addToChangedDocumentsFile(doc_a)
      assert.is_false(sync_manager:dispatchNextSync())
      assert.is_equal(initial_count + 1, #jobs)

      -- Add doc_b to pending queue: doc_b is NOT in cooldown and dispatches immediately
      sync_manager:addToChangedDocumentsFile(doc_b)
      assert.is_true(sync_manager:dispatchNextSync())
      assert.is_equal(initial_count + 2, #jobs)
      assert.are.equal(doc_b, dispatched_file)

      local job_b = jobs[#jobs]
      finish_job_success(job_b, doc_b)
      assert.is_false(is_pending(doc_b))
      assert.is_true(is_pending(doc_a))
    end)

    it(
      "syncNow and syncAllChangedDocuments clear cooldown so books sync immediately",
      function()
        local jobs = require("pluginshare").backgroundJobs
        local doc = new_doc("cooldown_manual_override")
        finally(function()
          os.remove(doc)
        end)

        local initial_count = #jobs
        sync_manager:addToChangedDocumentsFile(doc)
        assert.is_true(sync_manager:dispatchNextSync())
        local job1 = jobs[#jobs]
        finish_job_success(job1, doc)

        -- doc is now in cooldown
        assert.is_true(sync_manager:getRemainingCooldown(doc) > 0)
        sync_manager:addToChangedDocumentsFile(doc)
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 1, #jobs)

        -- Calling syncNow clears cooldown and dispatches immediately
        sync_manager:syncNow(doc)
        assert.is_nil(sync_manager.last_sync_time[doc])
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 2, #jobs)

        local job2 = jobs[#jobs]
        finish_job_success(job2, doc)
        assert.is_false(is_pending(doc))

        -- Now put in cooldown again
        assert.is_true(sync_manager:getRemainingCooldown(doc) > 0)
        sync_manager:addToChangedDocumentsFile(doc)
        assert.is_false(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 2, #jobs)

        -- Calling syncAllChangedDocuments clears cooldown and dispatches immediately
        sync_manager:syncAllChangedDocuments()
        assert.is_nil(sync_manager.last_sync_time[doc])
        assert.is_true(sync_manager:dispatchNextSync())
        assert.is_equal(initial_count + 3, #jobs)

        local job3 = jobs[#jobs]
        finish_job_success(job3, doc)
        assert.is_false(is_pending(doc))
      end
    )

    it(
      "returns failure and cleans temp files when snapshot, trash, or uploaded cache write fails",
      function()
        local util = require("util")
        local lfs = require("libs/libkoreader-lfs")
        local remote = require("plugins/AnnotationSync.koplugin/remote")
        local SyncService = require("apps/cloudstorage/syncservice")
        local jobs = require("pluginshare").backgroundJobs

        local orig_write = util.writeToFile
        local orig_sync_annotations = remote.sync_annotations
        local orig_sync = SyncService.sync
        local created_docs = {}
        finally(function()
          util.writeToFile = orig_write
          remote.sync_annotations = orig_sync_annotations
          SyncService.sync = orig_sync
          sync_manager.running = nil
          sync_manager.last_sync_time = {}
          for _, d in ipairs(created_docs) do
            os.remove(d)
          end
        end)

        -- Case 1: snapshot_path write failure (manager.lua)
        local doc1 = new_doc("disk_full_snapshot")
        table.insert(created_docs, doc1)
        local sync_calls = 0
        SyncService.sync = function()
          sync_calls = sync_calls + 1
        end
        util.writeToFile = function(content, path, ...)
          if type(path) == "string" and path:sub(-9) == ".snapshot" then
            return false, "No space left on device"
          end
          return orig_write(content, path, ...)
        end

        sync_manager:syncNow(doc1)
        assert.is_true(sync_manager:dispatchNextSync())
        local job1 = jobs[#jobs]
        local res1 = job1.action()
        assert.is_table(res1)
        assert.is_false(res1.success)
        assert.is_equal(0, sync_calls)
        job1.result = res1
        job1.callback(job1)
        assert.is_nil(lfs.attributes(res1.json_path))
        assert.is_true(is_pending(doc1))

        -- Case 2: trash payload write failure (manager.lua)
        util.writeToFile = orig_write
        local doc2 = new_doc("disk_full_trash")
        table.insert(created_docs, doc2)
        local trash2 = {
          {
            page = "/body/DocFragment[1]/body/p[1]",
            pos0 = "/body/DocFragment[1]/body/p[1]/text().0",
            pos1 = "/body/DocFragment[1]/body/p[1]/text().5",
            drawer = "lighten",
            text = "deleted",
            deleted = true,
            datetime = "2026-01-01 10:00:00",
            datetime_updated = "2026-01-02 10:00:00",
          },
        }

        local snap_written = false
        util.writeToFile = function(content, path, ...)
          if type(path) == "string" and path:sub(-9) == ".snapshot" then
            snap_written = true
          elseif
            snap_written
            and type(path) == "string"
            and path:match("%.json$")
          then
            return false, "No space left on device"
          end
          return orig_write(content, path, ...)
        end

        sync_manager:addToChangedDocumentsFile(doc2)
        sync_manager.running = doc2
        sync_manager:_startSync(doc2, nil, trash2)
        local job2 = jobs[#jobs]
        local res2 = job2.action()
        assert.is_table(res2)
        assert.is_false(res2.success)
        assert.is_equal(0, sync_calls)
        job2.result = res2
        job2.callback(job2)
        assert.is_nil(lfs.attributes(res2.json_path))
        assert.is_nil(lfs.attributes(res2.json_path .. ".snapshot"))
        assert.is_true(is_pending(doc2))

        -- Case 3: UPLOADED_SUFFIX write failure (manager.lua)
        util.writeToFile = function(content, path, ...)
          if type(path) == "string" and path:sub(-9) == ".uploaded" then
            return false, "No space left on device"
          end
          return orig_write(content, path, ...)
        end
        remote.sync_annotations = function(_, _, on_done)
          on_done(true, {}, '[{"text":"uploaded"}]')
        end
        local doc3 = new_doc("disk_full_uploaded")
        table.insert(created_docs, doc3)
        sync_manager:syncNow(doc3)
        assert.is_true(sync_manager:dispatchNextSync())
        local job3 = jobs[#jobs]
        local res3 = job3.action()
        assert.is_table(res3)
        assert.is_false(res3.success)
        assert.is_false(res3.uploaded)
        job3.result = res3
        job3.callback(job3)
        assert.is_nil(lfs.attributes(res3.json_path))
        assert.is_nil(lfs.attributes(res3.json_path .. ".snapshot"))
        assert.is_nil(lfs.attributes(res3.json_path .. ".uploaded"))
        assert.is_true(is_pending(doc3))
      end
    )
  end)
end)
