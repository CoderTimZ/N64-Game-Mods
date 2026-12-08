-- improve_maple: Maple's clubs (28 to 41) read 8% further and 12.5% faster (both the power shot's speed and the normal
-- shot's); no other club changes. Plum gets Maple's clubs, so the tee shot uses Maple's driver. The game launches the
-- ball at the speed for the shot's mode (club->power[shotMode]), so a faster club sends it further.
local t = require "rmg.test"
local h = require "mg64_test"

local M = {}

-- How far from the tee (course units) Maple's driver sends the ball with h.swing's swing, without the feature: the off
-- tests check these
local TRAVEL = {normal = 3140493, power = 3434879}

-- A full-power tee shot with Maple's clubs (a power shot if power_shot): what the game read from the clubs, and how far
-- the ball went
local function maple_shot(on, power_shot)
  h.give_clubs(2)
  local reads = h.new_reads()
  for i = 0, 191 do
    local maple = on and 28 <= i and i < 42
    h.expect_reads(reads, i, "distance", "u16", h.scaled(maple and 1.08 or 1))
    h.expect_reads(reads, i, "powerSpeed", "u32", h.scaled(maple and 1.125 or 1))
    h.expect_reads(reads, i, "normalSpeed", "u32", h.scaled(maple and 1.125 or 1))
  end
  if power_shot then h.power_shot() end
  return reads, h.measure_shot()
end

local function only_maples(reads)
  local others = {}
  for c in pairs(reads.clubs) do
    if c < 28 or c >= 42 then others[#others + 1] = c end
  end
  t.check(#others == 0, "clubs other than Maple's were read: " .. table.concat(others, ", "))
end

-- In the air, 12.5% faster comes out 7 or 8% further
local function further(travel, without)
  t.check(travel >= without * 1.05,
    string.format("the ball went %d, not 5%% further than the unchanged club's %d", travel, without))
end

M.tests = {
  {name = "improve_maple.normal_shot", config = {improve_maple = true}, state = "mg64/tee", run = function()
    local reads, travel = maple_shot(true, false)
    h.check_reads(reads, "distance")
    h.check_reads(reads, "normalSpeed")
    only_maples(reads)
    further(travel, TRAVEL.normal)
  end},

  -- A power shot reads the club's power speed
  {name = "improve_maple.power_shot", config = {improve_maple = true}, state = "mg64/tee", run = function()
    local reads, travel = maple_shot(true, true)
    h.check_reads(reads, "distance")
    h.check_reads(reads, "powerSpeed")
    only_maples(reads)
    further(travel, TRAVEL.power)
  end},

  -- (the controls: without it, Maple's clubs read as they are, and the ball goes TRAVEL's distances)
  {name = "improve_maple.off", state = "mg64/tee", run = function()
    local reads, travel = maple_shot(false, false)
    h.check_reads(reads, "distance")
    h.check_reads(reads, "normalSpeed")
    t.eq(travel, TRAVEL.normal, "how far the ball went")
  end},

  {name = "improve_maple.off_power", state = "mg64/tee", run = function()
    local reads, travel = maple_shot(false, true)
    h.check_reads(reads, "powerSpeed")
    t.eq(travel, TRAVEL.power, "how far the ball went")
  end},
}

return M
