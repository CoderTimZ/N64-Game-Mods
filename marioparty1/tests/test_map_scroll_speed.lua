-- map_scroll_speed: the board map (B at the dice block) scrolls at the multiplier times the normal speed: the speed
-- the map view's scroll call at 0x80058F5C gets (f12; the feature changes it there). P1 is made human (controller 1)
-- on DK's first turn.
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local SCROLL = 0x80058F5C

-- P1 opens the map at the dice block and scrolls it up (B, then the stick up, until it scrolls); the scroll speed
local function scroll_speed()
  h.set_cpu(0, false)
  local speeds = {}
  test.on_exec(SCROLL, function() speeds[#speeds + 1] = fpr.f12 end)
  for _ = 1, 10 do
    t.press(0, t.PAD.B)
    t.wait(40)
    t.hold(0, 0, 0, 80)
    t.wait(20)
    t.release(0)
    if #speeds > 0 then break end
  end
  t.check(#speeds > 0, "the map didn't scroll")
  return speeds[1]
end

M.tests = {
  {name = "map_scroll_speed.faster", config = {map_scroll_speed = true, map_scroll_speed_multiplier = 2.5},
   state = "mp1/dk/turn1", run = function()
    local speed = scroll_speed()
    t.note("Scroll speed ", speed)
    t.check(math.abs(speed - 10) < 0.001, "the map's scroll speed is " .. speed .. ", not 10")
    t.screenshot("the map after scrolling up")
  end},

  -- (the control: the normal speed)
  {name = "map_scroll_speed.off", state = "mp1/dk/turn1", run = function()
    local speed = scroll_speed()
    t.check(math.abs(speed - 4) < 0.001, "the map's scroll speed is " .. speed .. ", not 4")
    t.screenshot("the map after scrolling up")
  end},
}

return M
