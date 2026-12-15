-- A custom space uses the public registration API. The engine chooses
-- the spaces, loads the texture, and calls these handlers on landing.
local NAME = ...
local spaces = require "marioparty3.mp3_extra_spaces"
local game = require "marioparty3"
local column = require "lucky_results_column"
local M = {}

local function count(_, player)
  if player == nil then return false end
  local counts = state_of("marioparty3").lucky_counts
  counts[player + 1] = counts[player + 1] + 1
  return true -- count toward the Lucky Star instead of Blue Spaces
end

local function land()
  if random.float() < (config.lucky_space_item_chance or 0.333) then return game.SPACE.ITEM end
end

local function coins(_, player, amount)
  if amount == 3 then
    local choices = {7, 10, 12, 15, 20}
    return choices[random.int(#choices)]
  elseif amount == 6 then
    local choices = {12, 15, 20}
    return choices[random.int(#choices)]
  end
end

spaces.register_type {
  name = NAME,
  texture = asset("lucky_space.rgba"),
  ratio = config.lucky_space_ratio or 0,
  on_count = count,
  on_land = land,
  on_coins = coins,
  on_visitor = function() return random.int(0, 1) end,
}

function M.setup()
  if (config.lucky_space_ratio or 0) > 0 then column.install() end
end

return M
