-- The game's random numbers come from the scripts' (see marioparty's mp_randomize_state)
local game = require "marioparty2"
local shared = require "mp_randomize_state"

local M = {}

function M.setup() shared.install(addr_of(game.data, "randomState")) end

return M
