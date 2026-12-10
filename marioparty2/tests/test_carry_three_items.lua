-- carry_three_items: humans carry up to three items (computers one); the game's own slot stays empty. P1 (made
-- human, 30 coins) passes Western Land's item shop with two items already, mashing A: the shop sells the first item
-- (a Mushroom), which becomes P1's third.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local players, ITEM = h.players, h.ITEM

local function items_of(i) return state_of("carry_three_items").items[i + 1] end

local function names(list)
  local out = {}
  for k, item in ipairs(list) do out[k] = h.item_name(item) end
  return out
end

-- P1 passes the shop with 30 coins, mashing A; the shop's texts
local function shop()
  local moved = false
  return h.shop(30, function()
    moved = moved or h.steps_left() > 0
    return moved and h.steps_left() <= 0
  end, "P1's move past the shop", 3000)
end

M.tests = {
  {name = "carry_three_items.third", config = {carry_three_items = true}, state = "mp2/western/turn1", run = function()
    local items = items_of(0)
    items[1], items[2] = ITEM.WARP_BLOCK, ITEM.BOO_BELL
    local texts = shop()
    t.check(#texts > 0, "no shop with two items")
    t.note("P1's items: ", t.show(names(items_of(0))), ", slot ", h.item_name(players[0].item), ", coins ",
           players[0].coins)
    t.eq(names(items_of(0)), {"WARP_BLOCK", "BOO_BELL", "MUSHROOM"}, "P1's items")
    t.eq(players[0].item, ITEM.NONE, "P1's slot")
    -- (the panel's icon, 0x8005EEA8, reads the first)
    local icon
    test.on_read(addr_of(players[0], "item"), "s8", function(item) if emu.pc() == 0x8005EEA8 then icon = item end end)
    t.wait(60)
    t.eq(h.item_name(icon), "WARP_BLOCK", "the item P1's panel shows")
    t.screenshot("P1 with three items")
  end},

  -- A human with three can't buy a fourth (the shop doesn't sell)
  {name = "carry_three_items.full", config = {carry_three_items = true}, state = "mp2/western/turn1", run = function()
    local items = items_of(0)
    items[1], items[2], items[3] = ITEM.WARP_BLOCK, ITEM.BOO_BELL, ITEM.MAGIC_LAMP
    t.wait(60)
    t.screenshot("P1's panel with three items")
    shop()
    t.eq(names(items_of(0)), {"WARP_BLOCK", "BOO_BELL", "MAGIC_LAMP"}, "P1's items")
    t.check(players[0].coins >= 30, "P1 paid for something: " .. players[0].coins .. " coins")
  end},

  -- (the control: a human with an item in the game's slot doesn't get to shop)
  {name = "carry_three_items.off", state = "mp2/western/turn1", run = function()
    players[0].item = ITEM.WARP_BLOCK
    local texts = shop()
    t.eq(#texts, 0, "shop texts with an item")
    t.eq(players[0].item, ITEM.WARP_BLOCK, "P1's item")
  end},
}

return M
