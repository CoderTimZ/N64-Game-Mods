-- The game's random numbers are always the scripts' (mp_lib's random_byte, no setting): as the game's random byte
-- routine returns, the byte it returns is replaced (most differ from the game's own), while the random state it
-- stores still follows the game's own sequence
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local game, data = h.game, h.data

-- Random bytes the game asks for in the state's first 1800 frames (at least): the round's end, where the mini-game
-- roulette asks for 8 in about 120 frames
local N = 8

M.tests = {
  {name = "random_state.scripts", state = "mp1/minigames/round_end", run = function()
    local calls, differ, values, lcg = 0, 0, {}, 0
    local seed, last
    t.eq(mem.u32(game.RANDOM_BYTE_RETURN), 0x03E00008, "the instruction at RANDOM_BYTE_RETURN (jr ra)")
    -- The game's own byte, from the state the routine just stored (it returns the state + 1's bits 16 to 23), and the
    -- scripts' byte in v0 where the routine returns to
    test.on_exec(game.RANDOM_BYTE_RETURN, function()
      if calls >= N then return end
      calls = calls + 1
      seed = mem.u32(addr_of(data, "randomState"))
      local own = ((seed + 1) >> 16) & 0xFF
      if last and seed == (last * 0x41C64E6D + 0x3039) & 0xFFFFFFFF then lcg = lcg + 1 end
      last = seed
      t.once(gpr.ra, function()
        local v = gpr.v0
        values[v] = true
        if v ~= own then differ = differ + 1 end
      end)
    end)
    t.wait_for(function() return calls >= N end, 1800)
    t.check(calls >= N, "only " .. calls .. " random bytes in 1800 frames")
    t.wait(2)
    local kinds = 0
    for _ in pairs(values) do kinds = kinds + 1 end
    t.check(differ >= N // 2, differ .. " of " .. N .. " bytes differ from the game's own")
    t.check(kinds >= N // 4, kinds .. " different bytes in " .. N)
    t.eq(lcg, N - 1, "steps of the stored state that follow the game's own sequence")
  end},
}

return M
