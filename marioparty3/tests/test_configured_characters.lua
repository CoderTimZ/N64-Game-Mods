-- configured_characters: a player with a character set is always that character, from the start of the game on (two
-- players can be the same one), and on a board loaded from a state made before
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local players, C = h.players, h.mp.CHARACTER

local function characters()
  local list = {}
  for i = 0, 3 do list[i + 1] = h.character_name(players[i].character) end
  return list
end

-- The panels' characters (by player, from memory) are the set ones (set: [player 1-4] = character), and the others are
-- different characters, none of them a set one
local function check_panels(set)
  local seen, list = {}, characters()
  t.note("Panels: ", t.show(list))
  for i = 0, 3 do
    local c = players[i].character
    if set[i + 1] then
      t.eq(c, set[i + 1], "P" .. (i + 1) .. "'s character")
    else
      t.check(c >= 0 and c <= h.mp.game().last_character, "P" .. (i + 1) .. " has no character: " .. c)
      for _, s in pairs(set) do t.check(c ~= s, "P" .. (i + 1) .. " has a set character: " .. list[i + 1]) end
      t.check(not seen[c], "P" .. (i + 1) .. "'s character is another unset panel's: " .. list[i + 1])
      seen[c] = true
    end
  end
end

-- (from "Are these settings OK?" to the board's opening, which has the players' characters: the setup's picks are
-- written as the game starts)
local function start_game()
  h.steps("mash:A:msg=0x152F mash:A:scene=START_BOARD")
end

M.tests = {
  -- Set by panel: after the turn order (which moves the players around), panel 1 is Wario and panel 3 Yoshi, and
  -- panels 2 and 4 two other characters. From the board's opening (a state made before the setting: Mario, Luigi,
  -- Peach, Daisy), through the turn order's dice blocks, to the board, and to the first turn.
  {name = "configured_characters.turn_order", config = {configured_characters = true, character_1 = "Wario",
                                                         character_3 = "Yoshi"},
   state = "mp3/chilly/opening", frames = 6000, seconds = 40, run = function()
    t.wait(1)
    check_panels({C.WARIO, nil, C.YOSHI})
    h.steps("mash:A:board w30")
    check_panels({C.WARIO, nil, C.YOSHI})
    h.steps("mash:A:scene=TRANSITION until:board w120")
    check_panels({C.WARIO, nil, C.YOSHI})
    t.screenshot("the panels after the turn order")
  end},
  -- P1 picks Mario, and is Wario; the computers are the game's picks
  {name = "configured_characters.player", config = {configured_characters = true, character_1 = "Wario"},
   state = "mp3/settings_ok", seconds = 20, run = function()
    start_game()
    t.eq(characters(), {"WARIO", "LUIGI", "PEACH", "DAISY"}, "the characters")
    -- (they line up for the turn order's dice blocks)
    t.wait_until(h.condition("msg=0x180C"), "the turn order", 1500)
    t.screenshot("P1 Wario")
  end},

  -- A computer set to Mario is Mario, and P1, who picked Mario, is another character (none of the others)
  {name = "configured_characters.same", config = {configured_characters = true, character_3 = "Mario"},
   state = "mp3/settings_ok", run = function()
    start_game()
    check_panels({nil, nil, C.MARIO})
  end},

  -- (the control: the game's picks)
  {name = "configured_characters.off", state = "mp3/settings_ok", run = function()
    start_game()
    t.eq(characters(), {"MARIO", "LUIGI", "PEACH", "DAISY"}, "the characters")
  end},

  -- A state made before the setting: on the board, P1 is Yoshi as it loads, and the game can't write another
  {name = "configured_characters.state", config = {configured_characters = true, character_1 = "Yoshi"},
   state = "mp3/chilly/turn1", run = function()
    t.wait(1)
    t.eq(players[0].character, C.YOSHI, "P1's character")
    t.wait_until(h.condition("msg=0x3002"), "P1's turn", 600)
    t.eq(players[0].character, C.YOSHI, "P1's character")
    t.screenshot("P1 Yoshi on the board")
  end},
}

return M
