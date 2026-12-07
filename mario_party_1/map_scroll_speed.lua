-- How fast the board map scrolls (see mario_party's mp_map_scroll_speed)
local NAME = ...
local mp = require "mario_party"
require "mario_party_1"
local shared = require "mp_map_scroll_speed"

local M = {}

-- The US version's code where the hook is (see mario_party's known_code)
local WORDS = {{0x80058F5C, 0x0C012E0E}, {0x80058F60, 0x00000000}}

function M.setup()
  local multiplier = config.map_scroll_speed_multiplier or 1
  if multiplier ~= 1.0 then mp.check_code_at_boot(NAME, WORDS) end
  shared.install(0x80058F5C, multiplier, NAME, WORDS)
end

return M
