-- The player in last place hits two dice blocks (see mp_lib's mp_last_place_double_roll)
require "marioparty3"
local shared = require "mp_lib.mp_last_place_double_roll"

local M = {}

function M.setup() shared.install() end

return M
