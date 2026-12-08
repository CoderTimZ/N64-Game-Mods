-- prevent_repeat_mini_games: the roulette lands on the type's queue's next mini-game, never a blocked one, and goes
-- through the type's mini-games before repeating
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game = h.data, h.game

-- The roulette at the round's end (a 4-player one): the mini-game it landed on, its 5 entries, and the 4-player
-- queue (rmg.random's stream: its first cycle, and which are taken)
local function roulette()
  h.watch_landing()
  local landed = h.wait_landing()
  local entries = {}
  for k = 0, 4 do entries[k + 1] = data.miniGameRoulette[k] end
  local queue = state_of("mp_mini_game_roulette").queues[tostring(game.MINI_GAME_TYPE.FOUR_PLAYER)]
  t.check(queue ~= nil, "no 4-player queue")
  return landed.game, entries, queue.cycles[1], queue.taken[1]
end

local function sorted(list)
  local copy = {}
  for i, x in ipairs(list) do copy[i] = x end
  table.sort(copy)
  return copy
end

local FOUR_PLAYER = game.mini_games_of(game.MINI_GAME_TYPE.FOUR_PLAYER)

M.tests = {
  -- The roulette lands on the queue's next mini-game: the first of a shuffle of all 20 4-player mini-games (so each
  -- comes up once before any repeats), and its 5 entries are different 4-player mini-games
  {name = "prevent_repeat_mini_games.queue", config = {prevent_repeat_mini_games = true},
   state = "mp3/chilly/round_end", run = function()
    local g, entries, cycle, taken = roulette()
    t.note("landed on ", game.MINI_GAME_KEYS[g], "; entries ", t.show(entries), "; queue ", t.show(cycle))
    t.eq(sorted(cycle), FOUR_PLAYER, "the queue's mini-games")
    t.eq(g, cycle[1], "the mini-game landed on")
    t.check(taken[1] and not taken[2], "the queue's first isn't the only one taken")
    local seen = {}
    for _, e in ipairs(entries) do
      t.check(game.mini_game_type(e) == game.MINI_GAME_TYPE.FOUR_PLAYER, "an entry isn't 4-player: " .. e)
      t.check(not seen[e], "an entry is there twice: " .. e)
      seen[e] = true
    end
    t.wait(30)
    t.screenshot("roulette")
  end},

  -- Every 4-player mini-game but Aces High blocked: the roulette lands on Aces High (the queue has only it)
  {name = "prevent_repeat_mini_games.blocked", state = "mp3/chilly/round_end",
   config = {prevent_repeat_mini_games = true, blocked_mini_games = (function()
     local names = {}
     for _, g in ipairs(FOUR_PLAYER) do
       if g ~= game.MINI_GAME.ACES_HIGH then names[#names + 1] = game.MINI_GAMES[g][2] end
     end
     return names
   end)()},
   run = function()
    local g, _, cycle = roulette()
    t.eq(g, game.MINI_GAME.ACES_HIGH, "the mini-game landed on")
    t.eq(cycle, {game.MINI_GAME.ACES_HIGH}, "the queue")
  end},

  -- Every 4-player mini-game blocked: they're all played after all
  {name = "prevent_repeat_mini_games.all_blocked", state = "mp3/chilly/round_end",
   config = {prevent_repeat_mini_games = true, blocked_mini_games = (function()
     local names = {}
     for _, g in ipairs(FOUR_PLAYER) do names[#names + 1] = game.MINI_GAMES[g][2] end
     return names
   end)()},
   run = function()
    local g, _, cycle = roulette()
    t.eq(sorted(cycle), FOUR_PLAYER, "the queue's mini-games")
    t.eq(g, cycle[1], "the mini-game landed on")
  end},
}

return M
