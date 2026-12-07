-- The player in last place hits two dice blocks (see mario_party's mp_last_place_double_roll)
require "mario_party_3"
local shared = require "mp_last_place_double_roll"

local M = {}

function M.setup() shared.install() end

return M
