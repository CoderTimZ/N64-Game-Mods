-- How fast the board map scrolls (see mp_lib's mp_map_scroll_speed)
local NAME = ...
local game = require "marioparty3"
local shared = require "mp_lib.mp_map_scroll_speed"

local M = {}

function M.setup()
  shared.install(0x80100350, config.map_scroll_speed_multiplier or 1, NAME, game.code(0x80100350))
end

return M
