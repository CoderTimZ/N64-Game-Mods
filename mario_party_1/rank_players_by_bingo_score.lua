-- Ranks the players in the final results by their bingo cards (see mario_party's mp_bingo_ranking)
local NAME = ...
local mp = require "mario_party"
require "mario_party_1"
local shared = require "mp_bingo_ranking"

local M = {}

-- The US version's placement function (main code), where the hooks are: its start, its return, and the load it's recognized
-- by (see mario_party's known_code)
local WORDS = {{0x8004FEBC, 0x27BDFFF0}, {0x8004FEC0, 0x00803821}, {0x8004FEE4, 0x846332BC},
               {0x8004FF60, 0x03E00008}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(0x8004FEBC, 0x8004FF60, nil, nil, NAME, WORDS)
end

return M
