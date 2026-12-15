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
    t.check(not cs().active, "ordinary board still overrides the game lists")
    data.currentTurn = data.totalTurns
    t.eq(gold(), blocks(), "the gold spaces on the final turn")
    t.check(cs().textures[HIDDEN] ~= nil, "no gold texture")
    t.check(cs().active and cs().buffer, "no replacement lists on the final turn")
    data.currentTurn = data.totalTurns - 1
    t.eq(gold(), {}, "the gold spaces after going back a turn")
    t.check(not cs().active, "custom drawing stayed on outside the reveal window")
  end},

  -- Lucky Spaces keep their texture and list while the gold pass comes and goes.
  {name = "reveal_hidden_blocks.with_lucky", config = {reveal_hidden_blocks = true, lucky_spaces = true},
   state = "mp3/chilly/turn1", run = function()
    rendered()
    data.currentTurn = data.totalTurns - 1
    t.eq(gold(), {}, "no early gold spaces")
    local lucky = cs().space_lists[game.LUCKY + 1]
    t.check(#lucky > 0 and cs().active, "no Lucky Spaces before the reveal")
    t.check(not cs().space_lists[HIDDEN + 1], "empty gold draw pass")
    data.currentTurn = data.totalTurns
    t.eq(gold(), blocks(), "the gold spaces with Lucky Spaces enabled")
    t.eq(cs().space_lists[game.LUCKY + 1], lucky, "Lucky Spaces on the final turn")
    t.check(cs().space_lists[HIDDEN + 1], "missing gold draw pass")
  end},

  -- Observe both sides of a draw pass, then load a mid-board save
  -- after changing the reveal window.
  {name = "reveal_hidden_blocks.restore", config = {reveal_hidden_blocks = true, lucky_spaces = true},
   state = "mp3/chilly/turn1", run = function()
    rendered()
    local at = 0x801012C4
    local original, swapped, restored
    test.on_exec(0x800EA6F4, function() original = mem.u32(at) end)
    test.on_exec(0x800EA838, function()
      if original and mem.u32(at) == cs().buffer and original ~= cs().buffer then swapped = true end
    end)
    test.on_exec(0x800EADD0, function()
      if swapped and mem.u32(at) == original and not cs().original then restored = true end
    end)
    t.wait_until(function() return restored end, "the original list pointer after drawing", 60)
    data.currentTurn = data.totalTurns
    t.eq(gold(), blocks(), "gold before saving")
    local file = "TestStates/mp3-space-renderer-roundtrip.st"
    t.check(test.save_state(file), "saving the board")
    t.wait(30)
    data.currentTurn = 1
    t.eq(gold(), {}, "gold before loading")
    t.load_state(file)
    t.eq(gold(), blocks(), "gold after loading")
    t.eq(data.currentTurn, data.totalTurns, "the loaded turn")
    t.check(not cs().overflow_hook, "ordinary board used the overflow fallback")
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
