-- percentages: the HUD shows the lie's one percentage (its range's two, blended as the game scales the shot's speed by
-- them: 100% for putts, lower in the rain), a bit to the right, and the shot distance at the chosen power
local t = require "rmg.test"
local h = require "mg64_test"
local rmath = require "rmg.math"

local M = {}

local game, L = h.game, h.L

-- What the HUD's sprintf of the lie's percentages gets the next n times (after the features' hooks: the test's run
-- after theirs): {format, a2, a3, x (the text's x, from lieTextDraw)}
local function lie_prints(n)
  local prints, x = {}, nil
  test.on_exec(L.lieTextDraw, function() x = gpr.a1 end)
  test.on_exec(L.lieText, function()
    if #prints < n then prints[#prints + 1] = {format = mem.string(gpr.a1), a2 = gpr.a2, a3 = gpr.a3} end
  end)
  t.wait_until(function() return #prints >= n and x ~= nil end, "the HUD's percentages", 120)
  prints.x = x
  return prints
end

-- The tee's numbers without the feature: the lie's percentages, 98 and 100 ("98-100"), and the text's x (the HUD has
-- slid in)
local LOW, HIGH, X = 98, 100, 240

local function percentage(rain) return rmath.round((rain and 0.95 or 1) * (0.25 * LOW + 0.75 * HIGH)) end

M.tests = {
  -- (the numbers the others count on: without the feature, "98-100")
  {name = "percentages.off", state = "mg64/tee", run = function()
    local p = lie_prints(3)[1]
    t.eq(p.format, "%3d-%3d", "the format")
    t.eq({p.a2, p.a3}, {LOW, HIGH}, "the percentages")
  end},

  {name = "percentages.one_number", config = {percentages = true}, state = "mg64/tee", run = function()
    local prints = lie_prints(3)
    local p = prints[3]
    t.eq(p.format, "%3d%%", "the format")
    t.eq(p.a2, percentage(false), "the percentage")
    t.screenshot("the tee's percentage")
  end},

  -- The format is put back once printed (the game's other uses of it are untouched)
  {name = "percentages.format_restored", config = {percentages = true}, state = "mg64/tee", run = function()
    local format
    test.on_exec(L.lieText, function() format = gpr.a1 end)
    local done = false
    test.on_exec(L.lieTextDraw, function() if format then done = true end end)
    t.wait_until(function() return done end, "the HUD's print", 120)
    t.eq(mem.string(format), "%3d-%3d", "the format after the print")
  end},

  -- The text is moved 15 to the right
  {name = "percentages.moved", config = {percentages = true}, state = "mg64/tee", run = function()
    t.eq(lie_prints(3).x, X + 15, "the text's x")
  end},

  {name = "percentages.off_x", state = "mg64/tee", run = function()
    t.eq(lie_prints(3).x, X, "the text's x without the feature")
  end},

  -- In the rain, 95%
  {name = "percentages.rain", config = {percentages = true}, state = "mg64/tee", run = function()
    mem.set_u32(L.g_HoleSetup + 0x20, 1)
    t.check(game.is_raining(), "it isn't raining")
    t.eq(lie_prints(3)[3].a2, percentage(true), "the percentage in the rain")
  end},

  -- A putt is always 100% (80% in the rain): each D-pad down picks the next club, from the driver (club slot 0) to the
  -- putter (13)
  {name = "percentages.putter", config = {percentages = true}, state = "mg64/tee", run = function()
    for slot = 1, 13 do
      t.steps("DOWN")
      t.eq(game.shot().clubType, slot, "the club after D-pad down")
    end
    t.eq(game.shot().clubType, game.PUTTER, "the club")
    t.eq(lie_prints(3)[3].a2, 100, "the putter's percentage")
    mem.set_u32(L.g_HoleSetup + 0x20, 1)
    t.eq(lie_prints(3)[3].a2, 80, "the putter's percentage in the rain")
  end},

  -- The shot distance on the HUD is the club's, times the chosen power / 30, once there is one
  {name = "percentages.power", config = {percentages = true}, state = "mg64/tee", run = function()
    local plain, wrong, scaled = nil, {}, 0
    for _, a in ipairs(L.shotDistance) do
      test.on_exec(a, function()
        local power = game.shot_power()
        if power == 0 then
          plain = gpr.v0
        elseif plain then
          scaled = scaled + 1
          local want = plain * power // 30
          if gpr.v0 ~= want and #wrong < 5 then wrong[#wrong + 1] = gpr.v0 .. " at power " .. power .. ", not " .. want end
        end
      end)
    end
    t.wait_until(function() return plain ~= nil end, "the shot distance", 120)
    t.note("the club's distance: ", plain)
    h.swing(20, false)
    t.wait(20)
    t.check(scaled > 0, "the distance wasn't printed with a power")
    t.check(#wrong == 0, "distances: " .. table.concat(wrong, "; "))
    t.screenshot("the distance at the power")
  end},
}

return M
