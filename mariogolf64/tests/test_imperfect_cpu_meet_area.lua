-- imperfect_cpu_meet_area: a computer player's shot is hit close to the perfect impact point, not always on it. P1
-- (Plum) is made a computer as the course starts (mg64/course: the turn reads it as it starts), and swings by itself.
local t = require "rmg.test"
local h = require "mg64_test"
local feature = require "imperfect_cpu_meet_area"

local M = {}

local function make_cpu() h.game.players()[0].cpu = 1 end

M.tests = {
  -- Within 2 of the perfect frame, and set by the feature
  {name = "imperfect_cpu_meet_area.near_perfect", config = {imperfect_cpu_meet_area = true}, state = "mg64/course",
   run = function()
    local impacts = h.watch_impacts()
    make_cpu()
    local i = h.wait_for_impact(impacts, 1800)
    t.check(math.abs(i.gauge - h.PERFECT) <= 2, "the impact is at " .. i.gauge .. ", not near " .. h.PERFECT)
    t.check(i.set == i.gauge, "the feature didn't set the impact")
  end},

  -- Its spread: the feature's own function, 40 times. On the perfect frame about two thirds of the time, the rest
  -- within 2.
  {name = "imperfect_cpu_meet_area.spread", config = {imperfect_cpu_meet_area = true}, state = "mg64/course",
   run = function()
    local samples = h.sample_impacts(feature.cpu_swing, 40)
    make_cpu()
    t.wait_until(function() return #samples > 0 end, "the impact", 1800)
    local perfect, far = h.spread(samples, 2)
    t.check(#far == 0, "impacts far from the perfect frame: " .. t.show(far))
    t.check(perfect >= 15 and perfect <= 35, perfect .. " of 40 on the perfect frame (about 27 expected)")
  end},

  -- (the control: without it, the computer hits the perfect impact point)
  {name = "imperfect_cpu_meet_area.off", state = "mg64/course", run = function()
    local impacts = h.watch_impacts()
    make_cpu()
    t.eq(h.wait_for_impact(impacts, 1800).gauge, h.PERFECT, "the impact")
  end},

  -- A human's swing is left alone (with no impact press, at the meter's end)
  {name = "imperfect_cpu_meet_area.human", config = {imperfect_cpu_meet_area = true}, state = "mg64/tee",
   run = function()
    local impacts = h.watch_impacts()
    h.swing(h.FULL, false)
    t.eq(h.wait_for_impact(impacts).gauge, h.END, "the human's impact")
  end},
}

return M
