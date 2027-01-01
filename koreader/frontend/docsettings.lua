--[[--
This module is responsible for reading and writing `metadata.lua` files
in the so-called sidecar directory
([Wikipedia definition](https://en.wikipedia.org/wiki/Sidecar_file)).
]]

local CachedTable = require("cachedtable")
local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local dump = require("dump")
local ffiutil = require("ffi/util")
local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local lru = require("ffi/lru")
local util = require("util")

local DocSettings = LuaSettings:extend({})

local HISTORY_DIR = DataStorage:getHistoryDir()
local DOCSETTINGS_DIR = DataStorage:getDocSettingsDir()
local DOCSETTINGS_HASH_DIR = DataStorage:getDocSettingsHashDir()
local custom_metadata_filename = "custom_metadata.lua"

function DocSettings.getSidecarStorage(location)
  if location == "dir" then
    return DOCSETTINGS_DIR
  elseif location == "hash" then
    return DOCSETTINGS_HASH_DIR
  else
    assert(false, "Invalid sidecar storage location: " .. tostring(location))
  end
end

local doc_hash_cache = lru.new(1024, nil, false)

function DocSettings.isHashLocationEnabled()
  return util.directoryExists(DOCSETTINGS_HASH_DIR)
end

--- Cleans up DOCSETTINGS_HASH_DIR if it contains no files.
-- Uses util.isDirContainingFiles to probe for any files in the tree.
-- If no files exist in the tree at all, removes the empty directory tree bottom-up.
function DocSettings.cleanHashLocationIfEmpty()
  if not util.isDirContainingFiles(DOCSETTINGS_HASH_DIR) then
    local ok, err = util.removeEmptyTree(DOCSETTINGS_HASH_DIR)
    if not ok then
      logger.warn("DocSettings: failed to clean empty hash directory:", err)
    end
  end
end

-- Lazily requires UI components to prevent cyclic dependencies when DocSettings
-- is loaded early or in headless environments.
local function showNotification(text)
  require("ui/uimanager"):show(
    require("ui/widget/notification"):new({ text = text })
  )
end

local function showInfoMessage(text)
  require("ui/uimanager"):show(
    require("ui/widget/infomessage"):new({ text = text })
  )
end

local function isCandidateNotInPreferredLocation(cand, preferred_location)
  return cand ~= nil
    and cand.location
      ~= (preferred_location or G_named_settings.document_metadata_folder())
end

local function getFallbackStatus(cand, preferred_location)
  if not cand then
    return "readonly"
  elseif cand.location == "tmp" then
    return "tmp"
  elseif isCandidateNotInPreferredLocation(cand, preferred_location) then
    return "fallback"
  end
end

function DocSettings.getSidecarFilename(doc_path)
  local _, filename = util.splitFilePathName(doc_path)
  local _, suffix = util.splitFileNameSuffix(filename)
  if suffix == "" then
    suffix = "_"
  end
  return "metadata." .. suffix .. ".lua"
end

function DocSettings:getHistoryPath(doc_path)
  if doc_path == nil or doc_path == "" then
    return ""
  end
  return HISTORY_DIR
    .. "/["
    .. doc_path:gsub("(.*/)([^/]+)", "%1] %2"):gsub("/", "#")
    .. ".lua"
end

function DocSettings:getPathFromHistory(hist_name)
  if hist_name == nil or hist_name == "" then
    return ""
  end
  if hist_name:sub(-4) ~= ".lua" then
    return ""
  end -- ignore .lua.old backups
  -- 1. select everything included in brackets
  local s = string.match(hist_name, "%b[]")
  if s == nil or s == "" then
    return ""
  end
  -- 2. crop the bracket-sign from both sides
  -- 3. and finally replace decorative signs '#' to dir-char '/'
  return string.gsub(string.sub(s, 2, -3), "#", "/")
end

function DocSettings:getNameFromHistory(hist_name)
  if hist_name == nil or hist_name == "" then
    return ""
  end
  if hist_name:sub(-4) ~= ".lua" then
    return ""
  end -- ignore .lua.old backups
  local s = string.match(hist_name, "%b[]")
  if s == nil or s == "" then
    return ""
  end
  -- at first, search for path length
  -- and return the rest of string without 4 last characters (".lua")
  return string.sub(hist_name, string.len(s) + 2, -5)
end

function DocSettings:getFileFromHistory(hist_name)
  local path = self:getPathFromHistory(hist_name)
  if path ~= "" then
    local name = self:getNameFromHistory(hist_name)
    if name ~= "" then
      return ffiutil.joinPath(path, name)
    end
  end
end

local function getCandidates(doc_path, preferred_location)
  assert(
    type(doc_path) == "string" and doc_path ~= "",
    "DocSettings: doc_path must not be nil or empty"
  )

  local dir, filename = util.splitFilePathName(doc_path)
  local stem_name = util.splitFileNameSuffix(filename)
  local stem = dir .. stem_name
  local sidecar_filename = DocSettings.getSidecarFilename(doc_path)

  local doc_dir = stem .. ".sdr"
  local doc_cand = {
    file = doc_dir .. "/" .. sidecar_filename,
    dir = doc_dir,
    location = "doc",
  }
  local dir_dir = DOCSETTINGS_DIR .. stem .. ".sdr"
  local dir_cand = {
    file = dir_dir .. "/" .. sidecar_filename,
    dir = dir_dir,
    location = "dir",
  }
  preferred_location = preferred_location
    or G_named_settings.document_metadata_folder()
  local hash_cand
  if preferred_location == "hash" or DocSettings.isHashLocationEnabled() then
    hash_cand = CachedTable:new(function()
      local attr = lfs.attributes(doc_path)
      local cached = doc_hash_cache:get(doc_path)
      local hsh
      -- When attr is nil (e.g., updateLocation() called after os.rename/os.remove),
      -- keep the last cached hash so hash-based sidecars can still be located.
      if
        cached
        and (
          not attr
          or (cached.size == attr.size and cached.mtime == attr.modification)
        )
      then
        hsh = cached.hash
        logger.dbg(
          "DocSettings: Using cached partial MD5 hash for",
          doc_path,
          "as",
          hsh
        )
      else
        hsh = util.partialMD5(doc_path)
        if hsh and attr then
          doc_hash_cache:set(doc_path, {
            hash = hsh,
            size = attr.size,
            mtime = attr.modification,
          })
          logger.dbg(
            "DocSettings: Caching new partial MD5 hash for",
            doc_path,
            "as",
            hsh
          )
        end
      end
      if hsh then
        -- converts b3fb8f4f8448160365087d6ca05c7fa2 to b3/ to avoid too many files in one dir
        local subpath = string.format("/%s/", hsh:sub(1, 2))
        local hash_dir = DOCSETTINGS_HASH_DIR .. subpath .. hsh .. ".sdr"
        return {
          file = hash_dir .. "/" .. sidecar_filename,
          dir = hash_dir,
        }
      end
    end, { location = "hash" })
  end

  local candidates
  if preferred_location == "hash" then
    candidates = hash_cand and { hash_cand, dir_cand, doc_cand }
      or { dir_cand, doc_cand }
  elseif preferred_location == "dir" then
    candidates = hash_cand and { dir_cand, hash_cand, doc_cand }
      or { dir_cand, doc_cand }
  else
    candidates = hash_cand and { doc_cand, dir_cand, hash_cand }
      or { doc_cand, dir_cand }
  end

  -- Legacy sidecar format: early KOReader versions stored settings as
  -- `<stem>.sdr/<basename>.lua` before standardizing on `metadata.<ext>.lua`.
  -- This legacy format only ever existed directly next to the document.
  -- If doc_path is named metadata.<ext>, basename.lua is identical to
  -- metadata.<ext>.lua, so omit doc_legacy_file to prevent duplicates.
  local doc_legacy_file = doc_dir .. "/" .. ffiutil.basename(doc_path) .. ".lua"
  if doc_legacy_file ~= doc_cand.file then
    table.insert(candidates, {
      file = doc_legacy_file,
      -- Note: without `dir`, the candidate is read-only.
      location = "doc_legacy",
    })
  end

  -- Note: "doc_legacy", "hist", "kpdfview", and "tmp" are internal location identifiers
  -- used for code clarity and diagnostics, not configurable user options in G_named_settings.
  table.insert(candidates, {
    file = DocSettings:getHistoryPath(doc_path),
    location = "hist",
  })
  table.insert(candidates, {
    file = doc_path .. ".kpdfview.lua",
    location = "kpdfview",
  })
  local base_tmp = DataStorage:getTmpDir()
  if base_tmp and base_tmp ~= DataStorage:getDataDir() then
    local tmp_dir = base_tmp
      .. "/docsettings"
      .. (stem:sub(1, 1) == "/" and stem or ("/" .. stem))
      .. ".sdr"
    table.insert(candidates, {
      file = tmp_dir .. "/" .. sidecar_filename,
      dir = tmp_dir,
      location = "tmp",
    })
  end

  local seen_files = {}
  for _, cand in ipairs(candidates) do
    if cand.location ~= "hash" then
      assert(
        cand.file and cand.file ~= "",
        "DocSettings: candidate file must not be nil or empty"
      )
      assert(
        not seen_files[cand.file],
        "DocSettings: duplicate candidate file: " .. tostring(cand.file)
      )
      seen_files[cand.file] = true
    end
  end

  return candidates
end

--- Returns `true` if there is a `metadata.lua` file.
-- @string doc_path path to the document (e.g., `/foo/bar.pdf`)
-- @treturn bool
function DocSettings:hasSidecarFile(doc_path)
  return self:_findSidecarFile(doc_path) and true or false
end

--- Returns candidate of sidecar file if it exists, or nil.
-- @string doc_path path to the document (e.g., `/foo/bar.pdf`)
-- @treturn table candidate (or nil on failure)
function DocSettings:_findSidecarFile(doc_path)
  if doc_path == nil or doc_path == "" then
    return
  end
  for _, cand in ipairs(getCandidates(doc_path)) do
    if util.fileExists(cand.file) then
      return cand
    end
  end
end

function DocSettings.isSidecarFileNotInPreferredLocation(doc_path)
  return isCandidateNotInPreferredLocation(
    DocSettings:_findSidecarFile(doc_path)
  )
end

--- Returns a document's reading status from its sidecar via `DocSettings:open`.
-- @string doc_path path to the document (e.g., `/foo/bar.pdf`)
-- @treturn string stored status string (normally `"new"`, `"reading"`, `"abandoned"`, or `"complete"`)
function DocSettings.getStatus(doc_path)
  -- TODO: Avoid compiling large sidecar files when only reading status.
  local doc_settings = DocSettings:open(doc_path)
  if not doc_settings.file then
    return "new"
  end
  local summary = doc_settings:readTable("summary")
  if summary and summary.status and summary.status ~= "" then
    return summary.status
  end
  return "reading"
end

--- Opens a document's individual settings (font, margin, dictionary, etc.)
-- @string doc_path path to the document (e.g., `/foo/bar.pdf`)
-- @treturn DocSettings object
function DocSettings:open(doc_path)
  -- NOTE: Beware, our new instance is new, but self is still DocSettings!
  local new = DocSettings:extend({})

  new.candidates = getCandidates(doc_path)
  new.doc_path = doc_path
  new.sidecar_filename = DocSettings.getSidecarFilename(doc_path)

  local existing = {}
  for i, cand in ipairs(new.candidates) do
    if util.fileExists(cand.file) then
      local mtime = lfs.attributes(cand.file, "modification")
      table.insert(existing, {
        cand = cand,
        mtime = mtime,
        prio = i,
      })
    end
  end

  -- MRU sort, tie breaker is insertion order (higher priority locations were inserted first).
  table.sort(existing, function(l, r)
    if l.mtime == r.mtime then
      return l.prio < r.prio
    else
      return l.mtime > r.mtime
    end
  end)

  local source_cand, ok, stored
  for _, t in ipairs(existing) do
    source_cand = t.cand
    stored, ok = LuaSettings:load(source_cand.file)
    -- Ignore empty tables
    if ok and next(stored) ~= nil then
      logger.dbg("DocSettings: data is read from", source_cand.file)
      break
    end
    logger.dbg("DocSettings:", source_cand.file, "is invalid, removed.")
    os.remove(source_cand.file)
    DocSettings.removeSidecarDir(source_cand.dir)
  end
  if ok and next(stored) then
    new.data = stored
    -- Prune removed document settings in memory; persists on the next flush.
    for _, key in ipairs({
      "bookmarks_sorted_20220106",
      "bookmarks_version",
      "copt_page_margins",
      "copt_space_condensing",
      "docsettings_reset_done",
      "highlight_write_into_pdf",
      "partial_md5_checksum",
      "tile_cache_validity_ts",
    }) do
      new:delete(key)
    end
    new.file = source_cand.file
    new.source_cand = source_cand
  else
    new.data = {}
  end
  new.data.doc_path = doc_path

  return new
end

--- Light version of open(). Opens a sidecar file or a custom metadata file.
-- Returned object cannot be used to save changes to the sidecar file (flush()).
-- Must be used to save changes to the custom metadata file (flushCustomMetadata()).
-- TODO: Clean up or remove openSettingsFile. The returned object violates DocSettings invariants
-- (doc_path is nil, flush() asserts, and purge() is a no-op that cannot find or remove custom metadata).
-- Callers reading standalone files should use LuaSettings:open(), and custom metadata should have
-- a dedicated helper/lifecycle rather than pretending to be a DocSettings instance.
function DocSettings.openSettingsFile(sidecar_file)
  local new = DocSettings:extend({})
  new.data = sidecar_file and LuaSettings:load(sidecar_file) or {}
  new.file = sidecar_file
  new.candidates = {}
  return new
end

--- Serializes settings and writes them to `metadata.lua`.
function DocSettings:flush(data, no_custom_metadata, target_location)
  data = data or self.data
  local ser_data = dump(data)

  -- Always refresh candidates so order reflects current settings
  self.candidates = getCandidates(self.doc_path, target_location)

  for _, cand in ipairs(self.candidates) do
    if cand.dir and util.isDirRW(cand.dir, true) then
      logger.dbg("DocSettings: Writing to", cand.file)
      if util.writeToFile(ser_data, cand.file, true) then
        local reason = getFallbackStatus(cand, target_location)
        if reason and not self.fallback_notified then
          if reason == "tmp" then
            showNotification(
              gettext(
                "Storage is read-only. Reading progress for this book will be saved to temporary storage and may be lost."
              )
            )
          else
            showNotification(
              gettext(
                "The selected storage for book settings is read-only. Settings for this book will be saved to an alternate storage location instead."
              )
            )
          end
          self.fallback_notified = true
        end

        -- move custom cover file and custom metadata file to the metadata file location
        if not no_custom_metadata then
          local sidecar_dir_slash = cand.dir .. "/"
          local metadata_file, filepath, filename
          -- custom cover
          metadata_file = self:getCustomCoverFile()
          if metadata_file then
            filepath, filename = util.splitFilePathName(metadata_file)
            if filepath ~= sidecar_dir_slash then
              if
                ffiutil.copyFile(metadata_file, sidecar_dir_slash .. filename)
                == nil
              then
                os.remove(metadata_file)
                self:getCustomCoverFile(true) -- reset cache
              else
                showNotification(
                  gettext("Failed to save custom cover to disk.")
                )
              end
            end
          end
          -- custom metadata
          metadata_file = self:getCustomMetadataFile()
          if metadata_file then
            filepath, filename = util.splitFilePathName(metadata_file)
            if filepath ~= sidecar_dir_slash then
              if
                ffiutil.copyFile(metadata_file, sidecar_dir_slash .. filename)
                == nil
              then
                os.remove(metadata_file)
                self:getCustomMetadataFile(true) -- reset cache
              else
                showNotification(
                  gettext("Failed to save custom metadata to disk.")
                )
              end
            end
          end
        end

        self:purge(cand.file) -- remove old candidates and empty sidecar folders
        if cand.location ~= "tmp" then
          require("sdrlist"):addItem(self.doc_path)
        end

        return cand.dir
      end
    end
  end

  if not self.fallback_notified then
    showNotification(
      gettext(
        "Storage is completely read-only. Reading progress for this book cannot be saved to disk."
      )
    )
    self.fallback_notified = true
  end
  return nil
end

--- Purges (removes) sidecar directory.
function DocSettings:purge(sidecar_to_keep, data_to_purge)
  local custom_cover_file, custom_metadata_file
  if sidecar_to_keep == nil then
    custom_cover_file = self:getCustomCoverFile()
    custom_metadata_file = self:getCustomMetadataFile()
  end
  if data_to_purge == nil then -- purge all
    data_to_purge = {
      doc_settings = true,
      custom_cover_file = custom_cover_file,
      custom_metadata_file = custom_metadata_file,
    }
  end

  -- Remove any of the old ones we may consider as candidates in DocSettings:open()
  if data_to_purge.doc_settings then
    for _, cand in ipairs(self.candidates) do
      if util.fileExists(cand.file) then
        if not sidecar_to_keep or cand.file ~= sidecar_to_keep then
          os.remove(cand.file)
          logger.dbg("DocSettings: purged:", cand.file)
        end
      end
    end
  end

  -- Remove custom
  if data_to_purge.custom_cover_file then
    os.remove(data_to_purge.custom_cover_file)
    self:getCustomCoverFile(true) -- reset cache
  end
  if data_to_purge.custom_metadata_file then
    os.remove(data_to_purge.custom_metadata_file)
    self:getCustomMetadataFile(true) -- reset cache
  end

  -- Remove empty sidecar dirs
  if
    data_to_purge.doc_settings
    or data_to_purge.custom_cover_file
    or data_to_purge.custom_metadata_file
  then
    for _, cand in ipairs(self.candidates) do
      if cand.dir then
        DocSettings.removeSidecarDir(cand.dir)
      end
    end
  end
  if
    sidecar_to_keep == nil
    and data_to_purge.doc_settings
    and self.doc_path
  then
    require("sdrlist"):removeItem(self.doc_path)
  end
end

--- Removes sidecar dir iff empty.
function DocSettings.removeSidecarDir(dir)
  if dir and util.directoryExists(dir) then
    if
      util.stringStartsWith(dir, DOCSETTINGS_DIR)
      or util.stringStartsWith(dir, DOCSETTINGS_HASH_DIR)
    then
      util.removePath(dir) -- remove empty parent folders
    else
      os.remove(dir) -- keep parent folders
    end
  end
end

--- Updates sdr location for file rename/copy/move/delete operations.
function DocSettings.updateLocation(doc_path, new_doc_path, copy)
  local doc_settings = DocSettings:open(doc_path)
  local custom_cover_file = doc_settings:findCustomCoverFile()
  local custom_metadata_file = doc_settings:findCustomMetadataFile()
  if doc_settings.file or custom_cover_file or custom_metadata_file then
    local do_purge
    local new_sidecar_file

    if new_doc_path then -- copy/rename/move
      local source_cand = doc_settings.source_cand
      local target_location
      if new_doc_path ~= doc_path then
        if not source_cand then
          local custom_dir =
            util.splitFilePathName(custom_cover_file or custom_metadata_file)
          for _, cand in ipairs(doc_settings.candidates) do
            if cand.dir and cand.dir .. "/" == custom_dir then
              source_cand = cand
              break
            end
          end
        end
        if
          source_cand
          and (
            source_cand.location == "doc"
            or source_cand.location == "dir"
            or source_cand.location == "hash"
          )
        then
          target_location = source_cand.location
        end
      end

      local new_sidecar_dir
      if
        target_location == "hash"
        and (
          not doc_settings.file
          or doc_settings.sidecar_filename
            == DocSettings.getSidecarFilename(new_doc_path)
        )
      then
        new_sidecar_dir = source_cand.dir
        if doc_settings.file then
          new_sidecar_file = source_cand.file
        end
      elseif doc_settings.file then
        local new_doc_settings = DocSettings:open(new_doc_path)
        doc_settings.data.doc_path = new_doc_path
        new_sidecar_dir =
          new_doc_settings:flush(doc_settings.data, true, target_location) -- without custom
        if new_sidecar_dir then
          new_sidecar_file = new_sidecar_dir
            .. "/"
            .. new_doc_settings.sidecar_filename
        end
      else
        for _, cand in ipairs(getCandidates(new_doc_path, target_location)) do
          if cand.dir and util.isDirRW(cand.dir, true) then
            new_sidecar_dir = cand.dir
            break
          end
        end
      end
      if new_sidecar_dir then
        if custom_cover_file then
          local _, filename = util.splitFilePathName(custom_cover_file)
          local new_cover_file = new_sidecar_dir .. "/" .. filename
          if custom_cover_file == new_cover_file then
            custom_cover_file = false
          elseif
            ffiutil.copyFile(custom_cover_file, new_cover_file) ~= nil
          then
            showNotification(gettext("Failed to save custom cover to disk."))
            custom_cover_file = false
          end
        end
        if custom_metadata_file then
          local new_metadata_file = new_sidecar_dir
            .. "/"
            .. custom_metadata_filename
          if custom_metadata_file == new_metadata_file then
            custom_metadata_file = false
          elseif
            ffiutil.copyFile(custom_metadata_file, new_metadata_file) ~= nil
          then
            showNotification(
              gettext("Failed to save custom metadata to disk.")
            )
            custom_metadata_file = false
          end
        end
        do_purge = not copy
      else
        showInfoMessage(
          gettext(
            "Failed to save book settings to the new location. Original settings have been preserved."
          )
        )
      end
    else -- delete
      if doc_settings.file then
        local cache_file_path = doc_settings:readStr("cache_file_path")
        if cache_file_path then
          os.remove(cache_file_path)
        end
      end
      do_purge = true
    end

    if do_purge then
      doc_settings:purge(new_sidecar_file, {
        doc_settings = true,
        custom_cover_file = custom_cover_file,
        custom_metadata_file = custom_metadata_file,
      })
    end
  end

  if new_doc_path then
    require("sdrlist"):updateItem(doc_path, new_doc_path, copy)
  else
    require("sdrlist"):removeItem(doc_path)
  end
end

-- custom section

function DocSettings:getCustomLocationCandidate(doc_path)
  local sidecar_cand = self:_findSidecarFile(doc_path)
  if
    sidecar_cand
    and sidecar_cand.dir
    and util.isDirRW(sidecar_cand.dir, true)
  then
    return sidecar_cand
  end
  for _, cand in ipairs(getCandidates(doc_path)) do
    if cand.dir and util.isDirRW(cand.dir, true) then
      return cand
    end
  end
end

-- custom cover

local function findCustomCoverFileInDir(dir)
  local iter, dir_obj = lfs.dir(dir)
  if iter then
    for f in iter, dir_obj do
      if util.splitFileNameSuffix(f) == "cover" then
        return dir .. "/" .. f
      end
    end
  end
end

--- Returns path to book custom cover file if it exists, or nil.
function DocSettings:findCustomCoverFile(doc_path)
  local candidates = doc_path and getCandidates(doc_path) or self.candidates
  for _, cand in ipairs(candidates) do
    if cand.dir and util.directoryExists(cand.dir) then
      local custom_cover_file = findCustomCoverFileInDir(cand.dir)
      if custom_cover_file then
        return custom_cover_file
      end
    end
  end
end

function DocSettings:getCustomCoverFile(reset_cache)
  if reset_cache then
    self.custom_cover_file = nil
  else
    if self.custom_cover_file == nil then -- fill empty cache
      self.custom_cover_file = self:findCustomCoverFile() or false
    end
    return self.custom_cover_file
  end
end

function DocSettings:flushCustomCover(doc_path, image_file)
  if util.isMonkeyTest() then
    logger.warn("Skipping custom cover flush in monkey test mode.")
    return
  end
  local cand = self:getCustomLocationCandidate(doc_path)
  local reason = getFallbackStatus(cand)
  if reason == "readonly" then
    showInfoMessage(
      gettext(
        "Storage is completely read-only. Custom cover cannot be saved to disk."
      )
    )
    return
  end
  local new_cover_filename = "/cover."
    .. util.getFileNameSuffix(image_file):lower()
  local new_cover_file = cand.dir .. new_cover_filename
  if ffiutil.copyFile(image_file, new_cover_file) ~= nil then
    showInfoMessage(gettext("Failed to save custom cover to disk."))
    return
  end
  if reason == "tmp" then
    showInfoMessage(
      gettext(
        "Storage is read-only. Custom cover was saved to temporary storage and may be lost."
      )
    )
  elseif reason == "fallback" then
    showNotification(
      gettext(
        "The selected storage for book settings is read-only. Custom cover was saved to an alternate storage location instead."
      )
    )
  end
  return true
end

-- custom metadata

--- Returns path to book custom metadata file if it exists, or nil.
function DocSettings:findCustomMetadataFile(doc_path)
  local candidates = doc_path and getCandidates(doc_path) or self.candidates
  for _, cand in ipairs(candidates) do
    if cand.dir then
      local custom_metadata_file = cand.dir .. "/" .. custom_metadata_filename
      if util.fileExists(custom_metadata_file) then
        return custom_metadata_file
      end
    end
  end
end

function DocSettings:getCustomMetadataFile(reset_cache)
  if reset_cache then
    self.custom_metadata_file = nil
  else
    if self.custom_metadata_file == nil then -- fill empty cache
      self.custom_metadata_file = self:findCustomMetadataFile() or false
    end
    return self.custom_metadata_file
  end
end

function DocSettings:flushCustomMetadata(doc_path)
  local cand = self:getCustomLocationCandidate(doc_path)
  local reason = getFallbackStatus(cand)
  if reason == "readonly" then
    showInfoMessage(
      gettext(
        "Storage is completely read-only. Custom metadata cannot be saved to disk."
      )
    )
    return
  end
  local s_out = dump(self.data)
  local new_metadata_file = cand.dir .. "/" .. custom_metadata_filename
  if not util.writeToFile(s_out, new_metadata_file, true) then
    showInfoMessage(gettext("Failed to save custom metadata to disk."))
    return
  end
  if reason == "tmp" then
    showInfoMessage(
      gettext(
        "Storage is read-only. Custom metadata was saved to temporary storage and may be lost."
      )
    )
  elseif reason == "fallback" then
    showNotification(
      gettext(
        "The selected storage for book settings is read-only. Custom metadata was saved to an alternate storage location instead."
      )
    )
  end
  return true
end

-- "hash" section

-- Returns the list of tables { dir = ..., metadata = ..., custom_metadata = ..., cover = ... }.
-- Note: entries are grouped by content-hash directory (<partialMD5>.sdr). If multiple
-- documents share the same content hash (or have identical content under different extensions),
-- they resolve to the same sidecar directory and are reported as a single entry.
function DocSettings.findSidecarFilesInHashLocation()
  local by_dir = {}
  local dir_list = {}
  local callback = function(fullpath, name)
    local dir = fullpath:match("(.*)/[^/]*$")
    local entry = by_dir[dir]
    if not entry then
      entry = { dir = dir }
      by_dir[dir] = entry
      table.insert(dir_list, entry)
    end
    if name:match("^metadata%..+%.lua$") then
      entry.metadata = fullpath
    elseif name == custom_metadata_filename then
      entry.custom_metadata = fullpath
    elseif util.splitFileNameSuffix(name) == "cover" then
      entry.cover = fullpath
    end
  end
  util.findFiles(DOCSETTINGS_HASH_DIR, callback)
  local res = {}
  for _, entry in ipairs(dir_list) do
    if entry.metadata or entry.custom_metadata or entry.cover then
      table.insert(res, entry)
    end
  end
  return res
end

return DocSettings
