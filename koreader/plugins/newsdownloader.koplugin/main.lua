local Device = require("device")
if not Device:hasNetwork() then
  return { disabled = true }
end

local BD = require("ui/bidi")
local BackgroundJobs = require("background_jobs")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
--local DownloadBackend = require("plugins/newsdownloader.koplugin/internaldownloadbackend")
--local DownloadBackend = require("luahttpdownloadbackend")
local DownloadBackend =
  require("plugins/newsdownloader.koplugin/epubdownloadbackend")
local FFIUtil = require("ffi/util")
local FeedView = require("plugins/newsdownloader.koplugin/feed_view")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LuaSettings = require("frontend/luasettings")
local MultiConfirmBox = require("ui/widget/multiconfirmbox")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local Persist = require("persist")
local ReadHistory = require("readhistory")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local dateparser = require("plugins/newsdownloader.koplugin/lib/dateparser")
local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")
local T = FFIUtil.template

local NewsDownloader = WidgetContainer:extend({
  name = "news_downloader",
  initialized = false,
  feed_config_file = "feed_config.lua",
  feed_config_path = nil,
  settings = nil,
  download_dir_name = "news",
  download_dir = nil,
  file_extension = ".epub",
  config_key_custom_dl_dir = "custom_dl_dir",
  empty_feed = {
    [1] = "https://",
    limit = 5,
    download_full_article = true,
    include_images = true,
    enable_filter = false,
    filter_element = "",
  },
  kv = nil, -- KeyValuePage
})

local _feed_queue = {}
local _is_manual_sync = false
local _manual_sync_has_errors = false
local _current_fork_feed = nil
local _last_idle_time = nil

local _news_settings = nil
function NewsDownloader.getSettings()
  if not _news_settings then
    _news_settings = LuaSettings:open(
      ("%s/news_settings.lua"):format(DataStorage:getSettingsDir())
    )
  end
  return _news_settings
end

local function getPerFeedSyncTimes()
  return NewsDownloader.getSettings():readTableRef("feed_last_sync_times")
end

local function saveFeedSyncTime(url, timestamp)
  getPerFeedSyncTimes()[url] = timestamp
  NewsDownloader.getSettings():flush()
end

local function getFeedConfigLocation()
  local settings = NewsDownloader.getSettings()
  local download_dir
  if settings:has(NewsDownloader.config_key_custom_dl_dir) then
    download_dir = settings:read(NewsDownloader.config_key_custom_dl_dir)
  else
    download_dir = ("%s/%s/"):format(
      DataStorage:getFullDataDir(),
      NewsDownloader.download_dir_name
    )
  end
  return download_dir, download_dir .. NewsDownloader.feed_config_file
end

local function loadFeedConfig(path)
  local ok, feed_config = pcall(dofile, path)
  if not ok then
    return nil, tostring(feed_config)
  end
  if type(feed_config) ~= "table" then
    return nil, "expected table, got " .. type(feed_config)
  end
  for i, feed in ipairs(feed_config) do
    if type(feed) ~= "table" then
      return nil,
        string.format("expected table at index %d, got %s", i, type(feed))
    end
  end
  return feed_config, nil
end

local triggerNextQueueItem

local function backgroundSingleFeedAction()
  return NewsDownloader:processSingleFeedInBackground(_current_fork_feed)
end

local function backgroundSingleFeedCallback(job)
  local finished_item = table.remove(_feed_queue, 1)
  assert(
    finished_item and finished_item == _current_fork_feed and finished_item.url
  )
  saveFeedSyncTime(finished_item.url, os.time())

  local res = job.result
  if not (type(res) == "table" and res.ok) then
    if _is_manual_sync then
      _manual_sync_has_errors = true
    end
    if type(res) == "table" and res.unsupported_feeds_urls then
      for _, err_entry in ipairs(res.unsupported_feeds_urls) do
        logger.warn("NewsDownloader: feed error:", err_entry[1], err_entry[2])
      end
    else
      logger.warn(
        "NewsDownloader: background feed sync failed with result:",
        res
      )
    end
  end

  _current_fork_feed = nil
  triggerNextQueueItem()
end

triggerNextQueueItem = function()
  if #_feed_queue == 0 then
    if _is_manual_sync then
      _is_manual_sync = false
      if _manual_sync_has_errors then
        Notification:notify(gettext("Downloading news finished with errors."))
      else
        Notification:notify(gettext("Downloading news finished."))
      end
      _manual_sync_has_errors = false
    end
    _current_fork_feed = nil
    return
  end

  _current_fork_feed = _feed_queue[1]
  assert(BackgroundJobs.insertKeyed({
    executable = "fork",
    action = backgroundSingleFeedAction,
    callback = backgroundSingleFeedCallback,
  }))
end

local FEED_TYPE_RSS = "rss"
local FEED_TYPE_ATOM = "atom"

--local initialized = false
--local feed_config_file_name = "feed_config.lua"
--local news_downloader_config_file = "news_downloader_settings.lua

-- If a title looks like <title>blabla</title> it'll just be feed.title.
-- If a title looks like <title attr="alb">blabla</title> then we get a table
-- where [1] is the title string and the attributes are also available.
local function getFeedTitle(possible_title)
  if type(possible_title) == "string" then
    return util.htmlEntitiesToUtf8(possible_title)
  elseif possible_title[1] and type(possible_title[1]) == "string" then
    return util.htmlEntitiesToUtf8(possible_title[1])
  end
end

-- There can be multiple links.
-- For now we just assume the first link is probably the right one.
--- @todo Write unit tests.
-- Some feeds that can be used for unit test.
-- http://fransdejonge.com/feed/ for multiple links.
-- https://github.com/koreader/koreader/commits/master.atom for single link with attributes.
local function getFeedLink(possible_link)
  local E = {}
  if type(possible_link) == "string" then
    return possible_link
  elseif (possible_link._attr or E).href then
    return possible_link._attr.href
  elseif ((possible_link[1] or E)._attr or E).href then
    return possible_link[1]._attr.href
  end
end

function NewsDownloader:init()
  self.ui.menu:registerToMainMenu(self)
end

function NewsDownloader:addToMainMenu(menu_items)
  menu_items.news_downloader = {
    text = gettext("News downloader (RSS/Atom)"),
    sub_item_table_func = function()
      return self:getSubMenuItems()
    end,
  }
end

function NewsDownloader:getSubMenuItems()
  self:lazyInitialization()
  local sub_item_table
  sub_item_table = {
    {
      text = gettext("Go to news folder"),
      callback = function()
        self:openDownloadsFolder()
      end,
    },
    {
      text = gettext("Sync news feeds"),
      keep_menu_open = true,
      callback = function()
        self:syncNewsFeeds()
      end,
    },
    {
      text = gettext("Edit news feeds"),
      keep_menu_open = true,
      callback = function()
        local Trapper = require("ui/trapper")
        Trapper:wrap(function()
          self:viewFeedList()
        end)
      end,
    },
    {
      text = gettext("Settings"),
      sub_item_table = {
        {
          text = gettext("Set download folder"),
          keep_menu_open = true,
          callback = function()
            self:setCustomDownloadDirectory()
          end,
        },
        {
          text = gettext("Automatically sync when idle"),
          keep_menu_open = true,
          checked_func = function()
            return self.settings:isTrue("auto_sync")
          end,
          callback = function()
            self.settings:flipNilOrFalse("auto_sync")
            self.settings:flush()
          end,
        },
        {
          text = gettext("Never download images"),
          keep_menu_open = true,
          checked_func = function()
            return self.settings:isTrue("never_download_images")
          end,
          callback = function()
            self.settings:flipNilOrFalse("never_download_images")
            self.settings:flush()
          end,
        },
        {
          text = gettext("Delete all downloaded items"),
          keep_menu_open = true,
          callback = function()
            local Trapper = require("ui/trapper")
            Trapper:wrap(function()
              local should_delete = Trapper:confirm(
                gettext("Are you sure you want to delete all downloaded items?"),
                gettext("Cancel"),
                gettext("Delete")
              )
              if should_delete then
                self:removeNewsButKeepFeedConfig()
                Trapper:reset()
              else
                Trapper:reset()
              end
            end)
          end,
        },
      },
    },
    {
      text = gettext("About"),
      keep_menu_open = true,
      callback = function()
        UIManager:show(InfoMessage:new({
          text = T(
            gettext(
              "News downloader retrieves RSS and Atom news entries and stores them to:\n%1\n\nEach entry is a separate EPUB file that can be browsed by KOReader.\nFeeds can be configured with download limits and other customization through the Edit Feeds menu item."
            ),
            BD.dirpath(self.download_dir)
          ),
        }))
      end,
    },
  }
  return sub_item_table
end
-- lazyInitialization sets up variables that point to the
-- Downloads folder and the feeds configuration file.
function NewsDownloader:lazyInitialization()
  if not self.initialized then
    logger.dbg("NewsDownloader: obtaining news folder")
    self.settings = NewsDownloader.getSettings()
    self.download_dir, self.feed_config_path = getFeedConfigLocation()
    logger.dbg("NewsDownloader: Custom directory set to:", self.download_dir)
    -- If the directory doesn't exist we will create it.
    if not lfs.attributes(self.download_dir, "mode") then
      logger.dbg("NewsDownloader: Creating initial directory")
      lfs.mkdir(self.download_dir)
    end
    -- If the configuration file doesn't exist create it.
    if not lfs.attributes(self.feed_config_path, "mode") then
      logger.dbg("NewsDownloader: Creating initial feed config.")
      FFIUtil.copyFile(
        FFIUtil.joinPath(self.path, self.feed_config_file),
        self.feed_config_path
      )
    end
    self.initialized = true
  end
end

function NewsDownloader:syncNewsFeeds()
  self:lazyInitialization()
  local feed_config, err = loadFeedConfig(self.feed_config_path)
  if not feed_config then
    UIManager:show(InfoMessage:new({
      text = T(
        gettext("Invalid configuration file. Detailed error message:\n%1"),
        err
      ),
    }))
    return
  end
  local valid_feeds = 0
  for _, feed in ipairs(feed_config) do
    if feed[1] and tonumber(feed.limit) then
      valid_feeds = valid_feeds + 1
    end
  end
  if valid_feeds <= 0 then
    logger.err("NewsDownloader: empty feed list.", self.feed_config_path)
    UIManager:show(ConfirmBox:new({
      text = gettext(
        "Feed list is empty. If you want to download news, you'll have to add a feed first."
      ),
      ok_text = gettext("Edit feed list"),
      cancel_text = gettext("Close"),
      ok_callback = function()
        local feed_item_vc = FeedView:getItem(
          1,
          self.empty_feed,
          function(id, edit_key, value)
            self:editFeedAttribute(id, edit_key, value)
          end
        )
        self:viewFeedItem(feed_item_vc)
      end,
    }))
    return
  end

  NetworkMgr:runWhenOnline(function()
    self:_syncNewsFeeds(feed_config)
  end)
end

function NewsDownloader:_syncNewsFeeds(feed_config)
  local added_any = false
  local never_images = self.settings:isTrue("never_download_images")

  for _, feed in ipairs(feed_config) do
    local url = feed[1]
    local limit = tonumber(feed.limit)
    if url and limit then
      local already_queued = false
      for _, q_item in ipairs(_feed_queue) do
        if q_item.url == url then
          already_queued = true
          break
        end
      end

      if not already_queued then
        table.insert(_feed_queue, {
          url = url,
          limit = limit,
          download_full_article = feed.download_full_article,
          include_images = feed.include_images,
          enable_filter = feed.enable_filter,
          filter_element = feed.filter_element,
          credentials = feed.credentials,
          download_dir = self.download_dir,
          never_download_images = never_images,
          file_extension = self.file_extension,
        })
        added_any = true
      end
    end
  end

  if not _is_manual_sync then
    _is_manual_sync = true
    _manual_sync_has_errors = false
  end

  if not added_any then
    assert(_current_fork_feed ~= nil)
    Notification:notify(gettext("Sync is already in progress."))
    return
  end

  Notification:notify(gettext("Synchronizing news feeds…"))

  if _current_fork_feed == nil then
    triggerNextQueueItem()
  end
end

function NewsDownloader:processSingleFeedInBackground(item)
  assert(item and item.url and type(item.limit) == "number")

  local unsupported_feeds_urls = {}
  setmetatable({
    download_dir = item.download_dir,
    file_extension = item.file_extension,
  }, { __index = NewsDownloader }):processFeedSource(
    item.url,
    item.credentials,
    item.limit,
    unsupported_feeds_urls,
    item.download_full_article == nil or item.download_full_article,
    not item.never_download_images and item.include_images,
    item.enable_filter or item.enable_filter == nil,
    item.filter_element or item.filter_element == nil
  )

  return {
    ok = (#unsupported_feeds_urls == 0),
    url = item.url,
    unsupported_feeds_urls = unsupported_feeds_urls,
  }
end

function NewsDownloader.syncWhenIdle()
  local settings = NewsDownloader.getSettings()
  if not settings:isTrue("auto_sync") then
    return
  end

  if _last_idle_time and time.since(_last_idle_time) < time.s(60) then
    return
  end
  _last_idle_time = time.monotonic()

  if not NetworkMgr:isOnline() then
    return
  end

  if _current_fork_feed ~= nil or #_feed_queue > 0 then
    return
  end

  local download_dir, feed_config_path = getFeedConfigLocation()
  if not lfs.attributes(feed_config_path, "mode") then
    return
  end

  local feed_config = loadFeedConfig(feed_config_path)
  if not feed_config or #feed_config == 0 then
    return
  end

  local times = getPerFeedSyncTimes()
  local oldest_feed = nil
  local oldest_time = math.huge
  local now = os.time()

  for _, feed in ipairs(feed_config) do
    local url = feed[1]
    if url and tonumber(feed.limit) then
      local last = times[url]
      local effective_time
      if last == nil or now < last then
        effective_time = 0
      elseif now - last >= 3600 then
        effective_time = last
      else
        effective_time = nil
      end

      if effective_time and effective_time < oldest_time then
        oldest_time = effective_time
        oldest_feed = feed
      end
    end
  end

  if not oldest_feed then
    return
  end

  table.insert(_feed_queue, {
    url = oldest_feed[1],
    limit = tonumber(oldest_feed.limit),
    download_full_article = oldest_feed.download_full_article,
    include_images = oldest_feed.include_images,
    enable_filter = oldest_feed.enable_filter,
    filter_element = oldest_feed.filter_element,
    credentials = oldest_feed.credentials,
    download_dir = download_dir,
    never_download_images = settings:isTrue("never_download_images"),
    file_extension = NewsDownloader.file_extension,
  })

  triggerNextQueueItem()
end

function NewsDownloader:processFeedSource(
  url,
  credentials,
  limit,
  unsupported_feeds_urls,
  download_full_article,
  include_images,
  enable_filter,
  filter_element
)
  local cookies = nil
  if credentials ~= nil then
    logger.dbg("Auth Cookies from ", cookies)
    cookies =
      DownloadBackend:getConnectionCookies(credentials.url, credentials.auth)
  end

  local ok, response = pcall(function()
    return DownloadBackend:getResponseAsString(url, cookies)
  end)
  local feeds
  -- Check to see if a response is available to deserialize.
  if ok then
    feeds = self:deserializeXMLString(response)
  end
  -- If the response is not available (for a reason that we don't know),
  -- add the URL to the unsupported feeds list.
  if not ok or not feeds then
    local error_message
    if not ok then
      error_message = gettext("(Reason: Failed to download content)")
    else
      error_message = gettext("(Reason: Error during feed deserialization)")
    end
    table.insert(unsupported_feeds_urls, {
      url,
      error_message,
    })
    return
  end
  -- Normalize single item/entry to an array if simpleTreeHandler parsed a single table.
  if feeds.rss and feeds.rss.channel and feeds.rss.channel.item then
    if feeds.rss.channel.item[1] == nil then
      feeds.rss.channel.item = { feeds.rss.channel.item }
    end
  end
  if feeds.feed and feeds.feed.entry then
    if feeds.feed.entry[1] == nil then
      feeds.feed.entry = { feeds.feed.entry }
    end
  end

  -- Check to see if the feed uses RSS.
  local is_rss = feeds.rss
    and feeds.rss.channel
    and feeds.rss.channel.title
    and feeds.rss.channel.item
    and feeds.rss.channel.item[1]
    and feeds.rss.channel.item[1].title
    and feeds.rss.channel.item[1].link
  -- Check to see if the feed uses Atom.
  local is_atom = feeds.feed
    and feeds.feed.title
    and feeds.feed.entry
    and feeds.feed.entry[1]
    and feeds.feed.entry[1].title
    and feeds.feed.entry[1].link
  -- Process the feeds accordingly.
  if is_atom then
    ok = pcall(function()
      return self:processFeed(
        FEED_TYPE_ATOM,
        feeds,
        cookies,
        limit,
        download_full_article,
        include_images,
        enable_filter,
        filter_element
      )
    end)
  elseif is_rss then
    ok = pcall(function()
      return self:processFeed(
        FEED_TYPE_RSS,
        feeds,
        cookies,
        limit,
        download_full_article,
        include_images,
        enable_filter,
        filter_element
      )
    end)
  end
  -- If the feed can't be processed, or it is neither
  -- Atom or RSS, then add it to the unsupported feeds list
  -- and return an error message.
  if not ok or (not is_rss and not is_atom) then
    local error_message
    if not ok then
      error_message = gettext("(Reason: Failed to download content)")
    else
      error_message = gettext("(Reason: Couldn't process feed)")
    end
    table.insert(unsupported_feeds_urls, {
      url,
      error_message,
    })
  end
end

function NewsDownloader:deserializeXMLString(xml_str)
  -- uses LuaXML https://github.com/manoelcampos/LuaXML
  -- The MIT License (MIT)
  -- Copyright (c) 2016 Manoel Campos da Silva Filho
  -- see: koreader/plugins/newsdownloader.koplugin/lib/LICENSE_LuaXML
  local treehdl = require("plugins/newsdownloader.koplugin/lib/handler")
  local libxml = require("plugins/newsdownloader.koplugin/lib/xml")
  -- Instantiate the object that parses the XML file as a Lua table.
  local xmlhandler = treehdl.simpleTreeHandler()

  -- Remove UTF-8 byte order mark, as it will cause LuaXML to fail
  xml_str = xml_str:gsub("^\xef\xbb\xbf", "", 1)

  -- Instantiate the object that parses the XML to a Lua table.
  local ok = pcall(function()
    libxml.xmlParser(xmlhandler):parse(xml_str)
  end)
  if not ok then
    return
  end
  return xmlhandler.root
end

function NewsDownloader:processFeed(
  feed_type,
  feeds,
  cookies,
  limit,
  download_full_article,
  include_images,
  enable_filter,
  filter_element
)
  local feed_title
  local feed_item
  -- Setup the above vars based on feed type.
  if feed_type == FEED_TYPE_RSS then
    feed_title = util.htmlEntitiesToUtf8(feeds.rss.channel.title)
    feed_item = feeds.rss.channel.item
  else
    feed_title = getFeedTitle(feeds.feed.title)
    feed_item = feeds.feed.entry
  end
  -- Get the path to the output directory.
  local feed_output_dir = ("%s%s/"):format(
    self.download_dir,
    util.getSafeFilename(util.htmlEntitiesToUtf8(feed_title))
  )
  -- Create the output directory if it doesn't exist.
  if not lfs.attributes(feed_output_dir, "mode") then
    lfs.mkdir(feed_output_dir)
  end
  -- Download the feed
  for index, feed in pairs(feed_item) do
    -- If limit has been met, stop downloading feed.
    if limit ~= 0 and index - 1 == limit then
      break
    end
    -- Get the feed description.
    local feed_description
    if feed_type == FEED_TYPE_RSS then
      feed_description = feed.description
      if feed["content:encoded"] ~= nil then
        -- Spec: https://web.resource.org/rss/1.0/modules/content/
        feed_description = feed["content:encoded"]
      end
    else
      feed_description = feed.summary
    end
    -- Download the article.
    if download_full_article then
      self:downloadFeed(
        feed,
        cookies,
        feed_output_dir,
        include_images,
        enable_filter,
        filter_element
      )
    else
      self:createFromDescription(
        feed,
        feed_description,
        feed_output_dir,
        include_images
      )
    end
  end
end

local function parseDate(dateTime)
  -- Uses lua-feedparser https://github.com/slact/lua-feedparser
  -- feedparser is available under the (new) BSD license.
  -- see: koreader/plugins/newsdownloader.koplugin/lib/LICENCE_lua-feedparser
  local date = dateparser.parse(dateTime)
  return os.date("%y-%m-%d_%H-%M_", date)
end

-- This appears to be used by Atom feeds in processFeed.
local function getTitleWithDate(feed)
  local title = util.getSafeFilename(getFeedTitle(feed.title))
  if feed.updated then
    title = parseDate(feed.updated) .. title
  elseif feed.pubDate then
    title = parseDate(feed.pubDate) .. title
  elseif feed.published then
    title = parseDate(feed.published) .. title
  end
  return title
end

function NewsDownloader:downloadFeed(
  feed,
  cookies,
  feed_output_dir,
  include_images,
  enable_filter,
  filter_element
)
  local title_with_date = getTitleWithDate(feed)
  local news_file_path = ("%s%s%s"):format(
    feed_output_dir,
    title_with_date,
    self.file_extension
  )

  local file_mode = lfs.attributes(news_file_path, "mode")
  if file_mode == "file" then
    logger.dbg("NewsDownloader:", news_file_path, "already exists. Skipping")
  else
    logger.dbg("NewsDownloader: News file will be stored to :", news_file_path)
    local link = getFeedLink(feed.link)
    local html = DownloadBackend:loadPage(link, cookies)
    DownloadBackend:createEpub(
      news_file_path,
      html,
      link,
      include_images,
      enable_filter,
      filter_element
    )
  end
end

function NewsDownloader:createFromDescription(
  feed,
  content,
  feed_output_dir,
  include_images
)
  local title_with_date = getTitleWithDate(feed)
  local news_file_path = ("%s%s%s"):format(
    feed_output_dir,
    title_with_date,
    self.file_extension
  )
  local file_mode = lfs.attributes(news_file_path, "mode")
  if file_mode == "file" then
    logger.dbg("NewsDownloader:", news_file_path, "already exists. Skipping")
  else
    logger.dbg("NewsDownloader: News file will be stored to :", news_file_path)
    local footer = gettext(
      "This is just a description of the feed. To download the full article instead, go to the News Downloader settings and change 'download_full_article' to 'true'."
    )

    local html = string.format(
      [[<!DOCTYPE html>
<html>
<head><meta charset='UTF-8'><title>%s</title></head>
<body><header><h2>%s</h2></header><article>%s</article>
<br><footer><small>%s</small></footer>
</body>
</html>]],
      feed.title,
      feed.title,
      content,
      footer
    )
    local link = getFeedLink(feed.link)
    DownloadBackend:createEpub(news_file_path, html, link, include_images)
  end
end

function NewsDownloader:removeNewsButKeepFeedConfig()
  logger.dbg("NewsDownloader: Removing news from :", self.download_dir)
  local iter, dir_obj = lfs.dir(self.download_dir)
  if iter then
    for entry in iter, dir_obj do
      if entry ~= "." and entry ~= ".." and entry ~= self.feed_config_file then
        local entry_path = self.download_dir .. "/" .. entry
        local entry_mode = lfs.attributes(entry_path, "mode")
        if entry_mode == "file" then
          os.remove(entry_path)
        elseif entry_mode == "directory" then
          FFIUtil.purgeDir(entry_path)
        end
      end
    end
  end
  UIManager:show(InfoMessage:new({
    text = gettext("All downloaded news feed items deleted."),
  }))
end

function NewsDownloader:setCustomDownloadDirectory()
  require("ui/downloadmgr")
    :new({
      onConfirm = function(path)
        logger.dbg("NewsDownloader: set download directory to: ", path)
        self.settings:save(self.config_key_custom_dl_dir, ("%s/"):format(path))
        self.settings:flush()

        logger.dbg(
          "NewsDownloader: Coping to new download folder previous self.feed_config_file from: ",
          self.feed_config_path
        )
        FFIUtil.copyFile(
          self.feed_config_path,
          ("%s/%s"):format(path, self.feed_config_file)
        )

        self.initialized = false
        self:lazyInitialization()
      end,
    })
    :chooseDir()
end

function NewsDownloader:viewFeedList()
  local UI = require("ui/trapper")
  UI:info(gettext("Loading news feed list…"))
  -- Protected call to see if feed config path returns a valid feed list table.
  local feed_config = loadFeedConfig(self.feed_config_path)
  if not feed_config then
    local change_feed_config = UI:confirm(
      gettext("Could not open feed list. Feeds configuration file is invalid."),
      gettext("Close"),
      gettext("View file")
    )
    if change_feed_config then
      self:changeFeedConfig()
    end
    return
  end
  UI:clear()
  -- See if the config file contains any feed items
  if #feed_config <= 0 then
    logger.err("NewsDownloader: empty feed list.", self.feed_config_path)
    -- Why not ask the user if they want to add one?
    -- Or, in future, move along to our list UI with an entry for new feeds

    --return
  end

  local view_content = FeedView:getList(feed_config, function(feed_item_vc)
    self:viewFeedItem(feed_item_vc)
  end, function(id, edit_key, value)
    self:editFeedAttribute(id, edit_key, value)
  end, function(id)
    self:deleteFeed(id)
  end)
  -- Add a "Add new feed" button with callback
  table.insert(view_content, {
    gettext("Add new feed"),
    "",
    callback = function()
      -- Prepare the view with all the callbacks for editing the attributes
      local feed_item_vc = FeedView:getItem(
        #feed_config + 1,
        self.empty_feed,
        function(id, edit_key, value)
          self:editFeedAttribute(id, edit_key, value)
        end
      )
      self:viewFeedItem(feed_item_vc)
    end,
  })
  -- Show the list of feeds.
  if self.kv then
    UIManager:close(self.kv)
  end
  self.kv = KeyValuePage:new({
    title = gettext("RSS/Atom feeds"),
    value_overflow_align = "right",
    kv_pairs = view_content,
    callback_return = function()
      UIManager:close(self.kv)
    end,
  })
  UIManager:show(self.kv)
end

function NewsDownloader:viewFeedItem(data)
  if self.kv then
    UIManager:close(self.kv)
  end
  self.kv = KeyValuePage:new({
    title = gettext("Edit Feed"),
    value_overflow_align = "left",
    kv_pairs = data,
    callback_return = function()
      self:viewFeedList()
    end,
  })
  UIManager:show(self.kv)
end

function NewsDownloader:editFeedAttribute(id, key, value)
  -- There are basically two types of values: string (incl. numbers)
  -- and booleans. This block chooses what type of value our
  -- attribute will need and displays the corresponding dialog.
  if
    key == FeedView.URL
    or key == FeedView.LIMIT
    or key == FeedView.FILTER_ELEMENT
  then
    local title
    local input_type
    local description

    if key == FeedView.URL then
      title = gettext("Edit feed URL")
      input_type = "string"
    elseif key == FeedView.LIMIT then
      title = gettext("Edit feed limit")
      description =
        gettext("Set to 0 for no limit to how many items are downloaded")
      input_type = "number"
    elseif key == FeedView.FILTER_ELEMENT then
      title = gettext("Edit filter element.")
      description = gettext(
        "Filter based on the given CSS selector. E.g.: name_of_css.element.class"
      )
      input_type = "string"
    else
      return false
    end

    local input_dialog
    input_dialog = InputDialog:new({
      title = title,
      input = value,
      input_type = input_type,
      description = description,
      buttons = {
        {
          {
            text = gettext("Cancel"),
            id = "close",
            callback = function()
              UIManager:close(input_dialog)
            end,
          },
          {
            text = gettext("Save"),
            is_enter_default = true,
            callback = function()
              UIManager:close(input_dialog)
              self:updateFeedConfig(id, key, input_dialog:getInputValue())
            end,
          },
        },
      },
    })
    UIManager:show(input_dialog)
    return true
  else
    local text
    if key == FeedView.DOWNLOAD_FULL_ARTICLE then
      text = gettext("Download full article?")
    elseif key == FeedView.INCLUDE_IMAGES then
      text = gettext("Include images?")
    elseif key == FeedView.ENABLE_FILTER then
      text = gettext("Enable CSS filter?")
    end

    local multi_box
    multi_box = MultiConfirmBox:new({
      text = text,
      choice1_text = gettext("Yes"),
      choice1_callback = function()
        UIManager:close(multi_box)
        self:updateFeedConfig(id, key, true)
      end,
      choice2_text = gettext("No"),
      choice2_callback = function()
        UIManager:close(multi_box)
        self:updateFeedConfig(id, key, false)
      end,
    })
    UIManager:show(multi_box)
  end
end

function NewsDownloader:updateFeedConfig(id, key, value)
  local UI = require("ui/trapper")
  -- Because this method is called at the menu,
  -- we might not have an active view. So this conditional
  -- statement avoids closing a null reference.
  if self.kv then
    UIManager:close(self.kv)
  end
  -- It's possible that we will get a null value.
  -- This block catches that possibility.
  if id ~= nil and key ~= nil and value ~= nil then
    -- This logger is a bit opaque because T() wasn't playing nice with booleans
    logger.dbg("Newsdownloader: attempting to update config:")
  else
    logger.dbg(
      "Newsdownloader: null value supplied to update. Not updating config"
    )
    return
  end

  local feed_config, err = loadFeedConfig(self.feed_config_path)
  if not feed_config then
    UI:info(
      T(
        gettext("Invalid configuration file. Detailed error message:\n%1"),
        err
      )
    )
    return
  end
  -- If the file contains no table elements, then the user hasn't set any feeds.
  if #feed_config <= 0 then
    logger.dbg("NewsDownloader: empty feed list.", self.feed_config_path)
  end

  -- Check to see if the id is larger than the number of feeds. If it is,
  -- then we know this is a new add. Insert the base array.
  if id > #feed_config then
    table.insert(feed_config, util.tableDeepCopy(self.empty_feed))
  end

  local new_config = {}
  -- In this loop, we cycle through the feed items. A series of
  -- conditionals checks to see if we are at the right id
  -- and key (i.e.: the key that triggered this function.
  -- If we are at the right spot, we overwrite (or create) the value
  for idx, feed in ipairs(feed_config) do
    -- Check to see if this is the correct feed to update.
    if idx == id then
      if key == FeedView.URL then
        feed[1] = value
      elseif key == FeedView.LIMIT then
        feed.limit = value
      elseif key == FeedView.DOWNLOAD_FULL_ARTICLE then
        feed.download_full_article = value
      elseif key == FeedView.INCLUDE_IMAGES then
        feed.include_images = value
      elseif key == FeedView.ENABLE_FILTER then
        feed.enable_filter = value
      elseif key == FeedView.FILTER_ELEMENT then
        feed.filter_element = value
      end
    end
    -- Now we insert the updated (or newly created) feed into the
    -- new config feed that we're building in this loop.
    table.insert(new_config, feed)
  end
  -- Save the config
  logger.dbg("NewsDownloader: config to save", new_config)
  self:saveConfig(new_config)
  -- Refresh the view
  local feed_item_vc = FeedView:getItem(
    id,
    new_config[id],
    function(cb_id, cb_edit_key, cb_value)
      self:editFeedAttribute(cb_id, cb_edit_key, cb_value)
    end
  )
  self:viewFeedItem(feed_item_vc)
end

function NewsDownloader:deleteFeed(id)
  local UI = require("ui/trapper")
  logger.dbg("Newsdownloader: attempting to delete feed")
  -- Check to see if we can get the config file.
  local feed_config, err = loadFeedConfig(self.feed_config_path)
  if not feed_config then
    UI:info(
      T(
        gettext("Invalid configuration file. Detailed error message:\n%1"),
        err
      )
    )
    return
  end
  -- In this loop, we cycle through the feed items. A series of
  -- conditionals checks to see if we are at the right id
  -- and key (i.e.: the key that triggered this function.
  -- If we are at the right spot, we overwrite (or create) the value
  local new_config = {}
  for idx, feed in ipairs(feed_config) do
    -- Check to see if this is the correct feed to update.
    if idx ~= id then
      table.insert(new_config, feed)
    end
  end
  -- Save the config
  local Trapper = require("ui/trapper")
  Trapper:wrap(function()
    logger.dbg("NewsDownloader: config to save", new_config)
    self:saveConfig(new_config)
  end)
  -- Refresh the view
  self:viewFeedList()
end

function NewsDownloader:saveConfig(config)
  local UI = require("ui/trapper")
  UI:info(gettext("Saving news feed list…"))
  local persist = Persist:new({
    path = self.feed_config_path,
  })
  local ok = persist:save(config)
  if not ok then
    UI:info(gettext("Could not save news feed config."))
  else
    UI:info(gettext("News feed config updated successfully."))
  end
  UI:reset()
end

function NewsDownloader:changeFeedConfig()
  local feed_config_file = io.open(self.feed_config_path, "rb")
  local config = feed_config_file:read("*all")
  feed_config_file:close()
  local config_editor
  logger.info(
    "NewsDownloader: opening configuration file",
    self.feed_config_path
  )
  config_editor = InputDialog:new({
    title = T(gettext("Config: %1"), BD.filepath(self.feed_config_path)),
    input = config,
    input_type = "string",
    para_direction_rtl = false, -- force LTR
    fullscreen = true,
    condensed = true,
    allow_newline = true,
    cursor_at_end = false,
    add_nav_bar = true,
    reset_callback = function()
      return config
    end,
    save_callback = function(content)
      if content and #content > 0 then
        local parse_error = util.checkLuaSyntax(content)
        if not parse_error then
          local syntax_okay, syntax_error = pcall(loadstring(content))
          if syntax_okay then
            feed_config_file = io.open(self.feed_config_path, "w")
            feed_config_file:write(content)
            feed_config_file:close()
            return true, gettext("Configuration saved")
          else
            return false, T(gettext("Configuration invalid: %1"), syntax_error)
          end
        else
          return false, T(gettext("Configuration invalid: %1"), parse_error)
        end
      end
      return false, gettext("Configuration empty")
    end,
  })
  UIManager:show(config_editor)
end
function NewsDownloader:openDownloadsFolder()
  local FileManager = require("apps/filemanager/filemanager")
  if self.ui.document then
    self.ui:onExit()
  end
  if FileManager.instance then
    FileManager.instance:reinit(self.download_dir)
  else
    FileManager:showFiles(self.download_dir)
  end
end

function NewsDownloader:onCloseDocument()
  local document_full_path = self.ui.document.file
  if
    document_full_path
    and self.download_dir
    and self.download_dir
      == string.sub(document_full_path, 1, string.len(self.download_dir))
  then
    logger.dbg("NewsDownloader: document_full_path:", document_full_path)
    logger.dbg("NewsDownloader: self.download_dir:", self.download_dir)
    logger.dbg("NewsDownloader: removing NewsDownloader file from history.")
    ReadHistory:removeItemByPath(document_full_path)
    local doc_dir = util.splitFilePathName(document_full_path)
    self.ui:setLastDirForFileBrowser(doc_dir)
  end
end

BackgroundJobs.insert({
  when = "idle",
  repeated = true,
  executable = function()
    NewsDownloader.syncWhenIdle()
  end,
})

return NewsDownloader
