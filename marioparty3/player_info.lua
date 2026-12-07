-- The bingo page's player panels (marioparty's mp_player_info, plus the players' items).
-- They go to the bingo site (marioparty's send_message), with the players' items (marioparty3's
-- add_player_items).
local mp = require "marioparty"
local game = require "marioparty3"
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
