-- Mario Golf's save state recipes (see rmg.test), made with every feature off, the first time a test needs one. Raise
-- a recipe's version when you change it (the states made from it are made again too).
local t = require "rmg.test"
local h = require "mg64_test"

local M = {}

M.states = {
  -- A second after boot, on the intro. (The menus are played from this state loaded, not straight on from the reset:
  -- the recompiler doesn't always run the game the same way after a reset, and the loading after the play modes calls
  -- rand() a call more or less, which changes the course's wind. From a state loaded it runs the same every time.)
  {name = "mg64/boot", version = 1, make = function()
    t.wait(60)
  end},

  -- Toad Tournament, hole 1 (Toad Highlands), as the course starts: Plum (one player, clubs 0 to 13), before the
  -- turn sets the shot up (so a test can still make P1 a computer). From boot: the intro, the title (START), the main
  -- menu (one player), the character select (Plum), the play modes (Tournament), the course select (Toad Tournament),
  -- and the hole's flyover (g_GameState goes 13, 2, 3, 12, 4, then 6 on the course). (The menus have no variable
  -- that tells them apart, so their presses are timed: from boot, every time the same.)
  {name = "mg64/course", from = "mg64/boot", version = 2, make = function()
    t.steps("w340 START w60 START w60 START w90 A w60 A w60 A w60 A w60 A w60 A w60 until:state=6", h.condition)
    local clubs = h.game.players()[0].clubs
    t.check(clubs[0] == 0 and clubs[13] == 13, "P1 isn't Plum (clubs 0 to 13)")
  end},

  -- The first shot, with the driver, as it can start: the ball is on the tee, the shot HUD has slid in, and the game
  -- takes A (the swing) and B (a power shot) at once
  {name = "mg64/tee", from = "mg64/course", version = 3, make = function()
    t.steps("until:teed until:settled w60", h.condition)
  end},
}

return M
