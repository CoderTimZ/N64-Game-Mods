-- Chance Time picks two different players when two are the same character (see mario_party's mp_chance_time_fix)
local NAME = ...
require "mario_party_2"
local shared = require "mp_chance_time_fix"

local M = {}

-- (Chance Time's overlay's words where it hooks, the US version's: where it stores the players picked, sb a0)
local CODE = {{0x8010D6F0, 0xA0240180}, {0x8010D924, 0xA0240181}}

function M.setup() shared.install(0x8010D6F0, 0x8010D924, NAME, CODE) end

return M
