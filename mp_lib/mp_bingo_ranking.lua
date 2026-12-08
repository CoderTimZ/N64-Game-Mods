-- Ranks the players at the end of the game by their bingo cards: most bingos, then most
-- squares, then most stars, then most coins. A player's card is the first one with their character (mp.bingo_card);
-- without one (or without cards: not connected), they have 0 bingos and 0 squares, so the ranking is the game's.
--
--   install(start, finish, check, check_value, feature, words)  from the game's feature's setup. The game's placement
--       function starts at start (a0 = the player) and returns the number of players ahead of them at finish (v0).
--       check (optional): an address that has check_value when that function is loaded (another overlay can be at
--       its address); feature, words (optional): the feature's id and the known code's words where it hooks
--       (mp.known_code: the hooks do nothing on other code)
--   end_ranks(scores, ranks)  for the end of the game, which ranks the players with code of its own, not with the
--       placement function: from a hook after it counts the players ahead of each player (s32 each at ranks, player i
--       at ranks + 4i) by their scores (s32 each at scores: 1000 x stars + coins), makes the counts the cards' first.
--       Players still equal stay equal, for the game's own tie-break.
local mp = require "mp_lib"

local M = {}

local S = state {ranked = 0} -- The player being placed

function M.install(start, finish, check, check_value, feature, words)
  on_exec(start, M.ranking_started, check, check_value, feature, words)
  on_exec(finish, M.ranking_ended, check, check_value, feature, words)
end

local function loaded(check, check_value, feature, words)
  return (check == nil or mem.u32(check) == check_value) and mp.known_code(feature, words)
end

function M.ranking_started(check, check_value, feature, words)
  if loaded(check, check_value, feature, words) then S.ranked = gpr.a0 end
end

-- A player's score: bingos, squares, stars, coins
local function score(i)
  local p = mp.game().players[i]
  local card = mp.bingo_card(p.character)
  return {card and card.bingos or 0, card and card.squares or 0, p.stars, p.coins}
end

local function greater(a, b)
  for k = 1, #a do
    if a[k] ~= b[k] then return a[k] > b[k] end
  end
  return false
end

function M.ranking_ended(check, check_value, feature, words)
  if not loaded(check, check_value, feature, words) then return end
  local ranked = S.ranked
  if ranked > 3 then return end -- (no player left to rank: the game's ranking stays)
  local own, ahead = score(ranked), 0
  for i = 0, 3 do
    if i ~= ranked and greater(score(i), own) then ahead = ahead + 1 end
  end
  gpr.v0 = ahead
end

function M.end_ranks(scores, ranks)
  local keys = {}
  for i = 0, 3 do
    local card = mp.bingo_card(mp.game().players[i].character)
    keys[i] = {card and card.bingos or 0, card and card.squares or 0, mem.s32(scores + 4 * i)}
  end
  for i = 0, 3 do
    local ahead = 0
    for q = 0, 3 do
      if q ~= i and greater(keys[q], keys[i]) then ahead = ahead + 1 end
    end
    mem.set_u32(ranks + 4 * i, ahead)
  end
end

return M
