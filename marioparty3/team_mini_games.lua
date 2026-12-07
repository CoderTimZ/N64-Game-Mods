-- 2 vs 2 mini-games are team against team (see marioparty's mp_team_mini_games)
local NAME = ...
local game = require "marioparty3"
local shared = require "mp_team_mini_games"

local M = {}

function M.setup() shared.install(0x800F52C4, NAME, game.code(0x800F52C4)) end

return M
