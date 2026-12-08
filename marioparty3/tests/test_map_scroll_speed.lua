-- map_scroll_speed: the board map (R on a turn) scrolls faster: the speed the map view sets as it opens (f12 at
-- 0x80100350, the call of its setter) is multiplied, and so is how far the view moves while the stick is held
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local SCROLL = 0x80100350    -- The map view, setting its scroll speed (jal 0x800E9AC8, f12 = 4.0)
local SET_SPEED = 0x800E9AC8 -- ... the setter (stores f12 at 0x80102DBC)
local VIEW_X = 0x801049F8    -- The map view's x (f32), while it scrolls (up as it scrolls left)

-- P1 (made human) opens the map with R and holds the stick left (the view opens at the board's right edge): the speed
-- the map view set as it opened, and how far the view's x moves in 2 frames (the game runs at 30 fps) while held
local function scroll()
  h.set_cpu(0, false)
  local speed
  test.on_exec(SET_SPEED, function()
    if gpr.ra & 0xFFFFFFFF == SCROLL + 8 then speed = fpr.f12 end
  end)
  h.steps("until:msg=0x3002 w60 R w30")
  t.check(speed ~= nil, "the map view didn't set its scroll speed")
  t.hold(0, 0, -127, 0)
  t.wait(10)
  local x = mem.f32(VIEW_X)
  t.wait(2)
  local moved = mem.f32(VIEW_X) - x
  t.note("Speed ", speed, ", the view moved ", moved, " in 2 frames")
  return speed, moved
end

M.tests = {
  -- Twice as fast: the speed is 8 (not 4), and the view moves 32 every 2 frames (not 16)
  {name = "map_scroll_speed.faster", config = {map_scroll_speed = true, map_scroll_speed_multiplier = 2},
   state = "mp3/chilly/turn1", run = function()
    local speed, moved = scroll()
    t.eq(speed, 8, "the map's scroll speed")
    t.eq(moved, 32, "the view's movement in 2 frames")
    t.wait(10)
    t.screenshot("map scrolled")
    t.release(0)
  end},
  -- Off: the game's speed
  {name = "map_scroll_speed.off", state = "mp3/chilly/turn1", run = function()
    local speed, moved = scroll()
    t.eq(speed, 4, "the map's scroll speed")
    t.eq(moved, 16, "the view's movement in 2 frames")
    t.release(0)
  end},
}

return M
