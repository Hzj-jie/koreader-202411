--[[--
This module is responsible for converting files.
]]

local logger = require("logger")

local FileConverter = {}

--- Converts a markdown fragment to a full HTML document.
---- @string markdown the markdown fragment
---- @string title an optional title for the HTML document
---- @treturn string an HTML document
function FileConverter:mdToHtml(markdown, title, stylesheet)
  local MD = require("apps/filemanager/lib/md")
  stylesheet = stylesheet
      and string.format("<style>\n%s\n</style>\n", stylesheet)
    or ""
  local md_options = {
    prependHead = "<!DOCTYPE html>\n<html>\n<head>\n",
    insertHead = string.format(
      "<title>%s</title>\n%s</head>\n<body>\n",
      title,
      stylesheet
    ),
    appendTail = "\n</body>\n</html>",
  }
  local html, err = MD(markdown, md_options)
  if err then
    logger.warn("FileManagerConverter: could not generate HTML", err)
  end
  return html
end

return FileConverter
