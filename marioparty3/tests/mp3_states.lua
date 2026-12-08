-- Mario Party 3's save state recipes (see rmg.test): from boot to a party on Chilly Waters, and the moments the tests
-- start from. They're made with every feature off, the first time a test needs one. Raise a recipe's version when you
-- change it (the states made from it are made again too).
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local SCENE, data, players = h.SCENE, h.data, h.players
local steps = h.steps

local POPULATE = 0x800DFE90 -- The round's mini-game roulette, being filled

M.states = {
  -- The castle grounds, as the Millennium Star starts talking: a new file 1 (the game's EEPROM empty)
  {name = "mp3/castle", version = 1, make = function()
    -- (after the reset, memory still has the last game's scene a moment)
    t.wait_until(function() return data.currentScene == SCENE.BOOT or data.currentScene == SCENE.OPENING_CREDITS end,
                 "the boot")
    steps("until:scene=TITLE_SCREEN mash:START:scene=FILE_SELECTION mash:A:notscene=FILE_SELECTION " ..
          "mash:START:scene=CASTLE_GROUNDS")
  end},

  -- Party mode's setup, as it starts (from the castle: the Millennium Star's talk, the left star, no rules)
  -- (messages: 0x3100 "Ha, ha, ha!" (A's before it are lost), 0x3101 the stick's help, 0x3124 the center star's
  -- description (the hand is free), 0x3103 the left star's, 0x3109 "Want to hear the rules?" (No), 0x3117 "Let's go!")
  {name = "mp3/setup", from = "mp3/castle", version = 1, make = function()
    steps("until:msg=0x3100 mash:A:msg=0x3101 mash:A:msg=0x3124 stick:-80,0:10 until:msg=0x3103 " ..
          "mash:A:msg=0x3109 mash:A:msg=0x3117 mash:A:scene=GAME_SETUP")
  end},

  -- Party mode's setup takes the defaults (A), message by message: 0x1500 Tumble's welcome (A's before it are lost),
  -- 0x1503 how many play (0x1504: 1 player and 3 computers), 0x1508 the player's character (Mario), 0x1509 the
  -- computers' (Luigi, Peach, Daisy: 0x150D, 0x150E, 0x1512), 0x1514 their skill (all equal, 0x1517 normal), 0x1519
  -- handicap (0x151B none), 0x151D the board (0x151E Chilly Waters), 0x1524 turns (0x1525 20), 0x1530 mini-games
  -- (0x1531 any), 0x152A bonuses (0x152B on), 0x152D "Are these settings OK?" (yes), 0x152F "Let's go!"
  -- The player's character choice: the player picks next (A: Mario)
  {name = "mp3/characters", from = "mp3/setup", version = 1, make = function()
    steps("until:msg=0x1500 mash:A:msg=0x1508")
  end},

  -- "Are these settings OK?": A starts the party (the board loads after the transition)
  {name = "mp3/settings_ok", from = "mp3/characters", version = 1, make = function()
    steps("mash:A:msg=0x152D")
  end},

  -- Chilly Waters' opening, as it starts (Mario and 3 normal computers, 20 turns)
  {name = "mp3/chilly/opening", from = "mp3/settings_ok", version = 1, make = function()
    steps("mash:A:msg=0x152F mash:A:scene=START_BOARD")
  end},

  -- The first turn, just before it starts: the board loaded (P1's turn starts about 120 frames later, with message
  -- 0x3002; who's a computer counts from then). The opening (A's): 0x180C the dice blocks for the turn order (P1 the
  -- computer Luigi, P2 Peach, P3 the player's Mario, P4 Daisy), the board's first load, 0x5E00 "Let me show you where
  -- to find the first star!" (the star's messages depend on where it is), and the board loads again.
  {name = "mp3/chilly/turn1", from = "mp3/chilly/opening", version = 3, make = function()
    steps("mash:A:board mash:A:scene=TRANSITION until:board")
  end},

  -- The end of turn 1's round: P4's move done, every player a computer that rolled 1 (they're all on the space after
  -- the start: a Blue Space, so the round's mini-game is 4-player); the roulette starts about 250 frames later
  {name = "mp3/chilly/round_end", from = "mp3/chilly/turn1", version = 1, make = function()
    h.all_cpu()
    test.on_write(h.STEPS_LEFT, "s32", function(n)
      if n <= 1 or n == mem.s32(h.STEPS_LEFT) - 1 then return end
      return 1
    end)
    local v = test.vars()
    test.on_exec(POPULATE, function() v.populating = true end)
    t.wait_until(function() return data.currentPlayerIndex == 3 end, "P4's turn")
    t.wait_until(function() return h.steps_left() == 1 end, "P4's move")
    t.wait_until(function() return h.steps_left() == 0 end, "P4's move to end")
    t.check(not v.populating, "the roulette started already")
  end},

  -- P1 (a computer; everyone is), 50 coins, has rolled a 1 on turn 1 and walks past the Item Shop at space 119
  {name = "mp3/shop/walking", from = "mp3/chilly/turn1", version = 1, make = function()
    h.all_cpu()
    players[0].coins = 50
    h.move_before(0, h.SHOP_SPACE)
    h.force_roll(1)
    t.wait_until(function() return h.steps_left() == 1 end, "the roll", 60 * 30)
  end},

  -- ... and is in the shop, made Toad's: Toad's greeting (message 0x3B00), before the stock
  {name = "mp3/shop/toad", from = "mp3/shop/walking", version = 1, make = function()
    h.toads_shop()
    t.wait_until(h.condition("msg=0x3B00"), "Toad's greeting", 60 * 30)
  end},

  -- Chance Time, as its scene starts: P1 (a computer; everyone is) landed on a Chance Space on turn 1
  {name = "mp3/chance_time/start", from = "mp3/chilly/turn1", version = 1, make = function()
    h.all_cpu()
    local spaces = h.reachable_spaces(h.game.SPACE.CHANCE)
    t.check(#spaces > 0, "no Chance Space can be reached in one step")
    h.move_before(0, spaces[1])
    h.force_roll(1)
    t.wait_until(function() return data.currentScene == SCENE.CHANCE_TIME end, "Chance Time", 60 * 60)
  end},

  -- Chance Time, before its blocks stop (message 0x1B03): nothing picked yet
  {name = "mp3/chance_time/blocks", from = "mp3/chance_time/start", version = 1, make = function()
    t.wait_until(h.condition("msg=0x1B03"), "message 0x1B03", 60 * 60)
    t.check(data.chancePrize == -1 and data.chanceCharacter1 == -1 and data.chanceCharacter2 == -1,
            "something was picked already")
  end},

  -- The end of the game (see mp3_test): the last turn's mini-game results, on Chilly Waters (a game of 1 turn: its
  -- round played by 4 computers)
  {name = "mp3/end/last_results", from = "mp3/chilly/turn1", version = 1, make = function()
    data.totalTurns = data.currentTurn
    h.all_cpu()
    h.play_until(function() return data.currentScene == SCENE.MINI_GAME_RESULTS end, "the mini-game's results")
  end},

  -- ... the TRANSITION to FINISH_BOARD, as it starts: the stats are final, the bonus stars not picked yet (FINISH_BOARD
  -- starts about 10 frames later)
  {name = "mp3/end/transition", from = "mp3/end/last_results", version = 1, make = function()
    h.play_until(function() return data.currentScene == SCENE.TRANSITION end, "the transition", 1200)
  end},

  -- ... the last bonus star's message (0x1411): the bonus stars given, the ranking (h.RANKING) about 80 frames later
  {name = "mp3/end/ranking", from = "mp3/end/transition", version = 1, make = function()
    t.wait_until(h.condition("msg=0x1411"), "message 0x1411", 3600)
  end},

  -- ... the final results, as they start: P1 (controller 1) is made human (with only computers, the results go on by
  -- themselves after a second; the A check at 0x80109348 is the humans')
  {name = "mp3/end/final_results", from = "mp3/end/ranking", version = 1, make = function()
    t.wait_until(function() return data.currentScene == SCENE.FINAL_RESULTS end, "the final results", 3600)
    h.set_cpu(0, false, 0)
  end},
}

-- Runs recipes' steps, by name, in order (for tests that make them again: with a feature on, or on another ROM)
function M.make(names)
  local recipes = {}
  for _, r in ipairs(M.states) do recipes[r.name] = r end
  for _, name in ipairs(names) do
    t.note("Steps of ", name)
    recipes[name].make()
  end
end

return M
