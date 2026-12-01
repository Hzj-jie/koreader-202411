describe("SlidePuzzleScreen module", function()
  local SlidePuzzleScreen, Game

  setup(function()
    require("commonrequire")
    SlidePuzzleScreen =
      require("plugins/slidepuzzle.koplugin/slidepuzzle_screen")
    Game = require("plugins/slidepuzzle.koplugin/slidepuzzle_game")
  end)

  it("should initialize SlidePuzzleScreen", function()
    local game = Game:new(3)
    local screen = SlidePuzzleScreen:new({
      game = game,
      plugin = {
        path = "plugins/slidepuzzle.koplugin",
        getStats = function()
          return {}
        end,
        settings = {
          read = function()
            return {}
          end,
        },
      },
    })
    assert.is_table(screen)
  end)

  it("should handle onClose cleanup", function()
    local UIManager = require("ui/uimanager")
    local set_dirty_stub = stub(UIManager, "setDirty")
    finally(function()
      set_dirty_stub:revert()
    end)

    local game = Game:new(3)
    local screen = SlidePuzzleScreen:new({
      game = game,
      plugin = {
        path = "plugins/slidepuzzle.koplugin",
        saveCurrentState = function() end,
        onScreenClosed = function() end,
        getStats = function()
          return {}
        end,
        settings = {
          read = function()
            return {}
          end,
        },
      },
    })
    local save_spy = spy.on(screen.plugin, "saveCurrentState")
    local closed_spy = spy.on(screen.plugin, "onScreenClosed")
    screen:startTicker()
    assert.is_true(screen.tick_scheduled)

    screen:onClose()

    assert.is_false(screen.tick_scheduled)
    assert
      .stub(save_spy)
      .was_called_with(match.ref(screen.plugin), match.ref(game))
    assert.stub(closed_spy).was_called_with(match.ref(screen.plugin))
    assert.stub(set_dirty_stub).was_called_with(UIManager, nil, "full")
  end)
end)
