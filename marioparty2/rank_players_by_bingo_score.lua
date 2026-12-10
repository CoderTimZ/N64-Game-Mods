-- Ranks the players by their bingo cards (see mp_lib's mp_bingo_ranking): with the placement function (the final
-- results' place numbers), and at the end of the game, which ranks them with code of its own.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty2"
local shared = require "mp_lib.mp_bingo_ranking"

local M = {}

-- The US version's placement function (main code), where the hooks are: its start, its return, and the load it's recognized
-- by (see mp_lib's known_code)
local WORDS = {{0x80059FD0, 0x27BDFFF0}, {0x80059FD4, 0x00803821}, {0x8005A000, 0x8484D2CE},
               {0x8005A07C, 0x03E00008}}
-- FINISH_BOARD's ranking: the end of its loop that counts the players ahead of each player
local END_WORDS = {{0x80104BB4, 0x5440FFED}, {0x80104BBC, 0x00008821}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(0x80059FD0, 0x8005A07C, nil, nil, NAME, WORDS)
  on_exec(0x80104BBC, M.end_ranks)
end

-- FINISH_BOARD, after the bonus stars: the game has counted the players ahead of each player (by its score, on the
-- stack), and next breaks ties with dice blocks and puts the players in order (finalPlayerRankOrder) for the winner and
-- the final results
function M.end_ranks()
  if game.data.currentScene ~= game.SCENE.FINISH_BOARD or not mp.known_code(NAME, END_WORDS) then return end
  shared.end_ranks(gpr.sp + 0x30, gpr.sp + 0x40)
end

return M
