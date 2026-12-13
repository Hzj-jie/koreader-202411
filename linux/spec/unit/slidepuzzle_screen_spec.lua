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
        settings = require("luasettings"):extend({
          data = {},
        }),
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
        settings = require("luasettings"):extend({
          data = {},
        }),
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

  it("uses positive VerticalSpan heights throughout the layout", function()
    local Size = require("ui/size")
    local VerticalSpan = require("ui/widget/verticalspan")
    local screen
    finally(function()
      if screen then
        screen:stopTicker()
      end
    end)

    screen = SlidePuzzleScreen:new({
      game = Game:new(3),
      plugin = {
        path = "plugins/slidepuzzle.koplugin",
        getStats = function()
          return {}
        end,
        settings = require("luasettings"):extend({
          data = {},
        }),
      },
    })

    local span_count = 0
    for _, child in ipairs(screen.layout) do
      if child.getSize == VerticalSpan.getSize then
        span_count = span_count + 1
        assert.is_true(child:getSize().h > 0)
        assert.are.equal(Size.span.vertical_default, child:getSize().h)
      end
    end
    assert.are.equal(6, span_count)
  end)
end)
