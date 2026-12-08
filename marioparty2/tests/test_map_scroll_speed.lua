-- map_scroll_speed: the board map scrolls faster: the speed the map view passes on as it opens (f12 at 0x80067944) is
-- multiplied. Without the feature it's 3.5, and 30 frames of the stick held up move the map 210 units.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data = h.data
local SCROLL = 0x80067944

-- P1 (made human) opens the map with R (after the turn's banner) and holds the stick up for 30 frames: the speeds the
-- map view passed on, and how far the map moved
local function scroll()
  h.set_cpu(0, false, 0)
  local speeds = {}
  test.on_exec(SCROLL, function() speeds[#speeds + 1] = fpr.f12 end)
  h.steps("w300 A w100 R w60")
  local y = data.mapY
  t.hold(0, 0, 0, 80)
  t.wait(30)
  t.release(0)
  t.wait(2)
  t.note("speeds ", t.show(speeds), "; moved ", data.mapY - y)
  return speeds, data.mapY - y
end

M.tests = {
  -- Twice as fast: 7, and 420 units
  {name = "map_scroll_speed.faster", config = {map_scroll_speed = true, map_scroll_speed_multiplier = 2},
   state = "mp2/western/turn1", run = function()
    local speeds, moved = scroll()
    t.eq(speeds, {7.0}, "the map's speed")
    t.eq(moved, 420.0, "how far the map moved")
    t.screenshot("the map")
  end},

  -- (the control)
  {name = "map_scroll_speed.off", state = "mp2/western/turn1", run = function()
    local speeds, moved = scroll()
    t.eq(speeds, {3.5}, "the map's speed")
    t.eq(moved, 210.0, "how far the map moved")
  end},
}

return M
