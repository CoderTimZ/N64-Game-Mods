-- always_duel: a duel can happen on any turn. On turn 1, P1 (a computer, 10 coins) rolls 1 onto the Blue Space
-- P2 stands on: the game's duel check (0x800661AC, v0) says yes, and the duel scene starts; without the feature it says
-- no.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, game, SCENE = h.data, h.game, h.SCENE
local CHECK = 0x800661AC -- beqz v0: whether a duel happens

-- P1 rolls 1 onto a Blue Space P2 stands on; the duel check's answer, once it's made
local function land_on_p2()
  local space = h.reachable_spaces(game.SPACE.BLUE)[1]
  h.place(1, space)
  h.land_on(0, space)
  local v = test.vars()
  test.on_exec_done(CHECK, function() if v.duel == nil then v.duel = gpr.v0 end end)
  t.wait_until(function() return v.duel ~= nil end, "the duel check", 1500)
  return v.duel
end

M.tests = {
  {name = "always_duel.duels", config = {always_duel = true}, state = "mp2/western/turn1", run = function()
    t.eq(land_on_p2(), 1, "the duel check")
    t.wait_until(function() return data.currentScene == SCENE.WESTERN_LAND_DUEL end, "the duel scene", 600)
    t.wait(120)
    t.screenshot("the duel")
  end},

  -- (the control: on turn 1, the game says no)
  {name = "always_duel.off", state = "mp2/western/turn1", run = function()
    t.eq(land_on_p2(), 0, "the duel check")
  end},
}

return M
