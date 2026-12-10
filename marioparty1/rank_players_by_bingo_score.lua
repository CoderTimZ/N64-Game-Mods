-- Ranks the players by their bingo cards (see mp_lib's mp_bingo_ranking): with the placement function, and at the
-- end of the game, which ranks them with code of its own (for the winner and the final results).
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty1"
local shared = require "mp_lib.mp_bingo_ranking"

local M = {}
local SCENE = game.SCENE

-- The US version's placement function (main code), where the hooks are: its start, its return, and the load it's recognized
-- by (see mp_lib's known_code)
local WORDS = {{0x8004FEBC, 0x27BDFFF0}, {0x8004FEC0, 0x00803821}, {0x8004FEE4, 0x846332BC},
               {0x8004FF60, 0x03E00008}}

-- The bonus scene's ranking, by scene (FINISH_BOARD_NO_STARS is a copy of FINISH_BOARD at other addresses): the end of
-- its loop that counts the players ahead of each player, where it's hooked
local END_HOOKS = {[SCENE.FINISH_BOARD] = 0x800F8E14, [SCENE.FINISH_BOARD_NO_STARS] = 0x800F8F4C}
local END_WORDS = {[SCENE.FINISH_BOARD] = {{0x800F8E0C, 0x5440FFED}, {0x800F8E14, 0x00009821}},
                   [SCENE.FINISH_BOARD_NO_STARS] = {{0x800F8F44, 0x5440FFED}, {0x800F8F4C, 0x00009821}}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(0x8004FEBC, 0x8004FF60, nil, nil, NAME, WORDS)
  for scene, address in pairs(END_HOOKS) do on_exec(address, M.end_ranks, scene) end
end

-- After the bonus stars: the game has counted the players ahead of each player (by its score, on the stack), and next
-- breaks ties with dice blocks and puts the players in order for the winner and the final results
function M.end_ranks(scene)
  if game.data.currentScene ~= scene or not mp.known_code(NAME, END_WORDS[scene]) then return end
  shared.end_ranks(gpr.sp + 0x38, gpr.sp + 0x48)
end

return M
