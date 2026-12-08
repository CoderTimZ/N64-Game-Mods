-- block_weights: a roll's dice block is picked with the weights. P1 (a computer) rolls on DK's first turn; the block
-- is the one the game has at 0x80040828 (v0), after the feature's hook.
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local BLOCK = h.game.BLOCK

-- Every weight 0, but the ones given
local function weights(w)
  local c = {block_weights = true}
  for _, b in ipairs({"plus", "minus", "speed", "slow", "warp", "normal"}) do c["block_weight_" .. b] = w[b] or 0 end
  return c
end

-- P1's roll's block
local function first_block()
  local blocks = {}
  test.on_exec(0x80040828, function() blocks[#blocks + 1] = gpr.v0 end)
  t.wait_until(function() return #blocks > 0 end, "P1's dice block", 600)
  return blocks[1]
end

M.tests = {
  -- Only the Slow Block has a weight: P1's block is the Slow Block
  {name = "block_weights.one_block", config = weights({slow = 1}), state = "mp1/dk/turn1", run = function()
    t.eq(first_block(), BLOCK.SLOW, "the block")
    t.wait(90)
    t.screenshot("a Slow Block")
  end},

  -- Every weight 0: the normal block
  {name = "block_weights.all_zero", config = weights({}), state = "mp1/dk/turn1", run = function()
    t.eq(first_block(), BLOCK.NORMAL, "the block")
  end},
}

return M
