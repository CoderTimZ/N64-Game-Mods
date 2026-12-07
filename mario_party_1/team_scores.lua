-- Teammates share coins and stars (mario_party's mp_team_scores, with Mario Party 1's cases)
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_1"
local shared = require "mp_team_scores"

local M = {}
local SCENE = game.SCENE

local S = saved {coins_equalizing = false} -- In the Bowser Space event that sets everyone's coins to the average

-- The US version's code where the hooks are: the Bowser Space event's and the Boo scene's (overlays: see mario_party's
-- known_code). The hooks that only use the game's data (coins, stars, scenes) stay on with other code.
local BOWSER_WORDS = {{0x800F6AF8, 0x27BDFFD8}, {0x800F6AFC, 0xAFBF0024}}
local BOO_WORDS = {{0x800F7628, 0x8FBF0044}, {0x800F762C, 0x8FB40040}, {0x800F890C, 0x842232B8},
                   {0x800F8910, 0x14400005}, {0x800F8988, 0x842232BC}, {0x800F898C, 0x14400005},
                   {0x800F8B10, 0x842232B8}, {0x800F8B14, 0x1440001C}, {0x800F8B54, 0x842232BC},
                   {0x800F8B58, 0x1440000B}}

function M.setup()
  shared.install {locked = M.locked, disabled = M.disabled}
  on_exec(0x800F6AF8, M.bowser_equalizing)
  on_write(game.data, "currentScene", M.bowser_scene_changed)
  on_write(game.data, "currentScene", M.team_bonus_stars)
  for _, a in ipairs({0x800F890C, 0x800F8988, 0x800F8B10, 0x800F8B54}) do on_exec_done(a, M.boo_greys_out_teammate) end
  on_exec(0x800F7628, M.boo_cpu_victim)
end

-- A Chance Time between teammates changes nothing for the team. Once the blocks stop, chancePlayer1 and chancePlayer2
-- are player indices (Chance Time's own result window reads GwPlayer[] with them).
function M.locked()
  local d = game.data
  return d.currentScene == SCENE.CHANCE_TIME and d.chancePlayer1 < 4 and d.chancePlayer2 < 4 and
         mp.team(d.chancePlayer1) == mp.team(d.chancePlayer2)
end

-- The Bowser Space event that sets every player's coins to the average moves each player's coins one at a time, so
-- syncing teammates would count each change twice (like Mario Party 3's Bowser Revolution)
function M.disabled()
  return game.data.currentScene == SCENE.BOWSER and S.coins_equalizing
end

-- func_800F6AF8_BowserSpaceEvent: sets every player's coins to the average
function M.bowser_equalizing()
  if game.data.currentScene == SCENE.BOWSER and mp.known_code(NAME, BOWSER_WORDS) then
    S.coins_equalizing = true
  end
end

function M.bowser_scene_changed(scene)
  if scene ~= SCENE.BOWSER then S.coins_equalizing = false end
end

-- The final results add each player's own bonus stars to their stars, outside the scenes where teammates' scores are
-- kept the same. Each player's bonus stars are made their team's, before the board's winner is shown, so the final
-- results give every teammate the team's.
function M.team_bonus_stars(scene)
  if scene ~= SCENE.BOARD_WINNER or game.data.currentScene == SCENE.BOARD_WINNER then return end
  local bonus = game.data.bonusStars
  local team = {}
  for i = 0, 3 do
    local sum = 0
    for _, t in ipairs(mp.team_members(i)) do sum = sum + bonus[t] end
    team[i] = sum & 0xFFFF
  end
  for i = 0, 3 do bonus[i] = team[i] end
end

-- In the Boo scene: whether player i is a teammate of the player Boo steals for
local function booTeammate(i)
  local d = game.data
  return d.currentScene == SCENE.BOO and i < 4 and d.booPlayer < 4 and i ~= d.booPlayer and
         mp.team(i) == mp.team(d.booPlayer)
end

-- Boo can't steal from the player's teammates. The Boo scene (func_800F884C) enables "Steal Coins" and "Steal Stars"
-- if another player has coins or stars, and each player in "From whom?" if they have them: these loads (of player
-- s1's coins or stars) read 0 for teammates, so teammates are greyed out.
function M.boo_greys_out_teammate()
  if booTeammate(gpr.s1) and mp.known_code(NAME, BOO_WORDS) then gpr.v0 = 0 end
end

-- A CPU player decides in func_800F7278, which leaves here with its choice and victim. The menus move the cursor to
-- them, so a teammate (greyed out) can't be the victim: steal from the opponent with the most of what it's stealing
-- instead, or don't steal if no opponent has any.
function M.boo_cpu_victim()
  local d = game.data
  if d.currentScene ~= SCENE.BOO or not mp.known_code(NAME, BOO_WORDS) then return end
  local choice = d.booCpuChoice
  if (choice ~= 0 and choice ~= 1) or not booTeammate(d.booCpuVictim & 0xFFFFFFFF) then return end
  local function amount(i) return choice == 0 and game.players[i].coins or game.players[i].stars end
  local best
  for i = 0, 3 do
    if i ~= d.booPlayer and not booTeammate(i) and amount(i) > 0 and (best == nil or amount(i) > amount(best)) then
      best = i
    end
  end
  if best == nil then
    d.booCpuChoice = 2 -- Don't do anything
  else
    d.booCpuVictim = best
  end
end

return M
