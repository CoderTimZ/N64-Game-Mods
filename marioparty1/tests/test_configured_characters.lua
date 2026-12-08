-- configured_characters: the setting is by panel (after the turn order): a panel with a character set is always that
-- character, from the start of the game to its end, and on a board loaded from a state made before; the other panels
-- are different characters, none of them a set one
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local players, C = h.players, h.mp.CHARACTER
local characters = h.characters

-- (from the game setup's start to the board's opening, which has the players' characters: Toad's talk takes the
-- defaults)
local function start_game()
  h.steps("until:msg=666 mash:A:scene=START_BOARD")
end

-- The panels' characters (by player, from memory) are the set ones (set: [player 1-4] = character), and the others are
-- different characters, none of them a set one
local function check_panels(set)
  local seen, list = {}, h.characters()
  t.note("Panels: ", t.show(list))
  for i = 0, 3 do
    local c = players[i].character
    if set[i + 1] then
      t.eq(c, set[i + 1], "P" .. (i + 1) .. "'s character")
    else
      t.check(c >= 0 and c <= h.game.last_character, "P" .. (i + 1) .. " has no character: " .. c)
      for _, s in pairs(set) do t.check(c ~= s, "P" .. (i + 1) .. " has a set character: " .. list[i + 1]) end
      t.check(not seen[c], "P" .. (i + 1) .. "'s character is another unset panel's: " .. list[i + 1])
      seen[c] = true
    end
  end
end

M.tests = {
  -- Set by panel: after the turn order (which moves the players around), panel 1 is Wario and panel 3 Yoshi, and
  -- panels 2 and 4 two other characters. From the board's opening (a state made before the setting: Yoshi, Mario,
  -- Luigi, Peach), through the turn order's dice blocks (585-588), to the board's first-time explanation (scene 62,
  -- which shows the panels).
  {name = "configured_characters.turn_order", config = {configured_characters = true, character_1 = "Wario",
                                                         character_3 = "Yoshi"},
   state = "mp1/dk/opening", run = function()
    t.wait(1)
    check_panels({C.WARIO, nil, C.YOSHI})
    h.steps("mash:A:scene=62 w150")
    check_panels({C.WARIO, nil, C.YOSHI})
    t.screenshot("the panels after the turn order")
  end},

  -- The same at the end of the game (states made before the setting): the board's winner, and the final results
  {name = "configured_characters.winner", config = {configured_characters = true, character_1 = "Wario",
                                                     character_3 = "Yoshi"},
   state = "mp1/dk/winner", run = function()
    t.wait(1)
    check_panels({C.WARIO, nil, C.YOSHI})
    h.steps("mash:A:scene=BOARD_WINNER w60")
    check_panels({C.WARIO, nil, C.YOSHI})
    t.screenshot("the board's winner")
  end},

  {name = "configured_characters.final_results", config = {configured_characters = true, character_1 = "Wario",
                                                            character_3 = "Yoshi"},
   state = "mp1/dk/final_results", run = function()
    t.wait(1)
    check_panels({C.WARIO, nil, C.YOSHI})
    t.wait(300)
    check_panels({C.WARIO, nil, C.YOSHI})
    t.screenshot("the final results")
  end},

  -- P1 is Wario, and P3 Yoshi, like the game's P1; the others are the game's picks
  {name = "configured_characters.setup", config = {configured_characters = true, character_1 = "Wario",
                                                    character_3 = "Yoshi"},
   state = "mp1/setup", seconds = 30, run = function()
    start_game()
    t.eq(characters(), {"WARIO", "MARIO", "YOSHI", "PEACH"}, "the characters")
    h.steps("w240")
    t.screenshot("P1 Wario, P3 Yoshi")
  end},

  -- (the control: the game's picks)
  {name = "configured_characters.off", state = "mp1/setup", seconds = 30, run = function()
    start_game()
    t.eq(characters(), {"YOSHI", "MARIO", "LUIGI", "PEACH"}, "the characters")
  end},

  -- A state made before the setting: on the board, P1 is DK as it loads, the game reads DK, and it can't write another
  {name = "configured_characters.state", config = {configured_characters = true, character_1 = "DK"},
   state = "mp1/dk/turn1", run = function()
    t.wait(1)
    t.eq(players[0].character, C.DK, "P1's character")
    -- (a game read: a byte load of P1's character, in code the test writes)
    local read = h.call_code({0x3C08800F, 0x350832B4, 0x81020000, 0x03E00008, 0}) -- lui t0, 0x800F; ori t0, 0x32B4;
    t.eq(read, C.DK, "the game's read of P1's character")                          -- lb v0, 0(t0)
    h.call_code({0x3C08800F, 0x350832B4, 0x24090004, 0xA1090000, 0x03E00008, 0}) -- t1 = WARIO; sb t1, 0(t0)
    t.eq(players[0].character, C.DK, "P1's character after the game stored Wario")
    t.wait(150)
    t.screenshot("P1 DK on the board (the models are the state's)")
  end},
}

return M
