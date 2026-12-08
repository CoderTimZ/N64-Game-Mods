-- random_chance_order: Chance Time's three blocks stop in a random order, each equally likely. The game picks its own
-- with its random numbers, but not equally: the first is 2 seven times in ten, then the other two are swapped or not.
-- The tests make the game's numbers 0 (its order is then 2, 0, 1), so any other order is the feature's.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game = h.data, h.game

-- Where Chance Time's order code (its overlay's) gets the game's random numbers back: the first pick, then 5 swaps
local GAME_RANDOM_RETURNS = {0x80105A80, 0x80105B20}

-- The order Chance Time sets for its blocks (chanceOrder, written as it starts), with the game's random numbers made
-- 0 and the feature's random numbers seeded with seed
local function order(seed)
  t.load("mp3/chance_time/start")
  if seed then test.seed("random_chance_order", seed) end
  local zeroed, hooks = 0, {}
  for _, a in ipairs(GAME_RANDOM_RETURNS) do
    hooks[#hooks + 1] = test.on_exec(a, function()
      if data.currentScene == game.SCENE.CHANCE_TIME and mem.u32(a - 8) == 0x0C002C5B then
        gpr.v0 = 0
        zeroed = zeroed + 1
      end
    end)
  end
  t.wait(30)
  for _, id in ipairs(hooks) do test.remove(id) end
  t.eq(zeroed, 6, "the game's random numbers made 0")
  return data.chanceOrder[0] .. data.chanceOrder[1] .. data.chanceOrder[2]
end

M.tests = {
  -- Twelve Chance Times (the feature's numbers seeded differently): each order is a permutation, and they differ
  {name = "random_chance_order.random", config = {random_chance_order = true}, state = "mp3/chance_time/start",
   run = function()
    local seen, distinct = {}, 0
    for n = 1, 12 do
      local o = order(100 + n)
      t.check(o == "012" or o == "021" or o == "102" or o == "120" or o == "201" or o == "210",
              "the order " .. o .. " isn't a permutation")
      if not seen[o] then
        seen[o] = true
        distinct = distinct + 1
      end
    end
    local orders = {}
    for o in pairs(seen) do orders[#orders + 1] = o end
    table.sort(orders)
    t.note("Orders: ", table.concat(orders, " "))
    t.check(distinct >= 4, "only " .. distinct .. " different orders in 12")
  end},

  -- (the control: the game's own order, from its random numbers made 0)
  {name = "random_chance_order.off", state = "mp3/chance_time/start", run = function()
    t.eq(order(), "201", "the game's order")
  end},
}

return M
