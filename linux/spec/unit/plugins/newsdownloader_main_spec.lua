describe("NewsDownloader main plugin module", function()
  local NewsDownloader
  local UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    NewsDownloader = require("plugins/newsdownloader.koplugin/main")
    NewsDownloader.path = "plugins/newsdownloader.koplugin"
    UIManager = require("ui/uimanager")
  end)

  it(
    "should initialize NewsDownloader plugin and register to main menu",
    function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }

      local inst = NewsDownloader:new({
        ui = mock_ui,
        path = "plugins/newsdownloader.koplugin",
      })
      inst:init()

      local menu_items = {}
      inst:addToMainMenu(menu_items)
      assert.is_table(menu_items.news_downloader)
      assert.is_function(menu_items.news_downloader.sub_item_table_func)

      local sub_items = menu_items.news_downloader.sub_item_table_func()
      assert.is_table(sub_items)
      assert.is_true(#sub_items >= 3)
    end
  )

  it("should perform lazy initialization and configure paths", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }

    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
    })
    inst:lazyInitialization()

    assert.is_true(inst.initialized)
    assert.is_string(inst.download_dir)
    assert.is_string(inst.feed_config_path)
    assert.is_table(inst.settings)
  end)

  it("should open downloads folder via file manager", function()
    local FileManager = require("apps/filemanager/filemanager")
    local show_path = nil
    local old_show = FileManager.showFiles
    FileManager.showFiles = function(self, dir)
      show_path = dir
    end

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }

    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
    })
    inst:lazyInitialization()
    inst:openDownloadsFolder()

    assert.is_string(show_path)
    assert.are.equal(inst.download_dir, show_path)

    FileManager.showFiles = old_show
  end)

  it("should clean up read history on closing news document", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
      document = {
        file = "/tmp/news/article.epub",
      },
      setLastDirForFileBrowser = function() end,
    }

    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
    })
    inst.download_dir = "/tmp/news/"

    inst:onCloseDocument()
  end)

  it("should execute submenu item callbacks cleanly", function()
    local orig_show = UIManager.show
    UIManager.show = function() end

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }

    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
    })
    local sub_items = inst:getSubMenuItems()

    -- Submenu item 1: Go to news folder
    sub_items[1].callback()

    -- Submenu item 4: Settings sub items
    local settings_items = sub_items[4].sub_item_table
    assert.is_table(settings_items)
    settings_items[2].callback() -- flip never_download_images
    assert.is_boolean(settings_items[2].checked_func())

    -- Submenu item 5: About
    sub_items[5].callback()

    UIManager.show = orig_show
  end)

  it("should deserialize RSS and Atom XML strings", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
    })

    local rss_xml = [[<?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0">
      <channel>
        <title>Test RSS Feed</title>
        <item>
          <title>Article 1</title>
          <link>https://example.com/article1</link>
          <description>Article 1 description</description>
          <pubDate>Mon, 02 Jan 2006 15:04:05 MST</pubDate>
        </item>
      </channel>
    </rss>]]

    local rss_parsed = inst:deserializeXMLString(rss_xml)
    assert.is_table(rss_parsed)
    assert.is_table(rss_parsed.rss)

    local atom_xml = [[<?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <title>Test Atom Feed</title>
      <entry>
        <title>Atom Entry 1</title>
        <link href="https://example.com/atom1" />
        <summary>Atom Entry 1 summary</summary>
        <updated>2006-01-02T15:04:05Z</updated>
      </entry>
    </feed>]]

    local atom_parsed = inst:deserializeXMLString(atom_xml)
    assert.is_table(atom_parsed)
    assert.is_table(atom_parsed.feed)

    local invalid_parsed = inst:deserializeXMLString("<<<invalid xml")
    assert.is_nil(invalid_parsed)
  end)

  it(
    "should process RSS and Atom feeds with downloadFeed and createFromDescription",
    function()
      local DownloadBackend =
        require("plugins/newsdownloader.koplugin/epubdownloadbackend")
      local orig_get = DownloadBackend.getResponseAsString
      local orig_load = DownloadBackend.loadPage
      local orig_create = DownloadBackend.createEpub

      DownloadBackend.getResponseAsString = function(self, url, cookies)
        return [[<rss version="2.0"><channel><title>Mock RSS</title><item><title>Item 1</title><link>https://example.com/1</link><description>Desc 1</description></item><item><title>Item 2</title><link>https://example.com/2</link><description>Desc 2</description></item></channel></rss>]]
      end
      DownloadBackend.loadPage = function(self, link, cookies)
        return "<html><body>Mock HTML content</body></html>"
      end
      DownloadBackend.createEpub = function(
        self,
        path,
        html,
        link,
        include_images,
        msg
      )
        return true
      end

      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local inst = NewsDownloader:new({
        ui = mock_ui,
        path = "plugins/newsdownloader.koplugin",
      })
      inst:lazyInitialization()

      local unsupported = {}
      inst:processFeedSource(
        "https://example.com/rss",
        nil,
        1,
        unsupported,
        true,
        false,
        false,
        ""
      )
      assert.are.equal(#unsupported, 0)

      -- Test createFromDescription
      inst:processFeedSource(
        "https://example.com/rss",
        nil,
        1,
        unsupported,
        false,
        false,
        false,
        ""
      )
      assert.are.equal(#unsupported, 0)

      -- Test Atom processing
      DownloadBackend.getResponseAsString = function(self, url, cookies)
        return [[<feed xmlns="http://www.w3.org/2005/Atom"><title>Mock Atom</title><entry><title>Atom 1</title><link href="https://example.com/a1"/><summary>Summary 1</summary></entry><entry><title>Atom 2</title><link href="https://example.com/a2"/><summary>Summary 2</summary></entry></feed>]]
      end
      inst:processFeedSource(
        "https://example.com/atom",
        nil,
        1,
        unsupported,
        true,
        false,
        false,
        ""
      )
      assert.are.equal(#unsupported, 0)

      DownloadBackend.getResponseAsString = orig_get
      DownloadBackend.loadPage = orig_load
      DownloadBackend.createEpub = orig_create
    end
  )

  it("should manage feed list config CRUD operations", function()
    local orig_show = UIManager.show
    local orig_close = UIManager.close
    UIManager.show = function() end
    UIManager.close = function() end

    local tmp_dir = os.tmpname()
    os.remove(tmp_dir)
    require("libs/libkoreader-lfs").mkdir(tmp_dir)

    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
      download_dir = tmp_dir .. "/",
      feed_config_path = tmp_dir .. "/feed_config.lua",
    })
    inst.settings =
      require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")

    -- Save initial config
    local initial_config = {
      {
        [1] = "https://news.ycombinator.com/rss",
        limit = 5,
        download_full_article = true,
        include_images = false,
        enable_filter = false,
        filter_element = "",
      },
    }
    inst:saveConfig(initial_config)

    -- View feed list and item
    inst:viewFeedList()
    assert.is_table(inst.kv)

    local FeedView = require("plugins/newsdownloader.koplugin/feed_view")
    inst:editFeedAttribute(1, FeedView.URL, "https://example.com/feed")
    inst:editFeedAttribute(1, FeedView.LIMIT, 10)
    inst:editFeedAttribute(1, FeedView.FILTER_ELEMENT, "div.article")
    inst:editFeedAttribute(1, FeedView.DOWNLOAD_FULL_ARTICLE, true)
    inst:editFeedAttribute(1, FeedView.INCLUDE_IMAGES, false)
    inst:editFeedAttribute(1, FeedView.ENABLE_FILTER, false)

    -- Update config
    inst:updateFeedConfig(1, FeedView.LIMIT, 8)
    inst:updateFeedConfig(1, FeedView.DOWNLOAD_FULL_ARTICLE, false)
    inst:updateFeedConfig(1, FeedView.INCLUDE_IMAGES, true)
    inst:updateFeedConfig(1, FeedView.ENABLE_FILTER, true)
    inst:updateFeedConfig(1, FeedView.FILTER_ELEMENT, "article.content")

    -- Remove news
    inst:removeNewsButKeepFeedConfig()

    UIManager.show = orig_show
    UIManager.close = orig_close
  end)

  it("should handle feed configuration and processing states", function()
    local DownloadMgr = require("ui/downloadmgr")

    local tmp_dir = os.tmpname()
    os.remove(tmp_dir)
    require("libs/libkoreader-lfs").mkdir(tmp_dir)

    local mock_ui = {
      menu = { registerToMainMenu = function() end },
    }
    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
      download_dir = tmp_dir .. "/",
      feed_config_path = tmp_dir .. "/feed_config.lua",
    })
    inst.initialized = true
    inst.settings =
      require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")
    inst.settings:save(NewsDownloader.config_key_custom_dl_dir, tmp_dir .. "/")
    stub(NewsDownloader, "getSettings").returns(inst.settings)

    local DownloadBackend =
      require("plugins/newsdownloader.koplugin/epubdownloadbackend")
    local orig_get = DownloadBackend.getResponseAsString
    local orig_load = DownloadBackend.loadPage
    local orig_create = DownloadBackend.createEpub
    local orig_dm_new = DownloadMgr.new

    finally(function()
      NewsDownloader.getSettings:revert()
      DownloadBackend.getResponseAsString = orig_get
      DownloadBackend.loadPage = orig_load
      DownloadBackend.createEpub = orig_create
      DownloadMgr.new = orig_dm_new
      require("libs/libkoreader-lfs").rmdir(tmp_dir)
    end)

    DownloadBackend.getResponseAsString = function(self_db, url)
      if url == "https://example.com/rss" then
        return [[<rss version="2.0"><channel><title>Single Item RSS</title><item><title>Article 1</title><link>https://example.com/art1</link><description>Desc 1</description></item></channel></rss>]]
      end
      error("Download failed for: " .. tostring(url))
    end
    DownloadBackend.loadPage = function()
      return "<html><body>Content</body></html>"
    end
    DownloadBackend.createEpub = function() end

    -- 1. Valid feed config with mock processing
    local valid_config = {
      {
        [1] = "https://example.com/rss",
        limit = 2,
        download_full_article = true,
        include_images = false,
      },
    }
    inst:saveConfig(valid_config)

    local unsupported_valid = {}
    inst:processFeedSource(
      "https://example.com/rss",
      nil,
      2,
      unsupported_valid,
      true,
      false,
      false,
      ""
    )
    assert.are.equal(0, #unsupported_valid)

    -- 2. Feed config resulting in errors
    local unsupported_urls = {}
    inst:processFeedSource(
      "https://invalid.example.com",
      nil,
      2,
      unsupported_urls,
      false,
      false,
      false,
      ""
    )
    assert.are.equal(1, #unsupported_urls)
    assert.are.equal("https://invalid.example.com", unsupported_urls[1][1])

    -- 3. setCustomDownloadDirectory
    DownloadMgr.new = function(cls, opts)
      return {
        chooseDir = function(self_dm, curr_dir)
          if opts.onConfirm then
            opts.onConfirm(tmp_dir)
          end
        end,
      }
    end

    inst:setCustomDownloadDirectory()
  end)

  it(
    "should correctly set include_images and filter_element hash fields when updating feed with omitted fields",
    function()
      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      require("libs/libkoreader-lfs").mkdir(tmp_dir)

      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local inst = NewsDownloader:new({
        ui = mock_ui,
        path = "plugins/newsdownloader.koplugin",
        download_dir = tmp_dir .. "/",
        feed_config_path = tmp_dir .. "/feed_config.lua",
      })
      inst.settings =
        require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")

      -- Feed where include_images and filter_element are omitted
      local config = {
        {
          [1] = "https://example.com/rss",
          limit = 5,
        },
      }
      inst:saveConfig(config)

      local FeedView = require("plugins/newsdownloader.koplugin/feed_view")
      local orig_view = inst.viewFeedItem
      inst.viewFeedItem = function() end
      finally(function()
        inst.viewFeedItem = orig_view
      end)

      inst:updateFeedConfig(1, FeedView.INCLUDE_IMAGES, true)
      inst:updateFeedConfig(1, FeedView.FILTER_ELEMENT, "div.article")

      local Persist = require("persist")
      local saved = Persist:new({
        path = inst.feed_config_path,
      }):load()
      assert.is_true(saved[1].include_images == true)
      assert.are.equal("div.article", saved[1].filter_element)
    end
  )

  it(
    "should handle empty Atom feed without crash and process 1-item RSS feed",
    function()
      local DownloadBackend =
        require("plugins/newsdownloader.koplugin/epubdownloadbackend")
      local orig_get = DownloadBackend.getResponseAsString
      local orig_load = DownloadBackend.loadPage
      local orig_create = DownloadBackend.createEpub

      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local inst = NewsDownloader:new({
        ui = mock_ui,
        path = "plugins/newsdownloader.koplugin",
      })

      finally(function()
        DownloadBackend.getResponseAsString = orig_get
        DownloadBackend.loadPage = orig_load
        DownloadBackend.createEpub = orig_create
      end)

      -- 1. Empty Atom feed should not crash on feeds.feed.entry[1]
      DownloadBackend.getResponseAsString = function()
        return [[<feed xmlns="http://www.w3.org/2005/Atom"><title>Empty Atom Feed</title></feed>]]
      end
      local unsupported = {}
      local atom_ok, atom_err = pcall(function()
        inst:processFeedSource(
          "https://example.com/atom_empty",
          nil,
          5,
          unsupported,
          true,
          false,
          false,
          ""
        )
      end)
      assert.is_true(
        atom_ok,
        "empty Atom feed should not crash with error: " .. tostring(atom_err)
      )

      -- 2. 1-item RSS feed should be recognized and processed
      DownloadBackend.getResponseAsString = function()
        return [[<rss version="2.0"><channel><title>Single Item RSS</title><item><title>Article 1</title><link>https://example.com/art1</link><description>Desc 1</description></item></channel></rss>]]
      end
      DownloadBackend.loadPage = function()
        return "<html><body>Content</body></html>"
      end
      local epub_created = false
      DownloadBackend.createEpub = function()
        epub_created = true
      end

      local unsupported_rss = {}
      inst:processFeedSource(
        "https://example.com/rss_single",
        nil,
        5,
        unsupported_rss,
        true,
        false,
        false,
        ""
      )
      assert.are.equal(0, #unsupported_rss)
      assert.is_true(epub_created)
    end
  )

  it(
    "should delegate news sync to non-blocking background fork job with preflight validation and deduplication (issue #157)",
    function()
      local BackgroundJobs = require("background_jobs")
      local FFIUtil = require("ffi/util")
      local NetworkMgr = require("ui/network/manager")
      local Notification = require("ui/widget/notification")
      local gettext = require("gettext")

      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      require("libs/libkoreader-lfs").mkdir(tmp_dir)

      local shown_widgets = {}
      local orig_show = UIManager.show
      UIManager.show = function(self_ui, widget)
        table.insert(shown_widgets, widget)
      end

      local notifications = {}
      local orig_notify = Notification.notify
      Notification.notify = function(self_n, text, ...)
        table.insert(notifications, text)
      end

      local orig_run_when_online = NetworkMgr.runWhenOnline
      NetworkMgr.runWhenOnline = function(self_nm, callback)
        callback()
      end

      local mock_ui = {
        menu = { registerToMainMenu = function() end },
      }
      local inst = NewsDownloader:new({
        ui = mock_ui,
        path = "plugins/newsdownloader.koplugin",
        download_dir = tmp_dir .. "/",
        feed_config_path = tmp_dir .. "/feed_config.lua",
      })
      inst.initialized = true
      inst.settings =
        require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")
      inst.settings:save(
        NewsDownloader.config_key_custom_dl_dir,
        tmp_dir .. "/"
      )
      stub(NewsDownloader, "getSettings").returns(inst.settings)

      local captured_job
      local orig_insert = BackgroundJobs.insertKeyed
      BackgroundJobs.insertKeyed = function(job)
        captured_job = job
        return true
      end

      local orig_process = NewsDownloader.processFeedSource
      local processed_urls = {}
      local processed_limits = {}
      NewsDownloader.processFeedSource = function(
        self_p,
        url,
        creds,
        limit,
        unsupported,
        full_art,
        images,
        enable_filter,
        filter_elem
      )
        table.insert(processed_urls, url)
        table.insert(processed_limits, limit)
      end

      finally(function()
        UIManager.show = orig_show
        Notification.notify = orig_notify
        NetworkMgr.runWhenOnline = orig_run_when_online
        BackgroundJobs.insertKeyed = orig_insert
        NewsDownloader.processFeedSource = orig_process
        NewsDownloader.getSettings:revert()
        require("libs/libkoreader-lfs").rmdir(tmp_dir)
      end)

      -- 1. Preflight: invalid feed config syntax shows InfoMessage
      local invalid_file = io.open(inst.feed_config_path, "w")
      invalid_file:write("invalid lua syntax {[[")
      invalid_file:close()

      shown_widgets = {}
      inst:syncNewsFeeds()
      assert.are.equal(1, #shown_widgets)
      assert.is_not_nil(
        shown_widgets[1].text:find(
          gettext("Invalid configuration file. Detailed error message:\n%1"):gsub(
            "%%1.*",
            ""
          ),
          1,
          true
        )
      )

      -- Preflight: non-table feed config shows descriptive fallback instead of raw %1 or gsub crash
      for _, case in ipairs({
        { body = "", expected = "expected table, got nil" },
        { body = "return true", expected = "expected table, got boolean" },
      }) do
        local f = io.open(inst.feed_config_path, "w")
        f:write(case.body)
        f:close()

        shown_widgets = {}
        inst:syncNewsFeeds()
        assert.are.equal(1, #shown_widgets)
        assert.are.equal(
          FFIUtil.template(
            gettext("Invalid configuration file. Detailed error message:\n%1"),
            case.expected
          ),
          shown_widgets[1].text
        )
      end

      -- 2. Preflight: empty feed config shows ConfirmBox
      inst:saveConfig({})
      shown_widgets = {}
      inst:syncNewsFeeds()
      assert.are.equal(1, #shown_widgets)
      assert.are.equal(
        gettext(
          "Feed list is empty. If you want to download news, you'll have to add a feed first."
        ),
        shown_widgets[1].text
      )
      assert.are.equal(gettext("Edit feed list"), shown_widgets[1].ok_text)

      -- 2b. Preflight: invalid-only feed configs show ConfirmBox without starting sync
      for _, invalid_feeds in ipairs({
        { {} },
        { { [1] = "https://example.com/missing-limit.xml" } },
        {
          { [1] = "https://example.com/non-numeric-limit.xml", limit = "abc" },
        },
        { { [1] = "https://example.com/empty-limit.xml", limit = "" } },
        { { limit = 5 } },
        {
          { [1] = "https://example.com/missing-limit.xml" },
          { limit = 3 },
        },
      }) do
        inst:saveConfig(invalid_feeds)
        shown_widgets = {}
        notifications = {}
        captured_job = nil
        inst:syncNewsFeeds()
        assert.are.equal(0, #notifications)
        assert.is_nil(captured_job)
        assert.are.equal(1, #shown_widgets)
        assert.are.equal(
          gettext(
            "Feed list is empty. If you want to download news, you'll have to add a feed first."
          ),
          shown_widgets[1].text
        )
        assert.are.equal(gettext("Edit feed list"), shown_widgets[1].ok_text)
        assert.are.equal(gettext("Close"), shown_widgets[1].cancel_text)
      end

      -- 3. Valid config dispatches BackgroundJobs.insertKeyed with fork
      local valid_config = {
        {
          [1] = "https://example.com/feed.xml",
          limit = "2",
          download_full_article = true,
          include_images = false,
        },
      }
      inst:saveConfig(valid_config)

      captured_job = nil
      notifications = {}
      inst:syncNewsFeeds()

      assert.is_not_nil(captured_job)
      assert.are.equal("fork", captured_job.executable)
      assert.is_function(captured_job.action)
      assert.is_function(captured_job.callback)
      assert.are.equal(1, #notifications)
      assert.are.equal(gettext("Synchronizing news feeds…"), notifications[1])

      -- 4. Deduplication: when all feeds are already queued, report sync in progress
      notifications = {}
      inst:syncNewsFeeds()
      assert.are.equal(1, #notifications)
      assert.are.equal(
        gettext("Sync is already in progress."),
        notifications[1]
      )

      -- 5. Test background action execution with mock feed processing
      local bg_result = captured_job.action()
      assert.is_table(bg_result)
      assert.is_true(bg_result.ok)
      assert.are.equal(1, #processed_urls)
      assert.are.equal("https://example.com/feed.xml", processed_urls[1])
      assert.are.equal(2, processed_limits[1])

      -- 6. Callback updates feed timestamp and notifies on success
      notifications = {}
      captured_job.callback({ result = bg_result })
      local times = inst.settings:readTableRef("feed_last_sync_times")
      assert.is_number(times["https://example.com/feed.xml"])
      assert.are.equal(1, #notifications)
      assert.are.equal(gettext("Downloading news finished."), notifications[1])

      -- 7. Multi-feed error handling: queue another feed and callback with error
      captured_job = nil
      inst:syncNewsFeeds()
      assert.is_not_nil(captured_job)
      notifications = {}
      captured_job.callback({
        result = {
          ok = false,
          unsupported_feeds_urls = { { "https://broken.com", "404" } },
        },
      })
      assert.are.equal(1, #notifications)
      assert.are.equal(
        gettext("Downloading news finished with errors."),
        notifications[1]
      )

      -- 8. Callback handles non-table sentinels (e.g. fork failure or exit code) without crash
      captured_job = nil
      inst:syncNewsFeeds()
      assert.is_not_nil(captured_job)
      assert.has_no.errors(function()
        captured_job.callback({ result = false })
      end)

      -- 9. Rejects non-numeric feed limit in processSingleFeedInBackground
      assert.has.errors(function()
        NewsDownloader:processSingleFeedInBackground({
          url = "https://example.com/feed.xml",
          limit = "5",
        })
      end)

      -- 10. Preflight: mixed invalid and valid entries skips invalid ones and syncs valid feed
      inst:saveConfig({
        { [1] = "https://example.com/no-limit.xml" },
        { [1] = "https://example.com/non-numeric.xml", limit = "abc" },
        { limit = 4 },
        { [1] = "https://example.com/mixed-valid.xml", limit = "3" },
      })
      shown_widgets = {}
      notifications = {}
      captured_job = nil
      processed_urls = {}
      processed_limits = {}
      inst:syncNewsFeeds()
      assert.are.equal(0, #shown_widgets)
      assert.are.equal(1, #notifications)
      assert.are.equal(gettext("Synchronizing news feeds…"), notifications[1])
      assert.is_not_nil(captured_job)
      local mixed_result = captured_job.action()
      assert.is_true(mixed_result.ok)
      assert.are.same({ "https://example.com/mixed-valid.xml" }, processed_urls)
      assert.are.same({ 3 }, processed_limits)
      captured_job.callback({ result = mixed_result })
    end
  )

  it("handles automatic news sync when idle via BackgroundJobs", function()
    local BackgroundJobs = require("background_jobs")
    local tmp_dir = os.tmpname()
    os.remove(tmp_dir)
    require("libs/libkoreader-lfs").mkdir(tmp_dir)

    local mock_ui = {
      menu = { registerToMainMenu = function() end },
    }
    local inst = NewsDownloader:new({
      ui = mock_ui,
      path = "plugins/newsdownloader.koplugin",
      download_dir = tmp_dir .. "/",
      feed_config_path = tmp_dir .. "/feed_config.lua",
    })
    inst.initialized = true
    inst.settings =
      require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")
    inst.settings:save(NewsDownloader.config_key_custom_dl_dir, tmp_dir .. "/")
    stub(NewsDownloader, "getSettings").returns(inst.settings)

    local NetworkMgr = require("ui/network/manager")
    local orig_online = NetworkMgr.isOnline
    local is_online = true
    local online_call_count = 0
    NetworkMgr.isOnline = function()
      online_call_count = online_call_count + 1
      return is_online
    end

    local captured_job = nil
    local orig_insert = BackgroundJobs.insertKeyed
    BackgroundJobs.insertKeyed = function(job)
      captured_job = job
      return true
    end

    local orig_process = NewsDownloader.processFeedSource
    local orig_file_extension = NewsDownloader.file_extension
    NewsDownloader.file_extension = ".mobi"
    local processed_urls = {}
    local processed_extensions = {}
    NewsDownloader.processFeedSource = function(self_p, url)
      table.insert(processed_urls, url)
      table.insert(processed_extensions, self_p.file_extension)
    end

    finally(function()
      NetworkMgr.isOnline = orig_online
      BackgroundJobs.insertKeyed = orig_insert
      NewsDownloader.processFeedSource = orig_process
      NewsDownloader.file_extension = orig_file_extension
      NewsDownloader.getSettings:revert()
      require("libs/libkoreader-lfs").rmdir(tmp_dir)
    end)

    local test_config = {
      {
        [1] = "https://example.com/feed1.xml",
        limit = 2,
      },
      {
        [1] = "https://example.com/feed2.xml",
        limit = 3,
      },
    }
    inst:saveConfig(test_config)

    -- 1. Does nothing when auto_sync is false/nil
    inst.settings:delete("auto_sync")
    NewsDownloader.syncWhenIdle()
    assert.is_nil(captured_job)

    -- 2. Does nothing when network is offline
    inst.settings:save("auto_sync", true)
    is_online = false
    NewsDownloader.syncWhenIdle()
    assert.is_nil(captured_job)

    -- 3. Enqueues oldest due feed when online
    is_online = true
    online_call_count = 0
    local now = os.time()
    local times = inst.settings:readTableRef("feed_last_sync_times")
    times["https://example.com/feed1.xml"] = now - 7200 -- 2 hours ago (due)
    times["https://example.com/feed2.xml"] = now - 1800 -- 30 mins ago (not due)
    inst.settings:flush()

    NewsDownloader.syncWhenIdle()
    assert.are.equal(1, online_call_count)
    assert.is_not_nil(captured_job)
    assert.are.equal("fork", captured_job.executable)

    -- Verify it selected feed1 (the due feed)
    local bg_res = captured_job.action()
    assert.is_true(bg_res.ok)
    assert.are.equal(1, #processed_urls)
    assert.are.equal("https://example.com/feed1.xml", processed_urls[1])
    assert.are.equal(".mobi", processed_extensions[1])

    -- Callback updates feed1 timestamp for both success and error
    captured_job.callback({ result = bg_res })
    assert.is_true(times["https://example.com/feed1.xml"] >= now)

    -- 4. When all feeds are recent (<3600s), syncWhenIdle enqueues nothing, but checks online
    captured_job = nil
    times["https://example.com/feed1.xml"] = os.time() - 500
    times["https://example.com/feed2.xml"] = os.time() - 500
    NewsDownloader.syncWhenIdle()
    assert.are.equal(2, online_call_count)
    assert.is_nil(captured_job)

    -- 5. syncWhenIdle skips feeds with non-numeric or empty limits
    inst:saveConfig({
      { [1] = "https://example.com/bad-limit.xml", limit = "abc" },
      { [1] = "https://example.com/empty-limit.xml", limit = "" },
      { [1] = "https://example.com/valid-due.xml", limit = "4" },
    })
    captured_job = nil
    processed_urls = {}
    NewsDownloader.syncWhenIdle()
    assert.is_not_nil(captured_job)
    local valid_due_res = captured_job.action()
    assert.is_true(valid_due_res.ok)
    assert.are.same({ "https://example.com/valid-due.xml" }, processed_urls)
    captured_job.callback({ result = valid_due_res })

    inst:saveConfig({
      { [1] = "https://example.com/bad-limit.xml", limit = "abc" },
      { [1] = "https://example.com/empty-limit.xml", limit = "" },
    })
    captured_job = nil
    NewsDownloader.syncWhenIdle()
    assert.is_nil(captured_job)
  end)

  it("verifies standing idle job registration in BackgroundJobs", function()
    local PluginShare = require("pluginshare")
    local call_count = 0
    local orig_syncWhenIdle = NewsDownloader.syncWhenIdle
    NewsDownloader.syncWhenIdle = function()
      call_count = call_count + 1
    end
    finally(function()
      NewsDownloader.syncWhenIdle = orig_syncWhenIdle
    end)

    local found_count = 0
    for _, job in ipairs(PluginShare.backgroundJobs) do
      if job.when == "idle" and job.repeated == true then
        found_count = found_count + 1
        job.executable()
      end
    end
    assert.is_true(found_count > 0)
    assert.are.equal(1, call_count)
  end)

  it("returns disabled table when Device:hasNetwork() is false", function()
    local Device = require("device")
    local orig_has_network = Device.hasNetwork
    local orig_loaded = package.loaded["plugins/newsdownloader.koplugin/main"]
    finally(function()
      Device.hasNetwork = orig_has_network
      package.loaded["plugins/newsdownloader.koplugin/main"] = orig_loaded
    end)

    Device.hasNetwork = function()
      return false
    end
    package.loaded["plugins/newsdownloader.koplugin/main"] = nil
    local mod = require("plugins/newsdownloader.koplugin/main")
    assert.are.same({ disabled = true }, mod)
  end)

  it(
    "throttles registered idle sync job via BackgroundRunner 60s cooldown end-to-end",
    function()
      local Device = require("device")
      local MockTime = require("mock_time")
      local NetworkMgr = require("ui/network/manager")
      local PluginShare = require("pluginshare")

      local orig_jobs = {}
      local orig_insert_times = {}
      for i, job in ipairs(PluginShare.backgroundJobs) do
        orig_jobs[i] = job
        orig_insert_times[i] = job.insert_time
      end
      local orig_wait_event = Device.input.waitEvent
      Device.input.waitEvent = function() end
      local orig_device_idling = UIManager.DeviceIdling
      UIManager.DeviceIdling = true

      local online_checks = 0
      local orig_is_online = NetworkMgr.isOnline
      NetworkMgr.isOnline = function()
        online_checks = online_checks + 1
        return false
      end
      stub(NewsDownloader, "getSettings").returns({
        isTrue = function(_self, key)
          return key == "auto_sync"
        end,
      })

      MockTime:install()
      UIManager:setRunForeverMode()
      requireBackgroundRunner()

      finally(function()
        NewsDownloader.getSettings:revert()
        NetworkMgr.isOnline = orig_is_online
        stopBackgroundRunner()
        UIManager:unsetRunForeverMode()
        MockTime:increase(2)
        UIManager:handleInput()
        for i, job in ipairs(orig_jobs) do
          job.insert_time = orig_insert_times[i]
        end
        PluginShare.backgroundJobs = orig_jobs
        UIManager.DeviceIdling = orig_device_idling
        Device.input.waitEvent = orig_wait_event
        MockTime:uninstall()
      end)

      -- First tick stamps insert_time; waits 60s before running even while idling.
      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(0, online_checks)

      MockTime:increase(59)
      UIManager:handleInput()
      assert.are.equal(0, online_checks)

      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(1, online_checks)

      MockTime:increase(59)
      UIManager:handleInput()
      assert.are.equal(1, online_checks)

      MockTime:increase(1)
      UIManager:handleInput()
      assert.are.equal(2, online_checks)
    end
  )

  it(
    "preserves manual completion and error notifications across idle promotion and re-sync (issue #157)",
    function()
      local BackgroundJobs = require("background_jobs")
      local FFIUtil = require("ffi/util")
      local NetworkMgr = require("ui/network/manager")
      local Notification = require("ui/widget/notification")
      local gettext = require("gettext")
      local time = require("ui/time")

      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      require("libs/libkoreader-lfs").mkdir(tmp_dir)

      local notifications = {}
      local orig_notify = Notification.notify
      Notification.notify = function(_, text)
        table.insert(notifications, text)
      end

      local orig_run_when_online = NetworkMgr.runWhenOnline
      NetworkMgr.runWhenOnline = function(_, cb)
        cb()
      end
      local orig_online = NetworkMgr.isOnline
      NetworkMgr.isOnline = function()
        return true
      end

      local orig_monotonic = time.monotonic
      local orig_since = time.since
      local fake_now = time.s(1000)
      time.monotonic = function()
        return fake_now
      end
      time.since = function(t)
        return fake_now - t
      end

      local active_job
      local orig_insert = BackgroundJobs.insertKeyed
      BackgroundJobs.insertKeyed = function(job)
        active_job = job
        return true
      end

      local mock_ui = {
        menu = { registerToMainMenu = function() end },
      }
      local inst = NewsDownloader:new({
        ui = mock_ui,
        path = "plugins/newsdownloader.koplugin",
        download_dir = tmp_dir .. "/",
        feed_config_path = tmp_dir .. "/feed_config.lua",
      })
      inst.initialized = true
      inst.settings =
        require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")
      inst.settings:save(
        NewsDownloader.config_key_custom_dl_dir,
        tmp_dir .. "/"
      )
      inst.settings:save("auto_sync", true)
      stub(NewsDownloader, "getSettings").returns(inst.settings)

      finally(function()
        while active_job do
          local job = active_job
          active_job = nil
          job.callback({ result = { ok = true } })
        end
        Notification.notify = orig_notify
        NetworkMgr.runWhenOnline = orig_run_when_online
        NetworkMgr.isOnline = orig_online
        time.monotonic = orig_monotonic
        time.since = orig_since
        BackgroundJobs.insertKeyed = orig_insert
        NewsDownloader.getSettings:revert()
        FFIUtil.purgeDir(tmp_dir)
      end)

      local function drain_next(result)
        local job = assert(active_job)
        active_job = nil
        job.callback({ result = result })
      end

      -- Case 1: Idle sync already queued sole feed; manual sync promotes to notify completion.
      inst:saveConfig({
        { [1] = "https://example.com/sole.xml", limit = 2 },
      })
      NewsDownloader.syncWhenIdle()
      assert.is_not_nil(active_job)
      assert.are.same({}, notifications)

      inst:syncNewsFeeds()
      assert.are.same(
        { gettext("Sync is already in progress.") },
        notifications
      )

      notifications = {}
      drain_next({ ok = true })
      assert.is_nil(active_job)
      assert.are.same({ gettext("Downloading news finished.") }, notifications)

      -- Case 2: Mid-batch manual re-sync must not wipe earlier error state.
      inst:saveConfig({
        { [1] = "https://example.com/fail1.xml", limit = 1 },
        { [1] = "https://example.com/ok2.xml", limit = 1 },
      })
      notifications = {}
      inst:syncNewsFeeds()
      assert.are.same({ gettext("Synchronizing news feeds…") }, notifications)

      -- First feed fails; ok2 starts running.
      drain_next({
        ok = false,
        unsupported_feeds_urls = { { "https://example.com/fail1.xml", "500" } },
      })
      assert.is_not_nil(active_job)

      -- User appends ok3 (replacing fail1 in config) mid-batch and runs manual sync again (added_any == true).
      inst:saveConfig({
        { [1] = "https://example.com/ok2.xml", limit = 1 },
        { [1] = "https://example.com/ok3.xml", limit = 1 },
      })
      notifications = {}
      inst:syncNewsFeeds()
      assert.are.same({ gettext("Synchronizing news feeds…") }, notifications)

      notifications = {}
      drain_next({ ok = true }) -- ok2 succeeds
      drain_next({ ok = true }) -- ok3 succeeds
      assert.is_nil(active_job)
      assert.are.same(
        { gettext("Downloading news finished with errors.") },
        notifications
      )

      -- Case 3: Previous idle failure does not taint a later manual sync or emit idle toast.
      fake_now = fake_now + time.s(61)
      local times = inst.settings:readTableRef("feed_last_sync_times")
      times["https://example.com/ok2.xml"] = os.time() - 7200
      times["https://example.com/ok3.xml"] = os.time()
      inst.settings:flush()
      notifications = {}
      NewsDownloader.syncWhenIdle()
      assert.is_not_nil(active_job)
      drain_next({
        ok = false,
        unsupported_feeds_urls = { { "https://example.com/ok2.xml", "500" } },
      })
      assert.is_nil(active_job)
      assert.are.same({}, notifications)

      inst:saveConfig({
        { [1] = "https://example.com/ok3.xml", limit = 1 },
      })
      notifications = {}
      inst:syncNewsFeeds()
      drain_next({ ok = true })
      assert.are.same({
        gettext("Synchronizing news feeds…"),
        gettext("Downloading news finished."),
      }, notifications)
    end
  )

  it(
    "rejects non-table and malformed feed_config entries across all entry points without overwriting config",
    function()
      local BackgroundJobs = require("background_jobs")
      local FFIUtil = require("ffi/util")
      local FeedView = require("plugins/newsdownloader.koplugin/feed_view")
      local NetworkMgr = require("ui/network/manager")
      local Trapper = require("ui/trapper")
      local gettext = require("gettext")
      local lfs = require("libs/libkoreader-lfs")
      local util = require("util")

      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      lfs.mkdir(tmp_dir)

      local inst = NewsDownloader:new({
        ui = { menu = { registerToMainMenu = function() end } },
        path = "plugins/newsdownloader.koplugin",
        download_dir = tmp_dir .. "/",
        feed_config_path = tmp_dir .. "/feed_config.lua",
      })
      inst.initialized = true
      inst.settings =
        require("frontend/luasettings"):open(tmp_dir .. "/settings.lua")
      inst.settings:save(NewsDownloader.config_key_custom_dl_dir, tmp_dir .. "/")
      inst.settings:save("auto_sync", true)
      stub(NewsDownloader, "getSettings").returns(inst.settings)

      local shown_widgets = {}
      local orig_show = UIManager.show
      UIManager.show = function(_self, widget)
        table.insert(shown_widgets, widget)
      end

      local orig_close = UIManager.close
      UIManager.close = function() end

      local trapper_infos = {}
      local trapper_confirms = {}
      local confirm_result = false
      local orig_info = Trapper.info
      local orig_confirm = Trapper.confirm
      local orig_clear = Trapper.clear
      local orig_wrap = Trapper.wrap
      Trapper.info = function(_self, text)
        table.insert(trapper_infos, text)
      end
      Trapper.confirm = function(_self, text, ok_text, cancel_text)
        table.insert(trapper_confirms, {
          text = text,
          ok_text = ok_text,
          cancel_text = cancel_text,
        })
        return confirm_result
      end
      Trapper.clear = function() end
      Trapper.wrap = function(_self, fn)
        fn()
      end

      local online_checks = 0
      local orig_is_online = NetworkMgr.isOnline
      NetworkMgr.isOnline = function()
        online_checks = online_checks + 1
        return true
      end

      local captured_job
      local orig_insert = BackgroundJobs.insertKeyed
      BackgroundJobs.insertKeyed = function(job)
        captured_job = job
        return true
      end

      finally(function()
        UIManager.show = orig_show
        UIManager.close = orig_close
        Trapper.info = orig_info
        Trapper.confirm = orig_confirm
        Trapper.clear = orig_clear
        Trapper.wrap = orig_wrap
        NetworkMgr.isOnline = orig_is_online
        BackgroundJobs.insertKeyed = orig_insert
        NewsDownloader.getSettings:revert()
        FFIUtil.purgeDir(tmp_dir)
      end)

      local invalid_cases = {
        { body = "", expected = "expected table, got nil" },
        { body = "return", expected = "expected table, got nil" },
        { body = "return nil", expected = "expected table, got nil" },
        { body = "return 1", expected = "expected table, got number" },
        { body = "return true", expected = "expected table, got boolean" },
        { body = 'return "x"', expected = "expected table, got string" },
        {
          body = "return { 1 }",
          expected = "expected table at index 1, got number",
        },
        {
          body = 'return { { [1] = "https://example.com/ok.xml", limit = 1 }, 1 }',
          expected = "expected table at index 2, got number",
        },
        { body = "return { broken syntax", expected = nil },
      }

      for _, case in ipairs(invalid_cases) do
        util.writeToFile(case.body, inst.feed_config_path, false)

        -- 1. syncNewsFeeds
        shown_widgets = {}
        captured_job = nil
        inst:syncNewsFeeds()
        assert.is_nil(captured_job)
        assert.are.equal(1, #shown_widgets)
        if case.expected then
          assert.are.equal(
            FFIUtil.template(
              gettext("Invalid configuration file. Detailed error message:\n%1"),
              case.expected
            ),
            shown_widgets[1].text
          )
        else
          assert.is_truthy(shown_widgets[1].text:find(
            gettext("Invalid configuration file. Detailed error message:\n%1"):gsub(
              "%%1.*",
              ""
            ),
            1,
            true
          ))
        end

        -- 2. syncWhenIdle
        local prev_online_checks = online_checks
        captured_job = nil
        NewsDownloader.syncWhenIdle()
        assert.are.equal(prev_online_checks + 1, online_checks)
        assert.is_nil(captured_job)

        -- 3. viewFeedList
        trapper_confirms = {}
        shown_widgets = {}
        confirm_result = false
        inst:viewFeedList()
        assert.are.equal(1, #trapper_confirms)
        assert.are.equal(
          gettext(
            "Could not open feed list. Feeds configuration file is invalid."
          ),
          trapper_confirms[1].text
        )
        assert.are.equal(0, #shown_widgets)

        -- 4. updateFeedConfig (must report detail and preserve file bytes)
        trapper_infos = {}
        inst:updateFeedConfig(1, FeedView.LIMIT, 5)
        assert.are.equal(1, #trapper_infos)
        assert.are.equal(case.body, util.readFromFile(inst.feed_config_path))
        if case.expected then
          assert.are.equal(
            FFIUtil.template(
              gettext("Invalid configuration file. Detailed error message:\n%1"),
              case.expected
            ),
            trapper_infos[1]
          )
        end

        -- 5. deleteFeed (must report detail and preserve file bytes)
        trapper_infos = {}
        trapper_confirms = {}
        inst:deleteFeed(1)
        assert.are.equal(1, #trapper_infos)
        assert.are.equal(0, #trapper_confirms)
        assert.are.equal(case.body, util.readFromFile(inst.feed_config_path))
        if case.expected then
          assert.are.equal(
            FFIUtil.template(
              gettext("Invalid configuration file. Detailed error message:\n%1"),
              case.expected
            ),
            trapper_infos[1]
          )
        end
      end

      -- Confirm empty ({}) and empty-feed ({ {} }) tables remain valid for viewFeedList
      for _, valid_body in ipairs({ "return {}", "return { {} }" }) do
        util.writeToFile(valid_body, inst.feed_config_path, false)
        trapper_confirms = {}
        shown_widgets = {}
        inst:viewFeedList()
        assert.are.equal(0, #trapper_confirms)
        assert.are.equal(1, #shown_widgets)
      end
    end
  )

  it(
    "toggles boolean feed attributes via MultiConfirmBox without FixMe double-close",
    function()
      local FeedView = require("plugins/newsdownloader.koplugin/feed_view")
      local FFIUtil = require("ffi/util")
      local logger = require("logger")
      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      require("libs/libkoreader-lfs").mkdir(tmp_dir)

      local warn_spy = spy.on(logger, "warn")
      local shown_boxes = {}
      local inst
      finally(function()
        warn_spy:revert()
        for _, box in ipairs(shown_boxes) do
          UIManager:closeIfShown(box)
        end
        if inst and inst.kv then
          UIManager:closeIfShown(inst.kv)
        end
        FFIUtil.purgeDir(tmp_dir)
      end)

      inst = NewsDownloader:new({
        ui = { menu = { registerToMainMenu = function() end } },
        path = "plugins/newsdownloader.koplugin",
        download_dir = tmp_dir .. "/",
        feed_config_path = tmp_dir .. "/feed_config.lua",
      })
      inst.initialized = true
      inst:saveConfig({
        {
          [1] = "https://example.com/rss",
          limit = 5,
          download_full_article = false,
          include_images = false,
          enable_filter = false,
          filter_element = "",
        },
      })

      inst:editFeedAttribute(1, FeedView.DOWNLOAD_FULL_ARTICLE, false)
      local box_yes = UIManager._window_stack[#UIManager._window_stack].widget
      table.insert(shown_boxes, box_yes)
      box_yes[1][1][1][1][3].buttons[1][2].callback()
      assert.is_false(UIManager:isWindowWidget(box_yes))
      assert.is_true(
        dofile(inst.feed_config_path)[1].download_full_article
      )
      UIManager:closeIfShown(inst.kv)
      inst.kv = nil

      inst:editFeedAttribute(1, FeedView.INCLUDE_IMAGES, true)
      local box_no = UIManager._window_stack[#UIManager._window_stack].widget
      table.insert(shown_boxes, box_no)
      box_no[1][1][1][1][3].buttons[1][3].callback()
      assert.is_false(UIManager:isWindowWidget(box_no))
      assert.is_false(dofile(inst.feed_config_path)[1].include_images)

      for _, call in ipairs(warn_spy.calls) do
        assert.is_nil(tostring(call.vals[1]):match("FixMe"))
      end
    end
  )
end)
