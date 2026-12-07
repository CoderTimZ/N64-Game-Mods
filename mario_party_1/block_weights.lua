-- How often the dice block is each kind: the block a roll uses, picked with the
-- settings' weights
local NAME = ...
local game = require "mario_party_1"
local mp = require "mario_party"
local rrandom = require "rmg.random"

local M = {}

-- The settings' weights, by block, as rmg.random's weighted takes them. The blocks are taken in increasing order of
-- their numbers (NORMAL, 0xFF, last).
local B = game.BLOCK
M.weights = {
  [B.PLUS] = config.block_weight_plus or 0, [B.MINUS] = config.block_weight_minus or 0,
  [B.SPEED] = config.block_weight_speed or 0, [B.SLOW] = config.block_weight_slow or 0,
  [B.WARP] = config.block_weight_warp or 0, [B.NORMAL] = config.block_weight_normal or 0,
}

-- The US version's code where the hook is (see mario_party's known_code)
local WORDS = {{0x80040828, 0x3050001F}, {0x8004082C, 0x1600000E}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  on_exec(0x80040828, M.roll_block)
end

function M.roll_block()
  if mp.known_code(NAME, WORDS) then gpr.v0 = rrandom.weighted(M.weights) end
end

return M
