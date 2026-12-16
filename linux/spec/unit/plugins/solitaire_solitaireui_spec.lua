describe("SolitaireUI plugin module", function()
  local SolitaireUI
  local Blitbuffer
  local UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    SolitaireUI = require("plugins/solitaire.koplugin/solitaireui")
    Blitbuffer = require("ffi/blitbuffer")
    UIManager = require("ui/uimanager")
  end)

  local function createTestInst(save_suffix, opts)
    opts = opts or {}
    local tmp_settings = os.tmpname()
    local tmp_save = tmp_settings .. (save_suffix or "_save")
    local tmp_stats = tmp_settings .. "_stats"
    local orig_show = UIManager.show
    local orig_schedule = UIManager.scheduleIn
    local orig_close = UIManager.close
    local bb
    if opts.stub_show then
      UIManager.show = type(opts.stub_show) == "function" and opts.stub_show
        or function() end
    end
    local inst = SolitaireUI:new()
    inst.settings_path = tmp_settings
    inst.save_path = tmp_save
    inst.stats.stats_path = tmp_stats
    inst.stats:load()
    return inst,
      function()
        if opts.close_on_cleanup then
          inst:onClose()
        end
        if bb then
          bb:free()
        end
        UIManager.show = orig_show
        UIManager.scheduleIn = orig_schedule
        UIManager.close = orig_close
        os.remove(tmp_settings)
        os.remove(tmp_save)
        os.remove(tmp_stats)
      end,
      function(w, h)
        bb = Blitbuffer.new(
          w or inst.screen_width or 600,
          h or inst.screen_height or 800
        )
        return bb
      end
  end

  local function hasPaintedPixels(bb)
    for y = 0, bb.h - 1, 10 do
      for x = 0, bb.w - 1, 10 do
        if bb:getPixel(x, y) ~= Blitbuffer.COLOR_WHITE then
          return true
        end
      end
    end
    return false
  end

  it("should instantiate SolitaireUI container", function()
    local inst, cleanup = createTestInst()
    finally(cleanup)
    assert.is_table(inst)
    assert.is_table(inst.game)
    assert.is_table(inst.stats)
  end)

  it("should load and save draw mode settings", function()
    local inst, cleanup = createTestInst()
    finally(cleanup)

    inst.draw_mode_pref = 3
    inst:saveSettings()

    inst:loadSettings()
    assert.are.equal(3, inst.draw_mode_pref)
  end)

  it("should save, load, and delete game state", function()
    local util = require("util")
    local inst, cleanup = createTestInst()
    finally(cleanup)

    inst:saveGame()
    assert.is_true(util.fileExists(inst.save_path))
    local loaded = inst:loadGame()
    assert.is_true(loaded)

    inst:deleteSave()
    assert.is_false(util.fileExists(inst.save_path))
  end)

  it("should handle new game and undo move operations", function()
    local shown_widgets = {}
    local inst, cleanup = createTestInst("_save", {
      stub_show = function(_self, w)
        table.insert(shown_widgets, w)
      end,
    })
    finally(cleanup)

    inst:newGame()
    assert.is_table(inst.game)
    assert.are.equal(0, inst.game.moves)

    -- No move yet -> undo shows info message
    inst:undoMove()
    assert.are.equal(1, #shown_widgets)

    -- Make a stock draw move and verify undo reverts it
    inst.game.stock = { { rank = 7, suit = 2, face_up = false } }
    inst.game.waste = {}
    assert.is_true(inst.game:drawFromStock())
    assert.are.equal(0, #inst.game.stock)
    assert.are.equal(1, #inst.game.waste)

    inst:undoMove()
    assert.are.equal(1, #inst.game.stock)
    assert.are.equal(0, #inst.game.waste)
  end)

  it("should render UI and all card types onto Blitbuffer", function()
    local inst, cleanup, alloc_bb = createTestInst()
    finally(cleanup)

    local bb = alloc_bb()
    bb:fill(Blitbuffer.COLOR_WHITE)
    inst:paintTo(bb, 0, 0)

    -- Test individual drawing helpers
    inst:drawCard(
      bb,
      10,
      10,
      { rank = 1, suit = 1, face_up = true },
      true,
      true,
      false
    )
    inst:drawCard(
      bb,
      10,
      50,
      { rank = 12, suit = 2, face_up = true },
      false,
      false,
      true
    )
    inst:drawCard(
      bb,
      10,
      90,
      { rank = 5, suit = 3, face_up = false },
      false,
      false,
      false
    )
    inst:drawEmptySlot(bb, 10, 130, "K")
    inst:drawCardBackPattern(bb, 10, 170)

    assert.is_true(hasPaintedPixels(bb))
    assert.is_true(#inst.touch_zones > 0)
  end)

  it(
    "should render UI with Draw-3 waste fanning and empty tableau/foundation hints",
    function()
      local inst, cleanup, alloc_bb = createTestInst()
      finally(cleanup)

      inst.game.draw_mode = 3
      inst.game.waste = {
        { rank = 2, suit = 1, face_up = true },
        { rank = 3, suit = 2, face_up = true },
        { rank = 4, suit = 3, face_up = true },
      }
      inst.selected_source = { type = "waste" }
      inst.hint_highlight = {
        type = "waste_to_tableau",
        to = 2,
        card_idx = 1,
      }

      -- Set up tableau column 1 with cards, column 2 empty
      inst.game.tableau[1] = {
        { rank = 10, suit = 1, face_up = false },
        { rank = 9, suit = 2, face_up = true },
      }
      inst.game.tableau[2] = {}

      -- Set foundation 1 with card, foundation 2 empty
      inst.game.foundations[1] = {
        { rank = 1, suit = 1, face_up = true },
      }
      inst.game.foundations[2] = {}

      local bb = alloc_bb()
      bb:fill(Blitbuffer.COLOR_WHITE)
      inst:paintTo(bb, 0, 0)
      local zone_types = {}
      for _, z in ipairs(inst.touch_zones) do
        zone_types[z.type] = true
      end
      assert.is_true(zone_types.waste)
      assert.is_true(zone_types.tableau)
      assert.is_true(zone_types.foundation)

      -- Now test with empty waste
      inst.game.waste = {}
      inst.hint_highlight = {
        type = "tableau_to_tableau",
        from = 1,
        to = 2,
        card_idx = 2,
      }
      inst.selected_source = { type = "tableau", index = 1, card_pos = 2 }
      inst:paintTo(bb, 0, 0)

      assert.is_true(hasPaintedPixels(bb))
    end
  )

  it("should handle user taps and gestures across all zones", function()
    local inst, cleanup, alloc_bb = createTestInst("_save", { stub_show = true })
    finally(cleanup)

    local bb = alloc_bb()
    inst:paintTo(bb, 0, 0)
    local zones = inst.touch_zones
    assert.is_true(#zones > 0)

    -- Tap empty or outside
    assert.is_true(inst:onTap(nil, { pos = { x = 0, y = 0 } }))

    -- Exercise all painted touch zones
    local handled = 0
    for _, zone in ipairs(zones) do
      local mid_x = zone.x + math.floor(zone.w / 2)
      local mid_y = zone.y + math.floor(zone.h / 2)
      assert.is_true(inst:onTap(nil, { pos = { x = mid_x, y = mid_y } }))
      assert.is_true(inst:onHold(nil, { pos = { x = mid_x, y = mid_y } }))
      handled = handled + 1
    end
    assert.is_true(handled > 0)
  end)

  it("should handle drawing from stock and waste selection", function()
    local inst, cleanup, alloc_bb = createTestInst("_save", { stub_show = true })
    finally(cleanup)

    local bb = alloc_bb()

    -- 1. Tap stock to draw
    inst.game.stock = { { rank = 5, suit = 1, face_up = false } }
    inst.game.waste = {}
    inst:paintTo(bb, 0, 0)
    local stock_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "stock" then
        stock_zone = z
        break
      end
    end
    assert.is_not_nil(stock_zone)
    inst:onTap(nil, { pos = { x = stock_zone.x + 5, y = stock_zone.y + 5 } })
    assert.are.equal(1, #inst.game.waste)

    -- 2. Tap waste to select
    inst:paintTo(bb, 0, 0)
    local waste_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "waste" then
        waste_zone = z
        break
      end
    end
    assert.is_not_nil(waste_zone)
    inst:onTap(nil, { pos = { x = waste_zone.x + 5, y = waste_zone.y + 5 } })
    assert.is_table(inst.selected_source)
    assert.are.equal("waste", inst.selected_source.type)

    -- Tap waste again to deselect
    inst:onTap(nil, { pos = { x = waste_zone.x + 5, y = waste_zone.y + 5 } })
    assert.is_nil(inst.selected_source)
  end)

  it(
    "should handle waste to foundation and tableau to foundation moves",
    function()
      local inst, cleanup, alloc_bb =
        createTestInst("_save", { stub_show = true })
      finally(cleanup)

      local bb = alloc_bb()

      -- Waste to Foundation
      inst.game.waste = { { rank = 1, suit = 1, face_up = true } } -- Ace of Hearts
      inst.game.foundations[1] = {}
      inst:paintTo(bb, 0, 0)
      local waste_zone = nil
      for _, z in ipairs(inst.touch_zones) do
        if z.type == "waste" then
          waste_zone = z
          break
        end
      end
      local f1_zone = nil
      for _, z in ipairs(inst.touch_zones) do
        if z.type == "foundation" and z.index == 1 then
          f1_zone = z
          break
        end
      end

      inst:onTap(nil, { pos = { x = waste_zone.x + 5, y = waste_zone.y + 5 } })
      inst:paintTo(bb, 0, 0)
      inst:onTap(nil, { pos = { x = f1_zone.x + 5, y = f1_zone.y + 5 } })
      assert.are.equal(1, #inst.game.foundations[1])
      assert.are.equal(0, #inst.game.waste)

      -- Tableau to Foundation
      inst.game.tableau[1] = { { rank = 2, suit = 1, face_up = true } } -- 2 of Hearts
      inst:paintTo(bb, 0, 0)
      local t1_zone = nil
      for _, z in ipairs(inst.touch_zones) do
        if z.type == "tableau" and z.index == 1 then
          t1_zone = z
          break
        end
      end
      for _, z in ipairs(inst.touch_zones) do
        if z.type == "foundation" and z.index == 1 then
          f1_zone = z
          break
        end
      end

      inst:onTap(nil, { pos = { x = t1_zone.x + 5, y = t1_zone.y + 5 } })
      assert.is_table(inst.selected_source)
      assert.are.equal("tableau", inst.selected_source.type)
      inst:paintTo(bb, 0, 0)
      inst:onTap(nil, { pos = { x = f1_zone.x + 5, y = f1_zone.y + 5 } })
      assert.are.equal(2, #inst.game.foundations[1])
    end
  )

  it("should handle waste to tableau and tableau to tableau moves", function()
    local inst, cleanup, alloc_bb = createTestInst("_save", { stub_show = true })
    finally(cleanup)

    local bb = alloc_bb()

    -- Waste to Tableau
    inst.game.waste = { { rank = 8, suit = 4, face_up = true } } -- Black 8 (Spades)
    inst.game.tableau[2] = { { rank = 9, suit = 2, face_up = true } } -- Red 9 (Diamonds)
    inst:paintTo(bb, 0, 0)
    local waste_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "waste" then
        waste_zone = z
        break
      end
    end
    local t2_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "tableau" and z.index == 2 then
        t2_zone = z
        break
      end
    end

    inst:onTap(nil, { pos = { x = waste_zone.x + 5, y = waste_zone.y + 5 } })
    inst:paintTo(bb, 0, 0)
    inst:onTap(nil, { pos = { x = t2_zone.x + 5, y = t2_zone.y + 5 } })
    assert.are.equal(2, #inst.game.tableau[2])

    -- Tableau to Tableau
    inst.game.tableau[3] = { { rank = 10, suit = 4, face_up = true } } -- Black 10 (Spades)
    inst:paintTo(bb, 0, 0)
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "tableau" and z.index == 2 and z.card_pos == 1 then
        t2_zone = z
        break
      end
    end
    local t3_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "tableau" and z.index == 3 then
        t3_zone = z
        break
      end
    end

    inst:onTap(nil, { pos = { x = t2_zone.x + 5, y = t2_zone.y + 5 } })
    inst:paintTo(bb, 0, 0)
    inst:onTap(nil, { pos = { x = t3_zone.x + 5, y = t3_zone.y + 5 } })
    assert.are.equal(3, #inst.game.tableau[3])

    -- Foundation to Tableau
    inst.game.foundations[1] = {
      { rank = 1, suit = 1, face_up = true },
      { rank = 2, suit = 1, face_up = true },
    } -- Hearts (Red)
    inst.game.tableau[4] = { { rank = 3, suit = 4, face_up = true } } -- Spades 3 (Black)
    inst:paintTo(bb, 0, 0)
    local t4_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "tableau" and z.index == 4 then
        t4_zone = z
        break
      end
    end
    inst.selected_source = { type = "foundation", index = 1 }
    inst:onTap(nil, { pos = { x = t4_zone.x + 5, y = t4_zone.y + 5 } })
    assert.are.equal(2, #inst.game.tableau[4])
  end)

  it("should handle hold gestures on waste and tableau", function()
    local inst, cleanup, alloc_bb = createTestInst("_save", { stub_show = true })
    finally(cleanup)

    local bb = alloc_bb()

    inst.game.waste = { { rank = 1, suit = 2, face_up = true } } -- Ace of Diamonds
    inst.game.foundations[1] = { { rank = 1, suit = 1, face_up = true } } -- Hearts 1
    inst.game.foundations[2] = {}
    inst:paintTo(bb, 0, 0)
    local waste_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "waste" then
        waste_zone = z
        break
      end
    end
    inst:onHold(nil, { pos = { x = waste_zone.x + 5, y = waste_zone.y + 5 } })
    assert.are.equal(1, #inst.game.foundations[2])

    inst.game.tableau[5] = { { rank = 1, suit = 3, face_up = true } } -- Ace of Clubs
    inst.game.foundations[3] = {}
    inst:paintTo(bb, 0, 0)
    local t5_zone = nil
    for _, z in ipairs(inst.touch_zones) do
      if z.type == "tableau" and z.index == 5 then
        t5_zone = z
        break
      end
    end
    inst:onHold(nil, { pos = { x = t5_zone.x + 5, y = t5_zone.y + 5 } })
    assert.are.equal(1, #inst.game.foundations[3])
  end)

  it(
    "should handle gameplay actions: hint, autoMove, toggleDrawMode, dialogs, win",
    function()
      local shown_widgets = {}
      local inst, cleanup = createTestInst("_save", {
        stub_show = function(_self, widget)
          table.insert(shown_widgets, widget)
        end,
        close_on_cleanup = true,
      })
      finally(cleanup)
      UIManager.close = function() end
      UIManager.scheduleIn = function(_self, _delay, fn)
        fn()
      end

      -- Test newGame recording loss when game was active
      local prev_losses = inst.stats.games_lost or 0
      inst.game_started = true
      inst.game.moves = 5
      inst:newGame()
      assert.are.equal(prev_losses + 1, inst.stats.games_lost)
      assert.is_false(inst.game_started)

      -- Test showHint when hint available vs not (scheduleIn executes immediately, clearing hint_highlight)
      inst.game.tableau[1] = { { rank = 2, suit = 1, face_up = true } }
      inst.game.foundations[1] = { { rank = 1, suit = 1, face_up = true } }
      local seen_hint_during_refresh
      local orig_refresh = inst.refreshUI
      inst.refreshUI = function(self_arg, mode)
        if self_arg.hint_highlight then
          seen_hint_during_refresh = self_arg.hint_highlight
        end
        return orig_refresh(self_arg, mode)
      end
      inst:showHint()
      assert.is_table(seen_hint_during_refresh)
      assert.is_nil(inst.hint_highlight)

      inst.game.tableau = { {}, {}, {}, {}, {}, {}, {} }
      inst.game.stock = {}
      inst.game.waste = {}
      inst.game.foundations = { {}, {}, {}, {} }
      local before_empty_hint = #shown_widgets
      inst:showHint()
      assert.are.equal(before_empty_hint + 1, #shown_widgets)

      -- Test autoMove with no moves vs with Ace available
      inst:autoMove()
      assert.are.equal(before_empty_hint + 2, #shown_widgets)

      inst.game.tableau[1] = { { rank = 1, suit = 1, face_up = true } }
      inst:autoMove()
      assert.are.equal(1, #inst.game.foundations[1])
      assert.are.equal(0, #inst.game.tableau[1])

      local FFIUtil = require("ffi/util")
      local gettext = require("gettext")

      assert.are.equal(1, inst.draw_mode_pref)
      assert.are.equal(gettext("D1"), inst[1][1][3].buttons[1][5].text)
      assert.are.equal(
        FFIUtil.template(
          gettext("Moves: %1  |  Score: %2  |  Time: %3"),
          inst.game.moves,
          inst.game.score,
          inst.game:formatTime()
        ),
        inst[1][1][1][1][1].text
      )
      inst:toggleDrawMode()
      assert.are.equal(3, inst.draw_mode_pref)
      assert.are.equal(
        string.format(gettext("Switched to %s mode"), gettext("Draw 3")),
        shown_widgets[#shown_widgets].text
      )
      assert.are.equal(gettext("D3"), inst[1][1][3].buttons[1][5].text)
      inst:toggleDrawMode()
      assert.are.equal(1, inst.draw_mode_pref)
      assert.are.equal(
        string.format(gettext("Switched to %s mode"), gettext("Draw 1")),
        shown_widgets[#shown_widgets].text
      )

      local before_dialogs = #shown_widgets
      inst:showStats()
      inst:showLeaderboard()
      assert.are.equal(before_dialogs + 2, #shown_widgets)

      -- Test win message with new bests
      inst.stats.best_score = 0
      inst.stats.best_time = 10
      inst.stats.fewest_moves = 10
      inst.game.score = 500
      inst.game.moves = 10
      inst.game.getElapsedTime = function()
        return 10
      end
      local prev_wins = inst.stats.games_won or 0
      inst:showWinMessage()
      assert.are.equal(prev_wins + 1, inst.stats.games_won)
      local win_text = shown_widgets[#shown_widgets].text
      assert.is_not_nil(win_text:find(gettext("🏆 New Best Score!"), 1, true))
      assert.is_not_nil(win_text:find(gettext("⚡ New Best Time!"), 1, true))
      assert.is_not_nil(win_text:find(gettext("🎯 New Fewest Moves!"), 1, true))

      inst:confirmResetStats()
      inst:showMoreMenu()

      -- Trigger button dialog callbacks in confirmResetStats and showMoreMenu
      local clicked_buttons = 0
      local initial_shown = #shown_widgets
      for idx = 1, initial_shown do
        local w = shown_widgets[idx]
        if w.buttons then
          for _, row in ipairs(w.buttons) do
            for _, btn in ipairs(row) do
              if btn.callback then
                clicked_buttons = clicked_buttons + 1
                btn.callback()
              end
            end
          end
        end
      end
      assert.are.equal(6, clicked_buttons)
      assert.are.equal(0, inst.stats.games_played)
    end
  )

  it("selects foundation card on tap when no selection is active", function()
    local ffiUtil = require("ffi/util")
    local pid = tostring(ffiUtil.getpid())
    local inst, cleanup = createTestInst("_" .. pid)
    finally(cleanup)

    inst.game.foundations[1] = { { rank = 1, suit = 1, face_up = true } }
    local zone =
      { type = "foundation", index = 1, x = 100, y = 100, w = 50, h = 70 }
    inst.findTouchZone = function(self, x, y)
      return zone
    end

    inst.selected_source = nil
    inst:onTap(nil, { pos = { x = 100, y = 100 } })

    assert.is_not_nil(inst.selected_source)
    assert.are.equal("foundation", inst.selected_source.type)
    assert.are.equal(1, inst.selected_source.index)
  end)

  it("highlights foundation card when selected in drawFoundation", function()
    local ffiUtil = require("ffi/util")
    local pid = tostring(ffiUtil.getpid())
    local inst, cleanup, alloc_bb = createTestInst("_" .. pid)
    finally(cleanup)
    local bb = alloc_bb(600, 800)

    inst.game.foundations[1] = { { rank = 1, suit = 1, face_up = true } }
    inst.selected_source = { type = "foundation", index = 1 }

    local card_drawn = nil
    local is_highlighted = nil
    inst.drawCard = function(self, draw_bb, x, y, card, highlighted, face_up)
      card_drawn = card
      is_highlighted = highlighted
    end

    inst:drawFoundation(bb, 10, 10, 1)

    assert.is_not_nil(card_drawn)
    assert.is_true(is_highlighted)
  end)

  it("does not save completed won game on onClose", function()
    local ffiUtil = require("ffi/util")
    local util = require("util")
    local pid = tostring(ffiUtil.getpid())
    local inst, cleanup = createTestInst("_" .. pid .. ".lua", { stub_show = true })
    finally(cleanup)

    inst.game.checkWin = function()
      return true
    end
    inst:showWinMessage()
    assert.is_false(util.fileExists(inst.save_path))

    inst:onClose()
    assert.is_false(util.fileExists(inst.save_path))
  end)

  local function findButtonByText(widget, label)
    if type(widget) ~= "table" then
      return nil
    end
    if widget.buttons then
      for _, row in ipairs(widget.buttons) do
        for _, btn in ipairs(row) do
          if btn.text == label then
            return btn
          end
        end
      end
    end
    for _, child in ipairs(widget) do
      local found = findButtonByText(child, label)
      if found then
        return found
      end
    end
    return nil
  end

  local function verifyCloseOnce(trigger_close)
    local Device = require("device")
    local util = require("util")
    local tmp_settings = os.tmpname()
    local tmp_save = tmp_settings .. "_save.lua"
    local orig_has_keys = Device.hasKeys
    Device.hasKeys = function()
      return true
    end
    local inst = SolitaireUI:new()
    inst.settings_path = tmp_settings
    inst.save_path = tmp_save
    finally(function()
      Device.hasKeys = orig_has_keys
      if UIManager:isWindowWidget(inst) then
        UIManager:close(inst)
      end
      os.remove(tmp_settings)
      os.remove(tmp_save)
    end)

    local save_calls, stop_timer_calls = 0, 0
    local orig_save = inst.saveGame
    local orig_stop = inst.game.stopTimer
    inst.saveGame = function(self_arg)
      save_calls = save_calls + 1
      return orig_save(self_arg)
    end
    inst.game.stopTimer = function(game_arg)
      stop_timer_calls = stop_timer_calls + 1
      return orig_stop(game_arg)
    end

    UIManager:show(inst)
    assert.is_true(UIManager:isWindowWidget(inst))
    trigger_close(inst)
    assert.is_false(UIManager:isWindowWidget(inst))
    assert.are.equal(1, save_calls)
    assert.are.equal(1, stop_timer_calls)
    assert.is_true(util.fileExists(tmp_save))
  end

  it("closes via Back key press and runs onClose once", function()
    local Key = require("device/key")
    verifyCloseOnce(function(inst)
      assert.is_true(inst:onKeyPress(Key:new("Back", {})))
    end)
  end)

  it("closes via Close button and runs onClose once", function()
    local gettext = require("gettext")
    verifyCloseOnce(function(inst)
      local close_btn = findButtonByText(inst, gettext("Close"))
      assert.is_not_nil(close_btn)
      close_btn.callback()
    end)
  end)
end)
