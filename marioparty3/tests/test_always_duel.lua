-- always_duel: a duel can happen on any turn. On turn 1, P1 (a computer, 10 coins) lands where P2 stands: the game's
-- duel check (0x800FA854, v0) says yes, and the duel's roulette starts; without the feature it says no.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local game = h.game
local CHECK = 0x800FA854      -- bnez v0: whether a duel happens
local DUEL_ROULETTE = 0x800E11C0 -- The duel roulette (a0, a1: the duelists)

-- P1 (every player a computer) rolls 1 onto a Blue Space P2 stands on; the duel check's answer, once it's made
local function land_on_p2()
  h.all_cpu()
  local space = h.reachable_spaces(game.SPACE.BLUE)[1]
  h.put(1, h.find_reachable(space))
  h.move_before(0, space)
  h.force_roll(1)
  local v = test.vars()
  test.on_exec_done(CHECK, function() v.duel = v.duel or gpr.v0 end)
  t.wait_until(function() return v.duel ~= nil end, "the duel check", 1200)
  return v.duel
end

M.tests = {
  {name = "always_duel.duels", config = {always_duel = true}, state = "mp3/chilly/turn1", run = function()
    local duelists
    test.on_exec(DUEL_ROULETTE, function() duelists = {gpr.a0, gpr.a1} end)
    t.eq(land_on_p2(), 1, "the duel check")
    t.wait_until(function() return duelists ~= nil end, "the duel roulette", 1200)
    t.eq(duelists, {0, 1}, "the duelists")
    t.wait(60)
    t.screenshot("duel roulette")
  end},

  -- (the control: on turn 1, the game says no)
  {name = "always_duel.off", state = "mp3/chilly/turn1", run = function()
    t.eq(land_on_p2(), 0, "the duel check")
  end},
}

return M
