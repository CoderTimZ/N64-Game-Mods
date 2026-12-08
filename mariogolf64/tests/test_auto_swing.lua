-- auto_swing: a swing whose meter reaches its end without the impact press is hit close to the perfect impact point
local t = require "rmg.test"
local h = require "mg64_test"
local feature = require "auto_swing"

local M = {}

-- A full-power swing with no impact press: the impact as the game reads it
local function swing_without_impact()
  local impacts = h.watch_impacts()
  h.swing(h.FULL, false)
  return h.wait_for_impact(impacts).gauge
end

M.tests = {
  {name = "auto_swing.near_perfect", config = {auto_swing = true}, state = "mg64/tee", run = function()
    local gauge = swing_without_impact()
    t.check(math.abs(gauge - h.PERFECT) <= 3, "the impact is at " .. gauge .. ", not near " .. h.PERFECT)
  end},

  -- Its spread: the feature's own function, 40 times from the meter's end. On the perfect frame about half the time,
  -- the rest within 3.
  {name = "auto_swing.spread", config = {auto_swing = true}, state = "mg64/tee", run = function()
    local samples = h.sample_impacts(feature.swing, 40, h.END)
    h.swing(h.FULL, false)
    t.wait_until(function() return #samples > 0 end, "the impact", 600)
    local perfect, far = h.spread(samples, 3)
    t.check(#far == 0, "impacts far from the perfect frame: " .. t.show(far))
    t.check(perfect >= 10 and perfect <= 30, perfect .. " of 40 on the perfect frame (about 20 expected)")
  end},

  -- (the control: without it, the shot is hit at the meter's end)
  {name = "auto_swing.off", state = "mg64/tee", run = function()
    t.eq(swing_without_impact(), h.END, "the impact")
  end},

  -- A pressed impact is left alone
  {name = "auto_swing.pressed", config = {auto_swing = true}, state = "mg64/tee", run = function()
    local impacts = h.watch_impacts()
    h.swing(h.FULL, 50)
    t.eq(h.wait_for_impact(impacts).gauge, 50, "the impact")
  end},
}

return M
