describe("Checkers main plugin module", function()
  local Checkers, UIManager

  setup(function()
    require("commonrequire")
    Checkers = require("plugins/checkers.koplugin/main")
    UIManager = require("ui/uimanager")
  end)

  it("should initialize Checkers plugin instance", function()
    local plugin = Checkers:new({
      ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      },
      path = "plugins/checkers.koplugin",
    })

    assert.is_table(plugin)
  end)

  describe("Menu & Dispatcher Integration", function()
    it("should populate main menu items", function()
      local plugin = Checkers:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
        path = "plugins/checkers.koplugin",
      })
      local menu_items = {}
      plugin:addToMainMenu(menu_items)
      assert.is_table(menu_items.checkers)
    end)

    it("should start a game when onCheckersStart is triggered", function()
      local plugin = Checkers:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
        path = "plugins/checkers.koplugin",
      })
      finally(function()
        UIManager:closeIfShown(plugin)
      end)
      assert.is_true(plugin:onCheckersStart())
      assert.is_table(plugin.game)
      assert.is_table(plugin.board)
      assert.is_true(UIManager:isWindowWidget(plugin))
    end)
  end)
end)
