-- balance_super_hard_cpu: Super Hard computers play some mini-games (Toadstool Titan at Normal, others at Hard) at a
-- lower level: the mini-game reads their difficulty as that level
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game, players = h.data, h.game, h.players
local CPU = game.CPU_DIFFICULTY

-- The round's roulette (4-player) landed on this 4-player mini-game, with every player a Super Hard computer:
-- the difficulties the mini-game reads until 120 frames after the first, as a set
local function difficulties_in(scene)
  local v = test.vars()
  v.read = {}
  for i = 0, 3 do
    players[i].cpuDifficulty = CPU.SUPER_HARD
    test.on_read(addr_of(players[i], "cpuDifficulty"), "u8", function(value)
      if data.currentScene == scene then
        if not v.read[value] then t.note("read P", i + 1, "'s difficulty from ", string.format("%08X", emu.pc()),
                                         ": ", value) end
        v.read[value] = true
        v.any = true
      end
    end)
  end
  h.force_mini_game(scene)
  h.start_mini_game(scene)
  t.wait_until(function() return v.any end, "a difficulty read", 1200)
  t.wait(120)
  t.screenshot("the mini-game")
  return v.read
end

local function set(list)
  local s = {}
  for _, e in ipairs(list) do s[e] = true end
  return s
end

local function check_read(read, expected)
  local got, want = {}, {}
  for value in pairs(read) do got[#got + 1] = value end
  for value in pairs(expected) do want[#want + 1] = value end
  table.sort(got)
  table.sort(want)
  t.eq(table.concat(got, ","), table.concat(want, ","), "the difficulties read")
end

M.tests = {
  -- Toadstool Titan reads a Super Hard computer's difficulty as Normal
  {name = "balance_super_hard_cpu.toadstool_titan", config = {balance_super_hard_cpu = true},
   state = "mp3/chilly/round_end", seconds = 30, run = function()
    check_read(difficulties_in(h.SCENE.TOADSTOOL_TITAN), set {CPU.NORMAL})
  end},

  -- Cheep Cheep Chase reads it as Hard
  {name = "balance_super_hard_cpu.cheep_cheep_chase", config = {balance_super_hard_cpu = true},
   state = "mp3/chilly/round_end", seconds = 30, run = function()
    check_read(difficulties_in(h.SCENE.CHEEP_CHEEP_CHASE), set {CPU.HARD})
  end},

  -- Other mini-games, like Aces High, read Super Hard
  {name = "balance_super_hard_cpu.others", config = {balance_super_hard_cpu = true},
   state = "mp3/chilly/round_end", seconds = 30, run = function()
    check_read(difficulties_in(h.SCENE.ACES_HIGH), set {CPU.SUPER_HARD})
  end},

  -- Without the feature, Toadstool Titan reads Super Hard
  {name = "balance_super_hard_cpu.off", config = {}, state = "mp3/chilly/round_end", seconds = 30,
   run = function()
    check_read(difficulties_in(h.SCENE.TOADSTOOL_TITAN), set {CPU.SUPER_HARD})
  end},
}

return M
