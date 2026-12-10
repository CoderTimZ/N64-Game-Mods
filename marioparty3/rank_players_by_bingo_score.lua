-- Ranks the players by their bingo cards (see mp_lib's mp_bingo_ranking): on the board, with the placement
-- function in the boards' shared code (overlay 128, recognized as loaded by a call in it), and at the end of the game,
-- which ranks them with code of its own.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"
local shared = require "mp_lib.mp_bingo_ranking"

local M = {}

-- The US version's code where the hooks are (see mp_lib's known_code)
local CODE = game.code(0x800EE9C0, 0x800EEA50)
local END_CODE = game.code(0x8010A4C4, 0x8010A4CC)

function M.setup()
  shared.install(0x800EE9C0, 0x800EEA50, 0x800EE9E0, 0x0C03BB2C, NAME, CODE)
  on_exec(0x8010A4CC, M.end_ranks)
end

-- FINISH_BOARD, after the bonus stars: the game has counted the players ahead of each player (by its score, on the
-- stack), and next breaks ties with dice blocks and puts the players in order (finalPlayerRankOrder) for the winner and
-- the final results
function M.end_ranks()
  if game.scene() ~= game.SCENE.FINISH_BOARD or not mp.known_code(NAME, END_CODE) then return end
  shared.end_ranks(gpr.sp + 0x20, gpr.sp + 0x30)
end

return M
