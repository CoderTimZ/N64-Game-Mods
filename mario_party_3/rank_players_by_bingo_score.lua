-- Ranks the players in the final results by their bingo cards (see mario_party's mp_bingo_ranking). The placement
-- function is in the boards' shared code (overlay 128), recognized as loaded by a call in it.
local NAME = ...
local game = require "mario_party_3"
local shared = require "mp_bingo_ranking"

local M = {}

-- The US version's code where the hooks are (see mario_party's known_code)
local CODE = game.code(0x800EE9C0, 0x800EEA50)

function M.setup()
  shared.install(0x800EE9C0, 0x800EEA50, 0x800EE9E0, 0x0C03BB2C, NAME, CODE)
end

return M
