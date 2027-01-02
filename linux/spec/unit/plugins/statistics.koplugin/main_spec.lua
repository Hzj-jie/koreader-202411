describe("ReaderStatistics plugin main spec", function()
  local DataStorage, Device, Dispatcher, ReaderStatistics, UIManager
  local SQ3, ffi
  local db_location

  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    SQ3 = require("lua-ljsqlite3/init")
    ffi = require("ffi")
    db_location = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
  end)

  before_each(function()
    Device = require("device")
    UIManager = require("ui/uimanager")
    Dispatcher = require("dispatcher")

    stub(Device, "hasKeys")
    stub(Device, "isTouchDevice")
    stub(Device, "canUseWAL")
    stub(UIManager, "show")
    stub(UIManager, "close")
    stub(UIManager, "broadcastEvent")
    stub(UIManager, "tickAfterNext")
    stub(UIManager, "nextTick")
    stub(Dispatcher, "registerAction")

    Device.hasKeys.returns(true)
    Device.isTouchDevice.returns(true)
    Device.canUseWAL.returns(false)

    -- Clean up DB and settings before each test
    os.remove(db_location)
    G_reader_settings:delete("statistics")

    package.loaded["plugins/statistics.koplugin/main"] = nil
    ReaderStatistics = require("plugins/statistics.koplugin/main")
  end)

  after_each(function()
    Device.hasKeys:revert()
    Device.isTouchDevice:revert()
    Device.canUseWAL:revert()
    UIManager.show:revert()
    UIManager.close:revert()
    UIManager.broadcastEvent:revert()
    UIManager.tickAfterNext:revert()
    UIManager.nextTick:revert()
    Dispatcher.registerAction:revert()

    os.remove(db_location)
    G_reader_settings:delete("statistics")
  end)

  local function createMockDoc()
    return {
      file = "/tmp/test_book.epub",
      getPageCount = function()
        return 100
      end,
      hasHiddenFlows = function()
        return false
      end,
    }
  end

  local function createMockUI()
    local doc = createMockDoc()
    return {
      document = doc,
      menu = {
        registerToMainMenu = spy.new(function() end),
      },
      doc_props = {
        display_title = "Test Book",
        authors = "Test Author",
        language = "en",
        series = "Test Series",
        series_index = "1",
      },
      doc_settings = require("luasettings"):extend({
        data = {
          partial_md5_checksum = "12345678901234567890123456789012",
          stats = { performance_in_pages = {} },
          summary = { status = "reading" },
        },
      }),
      annotation = {
        getNumberOfHighlightsAndNotes = function()
          return 5, 2
        end,
      },
      getCurrentPage = function()
        return 10
      end,
      view = {
        state = { page = 10 },
      },
    }
  end

  local function createInstance(opts)
    opts = opts or {}
    local ui = opts.ui or createMockUI()
    local doc = opts.document or ui.document or createMockDoc()
    return ReaderStatistics:new({
      ui = ui,
      document = doc,
    })
  end

  it("should ignore initialization for picture documents", function()
    local stats = ReaderStatistics:new({
      ui = createMockUI(),
      document = { is_pic = true },
    })
    assert.is_table(stats.settings)
    assert.is_false(stats.is_doc)
    assert.is_false(stats.is_doc_not_frozen)
    assert.is_nil(stats.data_initialized)
    assert.is_nil(stats.id_curr_book)

    stats:onPostReaderReady()
    assert.is_false(stats.is_doc)
    assert.is_nil(stats.data_initialized)
    assert.is_nil(stats.id_curr_book)

    stats:onPosUpdate(nil, 1)
    stats:onPageUpdate(1)
    stats:onTimesChange_1M()
    stats:onSuspend()
    stats:onResume()
    stats:onCloseDocument()
  end)

  it("should initialize instance and DB correctly when doc is ready", function()
    local stats = createInstance()
    assert.is_true(stats.is_doc)
    assert.is_true(stats.data_initialized)
    assert.are.equal("Test Book", stats.data.title)
    assert.are.equal("Test Author", stats.data.authors)
    assert.are.equal("en", stats.data.language)
    assert.are.equal("Test Series #1", stats.data.series)
    assert.are.equal(100, stats.data.pages)
    assert.are.equal(5, stats.data.highlights)
    assert.are.equal(2, stats.data.notes)
    assert.is_number(stats.id_curr_book)
  end)

  it("should register dispatcher actions", function()
    local stats = createInstance()
    stats:onDispatcherRegisterActions()
    assert
      .stub(Dispatcher.registerAction)
      .was_called_with(match.ref(Dispatcher), "toggle_statistics", match.is_table())
    assert
      .stub(Dispatcher.registerAction)
      .was_called_with(match.ref(Dispatcher), "stats_calendar_view", match.is_table())
    assert
      .stub(Dispatcher.registerAction)
      .was_called_with(match.ref(Dispatcher), "stats_calendar_day_view", match.is_table())
    assert
      .stub(Dispatcher.registerAction)
      .was_called_with(match.ref(Dispatcher), "stats_sync", match.is_table())
    assert
      .stub(Dispatcher.registerAction)
      .was_called_with(match.ref(Dispatcher), "book_statistics", match.is_table())
  end)

  it("should return enabled and frozen statuses accurately", function()
    local stats = createInstance()
    assert.is_true(stats:isEnabled())
    assert.is_true(stats:isEnabledAndNotFrozen())

    stats.settings.is_enabled = false
    assert.is_false(stats:isEnabled())
    assert.is_false(stats:isEnabledAndNotFrozen())

    stats.settings.is_enabled = true
    stats.settings.freeze_finished_books = true
    stats.ui.doc_settings.readTableRef = function(self, key)
      if key == "summary" then
        return { status = "complete" }
      end
      return {}
    end
    stats:_updateFrozen()
    assert.is_true(stats:isEnabled())
    assert.is_false(stats:isEnabledAndNotFrozen())
  end)

  it("should create DB schema on a new connection", function()
    local test_db = DataStorage:getSettingsDir()
      .. "/test_schema_"
      .. tostring(ffi.C.getpid())
      .. ".sqlite3"
    os.remove(test_db)
    local conn = SQ3.open(test_db)

    ReaderStatistics:createDB(conn)
    local row = conn:rowexec(
      "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='book';"
    )
    assert.are.equal(1, tonumber(row))

    local version = tonumber(conn:rowexec("PRAGMA user_version;"))
    assert.are.equal(20221111, version)
    conn:close()
    os.remove(test_db)
  end)

  it("should handle DB schema upgrade routines from older versions", function()
    local test_db = DataStorage:getSettingsDir()
      .. "/test_upgrade_"
      .. tostring(ffi.C.getpid())
      .. ".sqlite3"
    os.remove(test_db)
    local conn = SQ3.open(test_db)

    -- Set up old schema prior to 20201010
    conn:exec([[
      CREATE TABLE book (id INTEGER PRIMARY KEY, title TEXT, authors TEXT, md5 TEXT, pages INTEGER, total_read_pages INTEGER, total_read_time INTEGER);
      CREATE TABLE page_stat (id_book INTEGER, page INTEGER, period INTEGER, start_time INTEGER);
    ]])

    ReaderStatistics:upgradeDBto20201010(conn)
    local v1 = tonumber(conn:rowexec("PRAGMA user_version;"))
    assert.are.equal(20201010, v1)

    ReaderStatistics:upgradeDBto20201022(conn)
    local v2 = tonumber(conn:rowexec("PRAGMA user_version;"))
    assert.are.equal(20201022, v2)

    ReaderStatistics:upgradeDBto20221111(conn)
    local v3 = tonumber(conn:rowexec("PRAGMA user_version;"))
    assert.are.equal(20221111, v3)

    conn:close()
    os.remove(test_db)
  end)

  it("should handle page updates and calculate durations correctly", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 10, 0 } }

    -- Page update within valid bounds (10s)
    stats:onPageUpdate(2)
    assert.are.equal(2, stats.curr_page)
    assert.are.equal(10, stats.mem_read_time)
    assert.are.equal(1, stats.mem_read_pages)

    -- Page update exceeding max_sec (default 120s)
    stats.page_stat[2] = { { os.time() - 300, 0 } }
    stats:onPageUpdate(3)
    assert.are.equal(3, stats.curr_page)
    assert.are.equal(10 + stats.settings.max_sec, stats.mem_read_time)

    -- On closing document (pageno = false)
    stats.page_stat[3] = { { os.time() - 5, 0 } }
    stats:onPageUpdate(false)
    assert.are.equal(3, stats.curr_page)
  end)

  it("should handle page turn flush trigger after max pageturns", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 10, 0 } }

    stats.pageturn_count = 49
    stats:onPageUpdate(2)
    assert.are.equal(0, stats.pageturn_count)
    assert.stub(UIManager.tickAfterNext).was_called()
  end)

  it("should handle position updates", function()
    local stats = createInstance()
    stub(stats, "onPageUpdate")
    stats.curr_page = 1

    stats:onPosUpdate(nil, 1)
    assert.stub(stats.onPageUpdate).was_not_called()

    stats:onPosUpdate(nil, 2)
    assert.stub(stats.onPageUpdate).was_called_with(match.ref(stats), 2)
    stats.onPageUpdate:revert()
  end)

  it("should handle pause, resume, suspend and save events", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 20, 0 } }

    stats:onReadingPaused()
    assert.is_number(stats._reading_paused_ts)

    -- Updating page while paused shouldn't change duration, only record requested page
    stats:onPageUpdate(2)
    assert.are.equal(1, stats.curr_page)
    assert.are.equal(2, stats._reading_paused_curr_page)

    stats:onReadingResumed()
    assert.is_nil(stats._reading_paused_ts)
    assert.are.equal(2, stats.curr_page)

    -- Suspend & Resume
    stats:onSuspend()
    stats:onResume()
    assert.is_nil(stats._reading_paused_ts)

    -- Save settings & Close document
    stats:onSaveSettings()
    stats:onCloseDocument()

    -- Annotations modified
    stats:onAnnotationsModified({ nb_highlights_added = 2, nb_notes_added = 1 })
    assert.are.equal(7, stats.data.highlights)
    assert.are.equal(3, stats.data.notes)
  end)

  it("should update metadata on onBookMetadataChanged", function()
    local stats = createInstance()

    stats:onBookMetadataChanged({
      filepath = stats.document.file,
      metadata_key_updated = "title",
      doc_props = { display_title = "New Title" },
    })
    assert.are.equal("New Title", stats.data.title)

    stats:onBookMetadataChanged({
      filepath = stats.document.file,
      metadata_key_updated = "authors",
      doc_props = { authors = "New Author" },
    })
    assert.are.equal("New Author", stats.data.authors)

    stats:onBookMetadataChanged({
      filepath = stats.document.file,
      metadata_key_updated = "language",
      doc_props = { language = "fr" },
    })
    assert.are.equal("fr", stats.data.language)

    stats:onBookMetadataChanged({
      filepath = stats.document.file,
      metadata_key_updated = "series",
      doc_props = { series = "New Series", series_index = "2" },
    })
    assert.are.equal("New Series #2", stats.data.series)
  end)

  it(
    "should populate main menu items correctly and trigger callbacks",
    function()
      local gettext = require("gettext")
      local stats = createInstance()
      local menu_items = {}
      stats:addToMainMenu(menu_items)

      assert.is_table(menu_items.statistics)
      assert.are.equal(gettext("Reading statistics"), menu_items.statistics.text)
      local sub = menu_items.statistics.sub_item_table
      assert.is_table(sub)
      assert.is_true(#sub > 0)

      -- Test sub-item callbacks and checked functions
      local enabled_item = sub[1]
      assert.is_true(enabled_item.checked_func())
      enabled_item.callback()
      assert.is_false(stats.settings.is_enabled)
      enabled_item.callback()
      assert.is_true(stats.settings.is_enabled)

      -- Settings sub-items
      local settings_sub = sub[2].sub_item_table
      assert.is_table(settings_sub)

      local dummy_menu = { updateItems = spy.new(function() end) }

      -- Read page duration limits
      local duration_item = settings_sub[1]
      assert.is_string(duration_item.text_func())
      duration_item.callback(dummy_menu)
      assert.stub(UIManager.show).was_called()

      -- Freeze finished books
      local freeze_item = settings_sub[2]
      assert.is_false(freeze_item.checked_func())
      freeze_item.callback()
      assert.is_true(stats.settings.freeze_finished_books)
      assert.is_true(freeze_item.checked_func())

      -- Calendar week start day
      local calendar_start_item = settings_sub[3]
      assert.is_string(calendar_start_item.text_func())
      local days_sub = calendar_start_item.sub_item_table
      assert.is_table(days_sub)
      days_sub[1].callback()
      assert.are.equal(6, stats.settings.calendar_start_day_of_week)
      assert.is_true(days_sub[1].checked_func())

      -- Books per calendar day
      local books_per_day_item = settings_sub[4]
      assert.is_string(books_per_day_item.text_func())
      books_per_day_item.callback(dummy_menu)

      -- Hourly histogram
      local histo_item = settings_sub[5]
      assert.is_true(histo_item.checked_func())
      histo_item.callback()
      assert.is_false(stats.settings.calendar_show_histogram)

      -- Browse future months
      local future_item = settings_sub[6]
      assert.is_false(future_item.checked_func())
      future_item.callback()
      assert.is_true(stats.settings.calendar_browse_future_months)

      -- Daily timeline start
      local timeline_start_item = settings_sub[7]
      assert.is_string(timeline_start_item.text_func())
      timeline_start_item.callback(dummy_menu)

      -- Use day time shift
      local time_shift_item = settings_sub[8]
      time_shift_item.callback()
      assert.is_true(stats.settings.calendar_use_day_time_shift)
    end
  )

  it("should handle toggle statistics action", function()
    local stats = createInstance()
    assert.is_true(stats.settings.is_enabled)

    stats:onToggleStatistics(true)
    assert.is_false(stats.settings.is_enabled)

    stats:onToggleStatistics(true)
    assert.is_true(stats.settings.is_enabled)
    assert
      .stub(UIManager.broadcastEvent)
      .was_called_with(match.ref(UIManager), "StatisticsStateChanged")
  end)

  it("should open statistics sub-views and menus", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 10, 10 } }
    stats:insertDB()

    -- statMenu
    UIManager.show:clear()
    stats:statMenu()
    assert.stub(UIManager.show).was_called(1)
    assert.is_table(stats.kv)

    -- View launchers
    UIManager.show:clear()
    stats:onShowCalendarView()
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:onShowCalendarDayView()
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:onShowReaderProgress()
    assert.stub(UIManager.show).was_called(1)
    assert.is_table(UIManager.show.calls[1].vals[2])

    UIManager.show:clear()
    stats:onShowBookStats()
    assert.stub(UIManager.show).was_called(1)
  end)

  it("should handle period callbacks", function()
    local stats = createInstance()
    UIManager.show:clear()
    stats:callbackMonthly(0, 100, "Jan 2026", false)
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:callbackMonthly(0, 100, "Jan 2026", true)
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:callbackWeekly(0, 100, "Week 1", false)
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:callbackWeekly(0, 100, "Week 1", true)
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:callbackDaily(0, 100, "2026-01-01")
    assert.stub(UIManager.show).was_called(1)
  end)

  it("should fetch statistics queries accurately", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 10, 10 } }
    stats:insertDB()

    local current_stat = stats:getCurrentStat()
    assert.is_table(current_stat)
    assert.is_true(#current_stat > 0)

    local book_stat = stats:getBookStat(stats.id_curr_book)
    assert.is_table(book_stat)
    assert.is_true(#book_stat > 0)

    local today_dur, today_pages = stats:getTodayBookStats()
    assert.is_number(today_dur)
    assert.is_number(today_pages)

    local cur_dur, cur_pages = stats:getCurrentBookStats()
    assert.is_number(cur_dur)
    assert.is_number(cur_pages)

    local status_stats = stats:getStatsBookStatus(stats.id_curr_book, true)
    assert.is_table(status_stats)

    local total_msg, total_stats = stats:getTotalStats()
    assert.is_string(total_msg)
    assert.is_table(total_stats)
  end)

  it("should retrieve dates and books stats periods", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 20, 20 } }
    stats:insertDB()

    local daily = stats:getDatesFromAll(7, "daily")
    assert.is_table(daily)

    local weekly = stats:getDatesFromAll(0, "weekly", true)
    assert.is_table(weekly)

    local monthly = stats:getDatesFromAll(0, "monthly", true)
    assert.is_table(monthly)

    local progress = stats:getReadingProgressStats(7)
    assert.is_table(progress)

    local dates_for_book = stats:getDatesForBook(stats.id_curr_book)
    assert.is_table(dates_for_book)

    local per_hour = stats:getReadingRatioPerHourByDay(os.date("%Y-%m"))
    assert.is_table(per_hour)

    local by_day = stats:getReadBookByDay(os.date("%Y-%m"))
    assert.is_table(by_day)

    local by_sec = stats:getReadingDurationBySecond(os.time())
    assert.is_table(by_sec)

    local read_pages = stats:getCurrentBookReadPages()
    assert.is_table(read_pages)

    local first_ts = stats:getFirstTimestamp()
    assert.is_number(first_ts)
  end)

  it("should handle deleting and resetting statistics", function()
    local stats = createInstance()
    stats.curr_page = 1
    stats.page_stat[1] = { { os.time() - 10, 10 } }
    stats:insertDB()

    local id = stats.id_curr_book
    assert.is_number(id)

    -- Reset routines
    UIManager.show:clear()
    stats:resetCurrentBook()
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:resetPerBook()
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:deleteBooksByTotalDuration(5)
    assert.stub(UIManager.show).was_called(1)

    UIManager.show:clear()
    stats:resetStatsForBookForPeriod(id, 0, 1000, "2026-01-01", function() end)
    assert.stub(UIManager.show).was_called(1)

    -- Delete book directly
    stats:deleteBook(id)

    local conn = SQ3.open(db_location)
    local count = conn:rowexec(
      string.format("SELECT count(*) FROM book WHERE id = %d;", id)
    )
    conn:close()
    assert.are.equal(0, tonumber(count))
  end)

  it("should handle sync check, triggers, and onSync callback", function()
    local stats = createInstance()
    assert.is_false(stats:canSync())

    stats.settings.sync_server = { type = "dropbox", url = "http://localhost" }
    assert.is_true(stats:canSync())

    local NetworkMgr = require("ui/network/manager")
    local BackgroundJobs = require("background_jobs")
    local orig_runWhenOnline = NetworkMgr.runWhenOnline
    local orig_insertKeyed = BackgroundJobs.insertKeyed
    local captured_job = nil

    finally(function()
      NetworkMgr.runWhenOnline = orig_runWhenOnline
      BackgroundJobs.insertKeyed = orig_insertKeyed
    end)

    NetworkMgr.runWhenOnline = function(_self_net, cb)
      cb()
      return true
    end
    BackgroundJobs.insertKeyed = function(job)
      captured_job = job
      return true
    end

    stats:onSyncBookStats()
    assert.stub(UIManager.show).was_called()
    assert.is_not_nil(captured_job)
    assert.are.equal("fork", captured_job.executable)
    captured_job.callback({ result = false })

    -- Test onSync function
    local local_db = DataStorage:getSettingsDir()
      .. "/sync_local_"
      .. tostring(ffi.C.getpid())
      .. ".sqlite3"
    local cached_db = DataStorage:getSettingsDir()
      .. "/sync_cached_"
      .. tostring(ffi.C.getpid())
      .. ".sqlite3"
    local income_db = DataStorage:getSettingsDir()
      .. "/sync_income_"
      .. tostring(ffi.C.getpid())
      .. ".sqlite3"

    os.remove(local_db)
    os.remove(cached_db)
    os.remove(income_db)

    local c_loc = SQ3.open(local_db)
    ReaderStatistics:createDB(c_loc)
    c_loc:close()

    local c_inc = SQ3.open(income_db)
    ReaderStatistics:createDB(c_inc)
    c_inc:close()

    local ok = ReaderStatistics.onSync(local_db, cached_db, income_db)
    assert.is_truthy(ok)

    os.remove(local_db)
    os.remove(cached_db)
    os.remove(income_db)
  end)

  it(
    "should close income DB connection when onSync returns early on empty or invalid income DB",
    function()
      local pid = tostring(ffi.C.getpid())
      local local_db = DataStorage:getSettingsDir()
        .. "/sync_invalid_local_"
        .. pid
        .. ".sqlite3"
      local cached_db = DataStorage:getSettingsDir()
        .. "/sync_invalid_cached_"
        .. pid
        .. ".sqlite3"
      local income_db = DataStorage:getSettingsDir()
        .. "/sync_invalid_income_"
        .. pid
        .. ".sqlite3"

      os.remove(local_db)
      os.remove(cached_db)
      os.remove(income_db)

      local orig_open = SQ3.open
      local opened_conns = {}
      finally(function()
        SQ3.open = orig_open
        for _, conn in ipairs(opened_conns) do
          if not conn._closed then
            conn:close()
          end
        end
        os.remove(local_db)
        os.remove(cached_db)
        os.remove(income_db)
      end)

      SQ3.open = function(...)
        local conn = orig_open(...)
        table.insert(opened_conns, conn)
        return conn
      end

      -- Case 1: uninitialized/empty DB (schema_version == 0)
      assert.is_true(ReaderStatistics.onSync(local_db, cached_db, income_db))
      assert.are.equal(1, #opened_conns)
      assert.is_true(opened_conns[1]._closed)

      -- Case 2: invalid non-SQLite file (PRAGMA schema_version errors)
      local fh = assert(io.open(income_db, "wb"))
      fh:write("not a sqlite database")
      fh:close()

      assert.is_true(ReaderStatistics.onSync(local_db, cached_db, income_db))
      assert.are.equal(2, #opened_conns)
      assert.is_true(opened_conns[2]._closed)
    end
  )

  it(
    "should cover DB upgrades, rerendering, period queries, and helper getters",
    function()
      local BookStatusWidget = require("ui/widget/bookstatuswidget")
      local ReaderFooter = require("apps/reader/modules/readerfooter")
      local Screensaver = require("ui/screensaver")
      local orig_bs_getstats = BookStatusWidget.getStats
      local orig_rf_avg = ReaderFooter.getAvgTimePerPage
      local orig_ss_avg = Screensaver.getAvgTimePerPage
      local orig_ss_rp = Screensaver.getReaderProgress
      local test_db = DataStorage:getSettingsDir()
        .. "/test_upgrade2_"
        .. tostring(ffi.C.getpid())
        .. ".sqlite3"
      local conn
      finally(function()
        if conn then
          conn:close()
        end
        os.remove(test_db)
        BookStatusWidget.getStats = orig_bs_getstats
        ReaderFooter.getAvgTimePerPage = orig_rf_avg
        Screensaver.getAvgTimePerPage = orig_ss_avg
        Screensaver.getReaderProgress = orig_ss_rp
      end)

      local stats = createInstance()
      stats.curr_page = 1
      stats.page_stat[1] = { { os.time() - 15, 15 } }
      stats:insertDB()

      -- Test DB upgrades
      os.remove(test_db)
      conn = SQ3.open(test_db)
      ReaderStatistics:createDB(conn)
      ReaderStatistics:upgradeDBto20221111(conn)
      conn:close()
      conn = nil
      os.remove(test_db)

      -- Test rerendering events
      stats:onPreserveCurrentSession()
      stats:onDocumentRerendered()
      stats:onDocumentPartiallyRerendered(true)
      stats:onDocumentPartiallyRerendered(false)

      -- Test getStatsBookStatus
      local status_str = stats:getStatsBookStatus(stats.id_curr_book, true)
      assert.is_table(status_str)
      local status_disabled =
        stats:getStatsBookStatus(stats.id_curr_book, false)
      assert.is_table(status_disabled)

      -- Test getPageTimeTotalStats
      local pages, duration = stats:getPageTimeTotalStats(stats.id_curr_book)
      assert.is_number(pages)
      assert.is_number(duration)

      -- Test period callbacks: monthly, weekly, daily
      local now = os.time()
      stats:callbackMonthly(now - 86400 * 30, now, "Last Month", false)
      stats:callbackMonthly(now - 86400 * 30, now, "Last Month", true)
      stats:callbackWeekly(now - 86400 * 7, now, "Last Week", false)
      stats:callbackWeekly(now - 86400 * 7, now, "Last Week", true)
      stats:callbackDaily(now - 86400, now, "Today")

      -- Test getDaysFromPeriod & getBooksFromPeriod
      local days = stats:getDaysFromPeriod(now - 86400 * 7, now)
      assert.is_table(days)
      local books = stats:getBooksFromPeriod(now - 86400 * 7, now)
      assert.is_table(books)

      -- Test genResetBookSubItemTable
      local reset_sub = stats:genResetBookSubItemTable()
      assert.is_table(reset_sub)

      -- Test widget helper closures installed by init
      assert.is_function(BookStatusWidget.getStats)
      local bs_stats = BookStatusWidget.getStats()
      assert.are.same({ days = 1, time = 15, pages = 1 }, bs_stats)

      assert.is_function(ReaderFooter.getAvgTimePerPage)
      local avg = ReaderFooter.getAvgTimePerPage()
      assert.are.equal(15, avg)

      assert.is_function(Screensaver.getReaderProgress)
      local rp = Screensaver.getReaderProgress()
      assert.is_table(rp)
      assert.is_true(rp.readonly)
      assert.is_table(rp.dates)
      assert.are.equal(1, rp.dates[1][1])
      assert.are.equal(15, rp.dates[1][2])
    end
  )

  it("should test DB upgrade routines and addBookStatToDB", function()
    local conn = SQ3.open(":memory:")
    -- Create initial legacy table
    conn:exec([[
      CREATE TABLE IF NOT EXISTS page_stat (
        id_book integer,
        page integer,
        period integer,
        start_time integer
      );
      CREATE TABLE IF NOT EXISTS book (
        id integer PRIMARY KEY autoincrement,
        title text,
        authors text,
        notes integer,
        last_open integer,
        highlights integer,
        pages integer,
        series text,
        language text,
        md5 text,
        total_read_time integer,
        total_read_pages integer
      );
    ]])

    local mock_ui = createMockUI()
    local stats = ReaderStatistics:new({
      ui = mock_ui,
      document = mock_ui.document,
    })

    conn:exec(
      "INSERT INTO book (id, title, authors, pages, md5) VALUES (1, 'Upgraded Book', 'Upgraded Author', 200, 'md5_123');"
    )
    conn:exec(
      "INSERT INTO page_stat (id_book, page, period, start_time) VALUES (1, 1, 60, 1000);"
    )

    -- Run upgrades
    stats:upgradeDBto20201010(conn)
    stats:upgradeDBto20201022(conn)
    stats:upgradeDBto20221111(conn)

    local book_count = tonumber(
      conn:rowexec("SELECT count(0) FROM book WHERE title='Upgraded Book';")
    )
    assert.are.equal(1, book_count)
    local page_stat_count = tonumber(
      conn:rowexec("SELECT count(0) FROM page_stat_data WHERE id_book=1;")
    )
    assert.are.equal(1, page_stat_count)

    conn:close()
  end)

  it("should register dispatcher actions safely", function()
    local gettext = require("gettext")
    Dispatcher.registerAction:clear()
    ReaderStatistics:onDispatcherRegisterActions()
    assert.stub(Dispatcher.registerAction).was_called(5)
    assert.stub(Dispatcher.registerAction).was_called_with(
      Dispatcher,
      "toggle_statistics",
      {
        category = "none",
        event = "ToggleStatistics",
        title = gettext("Toggle statistics"),
        general = true,
      }
    )
    assert.stub(Dispatcher.registerAction).was_called_with(
      Dispatcher,
      "stats_calendar_view",
      {
        category = "none",
        event = "ShowCalendarView",
        title = gettext("Statistics calendar view"),
        general = true,
      }
    )
    assert.stub(Dispatcher.registerAction).was_called_with(
      Dispatcher,
      "stats_calendar_day_view",
      {
        category = "none",
        event = "ShowCalendarDayView",
        title = gettext("Statistics today's timeline"),
        general = true,
      }
    )
    assert.stub(Dispatcher.registerAction).was_called_with(
      Dispatcher,
      "stats_sync",
      {
        category = "none",
        event = "SyncBookStats",
        title = gettext("Synchronize book statistics"),
        general = true,
        separator = true,
      }
    )
    assert.stub(Dispatcher.registerAction).was_called_with(
      Dispatcher,
      "book_statistics",
      {
        category = "none",
        event = "ShowBookStats",
        title = gettext("Book statistics"),
        reader = true,
      }
    )
  end)

  it(
    "omits sync dispatcher action and menu entries when Device:hasNetwork() is false",
    function()
      local gettext = require("gettext")
      local has_network_stub = stub(Device, "hasNetwork")
      finally(function()
        has_network_stub:revert()
      end)

      local function collectTexts(items)
        local texts = {}
        for _, item in ipairs(items) do
          if item.text then
            texts[item.text] = true
          end
        end
        return texts
      end

      local function registeredActions()
        local ids = {}
        for _, call in ipairs(Dispatcher.registerAction.calls) do
          ids[call.vals[2]] = true
        end
        return ids
      end

      has_network_stub.returns(false)
      Dispatcher.registerAction:clear()
      local stats = createInstance()
      local no_net_actions = registeredActions()
      assert.is_nil(no_net_actions["stats_sync"])
      assert.is_true(no_net_actions["toggle_statistics"])
      assert.is_true(no_net_actions["book_statistics"])

      local no_net_menu = {}
      stats:addToMainMenu(no_net_menu)
      local top_texts = collectTexts(no_net_menu.statistics.sub_item_table)
      assert.is_nil(top_texts[gettext("Synchronize now")])
      assert.is_true(top_texts[gettext("Reset statistics")])
      assert.is_true(top_texts[gettext("Current book")])

      local settings_item
      for _, item in ipairs(no_net_menu.statistics.sub_item_table) do
        if item.text == gettext("Settings") then
          settings_item = item
          break
        end
      end
      assert.is_table(settings_item)
      local settings_texts = collectTexts(settings_item.sub_item_table)
      assert.is_nil(settings_texts[gettext("Cloud sync")])
      assert.is_nil(settings_texts[gettext("Auto sync when idle")])
      assert.is_true(settings_texts[gettext("Also use in calendar view")])

      has_network_stub.returns(true)
      Dispatcher.registerAction:clear()
      local net_stats = createInstance()
      assert.is_true(registeredActions()["stats_sync"])

      local net_menu = {}
      net_stats:addToMainMenu(net_menu)
      assert.is_true(
        collectTexts(net_menu.statistics.sub_item_table)[gettext(
          "Synchronize now"
        )]
      )
      local net_settings_texts =
        collectTexts(net_menu.statistics.sub_item_table[2].sub_item_table)
      assert.is_true(net_settings_texts[gettext("Cloud sync")])
      assert.is_true(net_settings_texts[gettext("Auto sync when idle")])
    end
  )

  it(
    "should initialize DB schema on FileManager startup without an open document",
    function()
      local lfs = require("libs/libkoreader-lfs")
      local FFIUtil = require("ffi/util")
      local pid = tostring(ffi.C.getpid())
      local work_db = DataStorage:getSettingsDir()
        .. "/fm_sync_work_"
        .. pid
        .. ".sqlite3"
      local cached_db = DataStorage:getSettingsDir()
        .. "/fm_sync_cached_"
        .. pid
        .. ".sqlite3"
      local income_db = DataStorage:getSettingsDir()
        .. "/fm_sync_income_"
        .. pid
        .. ".sqlite3"
      finally(function()
        os.remove(work_db)
        os.remove(cached_db)
        os.remove(income_db)
      end)

      assert.is_nil(lfs.attributes(db_location, "mode"))

      local stats = ReaderStatistics:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
      })

      assert.are.equal("file", lfs.attributes(db_location, "mode"))
      local conn = SQ3.open(db_location)
      local table_count = tonumber(
        conn:rowexec(
          "SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN ('book', 'page_stat_data');"
        )
      )
      conn:close()
      assert.are.equal(2, table_count)

      -- Queries and sync from FileManager should work immediately
      assert.is_table(stats:getBooksFromPeriod(0, os.time()))
      assert.has_no_errors(function()
        stats:getReadingProgressStats(7)
      end)

      local c_inc = SQ3.open(income_db)
      ReaderStatistics:createDB(c_inc)
      c_inc:exec(
        "INSERT INTO book (id, title, authors, pages, md5, total_read_time, total_read_pages) VALUES (1, 'Remote Book', 'Remote Author', 120, 'remote_md5', 60, 2);"
      )
      c_inc:exec(
        "INSERT INTO page_stat_data (id_book, page, start_time, duration, total_pages) VALUES (1, 1, 1000, 30, 120);"
      )
      c_inc:close()

      assert.is_nil(FFIUtil.copyFile(db_location, work_db))
      assert.is_true(ReaderStatistics.onSync(work_db, cached_db, income_db))
      local c_merged = SQ3.open(work_db)
      local merged_count = tonumber(
        c_merged:rowexec("SELECT count(*) FROM book WHERE md5 = 'remote_md5';")
      )
      c_merged:close()
      assert.are.equal(1, merged_count)
    end
  )

  it(
    "should not call _initData from corrupt DB recreate callback before doc state is initialized",
    function()
      local ConfirmBox = require("ui/widget/confirmbox")
      local captured_boxes = {}
      UIManager.show:revert()
      stub(UIManager, "show", function(_, widget)
        if getmetatable(widget) == ConfirmBox then
          table.insert(captured_boxes, widget)
        end
      end)

      local function createCorruptDB()
        os.remove(db_location)
        local conn = SQ3.open(db_location)
        conn:exec(
          "CREATE TABLE dummy (x integer); PRAGMA user_version = 20221111;"
        )
        conn:close()
      end

      -- Picture document: self.document is set, but _initDocState skips it
      createCorruptDB()
      local pic_stats = ReaderStatistics:new({
        ui = createMockUI(),
        document = { is_pic = true },
      })
      assert.are.equal(1, #captured_boxes)
      local pic_init_spy = spy.on(pic_stats, "_initData")
      assert.has_no_errors(function()
        captured_boxes[1].ok_callback()
      end)
      assert.spy(pic_init_spy).was_not_called()

      -- Standard Reader startup before onPostReaderReady (doc_props is nil):
      -- _checkInitDatabase() is deferred out of init().
      createCorruptDB()
      local ui = createMockUI()
      ui.doc_props = nil
      local pre_ready_stats = ReaderStatistics:new({
        ui = ui,
        document = ui.document,
      })
      assert.are.equal(1, #captured_boxes)
      local pre_ready_check_spy = spy.on(pre_ready_stats, "_checkInitDatabase")
      local pre_ready_doc_stub = stub(pre_ready_stats, "_initDocState")
      finally(function()
        pre_ready_check_spy:revert()
        pre_ready_doc_stub:revert()
      end)
      pre_ready_stats:onPostReaderReady()
      assert.spy(pre_ready_check_spy).was_called(1)
      assert.are.equal(2, #captured_boxes)

      -- FileManager (document is nil): initializes immediately in init(), and
      -- ok_callback() must not call _initData() without doc state.
      createCorruptDB()
      local fm_stats = ReaderStatistics:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
      })
      assert.are.equal(3, #captured_boxes)
      local fm_init_spy = spy.on(fm_stats, "_initData")
      assert.has_no_errors(function()
        captured_boxes[3].ok_callback()
      end)
      assert.spy(fm_init_spy).was_not_called()
    end
  )

  it(
    "defers _checkInitDatabase until onPostReaderReady during Reader startup while keeping FileManager eager",
    function()
      local ReadHistory = require("readhistory")
      local orig_hist = ReadHistory.hist
      local repaint_stub = stub(UIManager, "forceRepaint")
      finally(function()
        ReadHistory.hist = orig_hist
        repaint_stub:revert()
      end)

      local function removeDB()
        os.remove(db_location)
      end

      -- Non-empty ReadHistory triggers the migrateToDB() forceRepaint() path.
      ReadHistory.hist = { { file = "/tmp/non_quickstart.epub", time = 1000 } }

      -- Standard Reader startup (document set, not ready): no DB creation or
      -- forceRepaint during init(); onPostReaderReady() triggers it.
      removeDB()
      local ui = createMockUI()
      ui.doc_props = nil
      ui.ready = function()
        return false
      end
      local reader_stats = ReaderStatistics:new({
        ui = ui,
        document = ui.document,
      })
      assert.is_nil(io.open(db_location, "r"))
      assert.stub(repaint_stub).was_not_called()

      ui.doc_props = {}
      ui.ready = function()
        return true
      end
      reader_stats:onPostReaderReady()
      local f = io.open(db_location, "r")
      assert.is_not_nil(f)
      f:close()
      assert.stub(repaint_stub).was_called()

      -- Picture document before ready: also defers until onPostReaderReady().
      removeDB()
      repaint_stub:clear()
      local pic_ui = createMockUI()
      pic_ui.doc_props = nil
      pic_ui.ready = function()
        return false
      end
      local pic_stats = ReaderStatistics:new({
        ui = pic_ui,
        document = { is_pic = true },
      })
      assert.is_nil(io.open(db_location, "r"))
      assert.stub(repaint_stub).was_not_called()
      pic_stats:onPostReaderReady()
      f = io.open(db_location, "r")
      assert.is_not_nil(f)
      f:close()
      assert.stub(repaint_stub).was_called()

      -- FileManager startup (document is nil): initializes eagerly in init().
      removeDB()
      ReaderStatistics:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
      })
      f = io.open(db_location, "r")
      assert.is_not_nil(f)
      f:close()
    end
  )

  it(
    "validates and repairs global statistics settings via LuaSettings.checkSchema",
    function()
      G_reader_settings:save("statistics", "corrupt")
      local stats_corrupt = ReaderStatistics:new({
        ui = createMockUI(),
        document = { is_pic = true },
      })
      assert.are.equal(5, stats_corrupt.settings.min_sec)
      assert.are.equal(120, stats_corrupt.settings.max_sec)
      assert.is_false(stats_corrupt.settings.freeze_finished_books)
      assert.is_false(stats_corrupt.settings.auto_sync)
      assert.is_true(stats_corrupt.settings.is_enabled)
      assert.are.equal(2, stats_corrupt.settings.calendar_start_day_of_week)
      assert.are.equal(3, stats_corrupt.settings.calendar_nb_book_spans)
      assert.is_true(stats_corrupt.settings.calendar_show_histogram)
      assert.is_false(stats_corrupt.settings.calendar_browse_future_months)

      G_reader_settings:save("statistics", {
        min_sec = "bad",
        max_sec = 0 / 0,
        freeze_finished_books = "bad",
        auto_sync = true,
        is_enabled = 123,
        calendar_nb_book_spans = math.huge,
        calendar_show_histogram = "bad",
        extra_setting = "keep",
      })
      local stats_repaired = ReaderStatistics:new({
        ui = createMockUI(),
        document = { is_pic = true },
      })
      assert.are.equal(5, stats_repaired.settings.min_sec)
      assert.are.equal(120, stats_repaired.settings.max_sec)
      assert.is_false(stats_repaired.settings.freeze_finished_books)
      assert.is_true(stats_repaired.settings.auto_sync)
      assert.is_true(stats_repaired.settings.is_enabled)
      assert.are.equal(2, stats_repaired.settings.calendar_start_day_of_week)
      assert.are.equal(3, stats_repaired.settings.calendar_nb_book_spans)
      assert.is_true(stats_repaired.settings.calendar_show_histogram)
      assert.is_false(stats_repaired.settings.calendar_browse_future_months)
      assert.are.equal("keep", stats_repaired.settings.extra_setting)
    end
  )

  it(
    "validates and repairs per-document stats table via LuaSettings.checkSchema",
    function()
      local LuaSettings = require("luasettings")
      local ui = createMockUI()
      local stats_path = DataStorage:getSettingsDir() .. "/stats_schema_test.lua"
      os.remove(stats_path)
      local doc_settings = LuaSettings:open(stats_path)
      doc_settings:save("partial_md5_checksum", "12345678901234567890123456789012")
      finally(function()
        os.remove(stats_path)
      end)
      ui.doc_settings = doc_settings

      local stats = ReaderStatistics:new({
        ui = ui,
        document = ui.document,
      })

      -- Non-table container falls back to valid stats schema.
      doc_settings:save("stats", "corrupt")
      stats.data_initialized = false
      stats:_initDocState(doc_settings)
      assert.is_table(stats.data.performance_in_pages)

      -- Corrupted performance_in_pages is repaired while preserving extra fields.
      doc_settings:save("stats", {
        performance_in_pages = "bad",
        custom_stat = 42,
      })
      stats.data_initialized = false
      stats:_initDocState(doc_settings)
      assert.is_table(stats.data.performance_in_pages)
      assert.are.same({}, stats.data.performance_in_pages)
      assert.are.equal(42, stats.data.custom_stat)

      -- Valid performance_in_pages entries are preserved.
      doc_settings:save("stats", {
        performance_in_pages = { [5] = 100 },
      })
      stats.data_initialized = false
      stats:_initDocState(doc_settings)
      assert.are.equal(100, stats.data.performance_in_pages[5])
    end
  )
end)
