-- The player in last place hits two dice blocks (see marioparty's mp_last_place_double_roll)
require "marioparty3"
local shared = require "mp_last_place_double_roll"

local M = {}

function M.setup() shared.install() end

return M
