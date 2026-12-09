-- team_scores: teammates share coins and stars (the teams of mp2_test's teams(): Mario and Luigi, and Peach and Yoshi,
-- the party's characters, whichever players they are)
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local players, mp = h.players, h.mp

local function scores(i) return players[i].coins .. "c " .. players[i].stars .. "s" end

-- P2's turn starts, P2 at 25 coins and 2 stars, the teammate at 10 and 0 (set as the state loads; P1 rolls 1 first):
-- whether the teammate gets P2's score
local function turn_start()
  local q = h.mate_of(1)
  players[1].coins, players[1].stars = 25, 2
  players[q].coins, players[q].stars = 10, 0
  h.force_roll(1)
  t.wait_until(function() return h.data.currentPlayerIndex == 1 end, "P2's turn", 1500)
  t.wait(1)
  return q
end

M.tests = {
  {name = "team_scores.turn_start", config = h.teams {team_scores = true}, state = "mp2/western/turn1", run = function()
    local q = turn_start()
    t.eq(scores(q), scores(1), "the teammate's score")
    t.eq(players[q].stars, 2, "the teammate's stars")
  end},

  {name = "team_scores.turn_start_off", config = h.teams(), state = "mp2/western/turn1", run = function()
    local q = turn_start()
    t.eq(players[q].stars, 0, "the teammate's stars")
  end},

  -- P1 (a computer) rolls 1 onto a Blue Space: 3 coins for P1, and the teammate's coins follow
  {name = "team_scores.blue_space", config = h.teams {team_scores = true}, state = "mp2/western/turn1", run = function()
    local q = h.mate_of(0)
    h.land_on_blue()
    t.wait(2)
    t.eq(players[q].coins, 13, "the teammate's coins")
    for i = 1, 3 do
      if i ~= q then t.eq(players[i].coins, 10, "P" .. (i + 1) .. "'s coins") end
    end
    t.screenshot("P1 and teammate at 13 coins")
  end},

  -- Every character on the Red Team: P1's 3 coins go to everyone
  {name = "team_scores.one_team", state = "mp2/western/turn1",
   config = {team_scores = true, team_mario = "Red Team", team_luigi = "Red Team", team_peach = "Red Team",
             team_yoshi = "Red Team", team_wario = "Red Team", team_dk = "Red Team"}, run = function()
    t.eq(#mp.teammates(0), 3, "P1's teammates")
    h.land_on_blue()
    t.wait(2)
    t.eq({players[1].coins, players[2].coins, players[3].coins}, {13, 13, 13}, "P2-P4's coins")
  end},

  -- The final results give each player their team's bonus stars, each bonus star once (team_scores works them out from
  -- the stats as the results add them): everyone at 1 star; P1's team ties for the Coin Star (both teammates the most
  -- coins), the other team's players win the Game Star and the Happening Star. So 2 stars for P1's team, 3 for the
  -- other.
  {name = "team_scores.bonus_stars", config = h.teams {team_scores = true}, state = "mp2/final_results",
   run = function()
    local others = {}
    for i = 0, 3 do
      if mp.team(i) ~= mp.team(0) then others[#others + 1] = i end
    end
    t.eq(#others, 2, "the other team's players")
    local stats = {[others[1]] = {minigameCoins = 50}, [others[2]] = {happeningSpaces = 4}}
    for _, i in ipairs(mp.team_members(0)) do stats[i] = {maxCoins = 60} end
    h.set_stats(stats)
    h.set_scores(nil, {1, 1, 1, 1})
    t.wait_until(function() return players[0].stars ~= 1 end, "P1's bonus stars", 600)
    t.wait(330) -- (the screen shows them later)
    t.screenshot("final results: P1's team 2 stars, the others 3")
    t.eq(h.stars(), h.by_team(0, 2, 3), "the stars")
  end},
}

return M
