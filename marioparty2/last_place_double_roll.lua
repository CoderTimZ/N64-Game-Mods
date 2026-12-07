-- The player in last place rolls twice (see marioparty's mp_last_place_double_roll)
require "marioparty2"
local shared = require "mp_last_place_double_roll"

local M = {}

function M.setup() shared.install() end

return M
