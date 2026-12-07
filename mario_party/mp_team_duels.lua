-- A player can't duel their teammates (Mario Party 2 and 3). The game only lets players with
-- coins be picked, so their teammates have no coins from the start of the duel function (duel) until they get the
-- team's coins back: at give_back if there's one, or else when the duel function returns.
-- In Mario Party 3 the opponent is picked inside the duel function, so giving them back when it returns works. In Mario
-- Party 2 it's picked in the next scene, after the duel function returns, so they only get them back at give_back
-- (when there's no duel, because the player has no coins or nobody to pick). Otherwise team scores give them the team's
-- coins in the duel scene (a score scene), when the wager is taken after the opponent is picked, and again when the
-- pot is paid out.
--
--   install(duel, give_back, feature, words)  addresses (give_back: nil if none), from the game's feature's setup.
--       feature, words (optional): the feature's id and the known code's words where it hooks (mp.known_code: the
--       hooks do nothing on other code)
local mp = require "mario_party"

local M = {}

function M.install(duel, give_back, feature, words)
  on_exec(duel, M.duel_started, give_back ~= nil, feature, words)
  if give_back then on_exec(give_back, M.coins_back, feature, words) end
end

function M.duel_started(hasGiveBack, feature, words)
  if not mp.is_board_scene() or not mp.known_code(feature, words) then return end
  local i = mp.current_player()
  if i ~= nil then
    for _, t in ipairs(mp.teammates(i)) do mp.game().players[t].coins = 0 end
  end
  if not hasGiveBack then on_exec_once(gpr.ra, M.coins_back) end
end

function M.coins_back(feature, words)
  if not mp.is_board_scene() or not mp.known_code(feature, words) then return end
  local i = mp.current_player()
  if i == nil then return end
  local players = mp.game().players
  for _, t in ipairs(mp.teammates(i)) do players[t].coins = players[i].coins end
end

return M
