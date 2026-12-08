-- player_info: the bingo page's player panels get a player's changes (test mode keeps what the scripts send: test.sent)
local t = require "rmg.test"
local h = require "mp1_test"
local json = require "rmg.json"

local M = {}

local data, players, SPACE = h.data, h.players, h.game.SPACE

-- The player messages sent since the last call, by player (1-4): the last of each
local function player_messages() return h.sent().players end

-- P1 (a computer) rolls 1 onto a Blue Space: 3 coins, and a blue panel
local function land_on_blue()
  h.land_next_on(0, h.reachable_spaces(SPACE.BLUE)[1])
  player_messages()
  t.wait_until(function() return players[0].coins == 13 end, "P1's 3 coins", 1200)
  t.wait(30)
  return player_messages()
end

M.tests = {
  {name = "player_info.blue_space", config = {player_info = true}, state = "mp1/dk/turn1", run = function()
    local p1 = land_on_blue()[1]
    t.check(p1 ~= nil, "P1 wasn't sent")
    t.note("P1: ", json.encode(p1))
    t.eq(p1.coins, 13, "P1's coins sent")
    t.eq(p1.color, "BLUE", "P1's panel color sent")
    t.eq(p1.chr, h.character_name(players[0].character), "P1's character sent")
  end},

  -- The final results add the bonus stars (outside the scenes where star changes are sent): the bingo page gets the
  -- stars with them. P1 (2 stars) has all three bonus stars.
  {name = "player_info.final_results", config = {player_info = true}, state = "mp1/dk/final_results", run = function()
    players[0].stars = 2
    for i = 0, 3 do data.bonusStars[i] = i == 0 and 3 or 0 end
    player_messages()
    local p1
    t.wait_until(function()
      p1 = player_messages()[1] or p1
      return p1 ~= nil
    end, "P1 sent in the final results", 600)
    t.note("P1: ", json.encode(p1))
    t.eq(p1.stars, 5, "P1's stars sent")
    t.eq(players[0].stars, 5, "P1's stars")
  end},

  -- (the control: nothing is sent)
  {name = "player_info.off", state = "mp1/dk/turn1", run = function()
    for i in pairs(land_on_blue()) do t.fail("P" .. i .. " was sent") end
  end},
}

return M
