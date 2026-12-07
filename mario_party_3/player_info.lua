-- The bingo page's player panels (mario_party's mp_player_info, plus the players' items).
-- They go to the bingo site (mario_party's send_message), with the players' items (mario_party_3's
-- add_player_items).
local mp = require "mario_party"
local game = require "mario_party_3"
local shared = require "mp_player_info"

local M = {}

function M.setup()
  shared.install()
  for i = 0, 3 do
    for k = 0, 2 do on_write(game.players[i].items, k, M.item_changed, i, k) end
  end
end

function M.item_changed(item, i, k)
  local items = game.players[i].items
  if not mp.is_score_scene() or item == items[k] then return end
  items[k] = item
  mp.send_player_info(i)
end

return M
