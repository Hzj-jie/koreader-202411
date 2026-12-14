local InputDialog = require("ui/widget/inputdialog")
local Schema = require("schema")
local UIManager = require("ui/uimanager")
local gettext = require("gettext")
local http = require("socket.http")
local json = require("rapidjson")
local logger = require("logger")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")

-- readwise exporter
local FlomoExporter = require("plugins/exporter.koplugin/base"):new({
  name = "flomo",
  is_remote = true,
})

local RESPONSE_SCHEMA = Schema.record({
  code = Schema.opt(Schema.int()),
  message = Schema.opt(Schema.str()),
}, { allow_unknown = true })

local function makeRequest(method, request_body, api)
  local sink = {}
  local request_body_json = json.encode(request_body)
  local source = ltn12.source.string(request_body_json)
  socketutil:set_timeout(
    socketutil.LARGE_BLOCK_TIMEOUT,
    socketutil.LARGE_TOTAL_TIMEOUT
  )
  local request = {
    url = api,
    method = method,
    sink = ltn12.sink.table(sink),
    source = source,
    headers = {
      ["Content-Type"] = "application/json",
      ["Content-Length"] = #request_body_json,
    },
  }
  local code, headers, status = socket.skip(1, http.request(request))
  socketutil:reset_timeout()

  if code ~= 200 then
    logger.warn(
      "Flomo: HTTP response code <> 200. Response status:",
      status or code or "network unreachable"
    )
    logger.dbg("Response headers:", headers)
    return nil, status
  end

  return Schema.decodeJson(table.concat(sink), RESPONSE_SCHEMA)
end

function FlomoExporter:isReadyToExport()
  if self.settings.api then
    return true
  end
  return false
end

function FlomoExporter:getMenuTable()
  return {
    -- @translators Flomo is a note taking app. The name probably doesn't need to be translated.
    text = gettext("Flomo"),
    checked_func = function()
      return self:isEnabled()
    end,
    sub_item_table = {
      {
        text = gettext("Set Flomo API URL"),
        keep_menu_open = true,
        callback = function()
          local auth_dialog
          auth_dialog = InputDialog:new({
            title = gettext("Set API URL for Flomo"),
            input = self.settings.api,
            buttons = {
              {
                {
                  text = gettext("Cancel"),
                  id = "close",
                  callback = function()
                    UIManager:close(auth_dialog)
                  end,
                },
                {
                  text = gettext("Set API URL"),
                  callback = function()
                    self.settings.api = auth_dialog:getInputText()
                    self:saveSettings()
                    UIManager:close(auth_dialog)
                  end,
                },
              },
            },
          })
          UIManager:show(auth_dialog)
        end,
      },
      {
        text = gettext("Export to Flomo"),
        checked_func = function()
          return self:isEnabled()
        end,
        callback = function()
          self:toggleEnabled()
        end,
      },
    },
  }
end

function FlomoExporter:createHighlights(booknotes)
  local number = 0
  local error_number = 0
  for _, chapter in ipairs(booknotes) do
    for _, clipping in ipairs(chapter) do
      local highlight = clipping.text .. "\n\n"
      if clipping.note then
        highlight = highlight .. clipping.note .. "\n\n"
      end
      highlight = highlight
        .. booknotes.title
        .. " (page: "
        .. clipping.page
        .. "）\n\n #"
        .. booknotes.title
        .. " #koreader"
      local result, err =
        makeRequest("POST", { content = highlight }, self.settings.api)
      if not result then
        logger.warn("error creating highlights", err)
        error_number = error_number + 1
      end
      number = number + 1
    end
  end
  local success_number = number - error_number
  logger.dbg(
    "createHighlights success number: "
      .. success_number
      .. " createHighlights error number: "
      .. error_number
  )
  return error_number == 0
end

function FlomoExporter:export(t)
  if not self:isReadyToExport() then
    return false
  end

  for _, booknotes in ipairs(t) do
    local ok = self:createHighlights(booknotes)
    if not ok then
      return false
    end
  end
  return true
end

return FlomoExporter
