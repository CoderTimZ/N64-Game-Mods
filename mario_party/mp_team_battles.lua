-- A team pays into a battle mini-game's pot once (Mario Party 3). The game collects coins
-- from every player in the battle function (battle), so each team's other players have no coins until it returns,
-- when they get the team's coins back.
--
--   install(battle, feature, words)  its address, from the game's feature's setup. feature, words (optional): the
--       feature's id and the known code's words where it hooks (mp.known_code: the hook does nothing on other code)
local mp = require "mario_party"

local M = {}

function M.install(battle, feature, words)
  on_exec(battle, M.battle_started, feature, words)
end

function M.battle_started(feature, words)
  if not mp.is_board_scene() or not mp.known_code(feature, words) then return end
  local players = mp.game().players
  for p = 0, 3 do
    for _, t in ipairs(mp.teammates(p)) do
      if t > p then players[t].coins = 0 end
    end
  end
  on_exec_once(gpr.ra, M.battle_ended)
end

function M.battle_ended()
  local players = mp.game().players
  for p = 0, 3 do
    for _, t in ipairs(mp.teammates(p)) do
      if t > p then players[t].coins = players[p].coins end
    end
  end
end

return M
