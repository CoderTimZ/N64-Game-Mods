-- expand_meet_area: the game reads every club's meet area halfway towards the same size (m // 2 + 59).
--
-- The field is the decomp's Club.lieRatingPercent (+0x14). The meet area is the lie's span: GetLieRating rates the club
-- from the surface's digit for its type, times the percent (rounded, 1 to 5); the swing meter draws a bar 2 * rating - 1
-- steps wide (GetLieSpan), and an impact within rating - 1 steps of the mark hits cleanly, while one further out is a
-- mishit that loses most of the ball's speed (f_ImpactEffects). From the tee the driver's digit is 3, so:
--   Plum's clubs (0 to 13, 150%): rating 5, clean within 4 steps; with the feature, 134%: rating 4, within 3
--   set 9's clubs (126 to 139, 50%): rating 2, clean within 1 step; with the feature, 84%: rating 3, within 2
local t = require "rmg.test"
local h = require "mg64_test"

local M = {}

-- What the game reads as each club's meet area while the shot HUD is up (it draws the bar every frame)
local function meet_area_reads(expected)
  local reads = h.new_reads()
  for i = 0, 191 do h.expect_reads(reads, i, "meetArea", "u16", expected) end
  t.wait(10)
  return reads
end

-- A clean drive goes well over this far (course units); a mishit well under it
local CLEAN = 150 * h.UNITS_PER_YARD

-- A full-power drive from the tee with club set `set`, hit `late` steps past the impact mark (with a screenshot of the
-- meet area's bar): how far the ball went
local function drive(set, late)
  h.give_clubs(set)
  return h.measure_shot(h.FULL, h.PERFECT + late, true)
end

local function clean(travel)
  t.check(travel >= CLEAN, string.format("a mishit: the ball went %d yards", travel // h.UNITS_PER_YARD))
end

local function mishit(travel)
  t.check(travel < CLEAN, string.format("a clean hit: the ball went %d yards", travel // h.UNITS_PER_YARD))
end

M.tests = {
  {name = "expand_meet_area.reads", config = {expand_meet_area = true}, state = "mg64/tee", run = function()
    h.check_reads(meet_area_reads(function(m) return m // 2 + 59 end), "meetArea")
  end},

  -- (the check's control: without it, the game reads the table as it is)
  {name = "expand_meet_area.off", state = "mg64/tee", run = function()
    h.check_reads(meet_area_reads(function(m) return m end), "meetArea")
  end},

  -- A small meet area gets bigger: 2 steps late is a mishit for set 9's driver, but clean with the feature
  {name = "expand_meet_area.wider", config = {expand_meet_area = true}, state = "mg64/tee", run = function()
    clean(drive(9, 2))
  end},
  {name = "expand_meet_area.wider_off", state = "mg64/tee", run = function() mishit(drive(9, 2)) end},

  -- A big one gets smaller: 4 steps late is clean for Plum's driver, but a mishit with the feature
  {name = "expand_meet_area.narrower", config = {expand_meet_area = true}, state = "mg64/tee", run = function()
    mishit(drive(0, 4))
  end},
  {name = "expand_meet_area.narrower_off", state = "mg64/tee", run = function() clean(drive(0, 4)) end},
}

return M
