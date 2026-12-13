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
    if type(screen.onClose) == "function" then
      screen:onClose()
    end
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
        settings = {
          read = function()
            return {}
          end,
        },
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
