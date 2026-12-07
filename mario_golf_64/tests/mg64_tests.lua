-- Mario Golf's tests (test mode: see rmg.test), from the D plugins' test/mg64test.d. make_tee_state makes the state
-- the others load, from boot (once); expand_meet_area and improve_maple check what the game reads with the features on
-- (N64TEST_CONFIG="expand_meet_area=true;improve_maple=true") or off.
local t = require "rmg.test"
local game = require "mario_golf_64"

local M = {}

-- The state the tests start from, in the test emulator's folder: Toad Tournament (one player, Plum, clubs 0 to 13),
-- hole 1, the first shot with the driver, before the swing
local STATE_TEE = "TestStates/mg64-tee.st"

-- From boot to STATE_TEE: the title, the main menu, one player, Plum, Toad Tournament
local TO_TEE = "wait400 START wait60 START wait60 START wait90 A wait60 A wait60 A wait60 A wait60 A wait60 A wait300"

-- A full swing: start, the power, the impact
local SWING = "A wait20 A wait15 A wait400"

-- Runs steps: waitN, load:<file>, save:<file>, or buttons (t.PAD's names, joined by +: held for 10 frames, then 30
-- without; shots: a screenshot after each)
local function run_steps(steps, shots)
  for step in string.gmatch(steps, "%S+") do
    local frames = step:match("^wait(%d+)$")
    if frames then
      t.wait(tonumber(frames))
    elseif step:sub(1, 5) == "load:" then
      t.load_state(step:sub(6))
    elseif step:sub(1, 5) == "save:" then
      t.save_state(step:sub(6))
    else
      local buttons = 0
      for b in string.gmatch(step, "[^+]+") do
        t.check(t.PAD[b] ~= nil, "unknown button " .. b)
        buttons = buttons | t.PAD[b]
      end
      t.hold(0, buttons)
      t.wait(10)
      t.hold(0, 0)
      t.wait(30)
      t.release(0)
      if shots then t.screenshot(step) end
    end
  end
end

-- What the game read from the club table, and the reads that weren't what the features should have made them
local function new_reads() return {count = {}, wrong = {}, clubs = {}} end

local function check_reads(reads, name)
  local n = reads.count[name] or 0
  t.note(name, ": ", n, " reads")
  t.check(n > 0, "the game didn't read any club's " .. name)
  local wrong = {}
  for i = 1, math.min(#reads.wrong, 10) do wrong[i] = reads.wrong[i] end
  t.check(#reads.wrong == 0, "reads that weren't changed as expected: " .. table.concat(wrong, "; "))
end

-- Checks the value the game reads from a club's field (after the features' hooks, which come first) against what it
-- is in memory
local function expect_read(reads, clubs, club, field, type, expected)
  local addr = addr_of(clubs[club], field)
  test.on_read(addr, type, function(v)
    reads.count[field] = (reads.count[field] or 0) + 1
    reads.clubs[club] = true
    local raw = mem[type](addr)
    local want = expected(raw)
    if v ~= want and #reads.wrong < 100 then
      reads.wrong[#reads.wrong + 1] = string.format("club %d's %s is %d, read as %d, not %d", club, field, raw, v, want)
    end
  end)
end

local function scaled(factor) return function(v) return math.floor(v * factor) end end

M.tests = {
  {name = "make_tee_state", run = function()
    run_steps(TO_TEE, false)
    local clubs = game.players()[0].clubs
    t.check(clubs[0] == 0 and clubs[13] == 13, "P1 isn't Plum (clubs 0 to 13)")
    t.save_state(STATE_TEE)
  end},

  -- The game reads the clubs' fields itself during a shot, and the feature changes what it reads
  {name = "expand_meet_area", run = function()
    t.load_state(STATE_TEE)
    local reads = new_reads()
    local clubs = game.clubs()
    for i = 0, 191 do
      expect_read(reads, clubs, i, "meetArea", "u16", function(m)
        if config.expand_meet_area then return m // 2 + 59 end
        return m
      end)
    end
    run_steps("A", false)
    t.screenshot("swing meter")
    run_steps("wait20 A wait15 A wait400", false)
    check_reads(reads, "meetArea")
  end},

  -- Plum gets Maple's clubs (28 to 41), so the shot uses theirs
  {name = "improve_maple", run = function()
    t.load_state(STATE_TEE)
    local player = game.players()[0]
    for i = 0, 13 do player.clubs[i] = 28 + i end
    local reads = new_reads()
    local clubs = game.clubs()
    for i = 0, 191 do
      local maple = config.improve_maple and 28 <= i and i < 42
      expect_read(reads, clubs, i, "distance", "u16", scaled(maple and 1.08 or 1))
      expect_read(reads, clubs, i, "powerSpeed", "u32", scaled(maple and 1.125 or 1))
      expect_read(reads, clubs, i, "normalSpeed", "u32", scaled(maple and 1.125 or 1))
    end
    run_steps("wait30", false)
    t.screenshot("Maple's driver")
    run_steps(SWING, false)
    t.screenshot("after the shot")
    check_reads(reads, "distance")
    check_reads(reads, "normalSpeed")
    local others = {}
    for c in pairs(reads.clubs) do
      if c < 28 or c >= 42 then others[#others + 1] = c end
    end
    t.check(#others == 0, "clubs other than Maple's were read: " .. table.concat(others, ", "))
  end},

  -- The steps in N64TEST_ARG, from boot, with a screenshot after each button press
  {name = "explore", run = function() run_steps(t.arg(), true) end},
}

return M
