-- (development) explore.steps runs N64TEST_ARG's steps ("from=<recipe> <steps>", see rmg.test's steps), tracing the
-- game (mp1_test's TRACE and every message the game loads), then logs where the game is: for writing recipes and
-- tests. More words: human:<player 1-4> and cpu:<player> (makes the player one), find=all (find_vars: every value, not
-- just small ones). With snap:<tag> steps, it lists the variables that tell the tags apart (rmg.test's find_vars).
--   tools\test.ps1 mp1 explore.steps -Notes -Arg "from=mp1/dk/turn1 human:1 A w60 shot"
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local arg = test.arg or ""
local from = arg:match("from=(%S+)")

M.tests = {
  {name = "explore.steps", state = from, frames = 60 * 60 * 30, seconds = 60, run = function()
    test.vars().trace_steps = true
    t.trace(h.TRACE)
    h.watch_messages()
    if not from then test.reset() end
    for word in arg:gmatch("%S+") do
      local kind, n = word:match("^(%a+):(%d)$")
      if kind == "human" or kind == "cpu" then
        t.note("step ", word)
        h.set_cpu(tonumber(n) - 1, kind == "cpu")
      elseif word == "spaces" then
        for s = 0, h.data.spaceCount - 1 do
          local c, k = h.find_reachable(s)
          t.note(string.format("space %d: %s%s%s", s, h.game.SPACE_NAMES[h.space_type(s)] or "?",
                               c >= 0 and string.format(", chain %d/%d", c, k) or ", not reachable",
                               h.event_list(s) ~= 0 and ", events" or ""))
        end
        for i = 0, 3 do t.note("P", i + 1, " on space ", h.space_of(i), ", controller ", h.players[i].controller) end
      elseif not word:find("^from=") and not word:find("^find=") then
        t.steps(word, h.condition)
      end
    end
    t.note("Now: ", h.describe())
    t.screenshot("end")
    for _, line in ipairs(t.find_vars({max = 60, small = not arg:find("find=all")})) do t.note("var ", line) end
  end},
}

return M
