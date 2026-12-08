-- connect_to_bingo (with its address, bingo_url): what the game sends the bingo site and gets from it. Test mode
-- keeps what the scripts send (test.sent) and gives them the site's messages (test.message), connected or not: the
-- turn messages, the cards (each character goes by its card's name) and a bingo admin's corrections of a player.
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local data, players, mp = h.data, h.players, h.mp
local C = mp.CHARACTER
local sent, from_site = h.sent, h.from_site

local function scores_and_characters()
  local r = {}
  for i = 0, 3 do
    r[#r + 1] = string.format("%s %dc %ds", h.character_name(players[i].character), players[i].coins, players[i].stars)
  end
  return table.concat(r, ", ")
end

-- A correction of P1 (to 77 coins and 4 stars), with changes
local function correction(changes)
  local m = {type = "player-override", player = 1, chr = h.character_name(players[0].character), coins = 77, stars = 4,
             items = {}}
  for k, v in pairs(changes) do m[k] = v end
  return m
end

M.tests = {
  -- The turn message: turn 1 as P1's turn starts, then 1.25 as P2's does (P1 rolls 1)
  {name = "connect_to_bingo.turns", config = h.bingo{}, state = "mp1/dk/turn1", run = function()
    t.wait(5)
    local turn = sent().last.turn
    t.check(turn ~= nil, "no turn message")
    t.eq({turn.currentTurn, turn.totalTurns}, {1, 20}, "the turn message")
    h.force_roll(1)
    t.wait_until(function() return data.currentPlayerIndex == 1 end, "P2's turn", 1200)
    t.wait(2)
    turn = sent().last.turn
    t.check(turn ~= nil, "no turn message for P2's turn")
    t.eq(turn.currentTurn, 1.25, "the turn message's turn")
  end},

  -- The cards: two characters share one (its formatted name isn't ASCII), one has one of its own, one shares one
  -- with DK (their names run together, in mixed case); each character goes by its card's name
  {name = "connect_to_bingo.cards", config = h.bingo{}, state = "mp1/dk/turn1", run = function()
    from_site({type = "cards", cards = {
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

  -- A correction of P2 to Wario (nobody's character in DK's party), 55 coins and 3 stars: P2 is changed, nobody else,
  -- and every player is sent
  {name = "connect_to_bingo.override", config = h.bingo{}, state = "mp1/dk/turn1", run = function()
    t.wait(2)
    local expected = {}
    for i = 0, 3 do
      expected[i + 1] = i == 1 and "WARIO 55c 3s" or
                        string.format("%s %dc %ds", h.character_name(players[i].character), players[i].coins,
                                      players[i].stars)
    end
    sent()
    from_site({type = "player-override", player = 2, chr = "WARIO", coins = 55, stars = 3, items = {}})
    t.eq(scores_and_characters(), table.concat(expected, ", "), "the players")
    t.check(players[1].maxCoins >= 55, "P2's most coins are " .. players[1].maxCoins)
    local s = sent()
    for i = 1, 4 do t.check(s.players[i] ~= nil, "no player message for P" .. i) end
    t.eq({s.players[2].chr, s.players[2].coins, s.players[2].stars}, {"WARIO", 55, 3}, "P2's player message")
    t.wait(120)
    t.screenshot("P2 corrected to Wario")
    t.check(h.game.is_board_scene(), "not on the board after the correction")
  end},

  -- With team_scores, the corrected player's teammates get the coins and stars too (P1 keeps its character, so its
  -- team)
  {name = "connect_to_bingo.override_team", config = h.bingo(h.teams({team_scores = true})), state = "mp1/dk/turn1",
   run = function()
    t.wait(2)
    from_site({type = "player-override", player = 1, chr = h.character_name(players[0].character), coins = 42,
               stars = 2, items = {}})
    t.eq(h.scores(), table.concat(h.by_team(0, "42c 2s", "10c 0s"), ", "), "the scores")
  end},

  -- Corrections that aren't valid change nothing and send nothing (the ones that aren't messages at all log an
  -- error, which the test takes: the others a warning)
  {name = "connect_to_bingo.invalid_overrides", config = h.bingo{}, state = "mp1/dk/turn1", run = function()
    t.wait(2)
    local before = scores_and_characters()
    for _, case in ipairs({
      {correction({player = 5}), "player 5"}, {correction({player = 0}), "player 0"},
      {correction({chr = "WALUIGI"}), "a character the game doesn't have"}, {correction({chr = "BOWSER"}), "not a character"},
      {correction({coins = 1000}), "1000 coins"}, {correction({coins = -1}), "-1 coins"},
      {correction({stars = 100}), "100 stars"}, {correction({items = {"MUSHROOM"}}), "an item (Mario Party has none)"},
      {correction({coins = "lots"}), "coins as text", true}, {"{\"type\": \"player-override\", \"player\": 1,", "not JSON", true},
      {{player = 1, coins = 77}, "no type", true},
    }) do
      sent()
      local errors = t.expect_errors(function() from_site(case[1]) end)
      t.eq(#errors > 0, case[3] == true, case[2] .. ": an error logged")
      t.eq(scores_and_characters(), before, case[2] .. ": the players")
      t.eq(sent().count, 0, case[2] .. ": the messages sent")
    end
  end},
}

return M
