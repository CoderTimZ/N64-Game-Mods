-- rank_players_by_bingo_score: the game's placement function (0x8004FEBC, a0 = the player; it returns the number of
-- players ahead of them, at 0x8004FF60) places the players by their cards' bingos, then squares, then stars, then
-- coins; here it's called on DK's first turn, with cards that put Mario first, Luigi second, Peach third and Yoshi
-- (without a card) last, against the stars and coins (P1 the most). The players' order for the winner and the final
-- results (h.FINAL_ORDER) is the bonus scene's own ranking, checked from just before it, with stars that put Yoshi
-- first, then Luigi, Peach and Mario.
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local PLACE = 0x8004FEBC

local data, players = h.data, h.players

local function send_cards()
  h.from_site({type = "cards", cards = {
    {name = "MARIO", formattedName = "Mario", bingos = 2, squares = 4, characters = {"MARIO"}},
    {name = "LUIGI", formattedName = "Luigi", bingos = 1, squares = 9, characters = {"LUIGI"}},
    {name = "PEACH", formattedName = "Peach", bingos = 1, squares = 3, characters = {"PEACH"}},
  }})
end

-- The end of the game's cards: Mario's best, then Peach's, then Luigi's; Yoshi has none
local function send_end_cards()
  h.from_site({type = "cards", cards = {
    {name = "MARIO", formattedName = "Mario", bingos = 2, squares = 1, characters = {"MARIO"}},
    {name = "PEACH", formattedName = "Peach", bingos = 1, squares = 5, characters = {"PEACH"}},
    {name = "LUIGI", formattedName = "Luigi", bingos = 1, squares = 2, characters = {"LUIGI"}},
  }})
end

-- The bonus scene ranks the players (stars by character: Yoshi 4, Luigi 3, Peach 2, Mario 1; the same coins; no
-- bonus stars): the players from 1st, by character, once it put them in order
local function final_order()
  local stars = {YOSHI = 4, LUIGI = 3, PEACH = 2, MARIO = 1}
  for i = 0, 3 do
    players[i].stars, players[i].coins = stars[h.character_name(players[i].character)], 10
    data.bonusStars[i] = 0
  end
  h.steps("mash:A:msg=279 w60")
  t.screenshot("the ranking")
  return h.final_order()
end

-- Each player's place (players ahead of them), by the game's function
local function places()
  local list = {}
  for i = 0, 3 do list[i + 1] = h.call(PLACE, {i}) end
  return list
end

M.tests = {
  {name = "rank_players_by_bingo_score.cards", config = h.bingo{rank_players_by_bingo_score = true},
   state = "mp1/dk/turn1", run = function()
    h.set_scores({50, 40, 10, 0}, {3, 2, 1, 0})
    send_cards()
    local ahead = {MARIO = 0, LUIGI = 1, PEACH = 2, YOSHI = 3}
    local expected = {}
    for i, c in ipairs(h.characters()) do expected[i] = ahead[c] end
    t.note("Characters ", t.show(h.characters()))
    t.eq(places(), expected, "the players ahead of each player")
  end},

  -- Without cards, by stars, then coins
  {name = "rank_players_by_bingo_score.no_cards", config = {rank_players_by_bingo_score = true},
   state = "mp1/dk/turn1", run = function()
    h.set_scores({50, 40, 10, 0}, {3, 2, 2, 0})
    t.eq(places(), {0, 1, 2, 3}, "the players ahead of each player")
  end},

  -- (the control: the game's placement, by stars and coins, cards or not)
  {name = "rank_players_by_bingo_score.off", state = "mp1/dk/turn1", run = function()
    h.set_scores({50, 40, 10, 0}, {3, 2, 1, 0})
    send_cards()
    t.eq(places(), {0, 1, 2, 3}, "the players ahead of each player")
  end},

  -- The players' order at the end, by the cards: Mario, Peach, Luigi, then Yoshi (who leads by stars)
  {name = "rank_players_by_bingo_score.order", config = h.bingo{rank_players_by_bingo_score = true},
   state = "mp1/dk/ranking", run = function()
    send_end_cards()
    t.eq(final_order(), {"MARIO", "PEACH", "LUIGI", "YOSHI"}, "the final results' order")
  end},

  -- (off: by stars)
  {name = "rank_players_by_bingo_score.order_off", config = h.bingo{}, state = "mp1/dk/ranking", run = function()
    send_end_cards()
    t.eq(final_order(), {"YOSHI", "LUIGI", "PEACH", "MARIO"}, "the final results' order")
  end},
}

return M
