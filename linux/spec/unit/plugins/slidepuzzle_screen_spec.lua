describe("SlidePuzzle Screen module", function()
  local Screen, Plugin, Game, Settings, UIManager, Blitbuffer

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    UIManager = require("ui/uimanager")
    Plugin = require("plugins/slidepuzzle.koplugin/main")
    Screen = require("plugins/slidepuzzle.koplugin/slidepuzzle_screen")
    Game = require("plugins/slidepuzzle.koplugin/slidepuzzle_game")
    Settings = require("plugins/slidepuzzle.koplugin/slidepuzzle_settings")
    Blitbuffer = require("ffi/blitbuffer")
  end)

  local function create_mock_plugin(game)
    local cur_game = game
    return {
      settings = {
        read = function()
          return nil
        end,
        readTable = function()
          return {}
        end,
        readTableRef = function()
          return {}
        end,
      },
      getStats = function(self, size)
        return { best_moves = 10, best_time = 30, plays = 2 }
      end,
      startNewGame = function(self, size)
        cur_game = Game:new(size or 3)
      end,
      getCurrentGame = function()
        return cur_game
      end,
      setActiveSize = function(self, size)
        cur_game = Game:new(size)
      end,
      recordResult = function() end,
      saveCurrentState = function() end,
      onScreenClosed = function() end,
    }
  end

  it("should initialize SlidePuzzle screen widget", function()
    local game = Game:new(3)
    local screen = Screen:new({
      plugin = create_mock_plugin(game),
      game = game,
    })

    assert.is_table(screen)
    assert.is_table(screen.board_widget)
    assert.is_table(screen.header_text)
    assert.is_table(screen.best_text)
    assert.is_table(screen.message_text)

    screen:stopTicker()
  end)

  it("should update header, timer tick, best label, and messages", function()
    local game = Game:new(3)
    local mock_plugin = create_mock_plugin(game)
    local screen = Screen:new({
      plugin = mock_plugin,
      game = game,
    })

    screen:updateHeader()
    screen:updateBestLabel()
    screen:updateMessage("Custom message")
    assert.are.equal(screen.message_text.text, "Custom message")

    -- Test tick
    screen:_onTick()

    screen:stopTicker()
  end)

  it(
    "should handle user tap/swipe, moves, new game, and size switches",
    function()
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      UIManager.show = function() end
      UIManager.close = function() end

      local game = Game:new(3)
      local mock_plugin = create_mock_plugin(game)
      local screen = Screen:new({
        plugin = mock_plugin,
        game = game,
      })

      -- Tap tiles
      screen:performTap(1, 1)
      screen:performTap(3, 3)

      -- Swipes
      screen:performSwipe("up")
      screen:performSwipe("down")
      screen:performSwipe("left")
      screen:performSwipe("right")

      -- Size Dialog and Switch
      screen:showSizeDialog()
      screen:switchSize(4)
      assert.are.equal(screen.game:getSize(), 4)

      -- Stats
      screen:showStats()

      -- New game
      screen:startNewGame()

      -- Paint to Blitbuffer
      local bb = Blitbuffer.new(600, 800)
      screen:paintTo(bb, 0, 0)
      bb:free()

      -- Close
      screen:onClose()

      UIManager.show = orig_show
      UIManager.close = orig_close
    end
  )

  it(
    "should close screen widget through UIManager on onExit without recursion",
    function()
      local game = Game:new(3)
      local screen = Screen:new({
        plugin = create_mock_plugin(game),
        game = game,
      })
      UIManager:show(screen)
      assert.is_true(UIManager:isWindowWidget(screen))

      screen:onExit()
      assert.is_false(UIManager:isWindowWidget(screen))
    end
  )

  it(
    "aligns monospace columns in showStats() using full-width CJK charwidth",
    function()
      local I18n = require("plugins/slidepuzzle.koplugin/slidepuzzle_i18n")
      local Utf8Proc = require("ffi/utf8proc")
      local orig_choice = I18n.getChoice()
      local shown = {}
      local orig_show = UIManager.show
      local screen
      UIManager.show = function(self, widget, ...)
        table.insert(shown, widget)
        return orig_show(self, widget, ...)
      end
      finally(function()
        if screen then
          screen:stopTicker()
        end
        I18n.setActive(orig_choice)
        UIManager.show = orig_show
        for _, w in ipairs(shown) do
          UIManager:closeIfShown(w)
        end
      end)

      I18n.setActive("zh_cn")
      local game = Game:new(3)
      screen = Screen:new({
        plugin = create_mock_plugin(game),
        game = game,
      })

      screen:showStats()
      local msg = shown[#shown]
      assert.is_table(msg)
      local lines = {}
      for line in msg.text:gmatch("[^\n]+") do
        table.insert(lines, line)
      end
      local header, rule, row1 = lines[2], lines[3], lines[4]
      assert.are.equal(Utf8Proc.charwidth(header), #rule)
      assert.are.equal(#rule, Utf8Proc.charwidth(row1))
      assert.is_true(Utf8Proc.charwidth(header) < #header)
    end
  )
end)
