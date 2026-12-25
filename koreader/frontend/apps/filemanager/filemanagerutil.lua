--[[--
This module contains miscellaneous helper functions for FileManager
]]

local BD = require("ui/bidi")
local Device = require("device")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
local gettext = require("gettext")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local T = ffiutil.template

local filemanagerutil = {}

function filemanagerutil.abbreviate(path)
  if not path then
    return ""
  end
  if G_reader_settings:nilOrTrue("shorten_home_dir") then
    local home_dir = G_named_settings.home_dir()
    if path == home_dir or path == home_dir .. "/" then
      return gettext("Home")
    end
    local len = home_dir:len()
    local start = path:sub(1, len)
    if start == home_dir and path:sub(len + 1, len + 1) == "/" then
      return path:sub(len + 2)
    end
  end
  return path
end

function filemanagerutil.splitFileNameType(filepath)
  local _, filename = util.splitFilePathName(filepath)
  local filename_without_suffix, filetype = util.splitFileNameSuffix(filename)
  filetype = filetype:lower()
  if filetype == "zip" then
    local filename_without_sub_suffix, sub_filetype =
      util.splitFileNameSuffix(filename_without_suffix)
    sub_filetype = sub_filetype:lower()
    local supported_sub_filetypes =
      { "fb2", "htm", "html", "log", "md", "rtf", "txt" }
    if util.arrayContains(supported_sub_filetypes, sub_filetype) then
      return filename_without_sub_suffix, sub_filetype .. ".zip"
    end
  end
  return filename_without_suffix, filetype
end

function filemanagerutil.getRandomFile(dir, match_func)
  if not dir:match("/$") then
    dir = dir .. "/"
  end
  local files = {}
  local iter, dir_obj = lfs.dir(dir)
  if iter then
    for entry in iter, dir_obj do
      local file = dir .. entry
      if lfs.attributes(file, "mode") == "file" and match_func(file) then
        table.insert(files, entry)
      end
    end
    if #files > 0 then
      return dir .. files[math.random(#files)]
    end
  end
end

-- Purge doc settings except kept
function filemanagerutil.resetDocumentSettings(file)
  local settings_to_keep = {
    annotations = true,
    annotations_paging = true,
    annotations_rolling = true,
    bookmarks = true,
    bookmarks_paging = true,
    bookmarks_rolling = true,
    bookmarks_sorted_20220106 = true,
    bookmarks_version = true,
    cre_dom_version = true,
    highlight = true,
    highlight_paging = true,
    highlight_rolling = true,
    highlights_imported = true,
    last_page = true,
    last_xpointer = true,
  }
  local file_abs_path = ffiutil.realpath(file)
  if file_abs_path then
    local doc_settings = DocSettings:open(file_abs_path)
    for k in pairs(doc_settings.data) do
      if not settings_to_keep[k] then
        doc_settings:delete(k)
      end
    end
    doc_settings:flush()
  end
end

function filemanagerutil.saveSummary(doc_settings_or_file, summary)
  -- In case the book doesn't have a sidecar file, this'll create it
  if type(doc_settings_or_file) ~= "table" then
    doc_settings_or_file = DocSettings:open(doc_settings_or_file)
  end
  summary.modified = os.date("%Y-%m-%d", os.time())
  doc_settings_or_file:save("summary", summary, {})
  doc_settings_or_file:flush()
  return doc_settings_or_file
end

function filemanagerutil.statusToString(status)
  local status_to_text = {
    new = gettext("Unread"),
    reading = gettext("Reading"),
    abandoned = gettext("On hold"),
    complete = gettext("Finished"),
  }

  return status_to_text[status]
end

-- Generate all book status file dialog buttons in a row
function filemanagerutil.genStatusButtonsRow(
  doc_settings_or_file,
  caller_callback
)
  local file, summary, status
  if type(doc_settings_or_file) == "table" then
    file = doc_settings_or_file:readStr("doc_path")
    summary = doc_settings_or_file:readTableRef("summary")
    status = summary.status
  else
    file = doc_settings_or_file
    summary = {}
    status = DocSettings.getStatus(file)
  end
  local function genStatusButton(to_status)
    return {
      text = filemanagerutil.statusToString(to_status)
        .. (status == to_status and "  ✓" or ""),
      enabled = status ~= to_status,
      callback = function()
        summary.status = to_status
        filemanagerutil.saveSummary(doc_settings_or_file, summary)
        UIManager:broadcastEvent(
          Event:new("DocSettingsItemsChanged", file, { summary = summary })
        ) -- for CoverBrowser
        caller_callback()
      end,
    }
  end
  return {
    genStatusButton("reading"),
    genStatusButton("abandoned"),
    genStatusButton("complete"),
  }
end

-- Generate "Reset" file dialog button
function filemanagerutil.genResetSettingsButton(
  doc_settings_or_file,
  caller_callback,
  button_disabled
)
  local doc_settings, file, has_sidecar_file
  if type(doc_settings_or_file) == "table" then
    doc_settings = doc_settings_or_file
    file = doc_settings_or_file:readStr("doc_path")
    has_sidecar_file = true
  else
    file = ffiutil.realpath(doc_settings_or_file) or doc_settings_or_file
    has_sidecar_file = DocSettings:hasSidecarFile(file)
  end
  local custom_cover_file = DocSettings:findCustomCoverFile(file)
  local has_custom_cover_file = custom_cover_file and true or false
  local custom_metadata_file = DocSettings:findCustomMetadataFile(file)
  local has_custom_metadata_file = custom_metadata_file and true or false
  return {
    text = gettext("Reset"),
    enabled = not button_disabled
      and (
        has_sidecar_file
        or has_custom_metadata_file
        or has_custom_cover_file
      ),
    callback = function()
      local CheckButton = require("ui/widget/checkbutton")
      local ConfirmBox = require("ui/widget/confirmbox")
      local check_button_settings, check_button_cover, check_button_metadata
      local confirmbox = ConfirmBox:new({
        text = T(
          gettext("Reset this document?")
            .. "\n\n%1\n\n"
            .. gettext("Information will be permanently lost."),
          BD.filepath(file)
        ),
        ok_text = gettext("Reset"),
        ok_callback = function()
          local data_to_purge = {
            doc_settings = check_button_settings.checked,
            custom_cover_file = check_button_cover.checked
              and custom_cover_file,
            custom_metadata_file = check_button_metadata.checked
              and custom_metadata_file,
          }
          (doc_settings or DocSettings:open(file)):purge(nil, data_to_purge)
          if
            data_to_purge.custom_cover_file
            or data_to_purge.custom_metadata_file
          then
            UIManager:broadcastEvent(Event:new("InvalidateMetadataCache", file))
          end
          if data_to_purge.doc_settings then
            UIManager:broadcastEvent(Event:new("DocSettingsItemsChanged", file)) -- for CoverBrowser
            require("readhistory"):fileSettingsPurged(file)
          end
          caller_callback()
        end,
      })
      check_button_settings = CheckButton:new({
        text = gettext(
          "document settings, progress, bookmarks, highlights, notes"
        ),
        checked = has_sidecar_file,
        enabled = has_sidecar_file,
        parent = confirmbox,
      })
      confirmbox:addWidget(check_button_settings)
      check_button_cover = CheckButton:new({
        text = gettext("custom cover image"),
        checked = has_custom_cover_file,
        enabled = has_custom_cover_file,
        parent = confirmbox,
      })
      confirmbox:addWidget(check_button_cover)
      check_button_metadata = CheckButton:new({
        text = gettext("custom book metadata"),
        checked = has_custom_metadata_file,
        enabled = has_custom_metadata_file,
        parent = confirmbox,
      })
      confirmbox:addWidget(check_button_metadata)
      UIManager:show(confirmbox)
    end,
  }
end

function filemanagerutil.genShowFolderButton(
  file,
  caller_callback,
  button_disabled
)
  return {
    text = gettext("Show folder"),
    enabled = not button_disabled,
    callback = function()
      caller_callback()
      local ui = require("apps/filemanager/filemanager").instance
      if ui then
        local pathname = util.splitFilePathName(file)
        ui.file_chooser:changeToPath(pathname, file)
      else
        ui = require("apps/reader/readerui").instance
        ui:onExit()
        ui:showFileManager(file)
      end
    end,
  }
end

function filemanagerutil.genBookInformationButton(
  doc_settings_or_file,
  book_props,
  caller_callback,
  button_disabled
)
  return {
    text = gettext("Book information"),
    enabled = not button_disabled,
    callback = function()
      caller_callback()
      local FileManagerBookInfo =
        require("apps/filemanager/filemanagerbookinfo")
      FileManagerBookInfo:show(
        doc_settings_or_file,
        book_props and FileManagerBookInfo.extendProps(book_props)
      )
    end,
  }
end

function filemanagerutil.genBookCoverButton(
  file,
  book_props,
  caller_callback,
  button_disabled
)
  local has_cover = book_props and book_props.has_cover
  return {
    text = gettext("Book cover"),
    enabled = (not button_disabled and (not book_props or has_cover)) and true
      or false,
    callback = function()
      caller_callback()
      local FileManagerBookInfo =
        require("apps/filemanager/filemanagerbookinfo")
      FileManagerBookInfo:onShowBookCover(file)
    end,
  }
end

function filemanagerutil.genBookDescriptionButton(
  file,
  book_props,
  caller_callback,
  button_disabled
)
  local description = book_props and book_props.description
  return {
    text = gettext("Book description"),
    -- enabled for deleted books if description is kept in CoverBrowser bookinfo cache
    enabled = (not (button_disabled or book_props) or description) and true
      or false,
    callback = function()
      caller_callback()
      local FileManagerBookInfo =
        require("apps/filemanager/filemanagerbookinfo")
      FileManagerBookInfo:onShowBookDescription(description, file)
    end,
  }
end

-- Generate "Execute script" file dialog button
function filemanagerutil.genExecuteScriptButton(file, caller_callback)
  local InfoMessage = require("ui/widget/infomessage")
  return {
    -- @translators This is the script's programming language (e.g., shell or python)
    text = T(gettext("Execute %1 script"), util.getScriptType(file)),
    callback = function()
      caller_callback()
      if util.isMonkeyTest() then
        logger.warn("Script execution is ignored in monkey test mode:", file)
        return
      end
      local script_is_running_msg = InfoMessage:new({
        -- @translators %1 is the script's programming language (e.g., shell or python), %2 is the filename
        text = T(
          gettext("Running %1 script %2…"),
          util.getScriptType(file),
          BD.filename(ffiutil.basename(file))
        ),
      })
      UIManager:show(script_is_running_msg)
      UIManager:scheduleIn(0.5, function()
        local dir = ffiutil.dirname(file)
        if dir:sub(1, 1) ~= "/" then
          dir = "./" .. dir
        end
        local is_android = Device:isAndroid()
        if is_android then
          Device:setIgnoreInput(true)
        end
        -- run by sh on Android, because sdcard has no execute permissions
        local rv = os.execute(
          "cd "
            .. util.shell_escape({ dir })
            .. " && "
            .. (is_android and "sh " or "")
            .. util.shell_escape({ ffiutil.realpath(file) })
        )
        if is_android then
          Device:setIgnoreInput(false)
        end
        UIManager:close(script_is_running_msg)
        if rv == 0 then
          UIManager:show(InfoMessage:new({
            text = gettext("The script exited successfully."),
          }))
        else
          --- @note: Lua 5.1 returns the raw return value from the os's system call. Counteract this madness.
          UIManager:show(InfoMessage:new({
            text = T(
              gettext("The script returned a non-zero status code: %1!"),
              bit.rshift(rv, 8)
            ),
            icon = "notice-warning",
          }))
        end
      end)
    end,
  }
end

function filemanagerutil.showChooseDialog(
  title_header,
  caller_callback,
  current_path,
  default_path,
  file_filter
)
  local is_file = file_filter and true or false
  local path = current_path or default_path
  local dialog
  local buttons = {
    {
      {
        text = is_file and gettext("Choose file") or gettext("Choose folder"),
        callback = function()
          UIManager:close(dialog)
          if path then
            if is_file then
              path = path:match("(.*/)")
            end
            if lfs.attributes(path, "mode") ~= "directory" then
              path = G_named_settings.home_dir()
            end
          end
          local PathChooser = require("ui/widget/pathchooser")
          local path_chooser = PathChooser:new({
            select_directory = not is_file,
            select_file = is_file,
            show_files = is_file,
            file_filter = file_filter,
            path = path,
            onConfirm = function(new_path)
              caller_callback(new_path)
            end,
          })
          UIManager:show(path_chooser)
        end,
      },
    },
  }
  if default_path then
    table.insert(buttons, {
      {
        text = gettext("Use default"),
        enabled = path ~= default_path,
        callback = function()
          UIManager:close(dialog)
          caller_callback(default_path)
        end,
      },
    })
  else
    table.insert(buttons, {
      {
        text = gettext("Clear"),
        enabled = current_path ~= nil,
        callback = function()
          UIManager:close(dialog)
          caller_callback(nil)
        end,
      },
    })
  end
  local title_value = path
      and (is_file and BD.filepath(path) or BD.dirpath(path))
    or gettext("not set")
  local ButtonDialog = require("ui/widget/buttondialog")
  dialog = ButtonDialog:new({
    title = title_header .. "\n\n" .. title_value .. "\n",
    buttons = buttons,
  })
  UIManager:show(dialog)
end

return filemanagerutil
