-- chance_time_fix: Chance Time picks two different players when two are the same character.
--
-- Chance Time picks its players by the characters its blocks stopped on: the first at 0x800FC830, the second at
-- 0x800FE1A0 (a0, stored as chancePlayer1 and chancePlayer2).
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local data, players, game = h.data, h.players, h.game

-- Watches the players Chance Time picks: test.vars().picked, {first, second} (0..3)
local function watch_picks()
  local v = test.vars()
  v.picked = {}
  test.on_exec(0x800FC830, function()
    if data.currentScene == game.SCENE.CHANCE_TIME then v.picked[1] = gpr.a0 & 0xFF end
  end)
  test.on_exec(0x800FE1A0, function()
    if data.currentScene == game.SCENE.CHANCE_TIME then v.picked[2] = gpr.a0 & 0xFF end
  end)
end

local function wait_for_picks()
  local v = test.vars()
  t.wait_until(function() return v.picked[1] ~= nil and v.picked[2] ~= nil end, "the players picked", 60 * 60)
  return v.picked[1], v.picked[2]
end

-- Every player the same character (P1's): whichever characters the blocks stop on, both are that one
local function same_characters()
  local c = players[0].character
  for i = 1, 3 do players[i].character = c end
  return c
end

M.tests = {
  {name = "chance_time_fix.different_players", config = {chance_time_fix = true}, state = "mp1/chance_time",
   seconds = 30, run = function()
    local c = same_characters()
    watch_picks()
    local p1, p2 = wait_for_picks()
    t.note("Chance Time picked P", p1 + 1, " and P", p2 + 1)
    t.check(p1 < 4 and p2 < 4, "a pick isn't a player")
    t.check(p1 ~= p2, "Chance Time picked P" .. (p1 + 1) .. " twice")
    t.wait(30)
    t.screenshot("Chance Time's players")
  end},

  -- (the control: without it, the game picks the first of them twice)
  {name = "chance_time_fix.off", state = "mp1/chance_time", seconds = 30, run = function()
    same_characters()
    watch_picks()
    local p1, p2 = wait_for_picks()
    t.note("Chance Time picked P", p1 + 1, " and P", p2 + 1)
    t.check(p1 == p2, "the game picked two players by itself")
  end},
}

return M
