-- Teammates share coins and stars (mp_lib's mp_team_scores, with the board's Boo routine hooked so Boo can't steal
-- from the player's team), a player can't duel a teammate (mp_team_duels), and a team pays into a battle's pot once
-- (mp_team_battles). A team is given each bonus star once.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"
local shared = require "mp_lib.mp_team_scores"
local duels = require "mp_lib.mp_team_duels"
local battles = require "mp_lib.mp_team_battles"

local M = {}
local SCENE = game.SCENE

local S = state {
  bonus_slot = -1, -- In FINISH_BOARD: the bonus star being given (0..2), or -1
  bonus_teams = {}, -- ... and the teams given it ([tostring(team)] = true)
}

-- Where FINISH_BOARD loads a player's stat for each of its bonus stars (mp_random_bonus's), before giving it
local BONUS_LOADS = {0x80108470, 0x80108898, 0x80108CC0}
local BONUS_CODE = game.code(table.unpack(BONUS_LOADS))

function M.setup()
  shared.install {locked = M.locked, disabled = M.disabled, counts_star = M.counts_star, boo = true}
  for slot, a in ipairs(BONUS_LOADS) do on_exec(a, M.bonus_star_judged, slot - 1) end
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

-- FINISH_BOARD gives each bonus star's winners a star each, one at a time (and teammates get it too): the team gets
-- it once. Its i-th bonus star is judged (the stats loaded) before it's given.
function M.bonus_star_judged(slot)
  if game.scene() ~= SCENE.FINISH_BOARD or S.bonus_slot == slot or not mp.known_code(NAME, BONUS_CODE) then return end
  S.bonus_slot = slot
  S.bonus_teams = {}
end

-- (for mp_team_scores) A star given in FINISH_BOARD counts once for each team
function M.counts_star(i, stars)
  if game.scene() ~= SCENE.FINISH_BOARD or S.bonus_slot < 0 or stars ~= game.players[i].stars + 1 then return true end
  local team = tostring(mp.team(i))
  if S.bonus_teams[team] then return false end
  S.bonus_teams[team] = true
  return true
end

return M
