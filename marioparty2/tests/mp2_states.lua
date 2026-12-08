-- Mario Party 2's save state recipes (see rmg.test): from boot to a party on Western Land, its first turn, and the end
-- of the game. They're made with every feature off, the first time a test needs one. Raise a recipe's version
-- when you change it (the states made from it are made again too).
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local SCENE, data = h.SCENE, h.data

M.states = {
  -- Mario Land's destinations, the cursor free on Rules Land (its description, message 0xCD). From boot: the title
  -- (START), then Toad's welcome (0xB9, two pages).
  {name = "mp2/menu", version = 1, make = function()
    -- (after the reset, memory still has the last game's scene a moment)
    t.wait_until(function() return data.currentScene == SCENE.BOOT or data.currentScene == SCENE.OPENING_CREDITS end,
                 "the boot")
    h.steps("until:scene=OPENING_CREDITS until:scene=TITLE_SCREEN mash:START:notscene=TITLE_SCREEN " ..
            "until:msg=0x00B9 w30 A w40 A until:msg=0x00CD")
  end},

  -- Western Land's setup, as it starts (the destinations: left 0xC6 Pirate Land, up 0xC5 Western Land, A)
  {name = "mp2/setup", from = "mp2/menu", version = 1, make = function()
    h.steps("push:-80,0:msg=0x00C6 push:0,80:msg=0x00C5 mash:A:scene=GAME_SETUP")
  end},

  -- The setup takes the defaults (A), message by message: 0x52 Toad, 0x54 how many play (0x55: 1 player and 3
  -- computers), 0x59 the player's character (Mario), 0x5A the computers' (Luigi, Peach, Yoshi: 0x5E-0x60), 0x67 their
  -- skill (0x68 all normal), 0x69 turns (0x6A 20), 0x6D bonus stars (0x6F on), 0x71 "Are these settings OK?" (yes),
  -- 0x73 "Let's go!"
  -- The player's character choice
  {name = "mp2/characters", from = "mp2/setup", version = 1, make = function()
    h.steps("until:msg=0x0052 mash:A:msg=0x0059")
  end},

  -- "Are these settings OK?": A starts the party
  {name = "mp2/settings_ok", from = "mp2/characters", version = 1, make = function()
    h.steps("mash:A:msg=0x0071")
  end},

  -- Western Land's opening, as it starts (Mario and 3 normal computers, 20 turns, bonus stars)
  {name = "mp2/western/opening", from = "mp2/settings_ok", version = 1, make = function()
    h.steps("mash:A:msg=0x0073 mash:A:scene=START_BOARD")
  end},

  -- The first turn, just before it starts: the board loaded. The opening (A's): 0x4E0, 0x4E1, the dice blocks for the
  -- turn order (random: which player is which of Mario, Luigi, Peach and Yoshi isn't fixed), 0x4DA-0x4DF, the board's
  -- first load, 0x6AF "Let me show you where the first Star is located", and the board loads again. Then every player
  -- is made a computer, player n on controller n (in memory): P1 rolls by itself about 200 frames later (who's a
  -- computer counts from the turn's start), and a test makes a player human where it needs one.
  {name = "mp2/western/turn1", from = "mp2/western/opening", version = 2, make = function()
    h.steps("mash:A:board mash:A:scene=TRANSITION until:board")
    for i = 0, 3 do h.set_cpu(i, true, i) end
  end},

  -- The end of the game, for a game of 1 turn (its turns set in memory)
  -- Turn 1's last move done, every player a computer that rolled 1 (all on the Blue Space after the start, so the
  -- round's mini-game is 4-player): the round's end, the roulette next
  {name = "mp2/round_end", from = "mp2/western/turn1", version = 1, make = function()
    h.all_cpu_rolls_1()
    local v = test.vars()
    test.on_exec(h.ROULETTE_LAND, function() v.landed = true end)
    t.wait_until(function() return data.currentPlayerIndex == 3 end, "P4's turn", 60 * 60)
    t.wait_until(function() return h.steps_left() == 1 end, "P4's move", 60 * 60)
    t.wait_until(function() return h.steps_left() == 0 end, "P4's move to end", 600)
    t.check(not v.landed, "the roulette landed already")
  end},

  -- The last turn's mini-game results (the game made 1 turn long)
  {name = "mp2/last_results", from = "mp2/round_end", version = 1, make = function()
    data.totalTurns = data.currentTurn
    h.all_cpu()
    h.play_until(function() return data.currentScene == SCENE.MINI_GAME_RESULTS end, "the mini-game's results")
  end},

  -- Past the results, the stats final, just before FINISH_BOARD (which picks and gives the bonus stars, then ranks the
  -- players): a test can set the stats and scores here
  {name = "mp2/board_end", from = "mp2/last_results", version = 1, make = function()
    h.play_until(function() return data.currentScene ~= SCENE.MINI_GAME_RESULTS end, "the results' end", 900)
  end},

  -- The final results, as they start: the bonus stars are added to the players' stars about 300 frames in
  {name = "mp2/final_results", from = "mp2/board_end", version = 1, make = function()
    h.play_until(function() return data.currentScene == SCENE.FINAL_RESULTS end, "the final results")
  end},
}

return M
