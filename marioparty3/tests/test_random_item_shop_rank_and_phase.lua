-- random_item_shop_rank_and_phase: an Item Shop's stock and its Item Bag's items are for a random rank (each equally
-- likely) and the phase of a random turn, the same for both in a visit
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local CONFIG = {random_item_shop_rank_and_phase = true}

M.tests = {
  -- Sixteen visits (the feature's numbers seeded differently): ranks 0-3 and phases 0-2 only, several of each (the
  -- game's own here is 0/0 every time)
  {name = "random_item_shop_rank_and_phase.random", config = CONFIG, state = "mp3/shop/toad",
   seconds = 30, run = function()
    local visits = h.visits("random_item_shop_rank_and_phase", 16, 500)
    local _, text = h.counts(visits)
    t.note("Stock phase/rank: ", text)
    local phases, ranks, np, nr = {}, {}, 0, 0
    for _, v in ipairs(visits) do
      local phase, rank = v:match("^(%d+)/(%d+)$")
      phase, rank = tonumber(phase), tonumber(rank)
      t.check(phase and phase <= 2 and rank <= 3, "a stock for " .. v)
      if not phases[phase] then phases[phase] = true np = np + 1 end
      if not ranks[rank] then ranks[rank] = true nr = nr + 1 end
    end
    t.check(np >= 2, "only " .. np .. " phases")
    t.check(nr >= 3, "only " .. nr .. " ranks")
  end},

  -- The computer buys the Item Bag: its items are for the same rank and phase as the stock
  {name = "random_item_shop_rank_and_phase.item_bag", config = CONFIG, state = "mp3/shop/toad",
   run = function()
    local v = test.vars()
    test.on_exec(0x8010BC38, function() gpr.v0 = 0 end)
    test.on_exec(0x8010C154, function() gpr.v1 = 19 end)
    test.on_exec(h.BAG_RETURN, function() v.bag = {gpr.s0, gpr.v0} end)
    local phase, rank = h.stock()
    t.wait_until(function() return v.bag ~= nil end, "the Item Bag's items", 60 * 10)
    t.note("Stock ", phase, "/", rank, ", Item Bag ", v.bag[1], "/", v.bag[2])
    t.eq(v.bag[1] .. "/" .. v.bag[2], phase .. "/" .. rank, "the Item Bag's phase/rank")
  end},
}

return M
