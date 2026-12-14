local InfoMessage = require("ui/widget/infomessage")
local Schema = require("schema")
local UIManager = require("ui/uimanager")
local json = require("rapidjson")
local T = require("ffi/util").template
local gettext = require("gettext")
local logger = require("logger")
local util = require("util")

-- SyncService runs exec synchronously only when online (Dropbox uses
-- runWhenOnline, WebDAV runWhenConnected, and isOnline() implies both). A
-- deferred exec would run after cleanup_tmp() has already deleted json_path.
local function isOnline()
  return require("ui/network/manager"):isOnline()
end

local annotations = require("plugins/AnnotationSync.koplugin/annotations")
local utils = require("plugins/AnnotationSync.koplugin/utils")

local SyncService = require("apps/cloudstorage/syncservice")

local M = {}

local function perform_sync(widget, json_path, sync_cb, is_silent, finish_cb)
  local server = widget.settings.sync_server
  if not server then
    if not is_silent then
      UIManager:show(InfoMessage:new({
        text = T(gettext("No cloud destination set in settings.")),
        timeout = 4,
      }))
    else
      logger.warn("AnnotationSync: No cloud destination set in settings.")
    end
    finish_cb(false)
    return
  end

  SyncService.sync(server, json_path, sync_cb, is_silent, finish_cb)
end

function M.sync_annotations(widget, json_path, on_complete, cached_path)
  local cleanup_tmp = function()
    os.remove(json_path)
    os.remove(json_path .. ".temp")
    os.remove(json_path .. ".sync")
  end
  if not isOnline() then
    logger.dbg("AnnotationSync: remote sync skipped, network is offline")
    cleanup_tmp()
    on_complete(false)
    return
  end
  local captured_merged_list = nil

  local sync_cb = function(local_file, cached_file, income_file, code_response)
    local actual_cached_file = cached_path or cached_file
    local success, merged_list = annotations.sync_callback(
      local_file,
      actual_cached_file,
      income_file,
      code_response
    )
    captured_merged_list = merged_list
    return success
  end
  local finished, uploaded, uploaded_json = false, nil, nil
  local ok, err = pcall(function()
    -- Runs in the forked background job, so always silent.
    perform_sync(widget, json_path, sync_cb, true, function(result)
      finished, uploaded = true, result
    end)
    -- The isOnline() gate makes SyncService run exec before returning. A
    -- postponed exec would merge json_path after cleanup_tmp() removed it.
    assert(finished, "AnnotationSync: SyncService postponed the sync")
    if uploaded then
      -- sync_callback wrote the merged list into json_path for the upload.
      -- The caller makes it the merge base (cached_path) once the merge
      -- has reached the book.
      uploaded_json = assert(util.readFromFile(json_path, "r"))
    end
  end)
  cleanup_tmp()
  if not ok then
    on_complete(false)
    error(err)
  end

  -- nil: nothing to upload (e.g. both sides empty), still in sync.
  on_complete(uploaded ~= false, captured_merged_list, uploaded_json)
end

local DEVICE_SETTINGS_MAP_SCHEMA =
  Schema.map(Schema.str({ nonempty = true }), Schema.any())

local DEVICE_ENTRY_SCHEMA = Schema.union(
  Schema.record({
    settings = DEVICE_SETTINGS_MAP_SCHEMA,
    timestamp = Schema.opt(Schema.str()),
  }, { allow_unknown = true }),
  Schema.record({
    settings = Schema.opt(DEVICE_SETTINGS_MAP_SCHEMA),
    timestamp = Schema.str(),
  }, { allow_unknown = true })
)

local function sanitize_settings_map(raw_map)
  local out = {}
  for device_id, data in pairs(raw_map) do
    if type(device_id) == "string" and device_id ~= "" then
      local parsed, err = Schema.parse(data, DEVICE_ENTRY_SCHEMA)
      if parsed then
        out[device_id] = parsed
      else
        logger.warn(
          "AnnotationSync: Skipping invalid remote settings entry for",
          device_id,
          err
        )
      end
    end
  end
  return out
end

-- Uploads json_path, which holds this device's settings. sync_cb first copies
-- the other devices' entries from the cloud file into it, so the upload
-- replaces only this device's entry.
function M.push_settings(widget, json_path, on_complete)
  local sync_cb = function(local_file, _, income_file, code_response)
    if SyncService.notFound(code_response) then
      return true
    end

    local income_raw = utils.read_json(income_file)
    if not income_raw then
      logger.warn(
        "AnnotationSync: Failed to parse remote settings from server. Aborting sync."
      )
      return false
    end

    local local_data = assert(utils.read_json(local_file))
    local my_device = widget.manager:getDeviceName()
    -- Merge incoming settings from other devices
    for device_id, data in pairs(sanitize_settings_map(income_raw)) do
      if device_id ~= my_device then
        local_data[device_id] = data
      end
    end

    local ok, write_err =
      util.writeToFile(json.encode(local_data, { stringify_keys = true }), local_file)
    if not ok then
      logger.warn(
        "AnnotationSync: Failed to write merged settings to",
        local_file,
        write_err
      )
      return false
    end
    return true
  end
  perform_sync(widget, json_path, sync_cb, false, function(uploaded)
    on_complete(uploaded ~= false)
  end)
end

-- Downloads the cloud settings for the devices menu. sync_cb returns nil,
-- so SyncService uploads nothing.
function M.pull_settings(widget, json_path, on_complete)
  local remote_data = nil
  local sync_cb = function(_, _, income_file, code_response)
    if SyncService.notFound(code_response) then
      remote_data = {}
      return nil
    end
    local raw_data = utils.read_json(income_file)
    if not raw_data then
      logger.warn(
        "AnnotationSync: Failed to parse remote settings from server."
      )
      return false
    end
    remote_data = sanitize_settings_map(raw_data)
    return nil
  end
  perform_sync(widget, json_path, sync_cb, false, function(result)
    on_complete(result ~= false, remote_data)
  end)
end

return M
