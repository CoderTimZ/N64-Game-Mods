-- Duels on any turn (see mario_party's mp_always_duel): the game decides whether a duel happens at 0x800661AC (v0)
local NAME = ...
local mp = require "mario_party"
require "mario_party_2"
local shared = require "mp_always_duel"

local M = {}

local CODE = {{0x800661AC, 0x1040003E}} -- (the US version's words where it hooks: see mp.known_code)

function M.setup()
  shared.install(0x800661AC, NAME, CODE)
  mp.check_code_at_boot(NAME, CODE)
end

return M
