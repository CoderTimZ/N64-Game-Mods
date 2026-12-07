-- 2 vs 2 mini-games are team against team (see mario_party's mp_team_mini_games)
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"
local shared = require "mp_team_mini_games"

local M = {}

local CODE = {{0x80060A1C, 0x27BDFFF0}} -- (the US version's words where it hooks: see mp.known_code)

function M.setup()
  shared.install(addr_of(game.data, "determineTeams"), NAME, CODE)
  mp.check_code_at_boot(NAME, CODE)
end

return M
