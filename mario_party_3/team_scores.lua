-- Teammates share coins and stars (mario_party's mp_team_scores, with the board's Boo routine hooked so Boo can't steal
-- from the player's team), a player can't duel a teammate (mp_team_duels), and a team pays into a battle's pot once
-- (mp_team_battles)
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
local shared = require "mp_team_scores"
local duels = require "mp_team_duels"
local battles = require "mp_team_battles"

local M = {}
local SCENE = game.SCENE

function M.setup()
  shared.install {locked = M.locked, disabled = M.disabled, boo = true}
  duels.install(0x800FAB98, nil, NAME, game.code(0x800FAB98)) -- (the opponent is picked inside the duel function)
  battles.install(0x800FB624, NAME, game.code(0x800FB624))
end

-- (for mp_team_scores) A Chance Time between teammates changes nothing for the team (chancePlayer1 and chancePlayer2
-- are player indices)
function M.locked()
  local d = game.data
  return game.scene() == SCENE.CHANCE_TIME and d.chancePlayer1 < 4 and d.chancePlayer2 < 4 and
         mp.team(d.chancePlayer1) == mp.team(d.chancePlayer2)
end

-- Coin Potluck and Bowser Revolution move each player's coins one at a time, so syncing teammates would count each
-- change twice
function M.disabled()
  local event = game.data.bowserEventType
  return game.scene() == SCENE.BOWSER_EVENT and
         (event == game.BOWSER_EVENT.COIN_POTLUCK or event == game.BOWSER_EVENT.REVOLUTION)
end

return M
