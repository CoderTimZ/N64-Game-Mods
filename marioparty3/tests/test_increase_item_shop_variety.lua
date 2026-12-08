-- increase_item_shop_variety: an Item Shop sometimes sells another game phase's or rank's items
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

M.tests = {
  -- Turn 1, P1 1st (50 coins to 10): the game's stock is the early phase's, 1st place's (0/0). With the feature, a
  -- third of the visits move to the middle phase (and then half of those to 2nd place's items): only 0/0, 1/0 and 1/1,
  -- mixed.
  {name = "increase_item_shop_variety.sometimes", config = {increase_item_shop_variety = true},
   state = "mp3/shop/toad", seconds = 30, run = function()
    local c, text = h.counts(h.visits("increase_item_shop_variety", 15, 300))
    t.note("Stock phase/rank: ", text)
    for k in pairs(c) do t.check(k == "0/0" or k == "1/0" or k == "1/1", "a stock for " .. k) end
    t.check(c["0/0"] and c["0/0"] >= 5, "too few of the game's own stock (0/0)")
    t.check((c["1/0"] or 0) + (c["1/1"] or 0) >= 2, "too few changed stocks")
  end},

  -- (the control: the game's stock here is 0/0)
  {name = "increase_item_shop_variety.off", state = "mp3/shop/toad", run = function()
    local phase, rank = h.stock()
    t.eq(phase .. "/" .. rank, "0/0", "the stock's phase/rank")
  end},
}

return M
