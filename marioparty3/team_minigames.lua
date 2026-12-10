-- 2 vs 2 minigames are team against team (see mp_lib's mp_team_minigames)
local NAME = ...
local game = require "marioparty3"
local shared = require "mp_lib.mp_team_minigames"

local M = {}

function M.setup() shared.install(0x800F52C4, NAME, game.code(0x800F52C4)) end

return M
