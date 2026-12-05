local DataStorage = require("datastorage")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local Menu = require("ui/widget/menu")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local gettext = require("gettext")

local TMP_MIN_HEADROOM = 4 * 1024 * 1024

local server_types = {
  dropbox = gettext("Dropbox"),
  webdav = gettext("WebDAV"),
}
local indent = ""

local function isPathInDir(path, dir)
  local norm = dir:gsub("/+$", "")
  return path == norm or util.stringStartsWith(path, norm .. "/")
end

local function resolvePersistentTempPath(file_path, file_name, tmp_dir)
  local candidate
  if not isPathInDir(file_path, tmp_dir) then
    candidate = file_path .. ".temp"
  else
    local settings_dir = DataStorage:getSettingsDir()
    if settings_dir and not isPathInDir(settings_dir, tmp_dir) then
      candidate = settings_dir .. "/" .. file_name .. ".temp"
    end
  end
  if candidate and not isPathInDir(candidate, tmp_dir) then
    return candidate
  end
  return nil
end

local function isNoSpaceError(code_response)
  if type(code_response) ~= "string" then
    return false
  end
  local lower = code_response:lower()
  return lower:find("no space", 1, true) ~= nil
    or lower:find("disk quota", 1, true) ~= nil
end

local SyncService = Menu:extend({
  no_title = false,
  is_popout = false,
  is_borderless = true,
  title = gettext("Cloud sync settings"),
  title_face = Font:getFace("smallinfofontbold"),
})

function SyncService:init()
  self.item_table = self:generateItemTable()
  self.width = Screen:getWidth()
  self.height = Screen:getHeight()
  Menu.init(self)
end

function SyncService:generateItemTable()
  local item_table = {}
  -- select and/or add server
  local added_servers = LuaSettings:open(
    DataStorage:getSettingsDir() .. "/cloudstorage.lua"
  ):readTableRef("cs_servers")
  for _, server in ipairs(added_servers) do
    if server.type == "dropbox" or server.type == "webdav" then
      local item = {
        text = indent .. server.name,
        address = server.address,
        username = server.username,
        password = server.password,
        type = server.type,
        url = server.url,
        mandatory = server_types[server.type],
      }
      item.callback = function()
        require("ui/downloadmgr")
          :new({
            item = item,
            onConfirm = function(path)
              server.url = path
              self.onConfirm(server)
              self:onExit()
            end,
          })
          :chooseCloudDir()
      end
      table.insert(item_table, item)
    end
  end
  if #item_table > 0 then
    table.insert(item_table, 1, {
      text = gettext("Choose cloud service:"),
      bold = true,
    })
  end
  table.insert(item_table, {
    text = gettext("Add service"),
    bold = true,
    keep_menu_open = true,
    callback = function()
      local cloud_storage = require("apps/cloudstorage/cloudstorage"):new()
      local onExit = cloud_storage.onExit
      cloud_storage.onExit = function(this)
        onExit(this)
        self:switchItemTable(nil, self:generateItemTable())
      end
      UIManager:show(cloud_storage)
    end,
  })
  return item_table
end

function SyncService.getReadablePath(server)
  local url = util.stringStartsWith(server.url, "/") and server.url:sub(2)
    or server.url
  url = util.urlDecode(url) or url
  url = util.stringEndsWith(url, "/") and url or url .. "/"
  if server.type == "dropbox" then
    url = "/" .. url
  elseif server.type == "webdav" then
    url = (
      server.address:sub(-1) == "/" and server.address
      or server.address .. "/"
    ) .. url
  end
  if url:sub(-2) == "//" then
    url = url:sub(1, -2)
  end
  return url
end

function SyncService.removeLastSyncDB(path)
  os.remove(path .. ".sync")
end

function SyncService.getLastSyncTime(file_path)
  return lfs.attributes(file_path .. ".sync", "modification")
end

-- Returns true if code_response, as passed to sync_cb, means the remote file
-- does not exist: 404, or 409 (Dropbox reports a missing path as 409).
function SyncService.notFound(code_response)
  return code_response == 404 or code_response == 409
end

-- Prepares three files for sync_cb to call to do the actual syncing:
-- * local_file (one that is being used)
-- * income_file (one that has just been downloaded from Cloud to be merged, then to be deleted)
-- * cached_file (the one that was uploaded in the previous round of syncing)
--
-- How it works:
--
-- If we simply merge the local file with the income file (ignore duplicates), then items that have been deleted locally
-- but not remotely (on other devices) will re-emerge in the result file. The same goes for items deleted remotely but
-- not locally. To avoid this, we first need to delete them from both the income file and local file.
--
-- The problem is how to identify them, and that is when the cached file comes into play.
-- The cached file represents what local and remote agreed on previously (was identical to local and remote after being uploaded
-- the previous round), by comparing it with local file, items no longer in local file are ones being recently deleted.
-- The same applies to income file. Then we can delete them from both local and income files to be ready for merging. (The actual
-- deletion and merging procedures happen in sync_cb as users of this service will have different file specifications)
--
-- After merging, the income file is no longer needed and is deleted. The local file is uploaded and then a copy of it is saved
-- and renamed to replace the old cached file (thus the naming). The cached file stays (in the same folder) till being replaced
-- in the next round.
-- Syncs local file with server file using sync_cb callback.
-- @param server table server configuration
-- @param file_path string path to local file
-- @param sync_cb function callback(file_path, cached_file_path, income_file_path, code_response):
--        code_response is the download's HTTP status: 200, 404, or 409 (Dropbox
--        only); any other status fails the sync before sync_cb runs. Use
--        SyncService.notFound(code_response) to tell a missing remote file.
--        Should return true to proceed with uploading local file to server, nil
--        if there is nothing to upload, or false if something went wrong.
-- @param is_silent boolean whether to suppress notification messages
-- @param finish_cb function optional, called as finish_cb(result) once the
--        sync has run: true if the local file was uploaded, nil if there was
--        nothing to upload, false if something went wrong (reported to the
--        user unless is_silent). The sync waits for the network if needed, so
--        finish_cb may run after sync() has returned.
function SyncService.sync(server, file_path, sync_cb, is_silent, finish_cb)
  local function exec()
    local fail_msg = gettext(
      "Something went wrong when syncing, please check your network connection and try again later."
    )
    local show_msg = function(msg)
      if is_silent then
        return
      end
      UIManager:show(InfoMessage:new({
        text = msg or fail_msg,
        timeout = 3,
      }))
    end
    local tmp_dir = DataStorage:getTmpDir()
    if not tmp_dir then
      show_msg()
      return false
    end
    local file_name = ffiutil.basename(file_path)
    local cached_file_path = file_path .. ".sync" -- file uploaded to server last time
    if server.type ~= "dropbox" and server.type ~= "webdav" then
      show_msg(gettext("Wrong server type."))
      return false
    end
    local fallback_path =
      resolvePersistentTempPath(file_path, file_name, tmp_dir)
    local income_file_path = tmp_dir .. "/" .. file_name .. ".temp" -- file downloaded from server
    local using_tmp = true
    if fallback_path then
      local _, tmp_free = ffiutil.df(tmp_dir)
      if
        not tmp_free
        or tmp_free
          < math.max(
              lfs.attributes(file_path, "size") or 0,
              lfs.attributes(cached_file_path, "size") or 0
            )
            * 2
            + TMP_MIN_HEADROOM
      then
        logger.warn(
          "SyncService: insufficient space in tmp dir, using persistent fallback:",
          fallback_path
        )
        income_file_path = fallback_path
        using_tmp = false
      end
    end
    local code_response = 412 -- If-Match header failed
    local etag
    local api = server.type == "dropbox"
        and require("apps/cloudstorage/dropboxapi")
      or require("apps/cloudstorage/webdavapi")
    local token = server.password
    if
      server.type == "dropbox"
      and not (server.address == nil or server.address == "")
    then
      token = api:getAccessToken(server.password, server.address)
    end
    local function downloadToIncome()
      os.remove(income_file_path)
      if server.type == "dropbox" then
        local url_base = server.url:sub(-1) == "/" and server.url
          or server.url .. "/"
        return api:downloadFile(url_base .. file_name, token, income_file_path)
      else
        local path = api:getJoinedPath(server.address, server.url)
        return api:downloadFile(
          api:getJoinedPath(path, file_name),
          server.username,
          server.password,
          income_file_path
        )
      end
    end
    while code_response == 412 do
      code_response, etag = downloadToIncome()
      if using_tmp and fallback_path and isNoSpaceError(code_response) then
        logger.warn(
          "SyncService: download hit low space in tmp dir, retrying in persistent storage:",
          fallback_path
        )
        os.remove(income_file_path)
        income_file_path = fallback_path
        using_tmp = false
        code_response, etag = downloadToIncome()
      end
      if
        code_response ~= 200
        and code_response ~= 404
        and not (server.type == "dropbox" and code_response == 409)
      then
        os.remove(income_file_path)
        show_msg()
        return false
      end
      if using_tmp and fallback_path and code_response == 200 then
        local dl_size = lfs.attributes(income_file_path, "size") or 0
        if dl_size > 0 then
          local _, free_after = ffiutil.df(tmp_dir)
          if not free_after or free_after < dl_size + TMP_MIN_HEADROOM then
            logger.warn(
              "SyncService: relocating downloaded file to persistent storage for merge:",
              fallback_path
            )
            if ffiutil.copyFile(income_file_path, fallback_path) ~= nil then
              os.remove(fallback_path)
              os.remove(income_file_path)
              show_msg()
              return false
            end
            os.remove(income_file_path)
            income_file_path = fallback_path
            using_tmp = false
          end
        end
      end
      local ok, cb_return = pcall(
        sync_cb,
        file_path,
        cached_file_path,
        income_file_path,
        code_response
      )
      if not ok then
        os.remove(income_file_path)
        show_msg()
        logger.err("sync service callback failed:", cb_return)
        return false
      end
      if not cb_return then
        -- nil: nothing to upload; false: the callback failed.
        os.remove(income_file_path)
        if cb_return == false then
          show_msg()
        end
        return cb_return
      end
      if server.type == "dropbox" then
        local url_base = server.url == "/" and "" or server.url
        code_response = api:uploadFile(url_base, token, file_path, etag, true)
      elseif server.type == "webdav" then
        local path = api:getJoinedPath(server.address, server.url)
        path = api:getJoinedPath(path, file_name)
        code_response = api:uploadFile(
          path,
          server.username,
          server.password,
          file_path,
          etag
        )
      end
    end
    os.remove(income_file_path)
    if
      type(code_response) == "number"
      and code_response >= 200
      and code_response < 300
    then
      if ffiutil.copyFile(file_path, cached_file_path) ~= nil then
        show_msg()
        return false
      end
      if not is_silent then
        UIManager:show(Notification:new({
          text = gettext("Successfully synchronized."),
          timeout = 2,
        }))
      end
      return true
    else
      show_msg()
      return false
    end
  end
  local function run()
    local result = exec()
    if finish_cb then
      finish_cb(result)
    end
  end
  if server.type == "dropbox" then
    NetworkMgr:runWhenOnline(run)
  else
    -- NOTE: Align behavior with CloudStorage:openCloudServer, where only Dropbox requires isOnline
    NetworkMgr:runWhenConnected(run)
  end
end

return SyncService
