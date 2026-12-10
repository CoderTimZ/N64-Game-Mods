-- connect_to_bingo (with its address, bingo_url): what the game sends the bingo site and gets from it. Test mode
-- keeps what the scripts send (test.sent) and gives them the site's messages (test.message): the turn messages, the
-- cards (each character goes by its card's name) and a bingo admin's corrections of a player.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, players, mp, ITEM = h.data, h.players, h.mp, h.ITEM
local C = mp.CHARACTER

-- A player as "MARIO 10c 0s NONE" (with these coins and stars, if given)
local function player_text(i, coins, stars)
  local p = players[i]
  return string.format("%s %dc %ds %s", h.character_name(p.character), coins or p.coins, stars or p.stars,
                       h.item_name(p.item))
end

-- Every player's text, with player i's `changed` (if given)
local function players_text(i, changed)
  local list = {}
  for j = 0, 3 do list[j + 1] = j == i and changed or player_text(j) end
  return table.concat(list, ", ")
end

-- A correction of P1 (to its character, 77 coins and 4 stars), with changes
local function correction(changes)
  return h.merge({type = "player-override", player = 1, chr = h.character_name(players[0].character), coins = 77,
                  stars = 4, items = {}}, changes)
end

M.tests = {
  -- The turn message: turn 1 as P1's turn starts, then 1.25 as P2's does (P1 rolls 1)
  {name = "connect_to_bingo.turns", config = h.bingo(), state = "mp2/western/turn1", run = function()
    t.wait(5)
    local turn = h.sent().last.turn
    t.check(turn ~= nil, "no turn message")
    t.eq({turn.currentTurn, turn.totalTurns}, {1, 20}, "the turn message")
    h.force_roll(1)
    t.wait_until(function() return data.currentPlayerIndex == 1 end, "P2's turn", 1500)
    t.wait(2)
    turn = h.sent().last.turn
    t.check(turn ~= nil, "no turn message for P2's turn")
    t.eq(turn.currentTurn, 1.25, "the turn message's turn")
  end},

  -- The cards: two characters share one (its formatted name isn't ASCII), one has one of its own, one shares one
  -- with DK (their names run together, in mixed case); each character goes by its card's name
  {name = "connect_to_bingo.cards", config = h.bingo(), state = "mp2/western/turn1", run = function()
    h.from_site({type = "cards", cards = {
      {name = "YOSHI PEACH", formattedName = "\xC3\x89quipe \xC3\x9Cber", bingos = 1, squares = 7,
       characters = {"YOSHI", "PEACH"}},
      {name = "mario", formattedName = "Red Team", bingos = 2, squares = 4, characters = {"MARIO"}},
      {name = "LuigiDK", formattedName = "Green", bingos = 1, squares = 9, characters = {"LUIGI", "DK"}},
    }})
    local s = state_of("mp_lib")
    t.eq(#s.cards, 3, "the cards")
    for key, formatted in pairs({YOSHI = "\xC3\x89quipe \xC3\x9Cber", PEACH = "\xC3\x89quipe \xC3\x9Cber",
                                 MARIO = "Red Team", LUIGI = "Green", DK = "Green"}) do
      t.eq(s.card_names[key], mp.game_name(formatted), key .. "'s card name")
    end
    t.eq(s.card_names.WARIO, nil, "Wario's card name")
    local card = mp.bingo_card(C.LUIGI)
    t.check(card ~= nil and card.bingos == 1 and card.squares == 9, "Luigi's card isn't the third")
    t.eq(mp.bingo_card(C.WARIO), nil, "Wario's card")
  end},

  -- A correction of P2 to Wario (nobody's character in the party), 55 coins, 3 stars and a Mushroom: P2 is changed,
  -- nobody else, and every player is sent
  {name = "connect_to_bingo.override", config = h.bingo(), state = "mp2/western/turn1", run = function()
    t.wait(2)
    h.sent()
    local expected = players_text(1, "WARIO 55c 3s MUSHROOM")
    h.from_site({type = "player-override", player = 2, chr = "WARIO", coins = 55, stars = 3, items = {"MUSHROOM"}})
    t.eq(players_text(), expected, "the players")
    t.check(players[1].maxCoins >= 55, "P2's most coins are " .. players[1].maxCoins)
    local s = h.sent()
    for i = 1, 4 do t.check(s.players[i] ~= nil, "no player message for P" .. i) end
    t.eq({s.players[2].chr, s.players[2].coins, s.players[2].stars, s.players[2].items}, {"WARIO", 55, 3, {"MUSHROOM"}},
         "P2's player message")
    t.wait(120)
    t.screenshot("P2 corrected to Wario")
    t.check(h.game.is_board_scene(), "not on the board after the correction")
  end},

  -- With team_scores, the corrected player's teammates get the coins and stars too
  {name = "connect_to_bingo.override_team", config = h.bingo(h.teams {team_scores = true}), state = "mp2/western/turn1",
   run = function()
    t.wait(2)
    local mate = h.mate_of(0)
    local list = {}
    for i = 0, 3 do list[i + 1] = (i == 0 or i == mate) and player_text(i, 42, 2) or player_text(i) end
    h.from_site(correction({coins = 42, stars = 2}))
    t.eq(players_text(), table.concat(list, ", "), "the players")
  end},

  -- With carry_three_items, a correction can give three items
  {name = "connect_to_bingo.override_items", config = h.bingo {carry_three_items = true}, state = "mp2/western/turn1",
   run = function()
    t.wait(2)
    h.from_site(correction({items = {"MUSHROOM", "WARP_BLOCK", "BOO_BELL"}}))
    t.eq(state_of("carry_three_items").items[1], {ITEM.MUSHROOM, ITEM.WARP_BLOCK, ITEM.BOO_BELL}, "P1's items")
  end},

  -- Corrections that aren't valid change nothing and send nothing (the ones that aren't messages at all log an
  -- error, which the test takes: the others a warning)
  {name = "connect_to_bingo.invalid_overrides", config = h.bingo(), state = "mp2/western/turn1", run = function()
    t.wait(2)
    local before = players_text()
    for _, case in ipairs({
      {correction({player = 5}), "player 5"}, {correction({player = 0}), "player 0"},
      {correction({chr = "WALUIGI"}), "a character the game doesn't have"},
      {correction({chr = "BOWSER"}), "not a character"},
      {correction({coins = 1000}), "1000 coins"}, {correction({coins = -1}), "-1 coins"},
      {correction({stars = 100}), "100 stars"}, {correction({items = {"STAR"}}), "not an item"},
      {correction({items = {"MUSHROOM", "WARP_BLOCK"}}), "two items without carry_three_items"},
      {correction({coins = "lots"}), "coins as text", true},
      {"{\"type\": \"player-override\", \"player\": 1,", "not JSON", true},
      {{player = 1, coins = 77}, "no type", true},
    }) do
      h.sent()
      local message = case[1]
      local errors = t.expect_errors(function() h.from_site(message) end)
      t.eq(#errors > 0, case[3] == true, case[2] .. ": an error logged")
      t.eq(players_text(), before, case[2] .. ": the players")
      t.eq(h.sent().count, 0, case[2] .. ": the messages sent")
    end
  end},
}

return M
