-- cheaper_and_better_items: the item shop's prices are 5 coins less, players with 5 coins can shop, and the shop has
-- the items it normally only has near the end of the game. P1 (made human) passes Western Land's item shop on
-- turn 1, mashing A: the shop's "Which item" message has the items and their prices.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

-- P1 passes the shop with `coins`, mashing A: the shop's first text, or nil if there's none in `max` frames
local function shop(coins, max)
  local start = test.frame()
  return h.shop(coins, function(texts) return #texts > 0 or test.frame() - start >= (max or 1500) end, "the shop",
                (max or 1500) + 10)[1]
end

-- The prices in a shop text
local function prices(text)
  local list = {}
  for n in (text or ""):gmatch("x%s+(%d+)") do list[#list + 1] = tonumber(n) end
  return list
end

-- The items in a shop text
local function items(text)
  local list = {}
  for name in (text or ""):gmatch("<CYAN><%d>([^<]+)<TAB>") do list[#list + 1] = name end
  return list
end

M.tests = {
  -- With 30 coins: 5 items, as near the end (a random pick of the later ones), each 5 coins less than its price
  {name = "cheaper_and_better_items.shop", config = {cheaper_and_better_items = true}, state = "mp2/western/turn1",
   run = function()
    local text = shop(30)
    t.check(text ~= nil, "no shop")
    local names, shown = items(text), prices(text)
    t.eq(#names, 5, "the items")
    for k, name in ipairs(names) do
      local item = h.ITEM[name:upper():gsub(" ", "_")]
      t.check(item ~= nil, "no item " .. name)
      t.eq(shown[k], mem.u8(0x800CC000 + item) - 5, name .. "'s price")
    end
    t.wait(20)
    t.screenshot("the item shop")
  end},

  -- With 7 coins, P1 can shop
  {name = "cheaper_and_better_items.five_coins", config = {cheaper_and_better_items = true},
   state = "mp2/western/turn1", run = function()
    t.check(shop(7) ~= nil, "no shop with 7 coins")
  end},

  -- (the controls: on turn 1, two items at 10 coins; and no shopping with 7 coins)
  {name = "cheaper_and_better_items.off", state = "mp2/western/turn1", run = function()
    local text = shop(30)
    t.check(text ~= nil, "no shop")
    t.eq(items(text), {"Mushroom", "Skeleton Key"}, "the items")
    t.eq(prices(text), {10, 10}, "the prices")
  end},

  {name = "cheaper_and_better_items.five_coins_off", state = "mp2/western/turn1", run = function()
    t.check(shop(7, 700) == nil, "a shop with 7 coins")
  end},
}

return M
