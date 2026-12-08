-- Mario Party 1's save state recipes (see rmg.test): from boot to a party on DK's Jungle Adventure, and the moments
-- the tests start from (on the board, and at the end of the game). They're made with every feature off, the first time a test needs one. Raise a
-- recipe's version when you change it (the states made from it are made again too).
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local SCENE, data = h.SCENE, h.data

local steps = h.steps

M.states = {
  -- The Mushroom Village, as it starts: a new file (the game's EEPROM empty: no file selection). The opening story
  -- is skipped with START.
  {name = "mp1/village", version = 1, make = function()
    -- (after the reset, memory still has the last game's scene a moment)
    t.wait_until(function() return data.currentScene == SCENE.LOGOS or data.currentScene == SCENE.LOGOS_2 end,
                 "the boot")
    steps("until:scene=OPENING mash:START:scene=TITLE_SCREEN mash:START:notscene=TITLE_SCREEN " ..
          "until:scene=MUSHROOM_VILLAGE")
  end},

  -- The game setup, as it starts (from the village: messages 150, 152 "This is the Warp Pipe", 153 "What will you
  -- do?", A: Depart for Adventure)
  {name = "mp1/setup", from = "mp1/village", version = 1, make = function()
    steps("until:msg=150 mash:A:msg=153 w30 A until:scene=GAME_SETUP")
  end},

  -- DK's Jungle Adventure's opening, as it starts: Toad's talk (666-671) takes the defaults, the first board (DK's),
  -- 20 turns
  {name = "mp1/dk/opening", from = "mp1/setup", version = 1, make = function()
    steps("until:msg=666 mash:A:scene=START_BOARD")
  end},

  -- The first turn, just before it starts: the board loaded again (P1's turn starts about 60 frames later; who's a
  -- computer counts from then). The opening (A's): 571 and 584-590 the dice blocks for the turn order (random: the
  -- four characters, Yoshi, Mario, Luigi and Peach, in any order), the board's first load, 1256 "Let me show you where
  -- to find the first Star", 1257, and the board loads again. Every player is then made a computer, player n on
  -- controller n (tests make the humans they need): the same whatever the turn order.
  {name = "mp1/dk/turn1", from = "mp1/dk/opening", version = 2, make = function()
    steps("mash:A:board mash:A:scene=53 until:board")
    for i = 0, 3 do
      h.set_cpu(i, true)
      h.players[i].controller = i
    end
  end},

  -- Chance Time, as its scene starts: P1 (a computer; everyone is) landed on the Blue Space after the start on turn 1,
  -- which started Chance Time as a ! Space does
  {name = "mp1/chance_time", from = "mp1/dk/turn1", version = 1, make = function()
    local space = h.reachable_spaces(h.SP.BLUE)[1]
    h.chance_time_on(space)
    h.land_next_on(0, space)
    t.wait_until(function() return data.currentScene == SCENE.CHANCE_TIME end, "Chance Time", 1800)
  end},

  -- Turn 1's last move done, every player a computer that rolled 1 (they're all on the space after the start: a Blue
  -- Space, so the round's mini-game is 4-player): the round's end, before the game counts the panels' colors
  {name = "mp1/minigames/round_end", from = "mp1/dk/turn1", version = 1, make = function()
    h.all_cpu_rolls_1()
    local v = test.vars()
    test.on_exec(addr_of(data, "determineTeams"), function() v.counted = true end)
    t.wait_until(function() return data.currentPlayerIndex == 3 end, "P4's turn", 3000)
    t.wait_until(function() return h.steps_left() == 1 end, "P4's move", 600)
    t.wait_until(function() return h.steps_left() == 0 end, "P4's move to end", 600)
    t.check(not v.counted, "the game counted the colors already")
  end},

  -- The end of the game. The last round's mini-game results, as they start: turn 20 of 20 (set on turn 1), everyone
  -- a computer rolling 1, stars 2, 1, 1, 2 (someone has a Star: the bonus stars come in FINISH_BOARD)
  {name = "mp1/dk/last_results", from = "mp1/dk/turn1", version = 1, frames = 60 * 60 * 10, seconds = 300,
   make = function()
    data.currentTurn = 20
    h.set_scores(nil, {2, 1, 1, 2})
    h.all_cpu_rolls_1()
    steps("mash:A:scene=MINI_GAME_RESULTS")
  end},

  -- The fade to the bonus scene (FINISH_BOARD, 30 frames later), which loads the players' bonus stats as it gives each
  -- bonus star (264-278, about 750 frames in for the first)
  {name = "mp1/dk/finish", from = "mp1/dk/last_results", version = 1, make = function()
    steps("mash:A:scene=53")
  end},

  -- The bonus scene's last bonus star message (278): it ranks the players about 100 frames later (by their stars and
  -- coins then), and puts them in order (h.FINAL_ORDER) with message 279, about 1480 frames later
  {name = "mp1/dk/ranking", from = "mp1/dk/finish", version = 2, make = function()
    steps("mash:A:scene=FINISH_BOARD mash:A:msg=278")
  end},

  -- The fade to the board's winner (BOARD_WINNER, 10 frames later)
  {name = "mp1/dk/winner", from = "mp1/dk/ranking", version = 1, make = function()
    steps("mash:A:scene=53")
  end},

  -- The final results, as they start (they add the bonus stars to the players' stars about 500 frames later)
  {name = "mp1/dk/final_results", from = "mp1/dk/winner", version = 1, make = function()
    steps("mash:A:scene=FINAL_RESULTS")
  end},
}

return M
