-- prevent_repeat_minigames: the roulette lands on the type's queue's next minigame, never a blocked one, and goes
-- through the type's minigames before repeating. From the round's end (mp1/minigames/round_end: the roulette next,
-- for a 4-player minigame).
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local data, game = h.data, h.game

-- The roulette at the round's end: the minigame it landed on, its 5 entries, and the 4-player queue (rmg.random's
-- stream: its first cycle, and which are taken)
local function roulette()
  h.watch_landing()
  local landed = h.wait_landing()
  local entries = {}
  for k = 0, 4 do entries[k + 1] = data.minigameRoulette[k] end
  local queue = state_of("mp_lib.mp_minigame_roulette").queues[tostring(game.MINIGAME_TYPE.FOUR_PLAYER)]
  t.check(queue ~= nil, "no 4-player queue")
  return landed.game, entries, queue.cycles[1], queue.taken[1]
end

local function sorted(list)
  local copy = {}
  for i, x in ipairs(list) do copy[i] = x end
  table.sort(copy)
  return copy
end

local FOUR_PLAYER = game.minigames_of(game.MINIGAME_TYPE.FOUR_PLAYER)

-- Every 4-player minigame's setting name, but the ones given
local function four_player_names(but)
  local names = {}
  for _, g in ipairs(game.MINIGAMES) do
    if g[4] == game.MINIGAME_TYPE.FOUR_PLAYER and g[1] ~= but then names[#names + 1] = g[3] end
  end
  return names
end

M.tests = {
  -- The roulette lands on the queue's next minigame: the first of a shuffle of all 24 4-player minigames (so each
  -- comes up once before any repeats), and its entries are different 4-player minigames
  {name = "prevent_repeat_minigames.queue", config = {prevent_repeat_minigames = true},
   state = "mp1/minigames/round_end", run = function()
    local g, entries, cycle, taken = roulette()
    t.note("landed on ", game.MINIGAME_KEYS[g], "; entries ", t.show(entries), "; queue ", t.show(cycle))
    t.eq(sorted(cycle), sorted(FOUR_PLAYER), "the queue's minigames")
    t.eq(g, cycle[1], "the minigame landed on")
    t.check(taken[1] and not taken[2], "the queue's first isn't the only one taken")
    local seen = {}
    for k = 1, data.minigameRouletteSizes[game.MINIGAME_TYPE.FOUR_PLAYER] do
      local e = entries[k]
      t.check(game.MINIGAME_TYPES[e] == game.MINIGAME_TYPE.FOUR_PLAYER, "an entry isn't 4-player: " .. e)
      t.check(not seen[e], "an entry is there twice: " .. e)
      seen[e] = true
    end
    t.wait(30)
    t.screenshot("roulette")
  end},

  -- Every 4-player minigame but Bumper Balls blocked: the roulette lands on Bumper Balls (the queue has only it)
  {name = "prevent_repeat_minigames.blocked", state = "mp1/minigames/round_end",
   config = {prevent_repeat_minigames = true, blocked_minigames = four_player_names(game.MINIGAME.BUMPER_BALLS)},
   run = function()
    local g, _, cycle = roulette()
    t.eq(g, game.MINIGAME.BUMPER_BALLS, "the minigame landed on")
    t.eq(cycle, {game.MINIGAME.BUMPER_BALLS}, "the queue")
  end},

  -- Every 4-player minigame blocked: they're all played after all
  {name = "prevent_repeat_minigames.all_blocked", state = "mp1/minigames/round_end",
   config = {prevent_repeat_minigames = true, blocked_minigames = four_player_names()}, run = function()
    local g, _, cycle = roulette()
    t.eq(sorted(cycle), sorted(FOUR_PLAYER), "the queue's minigames")
    t.eq(g, cycle[1], "the minigame landed on")
  end},
}

return M
