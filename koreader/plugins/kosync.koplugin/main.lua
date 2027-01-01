local Device = require("device")
if not Device:hasNetwork() then
  return { disabled = true }
end

local BackgroundJobs = require("background_jobs")
local ConfirmBox = require("ui/widget/confirmbox")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local Math = require("optmath")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local ReadHistory = require("readhistory")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local gettext = require("gettext")
local logger = require("logger")
local md5 = require("ffi/sha2").md5
local random = require("random")
local time = require("ui/time")
local util = require("util")
local T = require("ffi/util").template

if G_reader_settings:hasNot("device_id") then
  G_reader_settings:save("device_id", random.uuid())
end

local KOSync = WidgetContainer:extend({
  name = "kosync",
  is_doc_only = true,
  title = gettext("Register/login to KOReader server"),

  push_timestamp = nil,
  pull_timestamp = nil,
  initial_last_read_timestamp = nil,
  last_page_turn_timestamp = nil,

  settings = nil,
})

local SYNC_STRATEGY = {
  PROMPT = 1,
  SILENT = 2,
  DISABLE = 3,
}

local CHECKSUM_METHOD = {
  BINARY = 0,
  FILENAME = 1,
}

-- Debounce push/pull attempts
local API_CALL_DEBOUNCE_DELAY = time.s(25)

local DEFAULT_CUSTOM_SERVER_PREFIX = "https://"

local cached_client

local function getClient(custom_server)
  if not cached_client or cached_client.custom_url ~= custom_server then
    cached_client = require("plugins/kosync.koplugin/KOSyncClient"):new({
      custom_url = custom_server,
    })
  end
  return cached_client
end

function KOSync:init()
  self.push_timestamp = 0
  self.pull_timestamp = 0
  local item = ReadHistory:findByFile(self.ui.document.file)
  self.initial_last_read_timestamp = item and item.time or 0
  self.last_page_turn_timestamp = self.initial_last_read_timestamp

  self.settings = G_reader_settings:readTableRefAndCheck("kosync", {
    -- Do *not* default to auto-sync, as wifi may not be on at all times, and the nagging enabling this may cause requires careful consideration.
    auto_sync = false,
    sync_forward = SYNC_STRATEGY.PROMPT,
    sync_backward = SYNC_STRATEGY.DISABLE,
    checksum_method = CHECKSUM_METHOD.BINARY,
  })
  for _, field in ipairs({ "custom_server", "username", "userkey" }) do
    local value = self.settings[field]
    if value ~= nil and type(value) ~= "string" then
      logger.warn(
        "KOSync: ignoring non-string setting",
        field,
        type(value)
      )
      self.settings[field] = nil
    end
  end
  if
    self.settings.custom_server == ""
    or self.settings.custom_server == DEFAULT_CUSTOM_SERVER_PREFIX
  then
    self.settings.custom_server = nil
  end
  self.device_id = G_reader_settings:readStr("device_id")

  -- Disable auto-sync if beforeWifiAction was reset to "prompt" behind our back...
  if
    self.settings.auto_sync
    and Device:hasSeamlessWifiToggle()
    and G_reader_settings:readStr("wifi_enable_action") ~= "turn_on"
  then
    self.settings.auto_sync = false
    logger.warn(
      "KOSync: Automatic sync has been disabled because wifi_enable_action is *not* turn_on"
    )
  end

  self.ui.menu:registerToMainMenu(self)

  if self.ui.ready and self.ui:ready() then
    self:initDocumentState()
  end
end

function KOSync:initDocumentState()
  if self.data_initialized then
    return
  end
  self.data_initialized = true

  if self.settings.auto_sync then
    UIManager:scheduleIn(0.1, function()
      self.last_page_turn_timestamp = self.initial_last_read_timestamp
      self:_getProgress(false)
    end)
  end
  self:onDispatcherRegisterActions()
end

local function getNameStrategy(type)
  if type == 1 then
    return gettext("Prompt")
  elseif type == 2 then
    return gettext("Auto")
  else
    return gettext("Disable")
  end
end

local function showSyncedMessage()
  -- Unlike push, pulling progress is
  -- 1. noticeable, since the page was turned automatically.
  -- 2. usually following with reading experience.
  -- So instead of using an InfoMessage, shows a notification to avoid blocking
  -- most of the screen would provide a better user experience. Similar to the
  -- notifications used to change the font size.
  Notification:notify(gettext("Progress has been synchronized."))
end

local function promptLogin()
  UIManager:show(InfoMessage:new({
    text = gettext(
      "Please register or login before using the progress synchronization feature."
    ),
    timeout = 3,
  }))
end

local function getErrorMessage(body)
  if type(body) == "table" and type(body.message) == "string" and body.message:match("%S") then
    return body.message
  elseif body == "offline" then
    return gettext("offline")
  elseif type(body) == "string" and body:match("%S") then
    return body
  end
  return gettext("Unknown server error")
end

local function sanitizeErrorBody(body)
  if type(body) == "table" then
    return {
      message = type(body.message) == "string" and body.message:match("%S") and body.message
        or nil,
    }
  elseif type(body) == "string" then
    return body
  end
  return nil
end

local function showSyncError(body)
  UIManager:show(InfoMessage:new({
    text = T(gettext("Failed to sync progress: %1"), getErrorMessage(body)),
    timeout = 3,
  }))
end

local function validate(entry)
  if not entry then
    return false
  end
  if type(entry) == "string" then
    if entry == "" or not entry:match("%S") then
      return false
    end
  end
  return true
end

local function validateUser(user, pass)
  local error_message = nil
  local user_ok = validate(user)
  local pass_ok = validate(pass)
  if not user_ok and not pass_ok then
    error_message = gettext("invalid username and password")
  elseif not user_ok then
    error_message = gettext("invalid username")
  elseif not pass_ok then
    error_message = gettext("invalid password")
  end

  if not error_message then
    return user_ok and pass_ok
  else
    return user_ok and pass_ok, error_message
  end
end

function KOSync:onDispatcherRegisterActions()
  Dispatcher:registerAction("kosync_push_progress", {
    category = "none",
    event = "KOSyncPushProgress",
    title = gettext("Push progress from this device"),
    reader = true,
  })
  Dispatcher:registerAction("kosync_pull_progress", {
    category = "none",
    event = "KOSyncPullProgress",
    title = gettext("Pull progress from other devices"),
    reader = true,
    separator = true,
  })
end

function KOSync:onReaderReady()
  self:initDocumentState()
end

function KOSync:addToMainMenu(menu_items)
  menu_items.progress_sync = {
    text = gettext("Progress sync"),
    sub_item_table = {
      {
        text = gettext("Custom sync server"),
        tap_input_func = function()
          return {
            -- @translators Server address defined by user for progress sync.
            title = gettext("Custom progress sync server address"),
            input = self.settings.custom_server
              or self.last_custom_server_attempt
              or DEFAULT_CUSTOM_SERVER_PREFIX,
            allow_blank_input = true,
            callback = function(input)
              self:setCustomServer(input)
            end,
          }
        end,
      },
      {
        text_func = function()
          return self.settings.userkey and (gettext("Logout"))
            or gettext("Register") .. " / " .. gettext("Login")
        end,
        callback_func = function()
          if self.settings.userkey then
            return function(menu)
              self:_logout(menu)
            end
          else
            return function(menu)
              self:_login(menu)
            end
          end
        end,
        separator = true,
      },
      {
        text = gettext("Automatically keep documents in sync"),
        checked_func = function()
          return self.settings.auto_sync
        end,
        help_text = gettext(
          "Enable the feature will automatically pull and push progress when necessary."
        )
          .. "\n\n"
          .. gettext(
            [[This may lead to nagging about toggling WiFi on document close and suspend/resume, depending on the device's connectivity.]]
          ),
        callback = function()
          -- Actively recommend switching the before wifi action to "turn_on" instead of prompt, as prompt will just not be practical (or even plain usable) here.
          if
            Device:hasSeamlessWifiToggle()
            and G_reader_settings:readStr("wifi_enable_action") ~= "turn_on"
            and not self.settings.auto_sync
          then
            UIManager:show(InfoMessage:new({
              text = gettext(
                "You will have to switch the 'Action when Wi-Fi is off' Network setting to 'turn on' to be able to enable this feature!"
              ),
            }))
            return
          end

          self.settings.auto_sync = not self.settings.auto_sync
          if self.settings.auto_sync then
            -- Since we will update the progress when closing the document,
            -- pull the current progress now so as not to silently overwrite it.
            self:_getProgress(true)
          else
            -- Since we won't update the progress when closing the document,
            -- push the current progress now so as not to lose it.
            self:_updateProgress(true)
          end
        end,
      },
      {
        text_func = function()
          -- NOTE: With an up-to-date Sync server, "forward" means *newer*, not necessarily ahead in the document.
          return T(
            gettext("Sync to a newer state (%1)"),
            getNameStrategy(self.settings.sync_forward)
          )
        end,
        sub_item_table = {
          {
            text = gettext("Silently"),
            checked_func = function()
              return self.settings.sync_forward == SYNC_STRATEGY.SILENT
            end,
            callback = function()
              self:setSyncForward(SYNC_STRATEGY.SILENT)
            end,
          },
          {
            text = gettext("Prompt"),
            checked_func = function()
              return self.settings.sync_forward == SYNC_STRATEGY.PROMPT
            end,
            callback = function()
              self:setSyncForward(SYNC_STRATEGY.PROMPT)
            end,
          },
          {
            text = gettext("Never"),
            checked_func = function()
              return self.settings.sync_forward == SYNC_STRATEGY.DISABLE
            end,
            callback = function()
              self:setSyncForward(SYNC_STRATEGY.DISABLE)
            end,
          },
        },
      },
      {
        text_func = function()
          return T(
            gettext("Sync to an older state (%1)"),
            getNameStrategy(self.settings.sync_backward)
          )
        end,
        sub_item_table = {
          {
            text = gettext("Silently"),
            checked_func = function()
              return self.settings.sync_backward == SYNC_STRATEGY.SILENT
            end,
            callback = function()
              self:setSyncBackward(SYNC_STRATEGY.SILENT)
            end,
          },
          {
            text = gettext("Prompt"),
            checked_func = function()
              return self.settings.sync_backward == SYNC_STRATEGY.PROMPT
            end,
            callback = function()
              self:setSyncBackward(SYNC_STRATEGY.PROMPT)
            end,
          },
          {
            text = gettext("Never"),
            checked_func = function()
              return self.settings.sync_backward == SYNC_STRATEGY.DISABLE
            end,
            callback = function()
              self:setSyncBackward(SYNC_STRATEGY.DISABLE)
            end,
          },
        },
        separator = true,
      },
      {
        text = gettext("Push progress from this device now"),
        enabled_func = function()
          return self.settings.userkey ~= nil
        end,
        callback = function()
          self:_updateProgress(true)
        end,
      },
      {
        text = gettext("Pull progress from other devices now"),
        enabled_func = function()
          return self.settings.userkey ~= nil
        end,
        callback = function()
          self:_getProgress(true)
        end,
        separator = true,
      },
      {
        text = gettext("Document matching method"),
        sub_item_table = {
          {
            text = gettext(
              "Binary. Only identical files will be kept in sync."
            ),
            checked_func = function()
              return self.settings.checksum_method == CHECKSUM_METHOD.BINARY
            end,
            callback = function()
              self:setChecksumMethod(CHECKSUM_METHOD.BINARY)
            end,
          },
          {
            text = gettext(
              "Filename. Files with matching names will be kept in sync."
            ),
            checked_func = function()
              return self.settings.checksum_method == CHECKSUM_METHOD.FILENAME
            end,
            callback = function()
              self:setChecksumMethod(CHECKSUM_METHOD.FILENAME)
            end,
          },
        },
      },
    },
  }
end

function KOSync:setCustomServer(server)
  logger.dbg("KOSync: Setting custom server to:", server)
  local prev_server = self.settings.custom_server
  local target_server
  if server ~= "" and server ~= DEFAULT_CUSTOM_SERVER_PREFIX then
    target_server = server
  end
  local ok, res = pcall(getClient, target_server)
  if ok then
    self.settings.custom_server = target_server
    self.last_custom_server_attempt = nil
    return
  end
  self.settings.custom_server = prev_server
  -- Keep a reference to retry.
  self.last_custom_server_attempt = server
  UIManager:show(InfoMessage:new({
    text = T(
      gettext(
        "The new server address %1 is invalid, revert back to %2.\nError: %3"
      ),
      server,
      prev_server or "default server",
      res
    ),
    timeout = 3,
  }))
end

function KOSync:setSyncForward(strategy)
  self.settings.sync_forward = strategy
end

function KOSync:setSyncBackward(strategy)
  self.settings.sync_backward = strategy
end

function KOSync:setChecksumMethod(method)
  self.settings.checksum_method = method
end

function KOSync:_login(menu)
  NetworkMgr:runWhenOnline(function()
    -- For closure capture.
    local dialog
    dialog = MultiInputDialog:new({
      title = self.title,
      fields = {
        {
          text = self.settings.username,
          hint = "username",
        },
        {
          hint = "password",
          text_type = "password",
        },
      },
      buttons = {
        {
          {
            text = gettext("Cancel"),
            id = "close",
            callback = function()
              UIManager:close(dialog)
            end,
          },
          {
            text = gettext("Login"),
            callback = function()
              local username, password = unpack(dialog:getFields())
              local ok, err = validateUser(username, password)
              if not ok then
                UIManager:show(InfoMessage:new({
                  text = T(gettext("Cannot login: %1"), err),
                  timeout = 2,
                }))
              else
                UIManager:close(dialog)
                UIManager:runWith(function()
                  self:_doLogin(username, password, menu)
                end, gettext("Logging in. Please wait…"))
              end
            end,
          },
          {
            text = gettext("Register"),
            callback = function()
              local username, password = unpack(dialog:getFields())
              local ok, err = validateUser(username, password)
              if not ok then
                UIManager:show(InfoMessage:new({
                  text = T(gettext("Cannot register: %1"), err),
                  timeout = 2,
                }))
              else
                UIManager:close(dialog)
                UIManager:runWith(function()
                  self:_doRegister(username, password, menu)
                end, gettext("Registering. Please wait…"))
              end
            end,
          },
        },
      },
    })
    UIManager:show(dialog)
  end)
end

function KOSync:_doRegister(username, password, menu)
  local client = getClient(self.settings.custom_server)
  -- on Android to avoid ANR (no-op on other platforms)
  Device:setIgnoreInput(true)
  local userkey = md5(password)
  local ok, body = client:register(username, userkey)
  if ok then
    self.settings.username = username
    self.settings.userkey = userkey
    if menu then
      menu:updateItems()
    end
    UIManager:show(InfoMessage:new({
      text = gettext("Registered to KOReader server."),
    }))
  else
    UIManager:show(InfoMessage:new({
      text = T(gettext("Cannot register: %1"), getErrorMessage(body)),
    }))
  end
  Device:setIgnoreInput(false)
end

function KOSync:_doLogin(username, password, menu)
  local client = getClient(self.settings.custom_server)
  Device:setIgnoreInput(true)
  local userkey = md5(password)
  local ok, body = client:authorize(username, userkey)
  if ok then
    self.settings.username = username
    self.settings.userkey = userkey
    if menu then
      menu:updateItems()
    end
    UIManager:show(InfoMessage:new({
      text = gettext("Logged in to KOReader server."),
    }))
  else
    UIManager:show(InfoMessage:new({
      text = T(gettext("Cannot login: %1"), getErrorMessage(body)),
    }))
  end
  Device:setIgnoreInput(false)
end

function KOSync:_logout(menu)
  self.settings.userkey = nil
  self.settings.auto_sync = true
  if menu then
    menu:updateItems()
  end
end

function KOSync:_getLastPercent()
  if self.ui.document.info.has_pages then
    return Math.roundPercent(self.ui.paging:getLastPercent())
  else
    return Math.roundPercent(self.ui.rolling:getLastPercent())
  end
end

function KOSync:_getLastProgress()
  if self.ui.document.info.has_pages then
    return self.ui.paging:getLastProgress()
  else
    return self.ui.rolling:getLastProgress()
  end
end

function KOSync:_getDocumentDigest()
  assert(self.ui and self.ui.document, "KOSync: no document open")
  local file = self.ui.document.file
  assert(file, "KOSync: missing document file")
  if self.settings.checksum_method ~= CHECKSUM_METHOD.FILENAME then
    return util.partialMD5(file)
  else
    local _, file_name = util.splitFilePathName(file)
    return md5(file_name)
  end
end

function KOSync:_isCurrentDocument(doc_digest)
  assert(doc_digest ~= nil, "KOSync: doc_digest must not be nil")
  if self.ui ~= ReaderUI.instance or not self.ui or not self.ui.document then
    return false
  end
  return self:_getDocumentDigest() == doc_digest
end

local function isFiniteNumber(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isValidPercentage(v)
  return isFiniteNumber(v) and v >= 0 and v <= 1
end

local function isXPointerProgress(v)
  if type(v) ~= "string" or tonumber(v) ~= nil then
    return false
  end
  local trimmed = v:match("^%s*(.-)%s*$"):lower()
  return trimmed ~= ""
    and not trimmed:match("^[+-]?nan$")
    and not trimmed:match("^[+-]?inf$")
    and not trimmed:match("^[+-]?infinity$")
end

function KOSync:_syncToProgress(progress, percentage)
  assert(
    isValidPercentage(percentage),
    "KOSync: percentage must be a finite number in [0, 1]"
  )
  logger.dbg("KOSync: [Sync] progress to", progress, percentage)
  if self.ui.document == nil then
    return
  end

  if self.ui.document.info.has_pages then
    local page = tonumber(progress)
    if
      page
      and page >= 1
      and page ~= math.huge
      and math.floor(page) == page
    then
      UIManager:broadcastEvent(Event:new("GotoPage", page))
    else
      UIManager:broadcastEvent(Event:new("GotoPercent", percentage * 100))
    end
  else
    if isXPointerProgress(progress) then
      UIManager:broadcastEvent(Event:new("GotoXPointer", progress))
    else
      UIManager:broadcastEvent(Event:new("GotoPercent", percentage * 100))
    end
  end
end

local function applyPushUI(ok, body, doc_digest, interactive)
  logger.dbg("KOSync: [Push] ok:", ok, "doc_digest:", doc_digest)
  if interactive then
    if ok then
      UIManager:show(InfoMessage:new({
        text = gettext("Progress has been pushed."),
        timeout = 3,
      }))
    else
      showSyncError(body)
    end
  end
end

function KOSync:_applyPullUI(ok, body, doc_digest, interactive)
  if not self:_isCurrentDocument(doc_digest) then
    return
  end

  logger.dbg("KOSync: [Pull] progress for", self.ui.document.file)
  if not ok or not body then
    logger.dbg("KOSync: error body:", body)
    if interactive then
      showSyncError(body)
    end
    return
  end
  assert(type(body) == "table", "KOSync: pull body must be a table")
  assert(
    body.percentage == nil or isValidPercentage(body.percentage),
    "KOSync: pull percentage must be nil or a finite number in [0, 1]"
  )
  assert(
    body.timestamp == nil or isFiniteNumber(body.timestamp),
    "KOSync: pull timestamp must be nil or a finite number"
  )

  local function showInfo(msg)
    if interactive then
      UIManager:show(InfoMessage:new({
        text = msg,
        timeout = 3,
      }))
    end
  end

  if not body.percentage then
    showInfo(gettext("No progress found for this document."))
    return
  end

  if body.device == Device.model and body.device_id == self.device_id then
    showInfo(gettext("Latest progress is coming from this device."))
    return
  end

  local remote_percentage = Math.roundPercent(body.percentage)
  if
    self:_getLastPercent() == remote_percentage
    or (body.progress ~= nil and body.progress == self:_getLastProgress())
  then
    showInfo(gettext("The progress has already been synchronized."))
    return
  end

  if interactive then
    self:_syncToProgress(body.progress, body.percentage)
    showSyncedMessage()
    return
  end

  local is_newer
  if body.timestamp ~= nil then
    is_newer = (body.timestamp > self.last_page_turn_timestamp)
  else
    -- If we are working with an old sync server, we can only use the percentage field.
    is_newer = (body.percentage > self:_getLastPercent())
  end

  local strategy = is_newer and self.settings.sync_forward
    or self.settings.sync_backward

  if strategy == SYNC_STRATEGY.SILENT then
    self:_syncToProgress(body.progress, body.percentage)
    showSyncedMessage()
  elseif strategy == SYNC_STRATEGY.PROMPT then
    UIManager:show(ConfirmBox:new({
      text = T(
        is_newer and gettext("Sync to latest location %1% from device '%2'?")
          or gettext("Sync to previous location %1% from device '%2'?"),
        Math.round(remote_percentage * 100),
        body.device or ""
      ),
      ok_callback = function()
        if not self:_isCurrentDocument(doc_digest) then
          return
        end
        self:_syncToProgress(body.progress, body.percentage)
      end,
    }))
  end
end

function KOSync:_updateProgress(interactive)
  if self.ui.document == nil then
    return
  end

  if not self.settings.username or not self.settings.userkey then
    if interactive then
      promptLogin()
    end
    return
  end

  local now = UIManager:getElapsedTimeSinceBoot()
  if
    not interactive and now - self.push_timestamp <= API_CALL_DEBOUNCE_DELAY
  then
    logger.dbg("KOSync: We've already pushed progress less than 25s ago!")
    return
  end
  local doc_digest = self:_getDocumentDigest()
  if not doc_digest then
    logger.warn(
      "KOSync: failed to compute document digest for",
      self.ui.document.file
    )
    if interactive then
      UIManager:show(InfoMessage:new({
        text = gettext(
          "Failed to compute document checksum for progress sync."
        ),
        timeout = 3,
      }))
    end
    return
  end
  self.push_timestamp = now

  local client = getClient(self.settings.custom_server)
  local progress = self:_getLastProgress()
  local percentage = self:_getLastPercent()
  local username = self.settings.username
  local userkey = self.settings.userkey
  local device_id = self.device_id

  local function send()
    local ok, body = client:update_progress(
      username,
      userkey,
      doc_digest,
      progress,
      percentage,
      Device.model,
      device_id
    )
    return {
      ok = ok,
      body = not ok and sanitizeErrorBody(body) or nil,
    }
  end

  local function apply(res)
    if type(res) ~= "table" then
      logger.warn("KOSync: [Push] background job failed, result:", res)
      res = { ok = false }
    end
    if not res.ok then
      self.push_timestamp = 0
    end
    applyPushUI(res.ok, res.body, doc_digest, interactive)
  end

  if interactive then
    NetworkMgr:runWhenOnline(function()
      UIManager:runWith(function()
        apply(send())
      end, gettext("Pushing progress…"))
    end)
  else
    NetworkMgr:willRerunWhenOnline(function()
      BackgroundJobs.insertKeyed({
        executable = "fork",
        action = send,
        callback = function(job)
          apply(job.result)
        end,
      })
    end)
  end
end

function KOSync:_getProgress(interactive)
  if self.ui.document == nil then
    return
  end

  if not self.settings.username or not self.settings.userkey then
    if interactive then
      promptLogin()
    end
    return
  end

  local now = UIManager:getElapsedTimeSinceBoot()
  if
    not interactive and now - self.pull_timestamp <= API_CALL_DEBOUNCE_DELAY
  then
    logger.dbg("KOSync: We've already pulled progress less than 25s ago!")
    return
  end
  local doc_digest = self:_getDocumentDigest()
  if not doc_digest then
    logger.warn(
      "KOSync: failed to compute document digest for",
      self.ui.document.file
    )
    if interactive then
      UIManager:show(InfoMessage:new({
        text = gettext(
          "Failed to compute document checksum for progress sync."
        ),
        timeout = 3,
      }))
    end
    return
  end
  self.pull_timestamp = now

  local client = getClient(self.settings.custom_server)
  local username = self.settings.username
  local userkey = self.settings.userkey

  local function send()
    -- Unlike pushProgress, it's unreasonable to get the progress as a pending
    -- job after user closing the document. In the case, ignore the request.
    if not self:_isCurrentDocument(doc_digest) then
      return { skipped = true }
    end

    local ok, body = client:get_progress(username, userkey, doc_digest)
    if ok and type(body) == "table" then
      local sanitized_body = {}
      if isValidPercentage(body.percentage) then
        sanitized_body.percentage = body.percentage
      end
      if
        (type(body.progress) == "string" and body.progress ~= "")
        or isFiniteNumber(body.progress)
      then
        sanitized_body.progress = body.progress
      end
      for _, k in ipairs({ "device", "device_id" }) do
        if type(body[k]) == "string" then
          sanitized_body[k] = body[k]
        end
      end
      if isFiniteNumber(body.timestamp) then
        sanitized_body.timestamp = body.timestamp
      end
      body = sanitized_body
    elseif ok then
      ok = false
      body = gettext("Invalid server response")
    else
      body = sanitizeErrorBody(body)
    end
    return { ok = ok, body = body }
  end

  local function apply(res)
    if type(res) ~= "table" then
      logger.warn("KOSync: [Pull] background job failed, result:", res)
      res = { ok = false }
    end
    if res.skipped then
      return
    end
    if not res.ok then
      self.pull_timestamp = 0
    end

    self:_applyPullUI(res.ok, res.body, doc_digest, interactive)
  end

  if interactive then
    NetworkMgr:runWhenOnline(function()
      UIManager:runWith(function()
        apply(send())
      end, gettext("Pulling progress…"))
    end)
  else
    NetworkMgr:willRerunWhenOnline(function()
      BackgroundJobs.insertKeyed({
        executable = "fork",
        action = send,
        callback = function(job)
          apply(job.result)
        end,
      })
    end)
  end
end

function KOSync:onPageUpdate(page)
  if not self.settings.auto_sync then
    return
  end
  if page == nil then
    return
  end
  self.last_page_turn_timestamp = os.time()
end

function KOSync:onSaveSettings()
  if not self.settings.auto_sync then
    return
  end
  -- Do not block the current event, also give sufficient time to respond the
  -- user activity.
  UIManager:scheduleIn(0.1, function()
    -- Force triggering a push.
    self.push_timestamp = 0
    self:_updateProgress(false)
  end)
end

function KOSync:onResume()
  if not self.settings.auto_sync then
    return
  end
  -- If we have auto_restore_wifi enabled, skip this to prevent both the "Connecting..." UI to pop-up,
  -- *and* a duplicate NetworkConnected event from firing...
  if NetworkMgr:shouldRestoreWifi() then
    return
  end

  -- And if we don't, this *will* (attempt to) trigger a connection and as such a NetworkConnected event,
  -- but only a single pull will happen, since _getProgress debounces itself.
  UIManager:scheduleIn(0.1, function()
    self:_getProgress(false)
  end)
end

function KOSync:onNetworkOnline()
  if not self.settings.auto_sync then
    return
  end
  self:_getProgress(false)
end

function KOSync:onKOSyncPushProgress()
  self:_updateProgress(true)
end

function KOSync:onKOSyncPullProgress()
  self:_getProgress(true)
end

return KOSync
