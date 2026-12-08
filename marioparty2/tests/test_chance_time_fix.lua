-- chance_time_fix: Chance Time picks two different players when two are the same character. With every player Mario
-- (configured_characters), the game picks the first Mario for both blocks; the fix picks two different ones. Chance
-- Time's overlay stores the players it picked at 0x8010D6F0 and 0x8010D924 (sb a0).
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, game, SCENE = h.data, h.game, h.SCENE

M.states = {
  -- Chance Time, as its scene starts: P1 (a computer; everyone is) landed on a ! Space on turn 1
  {name = "mp2/chance_time", from = "mp2/western/turn1", version = 1, make = function()
    h.all_cpu()
    local spaces = h.reachable_spaces(game.SPACE.CHANCE)
    t.check(#spaces > 0, "no ! Space can be reached in one step")
    h.land_on(0, spaces[1])
    t.wait_until(function() return data.currentScene == SCENE.CHANCE_TIME end, "Chance Time", 60 * 60)
  end},
}

local ALL_MARIO = {configured_characters = true, character_1 = "Mario", character_2 = "Mario", character_3 = "Mario",
                   character_4 = "Mario"}

-- The players Chance Time picked, once it has
local function picks()
  local r = {}
  local function chance_time() return data.currentScene == SCENE.CHANCE_TIME end
  test.on_exec_done(0x8010D6F0, function() if chance_time() then r[1] = data.chancePlayer1 end end)
  test.on_exec_done(0x8010D924, function() if chance_time() then r[2] = data.chancePlayer2 end end)
  t.wait_until(function() return r[1] ~= nil and r[2] ~= nil end, "the players picked", 60 * 60)
  t.note("Chance Time picked P", r[1] + 1, " and P", r[2] + 1)
  return r[1], r[2]
end

M.tests = {
  {name = "chance_time_fix.different_players", state = "mp2/chance_time",
   config = h.merge(ALL_MARIO, {chance_time_fix = true}), run = function()
    local p1, p2 = picks()
    t.check(p1 < 4 and p2 < 4, "a pick isn't a player")
    t.check(p1 ~= p2, "Chance Time picked P" .. (p1 + 1) .. " twice")
    t.wait(60)
    t.screenshot("Chance Time's players")
  end},

  -- (the control: without it, the game picks the first Mario twice)
  {name = "chance_time_fix.off", config = ALL_MARIO, state = "mp2/chance_time", run = function()
    local p1, p2 = picks()
    t.check(p1 == p2, "the game picked two players by itself")
  end},
}

return M
