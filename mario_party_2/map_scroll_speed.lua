-- How fast the board map scrolls (see mario_party's mp_map_scroll_speed)
local NAME = ...
local mp = require "mario_party"
require "mario_party_2"
local shared = require "mp_map_scroll_speed"

local M = {}

local CODE = {{0x80067944, 0x0C014E60}} -- (the US version's words where it hooks: see mp.known_code)

function M.setup()
  shared.install(0x80067944, config.map_scroll_speed_multiplier or 1, NAME, CODE)
  mp.check_code_at_boot(NAME, CODE)
end

return M
