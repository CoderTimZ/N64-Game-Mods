-- turn_counter: the counter's window on the board shows the turn, and follows it
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game = h.data, h.game

local function counter() return state_of("turn_counter") end

-- (the counter is up: made, and not being made again)
local function counter_up()
  t.wait_until(function() return counter().counter >= 0 and not counter().busy end, "the counter", 300)
end

M.tests = {
  -- On the board, the counter shows "1 / 20" in the window it made
  {name = "turn_counter.shows", config = {turn_counter = true}, state = "mp3/chilly/turn1", run = function()
    counter_up()
    local c = counter()
    t.eq(c.shown, "<YELLOW>1 / 20<RESET>", "the counter's text")
    t.check(game.window_group(c.counter) == c.group, "the counter's window isn't the one it made")
    -- (the board fades in as P1's turn starts)
    t.wait_until(h.condition("msg=0x3002"), "P1's turn", 600)
    t.screenshot("turn 1")
  end},

  -- When the turn changes, the counter shows the new one
  {name = "turn_counter.follows", config = {turn_counter = true}, state = "mp3/chilly/turn1", run = function()
    counter_up()
    data.currentTurn = 7
    t.wait_until(function() return counter().shown == "<YELLOW>7 / 20<RESET>" and counter().counter >= 0 end,
                 "the counter to show turn 7", 300)
    t.check(game.window_group(counter().counter) == counter().group, "the counter's window isn't the one it made")
  end},
}

return M
