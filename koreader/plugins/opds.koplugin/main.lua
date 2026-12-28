local Device = require("device")
if not Device:hasNetwork() then
  return { disabled = true }
end

local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local gettext = require("gettext")

local OPDS = WidgetContainer:extend({
  name = "opds",
  is_doc_only = false,
})

function OPDS:onDispatcherRegisterActions()
  Dispatcher:registerAction("opds_show_catalog", {
    category = "none",
    event = "ShowOPDSCatalog",
    title = gettext("OPDS Catalog"),
    filemanager = true,
  })
end

function OPDS:init()
  self:onDispatcherRegisterActions()
  self.ui.menu:registerToMainMenu(self)
end

function OPDS:showCatalog()
  local OPDSCatalog = require("plugins/opds.koplugin/opdscatalog")
  local filemanagerRefresh = function()
    self.ui:onRefresh()
  end
  function OPDSCatalog:onExit()
    UIManager:close(self)
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then
      filemanagerRefresh()
    else
      FileManager:showFiles(G_reader_settings:readStr("download_dir"))
    end
  end
  OPDSCatalog:showCatalog()
end

function OPDS:onShowOPDSCatalog()
  self:showCatalog()
  return true
end

function OPDS:addToMainMenu(menu_items)
  if not self.ui.view then
    menu_items.opds = {
      text = gettext("OPDS catalog"),
      close_menu = true,
      callback = function()
        self:showCatalog()
      end,
    }
  end
end

return OPDS
