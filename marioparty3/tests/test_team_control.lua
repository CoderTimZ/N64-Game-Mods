-- team_control: a computer whose teammate is human on a lower-numbered controller is played with that controller.
-- Set up on Chilly Waters' first turn: P1 a computer on controller 2, P1's teammate the human on controller 1, the
-- others computers on controllers 3 and 4. (h.teams: Mario and Luigi against Peach and Daisy.)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local players, mp = h.players, h.mp

local function set_up()
  local mate = h.mate_of(0)
  local port = 2
  for i = 0, 3 do
    if i == mate then
      h.set_cpu(i, false, 0)
    else
      h.set_cpu(i, true)
      players[i].controller = i == 0 and 1 or port
      if i ~= 0 then port = port + 1 end
    end
  end
  h.force_roll(1)
  t.wait_until(h.condition("msg=0x3002"), "P1's turn", 600)
end

M.tests = {
  -- P1 isn't a computer any more, and doesn't hit the dice block by itself (a computer does about 100 frames into its
  -- turn); controller 1's A hits it
  {name = "team_control.plays", config = h.teams{team_control = true}, state = "mp3/chilly/turn1", run = function()
    set_up()
    t.check(not mp.is_cpu(0), "P1 is still a computer")
    t.wait(150)
    t.eq(h.steps_left(), 0, "the steps left before A")
    h.steps("mash:A:moving")
  end},

  -- (the control: P1 stays a computer and hits the block by itself)
  {name = "team_control.off", config = h.teams(), state = "mp3/chilly/turn1", run = function()
    set_up()
    t.check(mp.is_cpu(0), "P1 isn't a computer")
    t.wait_until(h.condition("moving"), "P1's roll", 200)
  end},
}

return M
