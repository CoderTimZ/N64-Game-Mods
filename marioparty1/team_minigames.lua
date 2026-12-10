-- 2 vs 2 minigames are team against team (see mp_lib's mp_team_minigames)
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty1"
local shared = require "mp_lib.mp_team_minigames"

local M = {}

-- The US version's code where the hook is (see mp_lib's known_code)
local WORDS = {{0x80054FE4, 0x27BDFFF0}, {0x80054FE8, 0x00003021}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(addr_of(game.data, "determineTeams"), NAME, WORDS)
end

return M
