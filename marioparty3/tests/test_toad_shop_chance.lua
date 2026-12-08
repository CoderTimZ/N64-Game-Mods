-- toad_shop_chance: how often a shop is Toad's rather than Baby Bowser's (the game's here: Toad's). The shopkeeper is
-- told by the greeting: message 0x3B00 is Toad's, 0x3D00 Baby Bowser's.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

-- From P1 walking to the Item Shop: whose it is ("Toad" or "Baby Bowser"), the feature's numbers seeded with seed
local function shopkeeper(seed)
  t.load("mp3/shop/walking")
  if seed then test.seed("toad_shop_chance", seed) end
  local messages = h.watch_messages()
  local from = #messages
  local who
  t.wait_until(function()
    for i = from + 1, #messages do
      if messages[i].id == 0x3B00 then who = "Toad" end
      if messages[i].id == 0x3D00 then who = "Baby Bowser" end
    end
    return who ~= nil
  end, "the shopkeeper's greeting", 60 * 10)
  return who
end

M.tests = {
  {name = "toad_shop_chance.never", config = {toad_shop_chance = true, toad_chance = 0},
   state = "mp3/shop/walking", run = function()
    t.eq(shopkeeper(), "Baby Bowser", "the shopkeeper")
    t.wait(60)
    t.screenshot("Baby Bowser's shop")
  end},

  {name = "toad_shop_chance.always", config = {toad_shop_chance = true, toad_chance = 1},
   state = "mp3/shop/walking", run = function()
    t.eq(shopkeeper(), "Toad", "the shopkeeper")
  end},

  -- Half the time: twelve visits (seeded differently) see both
  {name = "toad_shop_chance.half", config = {toad_shop_chance = true, toad_chance = 0.5},
   state = "mp3/shop/walking", seconds = 30, run = function()
    local toad = 0
    for n = 1, 12 do
      if shopkeeper(700 + n) == "Toad" then toad = toad + 1 end
    end
    t.note("Toad's ", toad, " of 12")
    t.check(toad >= 2 and toad <= 10, "Toad's " .. toad .. " of 12 times")
  end},
}

return M
