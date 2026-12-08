-- last_place_double_roll: from turn 2, the player in last place hits two dice blocks. The game reads how many from
-- data.numberOfRolls (1 in memory); the feature makes the reads 2. P1 (a computer) takes its turn on Chilly Waters.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players = h.data, h.players

-- P1's roll on turn `turn`, P1 with p1_coins and the others with 10: the most dice blocks the game read, and the
-- frame it first read 2
local function roll(turn, p1_coins)
  data.currentTurn = turn
  for i = 0, 3 do players[i].coins = i == 0 and p1_coins or 10 end
  local most, two_at = 0, nil
  test.on_read(addr_of(data, "numberOfRolls"), "u8", function(v)
    most = math.max(most, v)
    if v == 2 and two_at == nil then two_at = test.frame() end
  end)
  t.wait_until(h.condition("moving"), "P1's roll", 900)
  return most, two_at
end

M.tests = {
  -- P1, last with 0 coins on turn 2, hits two blocks
  {name = "last_place_double_roll.last", config = {last_place_double_roll = true}, state = "mp3/chilly/turn1",
   run = function()
    local most = roll(2, 0)
    t.eq(most, 2, "the dice blocks the game read")
    t.screenshot("after two blocks")
  end},

  -- P1, ahead of the others (20 coins to 10), hits one
  {name = "last_place_double_roll.not_last", config = {last_place_double_roll = true}, state = "mp3/chilly/turn1",
   run = function()
    t.eq(roll(2, 20), 1, "the dice blocks the game read")
  end},

  -- On turn 1, last place hits one
  {name = "last_place_double_roll.turn1", config = {last_place_double_roll = true}, state = "mp3/chilly/turn1",
   run = function()
    t.eq(roll(1, 0), 1, "the dice blocks the game read")
  end},
}

return M
