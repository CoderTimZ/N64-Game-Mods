-- rank_players_by_bingo_score: the players are placed by their bingo cards (bingos, then squares), then stars and coins
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local mp, data, players = h.mp, h.data, h.players
local C = mp.CHARACTER

-- Each character's card (bingos, squares): Luigi's is best, then Daisy's, then Mario's; Peach has none (at the end of
-- the game, mp3/end/ranking, Mario leads by stars, then Peach by coins, then Luigi and Daisy tied)
local CARDS = {[C.LUIGI] = {2, 1}, [C.DAISY] = {1, 5}, [C.MARIO] = {1, 2}}

local function send_cards()
  local cards = {}
  for c, card in pairs(CARDS) do
    local key = mp.CHARACTER_KEYS[c]
    cards[#cards + 1] = {name = key, formattedName = mp.CHARACTER_NAMES[c], bingos = card[1], squares = card[2],
                         characters = {key}}
  end
  h.send_cards(cards)
end

-- How many players are ahead of player i: by the cards (with_cards), then stars, then coins
local function ahead_of(i, with_cards)
  local function score(q)
    local card = with_cards and CARDS[players[q].character] or nil
    return {card and card[1] or 0, card and card[2] or 0, players[q].stars, players[q].coins}
  end
  local function greater(a, b)
    for k = 1, 4 do
      if a[k] ~= b[k] then return a[k] > b[k] end
    end
    return false
  end
  local ahead = 0
  for q = 0, 3 do
    if q ~= i and greater(score(q), score(i)) then ahead = ahead + 1 end
  end
  return ahead
end

-- The placements the game makes (its function's result at 0x800EEA50, in the boards' shared code: the players
-- ahead of the one placed) during frames: [player] = {got, wanted} (the first wrong one, or the last)
local function placements(frames, with_cards)
  local placed = {}
  test.on_exec(0x800EEA50, function()
    if mem.u32(0x800EE9E0) ~= 0x0C03BB2C then return end -- (another overlay)
    local i = test.vars().placing
    if i == nil or i > 3 then return end
    local e = placed[i]
    if e == nil or e[1] == e[2] then placed[i] = {gpr.v0, ahead_of(i, with_cards)} end
  end)
  -- (the player placed)
  test.on_exec(0x800EE9C0, function() test.vars().placing = gpr.a0 end)
  t.wait(frames)
  return placed
end

local function check(placed)
  for i = 0, 3 do
    local e = placed[i]
    t.check(e ~= nil, "P" .. (i + 1) .. " wasn't placed")
    if e then
      t.eq(e[1], e[2], string.format("players ahead of P%d (%s)", i + 1, h.character_name(players[i].character)))
    end
  end
end

-- From mp3/end/ranking: the end of the game's ranking (FINISH_BOARD), then its order (finalPlayerRankOrder, which the
-- winner and the final results show), with a screenshot as the winner is named (message 0x1417): the players from 1st,
-- by character, and the game's own count of the players ahead of each
local function end_ranking()
  local ahead = h.ranked(300)
  t.wait_until(function() return data.finalPlayerRankOrder[3] >= 0 end, "the order", 1200)
  t.wait_until(h.condition("msg=0x1417"), "the winner's message", 300)
  t.wait(60)
  t.screenshot("the winner")
  local order = {}
  for k = 0, 3 do order[k + 1] = h.character_name(players[data.finalPlayerRankOrder[k]].character) end
  return order, ahead
end

M.tests = {
  -- On the board (its panels place the players every frame): Luigi first, then Daisy, Mario, Peach, though they all
  -- have 0 stars and 10 coins
  {name = "rank_players_by_bingo_score.board", config = h.bingo{rank_players_by_bingo_score = true},
   state = "mp3/chilly/turn1", run = function()
    send_cards()
    check(placements(60, true))
    t.screenshot("the board's panels")
  end},

  -- (off: by stars and coins)
  {name = "rank_players_by_bingo_score.off", config = h.bingo(), state = "mp3/chilly/turn1", run = function()
    send_cards()
    check(placements(60, false))
  end},

  -- The end of the game ranks the players itself (FINISH_BOARD, before the winner: finalPlayerRankOrder, which the
  -- winner and the final results show): by the cards, Luigi, Daisy, Mario, Peach, whatever their stars and coins
  {name = "rank_players_by_bingo_score.final_results", config = h.bingo{rank_players_by_bingo_score = true},
   state = "mp3/end/ranking", run = function()
    send_cards()
    t.eq(end_ranking(), {"LUIGI", "DAISY", "MARIO", "PEACH"}, "the final order")
  end},

  -- Without cards, as the game ranks them: by stars and coins (its counts of the players ahead), ties in any order
  {name = "rank_players_by_bingo_score.final_results_no_cards", config = h.bingo{rank_players_by_bingo_score = true},
   state = "mp3/end/ranking", run = function()
    local _, ahead = end_ranking()
    local order = data.finalPlayerRankOrder
    for k = 0, 2 do
      local a, b = order[k], order[k + 1]
      t.check(ahead[a] <= ahead[b], string.format("P%d (%d ahead) is placed before P%d (%d ahead)", a + 1, ahead[a],
                                                  b + 1, ahead[b]))
    end
  end},
}

return M
