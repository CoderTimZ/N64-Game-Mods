-- final_results_do_not_proceed: the final results wait for A and Z held together (A alone doesn't leave them)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, SCENE, PAD = h.data, h.SCENE, t.PAD

-- Presses buttons on controller 1 (10 frames of every 30) until the final results end, for at most max frames
local function press_until_results_end(buttons, max)
  local start = test.frame()
  while test.frame() - start < max and data.currentScene == SCENE.FINAL_RESULTS do
    t.hold(0, (test.frame() - start) % 30 < 10 and buttons or 0)
    t.wait()
  end
  t.release(0)
end

-- (the final results, as they start, P1 human)
local STATE = "mp3/end/final_results"

M.tests = {
  -- A alone, for 15 seconds: the results stay
  {name = "final_results_do_not_proceed.a", config = {final_results_do_not_proceed = true}, state = STATE,
   frames = 1200, seconds = 20, run = function()
    press_until_results_end(PAD.A, 900)
    t.screenshot("the final results after A")
    t.eq(h.scene_name(data.currentScene), "FINAL_RESULTS", "the scene after A")
  end},

  -- A and Z: the results end
  {name = "final_results_do_not_proceed.a_z", config = {final_results_do_not_proceed = true}, state = STATE,
   frames = 1200, seconds = 20, run = function()
    press_until_results_end(PAD.A | PAD.Z, 900)
    t.check(data.currentScene ~= SCENE.FINAL_RESULTS, "A and Z didn't leave the final results")
  end},

  -- (off: A ends them)
  {name = "final_results_do_not_proceed.off", state = STATE, frames = 1200, seconds = 20, run = function()
    press_until_results_end(PAD.A, 900)
    t.check(data.currentScene ~= SCENE.FINAL_RESULTS, "A didn't leave the final results")
  end},
}

return M
