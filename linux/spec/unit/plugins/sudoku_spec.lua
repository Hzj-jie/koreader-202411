describe("Sudoku plugin", function()
  local Sudoku

  setup(function()
    require("commonrequire")
    Sudoku = require("plugins/sudoku.koplugin/main")
  end)

  it("should initialize Sudoku plugin class", function()
    assert.is_table(Sudoku)
    assert.is_function(Sudoku.new)
  end)

  it("should populate main menu entry", function()
    local sudoku = Sudoku:new({
      ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      },
    })
    local items = {}
    sudoku:addToMainMenu(items)
    assert.is_table(items.sudoku)
    if type(sudoku.onDispatcherRegisterActions) == "function" then
      sudoku:onDispatcherRegisterActions()
    end
  end)

  it(
    "renders conflicting digits in red across BB8 and BBRGB32 buffers",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local RenderText = require("ui/rendertext")
      local Screen = require("device").screen
      local UIManager = require("ui/uimanager")
      local orig_show = UIManager.show
      local orig_render = RenderText.renderUtf8Text
      local created_bbs = {}
      finally(function()
        UIManager.show = orig_show
        RenderText.renderUtf8Text = orig_render
        for _, bb in ipairs(created_bbs) do
          bb:free()
        end
      end)

      UIManager.show = function() end
      local sudoku = Sudoku:new({
        ui = {
          menu = {
            registerToMainMenu = function() end,
          },
        },
      })
      sudoku.settings = require("luasettings"):extend({
        data = {},
        flush = function() end,
      })
      sudoku:showGame()
      local screen = sudoku.screen

      local conflict_r, conflict_c, given_digit
      for r = 1, 9 do
        local g_digit, empty_c
        for c = 1, 9 do
          if screen.board:isGiven(r, c) then
            g_digit = screen.board.puzzle[r][c]
          elseif not empty_c then
            empty_c = c
          end
        end
        if g_digit and empty_c then
          conflict_r, conflict_c, given_digit = r, empty_c, g_digit
          break
        end
      end
      assert.is_not_nil(conflict_r)
      screen.board:setSelection(conflict_r, conflict_c)
      assert.is_true(screen.board:setValue(given_digit))
      assert.is_true(screen.board:isConflict(conflict_r, conflict_c))

      local expected_red = Blitbuffer.colorFromName("red")
      assert.is_not_nil(expected_red)

      for _, bb_type in ipairs({ Blitbuffer.TYPE_BB8, Blitbuffer.TYPE_BBRGB32 }) do
        local bb =
          Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), bb_type)
        table.insert(created_bbs, bb)
        local rendered = {}
        RenderText.renderUtf8Text = function(
          rt_self,
          dest_bb,
          rx,
          baseline,
          face,
          text,
          kerning,
          bold,
          fgcolor,
          ...
        )
          table.insert(rendered, {
            x = rx,
            y = baseline,
            text = text,
            fgcolor = fgcolor,
          })
          return orig_render(
            rt_self,
            dest_bb,
            rx,
            baseline,
            face,
            text,
            kerning,
            bold,
            fgcolor,
            ...
          )
        end

        screen.board_widget:paintTo(bb, 0, 0)

        local cell = screen.board_widget.dimen.w / 9
        local matched_conflict
        for _, call in ipairs(rendered) do
          local c = math.floor(call.x / cell) + 1
          local r = math.floor(call.y / cell) + 1
          if r == conflict_r and c == conflict_c then
            matched_conflict = call
            break
          end
        end
        assert.is_not_nil(matched_conflict)
        assert.are.equal(tostring(given_digit), matched_conflict.text)
        assert.is_not_nil(matched_conflict.fgcolor)
        assert.is_false(Blitbuffer.isColor8(matched_conflict.fgcolor))
        assert.are.equal(expected_red, matched_conflict.fgcolor)
      end
    end
  )
end)
