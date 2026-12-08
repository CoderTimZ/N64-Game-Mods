-- chance_swap_instead_of_transfer: Chance Time's "All Coins" and "All Stars" swap the two players' coins or stars
-- (the prize block is made to stop on it)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, game = h.data, h.players, h.game
local PRIZE = game.CHANCE_PRIZE

-- From before the blocks stop: everyone's coins or stars set (all different), the prize made `prize`; Chance Time is
-- played to its end. The two players picked, and everyone's field before
local function play(prize, field, values)
  local before = {}
  for i = 0, 3 do
    players[i][field] = values[i + 1]
    before[i] = values[i + 1]
  end
  test.on_write(addr_of(data, "chancePrize"), "s8", function(v) if v >= 0 then return prize end end)
  local p1, p2 = h.chance_players()
  t.check(p1 ~= p2, "Chance Time picked P" .. (p1 + 1) .. " twice")
  -- (the outcome's message, then the board)
  local shown = false
  t.wait_until(function()
    if not shown and h.condition("msg=" .. (field == "coins" and 0x1B0C or 0x1B0E))() then
      shown = true
      t.wait(60)
      t.screenshot("the swap's message")
    end
    return data.currentScene ~= game.SCENE.CHANCE_TIME
  end, "the board", 60 * 30)
  t.note(string.format("P%d %d -> %d, P%d %d -> %d %s", p1 + 1, before[p1], players[p1][field], p2 + 1, before[p2],
                       players[p2][field], field))
  return p1, p2, before
end

M.tests = {
  {name = "chance_swap_instead_of_transfer.coins", config = {chance_swap_instead_of_transfer = true},
   state = "mp3/chance_time/blocks", seconds = 30, run = function()
    local p1, p2, before = play(PRIZE.COINS_ALL, "coins", {7, 13, 25, 31})
    t.check(players[p1].coins == before[p2] and players[p2].coins == before[p1], "the coins weren't swapped")
  end},

  {name = "chance_swap_instead_of_transfer.stars", config = {chance_swap_instead_of_transfer = true},
   state = "mp3/chance_time/blocks", seconds = 30, run = function()
    local p1, p2, before = play(PRIZE.STARS_ALL, "stars", {1, 2, 3, 4})
    t.check(players[p1].stars == before[p2] and players[p2].stars == before[p1], "the stars weren't swapped")
  end},

  -- (the control: the game gives one player's coins to the other)
  {name = "chance_swap_instead_of_transfer.off", state = "mp3/chance_time/blocks", seconds = 30, run = function()
    local p1, p2, before = play(PRIZE.COINS_ALL, "coins", {7, 13, 25, 31})
    local sum = before[p1] + before[p2]
    t.check((players[p1].coins == 0 and players[p2].coins == sum) or
            (players[p2].coins == 0 and players[p1].coins == sum),
            "the game didn't move all of one player's coins")
  end},
}

return M
