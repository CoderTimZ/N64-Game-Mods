-- double_coin_mini_games: on turns 5, 10..., a message announces a bonus mini-game; the mini-game results after it
-- (on turn 6, 11...: (turn - 1) % 5 == 0) give twice the coins
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game, players, mp = h.data, h.game, h.players, h.mp

local GLOBAL_MESSAGE = 0x800EC92C -- (a1: the text)
local COINS = {10, 0, 25, 5} -- each player's mini-game coins

-- The text of the first global message shown
local function watch_message()
  test.on_exec(GLOBAL_MESSAGE, function()
    local v = test.vars()
    if not v.message and gpr.a1 >= 0x80000000 then v.message = mp.unformat_text(mem.string(gpr.a1, 200)) end
  end)
end

-- The round's mini-game skipped to its results with COINS, on the given turn (or the game's): each player's coins it
-- gives
local function results_on_turn(turn)
  h.skip_to_results(COINS)
  local v = test.vars()
  test.on_exec(h.OVERLAY_CALL, function()
    if gpr.a0 ~= h.SCENE.MINI_GAME_RESULTS then return end
    data.currentTurn = turn or data.currentTurn
    v.turn = data.currentTurn
    v.before = {}
    for i = 0, 3 do v.before[i + 1] = players[i].coins end
  end)
  t.wait_until(function() return v.before and game.is_board_scene() end, "the results and the board", 3000)
  local got = {}
  for i = 0, 3 do got[i + 1] = players[i].coins - v.before[i + 1] end
  t.note("turn ", v.turn, ": coins given: ", table.concat(got, ", "))
  return got
end

-- At the end of a round (the state), on the given turn: waits until 60 frames after the game runs its turn's start
-- (0x800FEF1C, which shows the bonus message: it runs as the round ends, after its last player's turn)
local TURN_START = 0x800FEF1C
local function round_ends_on_turn(turn)
  data.currentTurn = turn
  watch_message()
  local v = test.vars()
  test.on_exec_done(TURN_START, function() v.started = v.started or test.frame() end)
  t.wait_until(function() return v.started and test.frame() >= v.started + 60 end, "the turn's start", 600)
end

M.tests = {
  -- On turn 5, the turn's start shows the bonus message
  {name = "double_coin_mini_games.announces", config = {double_coin_mini_games = true},
   state = "mp3/chilly/round_end", run = function()
    round_ends_on_turn(5)
    t.note("message: ", test.vars().message)
    t.check(test.vars().message and test.vars().message:find("Bonus Mini%-Game"), "no bonus message")
    t.screenshot("the bonus mini-game message")
  end},

  -- On other turns, no message
  {name = "double_coin_mini_games.quiet", config = {double_coin_mini_games = true},
   state = "mp3/chilly/round_end", run = function()
    round_ends_on_turn(4)
    t.check(test.vars().message == nil, "a message on turn 4: " .. tostring(test.vars().message))
  end},

  -- The mini-game announced at the end of turn 5's round gives twice its coins
  {name = "double_coin_mini_games.doubles", config = {double_coin_mini_games = true},
   state = "mp3/chilly/round_end", seconds = 20, run = function()
    data.currentTurn = 5
    watch_message()
    local got = results_on_turn()
    t.check(test.vars().message and test.vars().message:find("Bonus Mini%-Game"), "no bonus message")
    for i = 1, 4 do t.eq(got[i], 2 * COINS[i], "P" .. i .. "'s coins") end
  end},

  -- The results on turn 7 (not announced) give the mini-game's coins
  {name = "double_coin_mini_games.other_turns", config = {double_coin_mini_games = true},
   state = "mp3/chilly/round_end", seconds = 20, run = function()
    local got = results_on_turn(7)
    for i = 1, 4 do t.eq(got[i], COINS[i], "P" .. i .. "'s coins") end
  end},

  -- Without the feature, turn 6's results give the mini-game's coins
  {name = "double_coin_mini_games.off", config = {}, state = "mp3/chilly/round_end", seconds = 20,
   run = function()
    local got = results_on_turn(6)
    for i = 1, 4 do t.eq(got[i], COINS[i], "P" .. i .. "'s coins") end
  end},
}

return M
