-- reveal_hidden_blocks: on the last turns, with the game's hidden blocks on, the Coin and Star blocks' spaces are drawn
-- gold (as a type of their own, with the gold texture); before them they're drawn as the Blue Spaces they are
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, game = h.data, h.game
local SP, HIDDEN = game.SPACE, game.HIDDEN

-- The spaces drawn gold over a few frames, sorted (the space render's type for each space: 0x800546B4, v0 after the
-- features' hook, s2 the space)
local function gold()
  local seen = {}
  local id = test.on_exec_done(0x800546B4, function()
    if gpr.v0 == HIDDEN then seen[gpr.s2] = true end
  end)
  t.wait(3)
  test.remove(id)
  local list = {}
  for s in pairs(seen) do list[#list + 1] = s end
  table.sort(list)
  return list
end

local function blocks()
  local list = {data.coinHiddenBlock, data.starHiddenBlock}
  table.sort(list)
  return list
end

-- (the spaces' first render after the state loads), with the game's hidden blocks on
local function set_up()
  h.extra_spaces()
  h.hidden_blocks_on()
  t.wait(2)
  t.note("Coin block on space ", data.coinHiddenBlock, ", Star block on ", data.starHiddenBlock)
end

-- The two Blue Spaces nearest P1 (for the screenshot)
local function near_p1()
  local function position(s)
    local v = game.space(s)
    return {v.x, v.y, v.z}
  end
  local p = position(h.space_of(0))
  local function distance(s)
    local q = position(s)
    return (q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2 + (q[3] - p[3]) ^ 2
  end
  local blue = {}
  for s = 0, data.spaceCount - 1 do
    if h.space_type(s) == SP.BLUE then blue[#blue + 1] = s end
  end
  table.sort(blue, function(a, b) return distance(a) < distance(b) end)
  return blue[1], blue[2]
end

M.tests = {
  -- On the final turn, the two blocks' spaces are drawn gold; on the turn before, none is
  {name = "reveal_hidden_blocks.final_turn", config = {reveal_hidden_blocks = true}, state = "mp2/western/turn1",
   run = function()
    set_up()
    data.currentTurn = data.totalTurns - 1
    t.eq(gold(), {}, "the gold spaces on the turn before the final one")
    data.currentTurn = data.totalTurns
    t.eq(gold(), blocks(), "the gold spaces on the final turn")
    t.check(state_of("mp2_extra_spaces").gold_texture ~= 0, "no gold texture")
    -- (the blocks moved next to P1, for the screenshot)
    data.coinHiddenBlock, data.starHiddenBlock = near_p1()
    t.eq(gold(), blocks(), "the gold spaces near P1")
    t.wait(150) -- (past the turn's banner)
    t.screenshot("hidden blocks in gold")
  end},

  -- With 5 turns: the blocks are shown from turn 16 of 20, not on turn 15
  {name = "reveal_hidden_blocks.turns", state = "mp2/western/turn1",
   config = {reveal_hidden_blocks = true, reveal_hidden_blocks_on_remaining_turns = 5}, run = function()
    set_up()
    data.currentTurn = data.totalTurns - 5
    t.eq(gold(), {}, "the gold spaces with 6 turns left")
    data.currentTurn = data.totalTurns - 4
    t.eq(gold(), blocks(), "the gold spaces with 5 turns left")
  end},

  -- With the game's hidden blocks off, none are shown
  {name = "reveal_hidden_blocks.blocks_off", config = {reveal_hidden_blocks = true}, state = "mp2/western/turn1",
   run = function()
    set_up()
    data.flags9 = data.flags9 & ~0x40
    data.currentTurn = data.totalTurns
    t.eq(gold(), {}, "the gold spaces with the hidden blocks off")
  end},
}

return M
