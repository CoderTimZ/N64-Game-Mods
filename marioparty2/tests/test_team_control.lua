-- team_control: a computer whose teammate is human on a lower-numbered controller is played with that controller.
-- Set up on Western Land's first turn: P1 a computer on controller 2, P1's teammate the human on
-- controller 1, the others computers on controllers 3 and 4.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local players, mp = h.players, h.mp

local function set_up()
  local mate = h.mate_of(0)
  local port = 2
  for i = 0, 3 do
    if i == mate then
      h.set_cpu(i, false, 0)
    elseif i == 0 then
      h.set_cpu(i, true, 1)
    else
      h.set_cpu(i, true, port)
      port = port + 1
    end
  end
  h.force_roll(1)
end

M.tests = {
  -- P1 isn't a computer any more, and doesn't hit the dice block by itself (a computer does about 200 frames after
  -- the state); controller 1's A (the turn's banner, then the block) hits it
  {name = "team_control.plays", config = h.teams {team_control = true}, state = "mp2/western/turn1", run = function()
    set_up()
    t.wait(400)
    t.check(not mp.is_cpu(0), "P1 is still a computer")
    t.eq(h.steps_left(), 0, "the steps left before A")
    t.screenshot("P1 waiting for controller 1")
    h.steps("mash:A:moving")
  end},

  -- (the control: P1 stays a computer and hits the block by itself)
  {name = "team_control.off", config = h.teams(), state = "mp2/western/turn1", run = function()
    set_up()
    t.wait_until(h.condition("moving"), "P1's roll", 400)
    t.check(mp.is_cpu(0), "P1 isn't a computer")
  end},
}

return M
