-- rank_players_by_bingo_score: the final results rank the players by their bingo cards (bingos, then squares), then
-- stars and coins. The game's placement function (0x80059FD0, a0 the player) returns at 0x8005A07C how many players are
-- ahead (v0): the final results' place numbers. The players' order (the winner, the final results) is the end of the
-- game's own ranking, in FINISH_BOARD. With the bingo site's cards sent.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, players, SCENE, mp = h.data, h.players, h.SCENE, h.mp

-- Bingos and squares by character: Peach first, then Mario, then Yoshi; Luigi none
local CARDS = {PEACH = {2, 1}, MARIO = {1, 5}, YOSHI = {1, 2}}

local function send_cards(by_character)
  local cards = {}
  for key, card in pairs(by_character or CARDS) do
    cards[#cards + 1] = {name = key, formattedName = key, bingos = card[1], squares = card[2], characters = {key}}
  end
  h.from_site({type = "cards", cards = cards})
end

local function greater(a, b)
  for k = 1, 4 do
    if a[k] ~= b[k] then return a[k] > b[k] end
  end
  return false
end

-- The final results' first 600 frames: each placement made there (once each: the player, how many are ahead, and how
-- many should be by `score`)
local function placements(score)
  local placed, seen = {}, {}
  test.on_exec(0x8005A07C, function()
    if data.currentScene ~= SCENE.FINAL_RESULTS then return end
    local i = state_of("mp_lib.mp_bingo_ranking").ranked
    if i > 3 then return end
    local ahead = 0
    for q = 0, 3 do
      if q ~= i and greater(score(q), score(i)) then ahead = ahead + 1 end
    end
    local key = string.format("P%d %d %d", i + 1, gpr.v0, ahead)
    if not seen[key] then
      seen[key] = true
      placed[#placed + 1] = {player = i, got = gpr.v0, want = ahead}
      t.note(string.format("P%d (%s): %d ahead, should be %d", i + 1, table.concat(score(i), "/"), gpr.v0, ahead))
    end
  end)
  t.wait(600)
  t.screenshot("final results")
  t.check(#placed > 0, "the final results placed nobody")
  for _, e in ipairs(placed) do
    t.eq(e.got, e.want, "the players ahead of P" .. (e.player + 1))
  end
end

local function by_cards(i)
  local card = CARDS[mp.CHARACTER_KEYS[players[i].character]] or {0, 0}
  return {card[1], card[2], players[i].stars, players[i].coins}
end

local function by_stars(i) return {0, 0, players[i].stars, players[i].coins} end

-- At the board's end, the stars by character (Mario leads, then Yoshi, Peach and Luigi: 10 coins each) and nobody's
-- stats (no bonus stars): the end of the game's order
local function end_order()
  h.set_stats()
  for c, stars in pairs({[mp.CHARACTER.MARIO] = 5, [mp.CHARACTER.YOSHI] = 4, [mp.CHARACTER.PEACH] = 3,
                         [mp.CHARACTER.LUIGI] = 2}) do
    local i = h.player_of(c)
    players[i].stars, players[i].coins = stars, 10
  end
  return h.end_order()
end

-- Luigi first by the cards, then Peach and Yoshi; Mario none
local ORDER_CARDS = {LUIGI = {2, 1}, PEACH = {1, 5}, YOSHI = {1, 2}}

M.tests = {
  {name = "rank_players_by_bingo_score.cards", config = h.bingo {rank_players_by_bingo_score = true},
   state = "mp2/final_results", run = function()
    send_cards()
    placements(by_cards)
  end},

  -- Without the cards, by stars and coins
  {name = "rank_players_by_bingo_score.no_cards", config = h.bingo {rank_players_by_bingo_score = true},
   state = "mp2/final_results", run = function()
    placements(by_stars)
  end},

  -- The players' order at the end of the game, by the cards
  {name = "rank_players_by_bingo_score.order", config = h.bingo {rank_players_by_bingo_score = true},
   state = "mp2/board_end", seconds = 20, run = function()
    send_cards(ORDER_CARDS)
    t.eq(end_order(), {"LUIGI", "PEACH", "YOSHI", "MARIO"}, "the end of the game's order")
  end},

  -- (the control: by stars)
  {name = "rank_players_by_bingo_score.order_off", config = h.bingo(), state = "mp2/board_end", seconds = 20,
   run = function()
    send_cards(ORDER_CARDS)
    t.eq(end_order(), {"MARIO", "YOSHI", "PEACH", "LUIGI"}, "the end of the game's order")
  end},
}

return M
