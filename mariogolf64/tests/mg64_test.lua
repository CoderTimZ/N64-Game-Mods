-- What Mario Golf's tests share: the game's data, conditions for rmg.test's steps, the tee state's clubs and swings,
-- the impact, and the club table's reads. (A module of the tests folder with no tests of its own.)
local t = require "rmg.test"
local game = require "mariogolf64"

local M = {}

M.game = game
local L = game.layout()
M.L = L

-- g_CurrentShot.shotMode (s32): 0 a power shot, 1 a normal shot, 2 an approach shot (B switches normal and power, or
-- normal and approach near the cup); the putter's are its long, middle and short putts
M.SHOT_MODE = L.g_CurrentShot + 0x0C
M.POWER_SHOT, M.NORMAL_SHOT = 0, 1
M.POWER_GAUGE = L.g_CurrentShot + 0x04 -- g_CurrentShot.powerGaugeFrame (s32): the gauge's frame as A set the power
-- g_CurrentShot.ballPosition (s32 x, y, z): where the turn's shot starts, set as the turn starts. In course units:
M.BALL = L.g_CurrentShot + 0x1C
M.UNITS_PER_YARD = 0.9144 * 15360

-- club_panel.c's f_ShotModeChangeFrame (u8, the byte before f_ChosenPowerFill): the frame of the shot mode panel's
-- change (B, or the turn's start), 0 once done. The game takes A and B only at 0 (IsShotModeChangeDone).
M.MODE_CHANGE = L.f_ChosenPowerFill - 1

-- The swing gauge's frames: it fills to FULL (full power), empties to the PERFECT impact mark, and stops at END
M.FULL, M.PERFECT, M.END = 30, 60, 69

function M.shot_mode() return mem.s32(M.SHOT_MODE) end
function M.ball() return mem.s32(M.BALL), mem.s32(M.BALL + 8) end -- (x and z)
function M.state_word() return mem.u32(L.g_GameState) end
function M.frame_count() return mem.u32(L.g_FrameCount) end -- (the game's: it goes up every other frame)

-- What t.trace logs by default
M.TRACE = {
  {"state", L.g_GameState, "u32"},
  {"time", function() return M.frame_count() // 60 end},
  {"club", function() return game.shot().clubType end},
  {"gauge", function() return game.shot().powerCursor end},
  {"power", function() return game.shot_power() end},
  {"choice", L.f_ChoiceBoxSelection, "u32"},
  {"shotmode", M.SHOT_MODE, "s32"},
}

-- The frame the shot HUD last printed the lie's percentages (lieText: it does while the HUD is up, before the swing)
function M.watch_hud()
  local v = test.vars()
  if v.hud_frame then return end
  v.hud_frame = -1
  test.on_exec(L.lieText, function() v.hud_frame = test.frame() end)
end

function M.hud_up() return test.vars().hud_frame ~= nil and test.frame() - test.vars().hud_frame <= 2 end

-- The conditions steps can wait for: state=<n> (g_GameState: 6 on the course), notstate=<n>, updates=<n> (the game's
-- frame counter went up n times since the condition was made), teed (the turn has set the ball's position), hud (the
-- shot HUD is up), club=<slot> (the club chosen), mode=<n> (the shot's mode), settled (the shot mode panel isn't
-- changing: the game takes A and B), swinging (the swing gauge is moving), gauge=<n> (it reached n)
function M.condition(what)
  local s = what:match("^state=(%-?%d+)$")
  if s then return function() return M.state_word() == tonumber(s) end end
  local ns = what:match("^notstate=(%-?%d+)$")
  if ns then return function() return M.state_word() ~= tonumber(ns) end end
  local n = what:match("^updates=(%d+)$")
  if n then
    local from = M.frame_count()
    return function() return M.frame_count() - from >= tonumber(n) end
  end
  if what == "teed" then return function() return M.ball() ~= 0 end end
  if what == "hud" then
    M.watch_hud()
    return M.hud_up
  end
  local club = what:match("^club=(%d+)$")
  if club then return function() return game.shot().clubType == tonumber(club) end end
  local mode = what:match("^mode=(%d+)$")
  if mode then return function() return M.shot_mode() == tonumber(mode) end end
  if what == "settled" then return function() return mem.u8(M.MODE_CHANGE) == 0 end end
  if what == "swinging" then return function() return game.shot().powerCursor > 0 end end
  local gauge = what:match("^gauge=(%d+)$")
  if gauge then return function() return game.shot().powerCursor >= tonumber(gauge) end end
  error("no condition " .. what)
end

-- --- The tee shot ---

-- Gives P1 (Plum) club set `set`: clubs set * 14 to set * 14 + 13 (Plum's set is 0, Maple's 2)
function M.give_clubs(set)
  local clubs = game.players()[0].clubs
  for i = 0, 13 do clubs[i] = set * 14 + i end
end

-- Makes the shot a power shot (B)
function M.power_shot()
  t.steps("until:settled B", M.condition)
  t.eq(M.shot_mode(), M.POWER_SHOT, "the shot's mode after B")
end

-- A swing, each press checked: A starts it, A on the gauge's frame `power` (FULL by default) sets the power, and A on
-- `impact` (PERFECT by default; false: no press, the gauge runs to its end) the impact. With shot, a screenshot of
-- the gauge on its way to the impact mark.
function M.swing(power, impact, shot)
  power = power or M.FULL
  if impact == nil then impact = M.PERFECT end
  t.steps("until:settled A", M.condition)
  t.check(game.shot().powerCursor > 0, "A didn't start the swing")
  t.steps("until:gauge=" .. power .. " A", M.condition)
  t.eq(mem.s32(M.POWER_GAUGE), power, "the power's gauge frame")
  if shot then t.steps("until:gauge=40 shot", M.condition) end
  if impact then
    t.steps("until:gauge=" .. impact .. " A", M.condition)
    t.eq(game.shot().impactGaugeFrame, impact, "the impact's gauge frame")
  end
end

-- M.swing's swing, then waits for the ball to stop: how far it went from where it was (course units)
function M.measure_shot(power, impact, shot)
  local x, z = M.ball()
  M.swing(power, impact, shot)
  t.wait_until(function()
    local x2, z2 = M.ball()
    return x2 ~= x or z2 ~= z
  end, "the ball to stop", 1500)
  local x2, z2 = M.ball()
  local travel = math.floor(math.sqrt((x2 - x) ^ 2 + (z2 - z) ^ 2))
  t.note("the ball went ", travel, " (", math.floor(travel / M.UNITS_PER_YARD), " yards)")
  return travel
end

-- --- The impact: where the game reads the swing gauge's frame for it (L.impact, in the round's overlay) ---

-- Records each impact as the game reads it (after the features' hooks: a test's run after theirs): {gauge, set
-- (impactGaugeFrame: 0 unless a feature set it), frame}
function M.watch_impacts()
  local impacts = {}
  test.on_exec(L.impact, function()
    if not game.at_impact() then return end
    local shot = game.shot()
    impacts[#impacts + 1] = {gauge = shot.powerCursor, set = shot.impactGaugeFrame, frame = test.frame()}
  end)
  return impacts
end

-- Waits for the first impact (max frames): its record
function M.wait_for_impact(impacts, max)
  t.wait_until(function() return #impacts > 0 end, "the impact", max or 600)
  local i = impacts[1]
  t.note("impact: gauge ", i.gauge, ", impactGaugeFrame ", i.set)
  return i
end

-- A feature's impact choice, n times: at the first impact, sets the gauge's frame to `from` (if given) and calls
-- choose() (the feature's own function) n times, then puts the impact back as it was. (The scripts' random numbers
-- start over with each state load, so the game's one impact is the same every run.) Returns the samples (filled at
-- the impact).
function M.sample_impacts(choose, n, from)
  local samples = {}
  test.on_exec(L.impact, function()
    if not game.at_impact() or #samples > 0 then return end
    local chosen = game.shot().powerCursor
    for k = 1, n do
      if from then game.shot().powerCursor = from end
      choose()
      samples[k] = game.shot().powerCursor
    end
    game.set_impact_frame(chosen)
  end)
  return samples
end

-- How many samples are on the perfect frame, and those further than `within` from it
function M.spread(samples, within)
  local perfect, far = 0, {}
  for _, g in ipairs(samples) do
    if g == M.PERFECT then perfect = perfect + 1 end
    if math.abs(g - M.PERFECT) > within then far[#far + 1] = g end
  end
  t.note(perfect, " of ", #samples, " on the perfect frame: ", t.show(samples))
  return perfect, far
end

-- --- The club table's reads: what the game reads from it, against what the features should make it read ---

function M.new_reads() return {count = {}, wrong = {}, clubs = {}} end

-- Expects what the game reads from club's field (after the features' hooks) to be expected(the value in memory)
function M.expect_reads(reads, club, field, type, expected)
  local addr = addr_of(game.clubs()[club], field)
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

-- Checks that the game read field, and read it as expected
function M.check_reads(reads, field)
  local n = reads.count[field] or 0
  t.note(field, ": ", n, " reads")
  t.check(n > 0, "the game didn't read any club's " .. field)
  local wrong = {}
  for i = 1, math.min(#reads.wrong, 10) do wrong[i] = reads.wrong[i] end
  t.check(#reads.wrong == 0, "reads that weren't as expected: " .. table.concat(wrong, "; "))
end

function M.scaled(factor) return function(v) return math.floor(v * factor) end end

return M
