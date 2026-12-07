-- A Wacky Watch a player gets while more than some turns remain is another rare item
local game = require "mario_party_3"

local M = {}
local ITEM = game.ITEM

M.turns = config.replace_wacky_watch_before_remaining_turns or 5

function M.setup()
  for i = 0, 3 do
    for k = 0, 2 do on_write(game.players[i].items, k, M.item_written) end
  end
end

local REPLACEMENTS = {ITEM.KOOPA_KARD, ITEM.BARTER_BOX, ITEM.LUCKY_CHARM}

function M.item_written(item)
  if not game.is_us() or game.remaining_turns() <= M.turns then return end
  if item == ITEM.WACKY_WATCH then return REPLACEMENTS[random.int(#REPLACEMENTS)] end
end

return M
