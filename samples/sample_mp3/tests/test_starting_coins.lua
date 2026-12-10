-- starting_coins (the sample package): every player has the set coins as the party starts, and the game's 10 more on the
-- first turn
local t = require "rmg.test"
local h = require "marioparty3.mp3_test"

local M = {}

local function coins()
  local list = {}
  for i = 0, 3 do list[i + 1] = h.players[i].coins end
  return list
end

M.tests = {
  {name = "starting_coins.start", config = {starting_coins = true, starting_coins_amount = 37},
   state = "mp3/settings_ok", frames = 6000, seconds = 40, run = function()
    h.steps("mash:A:msg=0x152F mash:A:scene=START_BOARD")
    t.wait(5)
    t.eq(coins(), {37, 37, 37, 37}, "the coins as the party starts")
    h.steps("mash:A:board mash:A:scene=TRANSITION until:board w120")
    t.eq(coins(), {47, 47, 47, 47}, "the coins on the first turn")
    t.screenshot("the first turn")
  end},
}

return M
