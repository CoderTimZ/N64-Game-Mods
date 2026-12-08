-- The test harness's own checks (rmg.test): a test runs, and its settings are the ones it asks for
local t = require "rmg.test"

local M = {}

M.tests = {
  {name = "harness.runs", run = function()
    t.wait(30)
    t.check(test.frame() > 0, "no frames")
  end},
  {name = "harness.config", config = {turn_counter = true}, run = function()
    t.eq(config.turn_counter, true, "turn_counter")
    t.eq(config.lucky_spaces, false, "lucky_spaces")
    t.eq(config.chance_time_fix, false, "chance_time_fix (on by default)")
  end},
}

return M
