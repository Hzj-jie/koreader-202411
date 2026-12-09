describe("SlidePuzzle main plugin module", function()
  local SlidePuzzle, Game

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    SlidePuzzle = require("plugins/slidepuzzle.koplugin/main")
    Game = require("plugins/slidepuzzle.koplugin/slidepuzzle_game")
  end)

  it("should initialize SlidePuzzle plugin instance", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local plugin = SlidePuzzle:new({
      ui = mock_ui,
    })

    assert.is_table(plugin)
    assert.is_number(plugin.active_size)
    assert.is_table(plugin.states)
    assert.is_table(plugin.stats)
  end)

  it(
    "should manage game instances, active size, and persistence state",
    function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local plugin = SlidePuzzle:new({
        ui = mock_ui,
      })

      plugin:setActiveSize(4)
      assert.are.equal(4, plugin.active_size)

      local game = plugin:getCurrentGame()
      assert.is_table(game)
      assert.are.equal(4, game:getSize())

      local save_spy = spy.on(plugin.settings, "save")
      finally(function()
        save_spy:revert()
      end)
      plugin:saveCurrentState(game)
      assert.is_table(plugin.states["4"])
      assert
        .spy(save_spy)
        .was_not_called_with(plugin.settings, "states", match._)
      assert
        .spy(save_spy)
        .was_not_called_with(plugin.settings, "stats", match._)
      local persisted = require("luasettings"):open(plugin.settings_file)
      assert.is_table(persisted:readTable("states")["4"])

      plugin:startNewGame(3)
      assert.are.equal(3, plugin.active_size)
    end
  )

  it(
    "should not return an already-solved cached puzzle from getCurrentGame",
    function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local plugin = SlidePuzzle:new({
        ui = mock_ui,
      })

      local game = plugin:getCurrentGame()
      assert.is_false(game:isWon())

      -- Mark current cached game as won/solved
      game:resetToSolved()
      assert.is_true(game:isWon())

      -- getCurrentGame should never hand out a puzzle that is already solved
      local next_game = plugin:getCurrentGame()
      assert.is_false(next_game:isWon())
    end
  )

  it("should record game results and compute stats", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local plugin = SlidePuzzle:new({
      ui = mock_ui,
    })

    local game = Game:new(3)
    game.elapsed = 45
    game.moves = 12

    plugin:recordResult(game)
    local stats = plugin:getStats(3)
    assert.is_table(stats)
    assert.are.equal(45, stats.best_time)
    assert.are.equal(12, stats.best_moves)
    assert.are.equal(1, stats.plays)
  end)

  it("should build main menu item structure", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local plugin = SlidePuzzle:new({
      ui = mock_ui,
    })

    local menu_items = {}
    plugin:addToMainMenu(menu_items)
    assert.is_table(menu_items.slidepuzzle)
    assert.is_function(menu_items.slidepuzzle.text_func)
    assert.is_function(menu_items.slidepuzzle.sub_item_table_func)

    local sub_items = menu_items.slidepuzzle.sub_item_table_func()
    assert.is_table(sub_items)
    assert.are.equal(2, #sub_items)
  end)

  it("does not emit FixMe Unknown widget before show", function()
    local UIManager = require("ui/uimanager")
    local plugin = SlidePuzzle:new({
      ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      },
    })
    local logger = require("logger")
    local orig_warn = logger.warn
    local unknown_warnings = {}
    logger.warn = function(...)
      local msg = table.concat({ ... }, " ")
      if msg:find("FixMe: Unknown widget", 1, true) then
        table.insert(unknown_warnings, msg)
      end
    end
    finally(function()
      logger.warn = orig_warn
      if plugin.screen then
        UIManager:close(plugin.screen)
      end
      UIManager:quit()
    end)

    plugin:showGame()
    assert.is_table(plugin.screen)
    assert.are.same({}, unknown_warnings)
  end)

  it(
    "validates and repairs corrupted slidepuzzle settings via LuaSettings.checkSchema",
    function()
      local DataStorage = require("datastorage")
      local util = require("util")
      local settings_path = DataStorage:getSettingsDir() .. "/slidepuzzle.lua"
      os.remove(settings_path)
      finally(function()
        os.remove(settings_path)
      end)

      util.writeToFile(
        [[return {
  ["active_size"] = 0/0,
  ["states"] = "bad",
  ["stats"] = 123,
  ["language"] = 99,
  ["font_size"] = 24,
  ["extra_key"] = "keep",
}
]],
        settings_path
      )

      local plugin = SlidePuzzle:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
      })

      assert.are.equal(Game.getMinSize(), plugin.active_size)
      assert.are.same({}, plugin.states)
      assert.are.same({}, plugin.stats)
      assert.are.equal("default", plugin.settings:read("language"))
      assert.are.equal(24, plugin.settings:read("font_size"))
      assert.are.equal("keep", plugin.settings:read("extra_key"))

      util.writeToFile(
        [[return {
  ["active_size"] = 999,
}
]],
        settings_path
      )
      local plugin2 = SlidePuzzle:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
      })
      assert.are.equal(Game.getMinSize(), plugin2.active_size)
    end
  )

  it("returns disabled table when Device:isTouchDevice() is false", function()
    local Device = require("device")
    local orig_is_touch = Device.isTouchDevice
    local orig_loaded = package.loaded["plugins/slidepuzzle.koplugin/main"]
    finally(function()
      Device.isTouchDevice = orig_is_touch
      package.loaded["plugins/slidepuzzle.koplugin/main"] = orig_loaded
    end)

    Device.isTouchDevice = function()
      return false
    end
    package.loaded["plugins/slidepuzzle.koplugin/main"] = nil
    local mod = require("plugins/slidepuzzle.koplugin/main")
    assert.are.same({ disabled = true }, mod)
  end)
end)
