-- replace_wacky_watch: a Wacky Watch a player gets while more than 5 turns remain (the setting's default) becomes a
-- Koopa Kard, Barter Box or Lucky Charm. P1 (a computer) buys an item in the Item Shop, which the game is made to store
-- as a Wacky Watch (its "sb v1, 0(a0)" at 0x8010BFE0, Chilly Waters' shop).
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, game = h.data, h.players, h.game
local ITEM = game.ITEM

-- P1's item bought (as a Wacky Watch)
local function buy_wacky_watch()
  h.say_yes()
  test.on_exec(0x8010BFE0, function() gpr.v1 = ITEM.WACKY_WATCH end)
  t.wait_until(function() return players[0].items[0] ~= ITEM.NONE end, "the item", 60 * 10)
  return players[0].items[0]
end

M.tests = {
  -- Turn 1 of 20: replaced
  {name = "replace_wacky_watch.early", config = {replace_wacky_watch = true},
   state = "mp3/shop/toad", run = function()
    local item = buy_wacky_watch()
    t.note("Bought: ", game.ITEM_KEYS[item])
    t.check(item == ITEM.KOOPA_KARD or item == ITEM.BARTER_BOX or item == ITEM.LUCKY_CHARM,
            "the item is " .. tostring(game.ITEM_KEYS[item]))
  end},

  -- Turn 16 of 20 (5 turns remain, counting it): kept
  {name = "replace_wacky_watch.late", config = {replace_wacky_watch = true},
   state = "mp3/shop/toad", run = function()
    data.currentTurn = 16
    t.eq(game.ITEM_KEYS[buy_wacky_watch()], "WACKY_WATCH", "the item")
  end},

  -- (the control: the game keeps it)
  {name = "replace_wacky_watch.off", state = "mp3/shop/toad", run = function()
    t.eq(game.ITEM_KEYS[buy_wacky_watch()], "WACKY_WATCH", "the item")
  end},
}

return M
