-- The game's random numbers come from the scripts' (see mario_party's mp_randomize_state)
local game = require "mario_party_1"
local shared = require "mp_randomize_state"

local M = {}

function M.setup() shared.install(addr_of(game.data, "randomState")) end

return M
