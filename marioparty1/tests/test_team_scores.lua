-- team_scores: teammates share coins and stars (mp1_test's teams: two teams of two in DK's party, whatever the turn
-- order; the controls have the teams too)
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local data, players, mp, game = h.data, h.players, h.mp, h.game
local SP, SCENE = game.SPACE, game.SCENE

local mate_of = h.mate_of

-- The scores (see h.scores) with P1 and its teammate at a, the others at b ("30c 1s")
local function team_scores(a, b)
  return table.concat(h.by_team(0, a, b), ", ")
end

-- Teammates whose coins or stars differ
local function team_problems()
  local problems = {}
  for p = 0, 3 do
    for _, q in ipairs(mp.teammates(p)) do
      if q > p and (players[p].coins ~= players[q].coins or players[p].stars ~= players[q].stars) then
        problems[#problems + 1] = string.format("teammates P%d (%s) and P%d (%s) differ", p + 1,
          players[p].coins .. "c " .. players[p].stars .. "s", q + 1, players[q].coins .. "c " .. players[q].stars .. "s")
      end
    end
  end
  return problems
end

-- P1 (a computer) lands on `space` (rolling 1), with these scores, and the board's event: the scene it leads to
-- starts, then the board comes back
local function land_for_event(space, coins, stars, scene)
  h.set_scores(coins, stars)
  h.land_next_on(0, space)
  t.wait_until(function() return data.currentScene == scene end, h.scene_name(scene), 1800)
  t.wait_until(function() return game.is_board_scene() end, "the board again", 60 * 60)
  t.wait(30)
end

M.tests = {
  -- P1 rolls 1 onto a Blue Space: 3 coins for P1, and the teammate's coins follow
  {name = "team_scores.blue_space", config = h.teams({team_scores = true}), state = "mp1/dk/turn1", run = function()
    local q = mate_of(0)
    h.land_next_on(0, h.reachable_spaces(SP.BLUE)[1])
    t.wait_until(function() return players[0].coins == 13 end, "P1's 3 coins", 1200)
    t.wait(2)
    t.eq(players[q].coins, 13, "the teammate's coins")
    for i = 1, 3 do
      if i ~= q then t.eq(players[i].coins, 10, "P" .. (i + 1) .. "'s coins") end
    end
    t.screenshot("P1 and teammate at 13 coins")
  end},

  -- (the control: the teammate's coins stay)
  {name = "team_scores.off", config = h.teams(), state = "mp1/dk/turn1", run = function()
    local q = mate_of(0)
    h.land_next_on(0, h.reachable_spaces(SP.BLUE)[1])
    t.wait_until(function() return players[0].coins == 13 end, "P1's 3 coins", 1200)
    t.wait(2)
    t.eq(players[q].coins, 10, "the teammate's coins")
  end},

  -- The Bowser Space event that sets everyone's coins to the average (forced: the roulette's result is made 2), P1
  -- landing on Bowser Space 16: 40 for P1's team and 10 for the other become 25 each (the event moves coins one at a
  -- time, which isn't synced)
  {name = "team_scores.bowser_average", config = h.teams({team_scores = true}), state = "mp1/dk/turn1", seconds = 40,
   run = function()
    for _, a in ipairs({0x800D670C, 0x800D6710}) do
      test.on_write(a, "s32", function(v) if v >= 0 then return 2 end end)
    end
    t.eq(h.space_type(16), SP.BOWSER, "space 16")
    land_for_event(16, h.by_team(0, 40, 10), {0, 0, 0, 0}, SCENE.BOWSER)
    t.note("Scores: ", h.scores())
    for i = 0, 3 do t.eq(players[i].coins, 25, "P" .. (i + 1) .. "'s coins") end
  end},

  -- Chance Time between teammates (its players made P1 and P1's teammate, with different scores, so any outcome would
  -- change them) changes nothing
  {name = "team_scores.chance_time", config = h.teams({team_scores = true}), state = "mp1/chance_time", seconds = 40,
   run = function()
    local before = M.chance_time_between_teammates()
    t.eq(h.scores(), before, "the scores")
  end},

  -- (the control: the same Chance Time without the feature changes the scores)
  {name = "team_scores.chance_time_off", config = h.teams(), state = "mp1/chance_time", seconds = 40, run = function()
    local before = M.chance_time_between_teammates()
    t.check(h.scores() ~= before, "the scores didn't change")
  end},

  -- At the end of the game (as the board's winner starts, the bonus stars are made the teams'), each team gets each
  -- bonus star once: P1's team ties for the Coin Star (both teammates the most coins), the other team's players win
  -- the Game Star and the Happening Star: 1 bonus star for each of P1's team, 2 for each of the other's
  {name = "team_scores.bonus_stars", config = h.teams({team_scores = true}), state = "mp1/dk/winner", run = function()
    local B = game.BONUS
    local o = h.opponents(0)
    local mini, happening = {0, 0, 0, 0}, {0, 0, 0, 0}
    mini[o[1] + 1], happening[o[2] + 1] = 200, 4
    h.set_stats({[B.MINI_GAME] = mini, [B.COIN] = h.by_team(0, 60, 10), [B.HAPPENING] = happening})
    h.steps("mash:A:scene=BOARD_WINNER w5")
    t.eq(h.bonus_stars(), h.by_team(0, 1, 2), "the bonus stars")
  end},

  -- Boo (DK's space 10), with only P1's team holding coins and stars: Boo can't steal from P1's teammate, so nobody
  -- loses any
  {name = "team_scores.boo_teammate", config = h.teams({team_scores = true}), state = "mp1/dk/turn1", seconds = 40,
   run = function()
    M.pass_boo(h.by_team(0, 30, 0), h.by_team(0, 1, 0))
    t.eq(h.scores(), team_scores("30c 1s", "0c 0s"), "the scores")
  end},

  -- (the control: without the feature, P1's computer steals from its teammate)
  {name = "team_scores.boo_teammate_off", config = h.teams(), state = "mp1/dk/turn1", seconds = 40, run = function()
    M.pass_boo(h.by_team(0, 30, 0), h.by_team(0, 1, 0))
    local q = mate_of(0)
    t.check(players[q].coins < 30 or players[q].stars < 1, "P1's teammate lost nothing")
  end},

  -- Boo with the opponents holding coins too: P1's computer steals from them, never from its teammate, and the
  -- teammate gets what P1 got
  {name = "team_scores.boo_opponents", config = h.teams({team_scores = true}), state = "mp1/dk/turn1", seconds = 40,
   run = function()
    M.pass_boo(h.by_team(0, 30, 20), {1, 1, 1, 1})
    local problems = team_problems()
    t.check(#problems == 0, table.concat(problems, "; "))
    local o = h.opponents(0)[1]
    t.check(players[o].coins < 20 or players[o].stars < 1, "Boo didn't steal from the opponents")
    local q = mate_of(0)
    t.check(players[q].coins >= 30 and players[q].stars >= 1, "P1's teammate lost some")
  end},
}

-- Chance Time (as it starts) between P1 and its teammate, P1 at 30 coins and 2 stars, the teammate at 20 and 1, the
-- others at 5 and 1; the scores before it, once the board is back
function M.chance_time_between_teammates()
  local q = mate_of(0)
  local coins, stars = {5, 5, 5, 5}, {1, 1, 1, 1}
  coins[1], stars[1], coins[q + 1] = 30, 2, 20
  h.set_scores(coins, stars)
  local before = h.scores()
  for k, field in ipairs({"chancePlayer1", "chancePlayer2"}) do
    test.on_write(addr_of(data, field), "u8", function() return k == 1 and 0 or q end)
  end
  t.wait_until(function() return game.is_board_scene() end, "the board again", 60 * 60)
  t.wait(30)
  t.note("Outcome ", data.chanceOutcome, "; scores ", before, " -> ", h.scores())
  return before
end

-- P1 (a computer) passes Boo (DK's space 10: put two spaces before it, P1 rolls 2), with these scores; the scores
-- after Boo's scene, back on the board
function M.pass_boo(coins, stars)
  local c, k = h.find_reachable(10)
  t.check(c >= 0 and k >= 2, "Boo's space can't be reached")
  local p = players[0]
  p.currentChainIndex, p.currentSpaceIndex, p.nextChainIndex, p.nextSpaceIndex = c, k - 2, c, k - 1
  h.force_roll(2)
  h.set_scores(coins, stars)
  t.wait_until(function() return data.currentScene == SCENE.BOO end, "Boo", 1800)
  t.wait_until(function() return game.is_board_scene() end, "the board again", 60 * 60)
  t.wait(30)
  t.note("Scores: ", h.scores())
end

return M
