-- (development) explore.steps runs N64TEST_ARG's steps ("from=<recipe> <steps>", see rmg.test's steps), tracing the
-- game (mp2_test's TRACE and every message the game loads), then logs where the game is: for writing recipes and
-- tests. More words: human:<player 1-4> and cpu:<player> (makes the player one), find=all (find_vars: every value, not
-- just small ones). With snap:<tag> steps, it lists the variables that tell the tags apart (rmg.test's find_vars).
--   tools\test.ps1 mp2 explore.steps -Notes -Arg "from=mp2/western/turn1 human:1 A w60 shot"
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local arg = test.arg or ""
local from = arg:match("from=(%S+)")

M.tests = {
  {name = "explore.steps", state = from, frames = 60 * 60 * 30, seconds = 30, run = function()
    test.vars().trace_steps = true
    t.trace(h.TRACE)
    h.watch_messages()
    if not from then test.reset() end
    for word in arg:gmatch("%S+") do
      local kind, n, port = word:match("^(%a+):(%d):?(%d?)$")
      if kind == "human" or kind == "cpu" then
        t.note("step ", word)
        h.set_cpu(tonumber(n) - 1, kind == "cpu", port ~= "" and tonumber(port) - 1 or nil)
      elseif not word:find("^from=") and not word:find("^find=") then
        h.steps(word)
      end
    end
    t.note("Now: ", h.describe())
    t.screenshot("end")
    for _, line in ipairs(t.find_vars({max = 60, small = not arg:find("find=all")})) do t.note("var ", line) end
  end},
}

return M
