-- The bingo page's player panels (mp_lib's mp_player_info, plus a player's item).
-- They go to the bingo site (mp_lib's send_message), with the players' items (marioparty2's
-- add_player_items).
local mp = require "mp_lib"
local game = require "marioparty2"
local shared = require "mp_lib.mp_player_info"

local M = {}

function M.setup()
  shared.install()
  for i = 0, 3 do on_write(game.players[i], "item", M.item_changed, i) end
end

-- (with carry_three_items, it sends the player when their items change)
function M.item_changed(item, i)
  local p = game.players[i]
  if config.carry_three_items or not mp.is_score_scene() or item == p.item then return end
  p.item = item
  mp.send_player_info(i)
end

return M
