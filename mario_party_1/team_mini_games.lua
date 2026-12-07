-- 2 vs 2 mini-games are team against team (see mario_party's mp_team_mini_games)
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_1"
local shared = require "mp_team_mini_games"

local M = {}

-- The US version's code where the hook is (see mario_party's known_code)
local WORDS = {{0x80054FE4, 0x27BDFFF0}, {0x80054FE8, 0x00003021}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(addr_of(game.data, "determineTeams"), NAME, WORDS)
end

return M
