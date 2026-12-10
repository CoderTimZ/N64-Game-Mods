-- Teammates share coins and stars (mp_lib's mp_team_scores, with the board's Boo routine hooked so Boo can't steal
-- from the player's team), and a player can't duel a teammate (mp_team_duels). Mario Party 2 has no scenes of its own that lock or disable the syncing.
-- The final results give every player their team's bonus stars.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty2"
local shared = require "mp_lib.mp_team_scores"
local duels = require "mp_lib.mp_team_duels"

local M = {}

-- (the US version's words where the duels are hooked: see mp.known_code. The Boo routine's hook is wherever the board
-- says its routine is.)
local DUEL_CODE = {{0x80064200, 0x27BDFFC8}, {0x80064478, 0x0C0157D8}}
local DUELS = NAME .. " (its duels)" -- (the team scores stay on: they only use the game's data)
-- (the final results' overlay, where it adds each player's bonus stars to their stars)
local BONUS_CODE = {{0x801071B0, 0x8463D2CE}, {0x801071C8, 0x94840000}, {0x801071D8, 0xA423D2CE}}
local SCENE = game.SCENE

function M.setup()
  shared.install {boo = true}
  duels.install(addr_of(game.data, "duelRoutine"), addr_of(game.data, "duelCancelRoutine"), DUELS, DUEL_CODE)
  mp.check_code_at_boot(DUELS, DUEL_CODE)
  on_exec_done(0x801071C8, M.team_bonus_stars)
end

-- The final results (outside the scenes where teammates' scores are kept the same) add each player's bonus stars to
-- their stars: this loads player s1's (into a0). It's their team's instead (each bonus star once: see
-- mp_team_scores).
function M.team_bonus_stars()
  if game.data.currentScene ~= SCENE.FINAL_RESULTS or gpr.s1 >= 4 or not mp.known_code(NAME, BONUS_CODE) then return end
  gpr.a0 = shared.team_bonus_stars(gpr.s1)
end

return M
