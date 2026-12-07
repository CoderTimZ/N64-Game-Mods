-- Teammates share coins and stars (mario_party's mp_team_scores, with the board's Boo routine hooked so Boo can't steal
-- from the player's team), and a player can't duel a teammate (mp_team_duels). Mario Party 2 has no scenes of its own that lock or disable the syncing.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"
local shared = require "mp_team_scores"
local duels = require "mp_team_duels"

local M = {}

-- (the US version's words where the duels are hooked: see mp.known_code. The Boo routine's hook is wherever the board
-- says its routine is.)
local DUEL_CODE = {{0x80064200, 0x27BDFFC8}, {0x80064478, 0x0C0157D8}}
local DUELS = NAME .. " (its duels)" -- (the team scores stay on: they only use the game's data)

function M.setup()
  shared.install {boo = true}
  duels.install(addr_of(game.data, "duelRoutine"), addr_of(game.data, "duelCancelRoutine"), DUELS, DUEL_CODE)
  mp.check_code_at_boot(DUELS, DUEL_CODE)
end

return M
