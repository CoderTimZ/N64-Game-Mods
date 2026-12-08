-- player_info: the bingo page's player panels get a player's changes (test mode keeps what the scripts send: test.sent)
local t = require "rmg.test"
local h = require "mp2_test"
local json = require "rmg.json"

local M = {}

local players = h.players

-- P1 (a computer) rolls 1 onto a Blue Space (3 coins): the player messages sent then, by player (1-4)
local function land_on_blue()
  h.sent()
  h.land_on_blue()
  t.wait(30)
  return h.sent().players
end

M.tests = {
  {name = "player_info.blue_space", config = h.bingo {player_info = true}, state = "mp2/western/turn1", run = function()
    local p1 = land_on_blue()[1]
    t.check(p1 ~= nil, "P1 wasn't sent")
    t.note("P1: ", json.encode(p1))
    t.eq(p1.coins, 13, "P1's coins sent")
    t.eq(p1.chr, h.character_name(players[0].character), "P1's character sent")
    t.eq(p1.cpu, true, "P1 sent as a computer")
    t.eq(p1.itemSlots, 1, "P1's item slots sent")
    -- (an empty slot isn't sent as an item, as in a correction's items)
    t.eq(players[0].item, h.game.ITEM.NONE, "P1's item")
    t.eq(#p1.items, 0, "P1's items sent")
  end},

  -- (the control: nothing is sent)
  {name = "player_info.off", config = h.bingo(), state = "mp2/western/turn1", run = function()
    for i in pairs(land_on_blue()) do t.fail("P" .. i .. " was sent") end
  end},
}

return M
