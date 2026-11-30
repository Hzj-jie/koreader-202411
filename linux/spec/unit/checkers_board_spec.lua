describe("Checkers Board widget module", function()
  local Board, Game

  setup(function()
    require("commonrequire")
    Board = require("plugins/checkers.koplugin/board")
    Game = require("plugins/checkers.koplugin/game")
  end)

  it("should initialize Checkers Board widget instance", function()
    local board = Board:new({
      game = Game:new(),
      width = 400,
      height = 400,
    })

    assert.is_table(board)
    board.hint_positions = { 10 }
    board:clearValidMoves()
    assert.are.same({}, board.hint_positions)
  end)

  it("should paint board to canvas context", function()
    local board = Board:new({
      game = Game:new(),
      width = 400,
      height = 400,
    })
    local size = board:getSize()
    assert.are.equal(400, size.w)
    assert.are.equal(400, size.h)
    board:paintTo(require("device").screen.bb, 0, 0)
    assert.is_table(board[1].dimen)
    assert.are.equal(400, board[1].dimen.w)
  end)
end)
