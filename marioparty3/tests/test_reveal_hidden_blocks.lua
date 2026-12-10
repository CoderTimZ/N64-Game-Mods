-- reveal_hidden_blocks: on the last turns, the hidden blocks' spaces are drawn gold (a list of their own, with the
-- gold texture); before them they're drawn as the Blue Spaces they are
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game = h.data, h.game
local HIDDEN = game.HIDDEN

local function cs() return state_of("mp3_extra_spaces") end

-- (the spaces' first render after the state loads: the extra spaces are assigned, and the hidden blocks placed)
local function rendered()
  h.extra_spaces()
  t.wait(2)
end

-- The spaces drawn gold (once the spaces are drawn again), sorted
local function gold()
  t.wait(3)
  local list = {}
  for _, s in ipairs(cs().space_lists[HIDDEN + 1] or {}) do list[#list + 1] = s end
  table.sort(list)
  return list
end

local function blocks()
  local list = {data.itemHiddenBlock, data.coinHiddenBlock, data.starHiddenBlock}
  table.sort(list)
  return list
end

M.tests = {
  -- On the final turn, the three blocks' spaces are drawn gold; on the turn before, none is
  {name = "reveal_hidden_blocks.final_turn", config = {reveal_hidden_blocks = true}, state = "mp3/chilly/turn1",
   run = function()
    rendered()
    data.currentTurn = data.totalTurns - 1
    t.eq(gold(), {}, "the gold spaces on the turn before the final one")
    data.currentTurn = data.totalTurns
    t.eq(gold(), blocks(), "the gold spaces on the final turn")
    t.check(cs().gold_texture ~= 0, "no gold texture")
  end},

  -- With 5 turns: the blocks are shown from turn 16 of 20, not on turn 15
  {name = "reveal_hidden_blocks.turns",
   config = {reveal_hidden_blocks = true, reveal_hidden_blocks_on_remaining_turns = 5},
   state = "mp3/chilly/turn1", run = function()
    rendered()
    data.currentTurn = data.totalTurns - 5
    t.eq(gold(), {}, "the gold spaces with 6 turns left")
    data.currentTurn = data.totalTurns - 4
    t.eq(gold(), blocks(), "the gold spaces with 5 turns left")
  end},

  -- The gold spaces on the board map (P1 made human opens it with Z on the final turn)
  {name = "reveal_hidden_blocks.map", config = {reveal_hidden_blocks = true}, state = "mp3/chilly/turn1",
   run = function()
    data.currentTurn = data.totalTurns
    h.set_cpu(0, false)
    h.steps("until:msg=0x3002 w60 Z w90")
    t.eq(gold(), blocks(), "the gold spaces")
    t.screenshot("the map with the hidden blocks in gold")
  end},
}

return M
