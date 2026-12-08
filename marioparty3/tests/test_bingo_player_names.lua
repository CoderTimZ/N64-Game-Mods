-- bingo_player_names: players go by their bingo cards' names, in their characters' colors
local t = require "rmg.test"
local h = require "mp3_test"
local names = require "bingo_player_names" -- (its functions)

local M = {}

local mp, game, players = h.mp, h.game, h.players
local C = mp.CHARACTER

-- The cards the bingo site sends: Daisy's has a name, Luigi's is "Cpu" (he goes by his character's name), Mario and
-- Peach share one (its name isn't ASCII); Waluigi has none
local function send_cards()
  h.send_cards({
    {name = "DAISY", formattedName = "Flower", bingos = 0, squares = 1, characters = {"DAISY"}},
    {name = "LUIGI", formattedName = "Cpu", bingos = 0, squares = 2, characters = {"LUIGI"}},
    {name = "MARIO PEACH", formattedName = "Team R\xC3\xA9d", bingos = 1, squares = 6, characters = {"MARIO", "PEACH"}},
  })
end

-- (a character's name as the feature makes it: in the character's color)
local function colored(c, name) return mp.format_text(game.text_color(c) .. name) end

M.tests = {
  -- The feature's text changes: a character's name alone (maybe in a color, in capitals) becomes the player's card
  -- name in their color; other text, and characters without a card, stay
  {name = "bingo_player_names.text", config = h.bingo{bingo_player_names = true}, state = "mp3/chilly/turn1",
   run = function()
    send_cards()
    local cases = {
      {"\x0BDaisy\x00", "\x0B" .. colored(C.DAISY, "Flower") .. "\x00"},
      {"\x0B\x05Daisy\x19\x00\x00", "\x0B" .. colored(C.DAISY, "Flower") .. "\x00\x00"},
      {"\x0BLUIGI\x00", "\x0B" .. colored(C.LUIGI, "Luigi") .. "\x00"},
      {"\x0BPeach\x00", "\x0B" .. colored(C.PEACH, mp.game_name("Team R\xC3\xA9d")) .. "\x00"},
      {"\x0BWaluigi\x00", "\x0BWaluigi\x00"},
      {"\x0BDaisy is here\x00", "\x0BDaisy is here\x00"},
    }
    for _, case in ipairs(cases) do
      local got = names.change_message(0x1B10, case[1])
      t.eq(mp.unformat_text(got), mp.unformat_text(case[2]), mp.unformat_text(case[1]))
    end
  end},

  -- In the game: the opening's turn order names each player (messages 0x1C00-0x1C07, the names in capitals, inserted
  -- into 0x1812...): as loaded, they're the cards' names in color
  {name = "bingo_player_names.turn_order", config = h.bingo{bingo_player_names = true}, state = "mp3/chilly/opening",
   seconds = 20, run = function()
    send_cards()
    local loaded = h.capture_messages()
    h.steps("mash:A:msg=0x1812")
    t.wait(60)
    t.screenshot("the first player's name")
    local expected = {[C.DAISY] = "Flower", [C.LUIGI] = "Luigi", [C.MARIO] = mp.game_name("Team R\xC3\xA9d"),
                      [C.PEACH] = mp.game_name("Team R\xC3\xA9d")}
    local count = 0
    for c = 0, 7 do
      local shown = loaded[0x1C00 + c]
      if shown then
        count = count + 1
        t.note(mp.CHARACTER_NAMES[c], ": ", shown)
        t.eq(shown, mp.unformat_text("\x0B" .. colored(c, expected[c])), mp.CHARACTER_NAMES[c] .. "'s name")
      end
    end
    t.check(count > 0, "no player's name was loaded")
  end},
}

return M
