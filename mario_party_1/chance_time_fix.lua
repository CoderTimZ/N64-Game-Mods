-- Chance Time picks two different players when two are the same character (see mario_party's mp_chance_time_fix)
local NAME = ...
require "mario_party_1"
local shared = require "mp_chance_time_fix"

local M = {}

-- The US version's Chance Time code where the hooks are (an overlay: see mario_party's known_code)
local WORDS = {{0x800FC830, 0xA02412E0}, {0x800FC834, 0x0803F288}, {0x800FE1A0, 0xA02412E1}, {0x800FE1A4, 0x0803F8E4}}

function M.setup() shared.install(0x800FC830, 0x800FE1A0, NAME, WORDS) end

return M
