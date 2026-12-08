-- random_item_and_duel_mini_games: Item Space and duel mini-games are a random board's (from a queue that skips
-- blocked ones). The game reads the board (data.currentBoard) to start them: 0x80066428 for the Item Space's,
-- 0x80064574 for the duel's. With every mini-game of the kind but Space Land's blocked, the read gets Space Land.
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, game, SCENE = h.data, h.game, h.SCENE
local ITEM_READ, DUEL_READ = 0x80066428, 0x80064574
local SPACE_LAND = game.BOARD.SPACE

local REGISTERS = {[0] = "r0", "at", "v0", "v1", "a0", "a1", "a2", "a3", "t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7",
                   "s0", "s1", "s2", "s3", "s4", "s5", "s6", "s7", "t8", "t9", "k0", "k1", "gp", "sp", "s8", "ra"}

-- The board a load instruction at addr got (its target register after it), the first time it runs on the board
local function watch_read(addr)
  local v = test.vars()
  test.on_exec_done(addr, function()
    if v.board ~= nil or not game.is_board_scene() then return end
    v.board = gpr[REGISTERS[(mem.u32(addr) >> 16) & 0x1F]]
    t.note("the board read: ", v.board)
  end)
  return function() return v.board end
end

-- P1 (every player a computer) rolls 1 onto an Item Space; the board the Item Space mini-game is read as, then waits
-- for the mini-game's scene
local function item_space()
  h.all_cpu()
  local board = watch_read(ITEM_READ)
  h.land_on(0, h.reachable_spaces(game.SPACE.ITEM)[1])
  t.wait_until(function() return board() ~= nil end, "the Item Space mini-game", 2400)
  local g = game.ITEM_MINI_GAMES[board()]
  local scene = SCENE[game.MINI_GAME_KEYS[g]]
  h.play_until(function() return data.currentScene == scene end, game.MINI_GAME_KEYS[g] .. "'s scene", 2400)
  return board()
end

-- P1 (every player a computer) rolls 1 onto the Blue Space P2 stands on, on turn 1 (with always_duel): the board the
-- duel's mini-game is read as
local function duel()
  h.all_cpu()
  local board = watch_read(DUEL_READ)
  local space = h.reachable_spaces(game.SPACE.BLUE)[1]
  h.place(1, space)
  h.land_on(0, space)
  h.play_until(function() return board() ~= nil end, "the duel's mini-game", 4800)
  return board()
end

-- A kind's mini-games (by board) blocked, but Space Land's
local function blocked_but_space_land(games) return h.mini_game_names_but(games, games[SPACE_LAND]) end

M.tests = {
  {name = "random_item_and_duel_mini_games.item", state = "mp2/western/turn1", seconds = 20,
   config = {random_item_and_duel_mini_games = true,
             blocked_item_and_duel_mini_games = blocked_but_space_land(game.ITEM_MINI_GAMES)}, run = function()
    t.eq(item_space(), SPACE_LAND, "the Item Space mini-game's board")
    t.wait(60)
    t.screenshot("Space Land's Item Space mini-game")
  end},

  {name = "random_item_and_duel_mini_games.duel", state = "mp2/western/turn1", seconds = 20,
   config = {random_item_and_duel_mini_games = true, always_duel = true,
             blocked_item_and_duel_mini_games = blocked_but_space_land(game.DUEL_MINI_GAMES)}, run = function()
    t.eq(duel(), SPACE_LAND, "the duel mini-game's board")
    t.wait(300) -- (past the fade)
    t.screenshot("Space Land's duel")
  end},

  -- (the controls: Western Land's own)
  {name = "random_item_and_duel_mini_games.item_off", state = "mp2/western/turn1", seconds = 20, run = function()
    t.eq(item_space(), game.BOARD.WESTERN, "the Item Space mini-game's board")
  end},

  {name = "random_item_and_duel_mini_games.duel_off", config = {always_duel = true}, state = "mp2/western/turn1",
   seconds = 20, run = function()
    t.eq(duel(), game.BOARD.WESTERN, "the duel mini-game's board")
  end},
}

return M
