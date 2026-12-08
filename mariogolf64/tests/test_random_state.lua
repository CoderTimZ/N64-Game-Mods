-- The game's rand() always returns the scripts' random numbers (mariogolf64's random_number, no setting): as it returns,
-- what it returns is replaced (most differ from the game's own). The game's own number is v0 >> 16 as its sra runs
-- (v0 is the stored random state + 1 there; the delay slot's andi keeps 15 bits), and the scripts' number is in v0
-- where rand() returns to.
local t = require "rmg.test"
local h = require "mg64_test"

local M = {}

local L = h.L

M.tests = {
  {name = "random_state.scripts", state = "mg64/tee", seconds = 20, run = function()
    local calls, differ, values = 0, 0, {}
    t.check(L.randReturn ~= nil, "the ROM's rand() wasn't found")
    t.eq(mem.u32(L.randReturn), 0x03E00008, "the instruction at randReturn (jr ra)")
    test.on_exec(L.randReturn - 4, function()
      if calls >= 20 then return end
      calls = calls + 1
      local own = (gpr.v0 >> 16) & 0x7FFF
      t.once(gpr.ra, function()
        local v = gpr.v0
        values[v] = true
        if v ~= own then differ = differ + 1 end
      end)
    end)
    -- rand() runs at the tee (if not, a swing)
    if not t.wait_for(function() return calls >= 20 end, 300) then h.swing() end
    t.wait_until(function() return calls >= 20 end, "20 random numbers", 900)
    t.wait(2)
    local kinds = 0
    for _ in pairs(values) do kinds = kinds + 1 end
    t.check(differ >= 15, differ .. " of 20 numbers differ from the game's own")
    t.check(kinds >= 15, kinds .. " different numbers in 20")
  end},
}

return M
