-- team_scores: teammates share coins and stars (the tests' teams, h.teams: Mario and Luigi against Peach and Daisy;
-- by default everyone plays alone)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local players, mp, SPACE = h.players, h.mp, h.game.SPACE

local function scores(i) return players[i].coins .. "c " .. players[i].stars .. "s" end

local function stars()
  local list = {}
  for i = 0, 3 do list[i + 1] = players[i].stars end
  return list
end

-- At the end of the game, before the bonus stars (the stats are final): everyone at 1 star; P1's team ties for the
-- Coin Star (both teammates the most coins), the other team's players win the Mini-Game Star and the Happening Star.
-- Each of P1's team gets 1 bonus star, each of the other's 2.
local function bonus_stars()
  local mates = mp.team_members(0)
  local others = {}
  for i = 0, 3 do
    if mp.team(i) ~= mp.team(0) then others[#others + 1] = i end
  end
  t.check(#mates == 2 and #others == 2, "the teams aren't two of two")
  for i = 0, 3 do
    local p = players[i]
    p.stars, p.miniGameCoins, p.maxCoins, p.happeningSpaces = 1, 0, 10, 0
  end
  for _, i in ipairs(mates) do players[i].maxCoins = 60 end
  players[others[1]].miniGameCoins, players[others[2]].happeningSpaces = 50, 4
end

-- P2's turn starts (the game writes whose turn it is; P1's first turn was set before the state), P2 at 25 coins and 2
-- stars, the teammate at 10 and 0 (set in memory as the state loads; P1 rolls 1 first): whether the teammate gets
-- P2's score. (Stars tell, since nothing on P1's turn gives any; P1's space can change coins, P2's too if they're
-- teammates.)
local function turn_start()
  local q = h.mate_of(1)
  players[1].coins, players[1].stars = 25, 2
  players[q].coins, players[q].stars = 10, 0
  h.force_roll(1)
  t.wait_until(function() return h.data.currentPlayerIndex == 1 end, "P2's turn", 1200)
  t.wait(1)
  return q
end

-- P1 rolls 1 onto a Blue Space (3 coins): teammate q's coins follow (q: nil for none), the others' stay 10
local function blue_space(q)
  local blue = h.reachable_spaces(SPACE.BLUE)
  t.check(#blue > 0, "no Blue Space can be reached")
  h.move_before(0, blue[1])
  h.force_roll(1)
  t.wait_until(function() return players[0].coins == 13 end, "P1's 3 coins", 1200)
  t.wait(2)
  if q then t.eq(players[q].coins, 13, "the teammate's coins") end
  for i = 1, 3 do
    if i ~= q then t.eq(players[i].coins, 10, "P" .. (i + 1) .. "'s coins") end
  end
end

M.tests = {
  {name = "team_scores.turn_start", config = h.teams{team_scores = true}, state = "mp3/chilly/turn1", run = function()
    local q = turn_start()
    t.eq(scores(q), scores(1), "the teammate's score")
    t.eq(players[q].stars, 2, "the teammate's stars")
  end},

  {name = "team_scores.turn_start_off", config = h.teams(), state = "mp3/chilly/turn1", run = function()
    local q = turn_start()
    t.eq(players[q].stars, 0, "the teammate's stars")
  end},

  -- P1 (a computer) rolls 1 onto a Blue Space: 3 coins for P1, and the teammate's coins follow
  {name = "team_scores.blue_space", config = h.teams{team_scores = true}, state = "mp3/chilly/turn1", run = function()
    blue_space(h.mate_of(0))
    t.screenshot("P1 and teammate at 13 coins")
  end},

  -- The teams are the settings': Mario and Peach on the red team, Luigi and Daisy on the blue one (not Mario and Luigi
  -- against Peach and Daisy, as in the other tests)
  {name = "team_scores.teams", state = "mp3/chilly/turn1",
   config = h.teams{team_scores = true, team_peach = "Red Team", team_luigi = "Blue Team"}, run = function()
    local C = mp.CHARACTER
    local partner = {[C.MARIO] = C.PEACH, [C.PEACH] = C.MARIO, [C.LUIGI] = C.DAISY, [C.DAISY] = C.LUIGI}
    local q
    for i = 1, 3 do
      if players[i].character == partner[players[0].character] then q = i end
    end
    t.check(q ~= nil, "P1's partner isn't playing")
    blue_space(q)
  end},

  -- (no teams, as by default: everyone plays alone)
  {name = "team_scores.no_teams", config = {team_scores = true}, state = "mp3/chilly/turn1", run = function()
    t.eq(#mp.teammates(0), 0, "P1's teammates")
    blue_space(nil)
  end},

  -- At the end of the game (FINISH_BOARD gives the bonus stars), each team gets each bonus star once (see
  -- bonus_stars), and every teammate gets the team's: by the ranking, P1's team has 2 stars each, the others 3
  {name = "team_scores.bonus_stars", config = h.teams{team_scores = true}, state = "mp3/end/transition",
   frames = 3600, seconds = 30, run = function()
    bonus_stars()
    h.ranked()
    t.eq(stars(), h.by_team(0, 2, 3), "the stars")
  end},
}

return M
