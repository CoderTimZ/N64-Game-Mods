-- battle_coin_distribution: a battle's results give each place its fraction of the pot (players tied for a place
-- share its coins, a place nobody finished in gives its share to the place above), and what's left over goes to the
-- pity coins
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players = h.data, h.players

local DISTRIBUTE = 0x80105BCC -- (in the battle's results: the pot shared out, into each player's gameCoinsExtra)
local POT = 40

-- The round's mini-game skipped to a battle's results, for a pot of POT, with these places (0-3): each player's
-- coins from the pot, and the pity coins, as the results share it out. A screenshot of the results.
local function battle_results(places)
  h.skip_to_results(places, h.SCENE.BATTLE_GAME_RESULTS)
  test.on_exec(h.OVERLAY_CALL, function()
    if gpr.a0 == h.SCENE.BATTLE_GAME_RESULTS then data.battleCoinTotal = POT end
  end)
  local v = test.vars()
  test.on_exec_done(DISTRIBUTE, function()
    if v.coins or data.currentScene ~= h.SCENE.BATTLE_GAME_RESULTS then return end
    v.coins = {}
    for i = 0, 3 do v.coins[i + 1] = players[i].gameCoinsExtra end
    v.pity = data.battlePityCoins
  end)
  t.wait_until(function() return v.coins end, "the battle's results", 3000)
  t.note("places ", table.concat(places, ", "), ": coins ", table.concat(v.coins, ", "), ", pity ", v.pity)
  t.wait(60)
  t.screenshot("the battle's results")
  return v.coins, v.pity
end

local function check(coins, pity, expected, expected_pity)
  for i = 1, 4 do t.eq(coins[i], expected[i], "P" .. i .. "'s coins") end
  t.eq(pity, expected_pity, "the pity coins")
end

local HALF = {battle_coin_distribution = true, battle_coins_1st = 0.5, battle_coins_2nd = 0.3,
              battle_coins_3rd = 0.2, battle_coins_4th = 0}

M.tests = {
  -- Each place gets its fraction: 1st 50%, 2nd 30%, 3rd 20%
  {name = "battle_coin_distribution.places", config = HALF, state = "mp3/chilly/round_end", run = function()
    local coins, pity = battle_results({1, 3, 0, 2})
    check(coins, pity, {12, 0, 20, 8}, 0)
  end},

  -- Two players tied for 2nd share 2nd's and 3rd's fractions (nobody's 3rd)
  {name = "battle_coin_distribution.tie", config = HALF, state = "mp3/chilly/round_end", run = function()
    local coins, pity = battle_results({0, 1, 1, 3})
    check(coins, pity, {20, 10, 10, 0}, 0)
  end},

  -- Fractions adding up to less than 1 leave the rest to the pity coins
  {name = "battle_coin_distribution.leftover", state = "mp3/chilly/round_end",
   config = {battle_coin_distribution = true, battle_coins_1st = 0.5, battle_coins_2nd = 0.2, battle_coins_3rd = 0.1,
             battle_coins_4th = 0},
   run = function()
    local coins, pity = battle_results({0, 1, 2, 3})
    check(coins, pity, {20, 8, 4, 0}, 8)
  end},

  -- Without the feature, the game's own: 70% and 30%
  {name = "battle_coin_distribution.off", config = {}, state = "mp3/chilly/round_end", run = function()
    local coins, pity = battle_results({0, 1, 2, 3})
    check(coins, pity, {28, 12, 0, 0}, 0)
  end},
}

return M
