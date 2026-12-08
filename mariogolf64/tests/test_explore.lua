-- (development) explore.steps runs N64TEST_ARG's steps ("from=<recipe> <steps>", see rmg.test's steps), tracing the
-- game (mg64_test's TRACE), then lists the variables snap:<tag> steps tell apart (rmg.test's find_vars; find=all: every
-- value, not just small ones): for writing recipes and tests.
--   tools\test.ps1 mg64 explore.steps -Notes -Arg "from=mg64/tee A w20 shot"
local t = require "rmg.test"
local h = require "mg64_test"

local M = {}

local arg = test.arg or ""
local from = arg:match("from=(%S+)")

M.tests = {
  {name = "explore.steps", state = from, frames = 60 * 60 * 30, seconds = 30, run = function()
    if arg == "" then return t.note("no steps (N64TEST_ARG)") end -- (in a run of all the tests)
    test.vars().trace_steps = true
    t.trace(h.TRACE)
    if not from then test.reset() end
    for word in arg:gmatch("%S+") do
      if not word:find("^from=") and not word:find("^find=") and not word:find("^range=") then
        t.steps(word, h.condition)
      end
    end
    t.screenshot("end")
    -- (range=0x80000000-0x80200000: only there; many snapshots of all of RDRAM go over a call's instruction limit)
    local low, high = arg:match("range=(0x%x+)%-(0x%x+)")
    local opts = {max = 60, small = not arg:find("find=all"), from = tonumber(low), to = tonumber(high)}
    for _, line in ipairs(t.find_vars(opts)) do t.note("var ", line) end
  end},
}

return M
