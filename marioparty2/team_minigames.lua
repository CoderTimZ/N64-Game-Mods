-- 2 vs 2 minigames are team against team (see mp_lib's mp_team_minigames)
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty2"
local shared = require "mp_lib.mp_team_minigames"

local M = {}

local CODE = {{0x80060A1C, 0x27BDFFF0}} -- (the US version's words where it hooks: see mp.known_code)

function M.setup()
  shared.install(addr_of(game.data, "determineTeams"), NAME, CODE)
  mp.check_code_at_boot(NAME, CODE)
end

return M
