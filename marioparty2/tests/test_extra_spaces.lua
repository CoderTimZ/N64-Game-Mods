-- extra_spaces: Blue Spaces become other kinds, up to each kind's ratio of the board's solid spaces, and land as them;
-- the hidden blocks are kept on Blue Spaces
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, game, players = h.data, h.game, h.players
local SP = game.SPACE

local CONFIG = {extra_spaces = true, red_space_ratio = 0.25, item_space_ratio = 0.2}

-- How many of the board's solid spaces each type has, and how many solid spaces there are
local function type_counts()
  local counts, solid = {}, 0
  for i = 0, data.spaceCount - 1 do
    local type = h.space_type(i)
    counts[type] = (counts[type] or 0) + 1
    if game.is_solid(type) then solid = solid + 1 end
  end
  return counts, solid
end

-- (half away from zero, as the feature rounds)
local function round(x) return math.floor(x + 0.5) end

M.tests = {
  -- A quarter of the solid spaces are Red Spaces and a fifth Item Spaces, and the extra spaces are the board's
  {name = "extra_spaces.ratios", config = CONFIG, state = "mp2/western/turn1", run = function()
    local spaces = h.extra_spaces()
    local counts, solid = type_counts()
    t.note("Solid spaces ", solid, ": red ", counts[SP.RED] or 0, ", item ", counts[SP.ITEM] or 0, ", blue ",
           counts[SP.BLUE] or 0)
    t.eq(counts[SP.RED], round(solid * 0.25), "the Red Spaces")
    t.eq(counts[SP.ITEM], round(solid * 0.2), "the Item Spaces")
    for i = 0, data.spaceCount - 1 do
      local c = spaces[i + 1]
      if (c == SP.RED or c == SP.ITEM) and h.space_type(i) ~= c then
        t.fail("space " .. i .. " is custom " .. c .. " but the board has it as " .. h.space_type(i))
      end
    end
    t.wait(60)
    t.screenshot("extra spaces")
  end},

  -- With the game's hidden blocks on, a block put on a Blue Space made red is moved to a Blue Space (not the other
  -- block's)
  {name = "extra_spaces.hidden_blocks", config = CONFIG, state = "mp2/western/turn1", run = function()
    local spaces = h.extra_spaces()
    local red
    for i = 0, data.spaceCount - 1 do
      if spaces[i + 1] == SP.RED and red == nil then red = i end
    end
    h.hidden_blocks_on()
    data.coinHiddenBlock = red
    t.wait(3)
    local coin, star = data.coinHiddenBlock, data.starHiddenBlock
    t.note("Coin block put on space ", red, " (made red): now on ", coin, "; Star block on ", star)
    t.check(coin ~= red, "the Coin block stayed on the Red Space")
    t.check(coin >= 0 and h.space_type(coin) == SP.BLUE, "the Coin block is on space " .. coin .. ", not a Blue Space")
    t.check(coin ~= star, "both blocks are on space " .. coin)
  end},

  -- P1 (a computer) rolls 1 onto a Blue Space made red, and loses a Red Space's 3 coins
  {name = "extra_spaces.lands", config = CONFIG, state = "mp2/western/turn1", run = function()
    local spaces = h.extra_spaces()
    local target
    for _, s in ipairs(h.reachable_spaces(SP.RED)) do
      if spaces[s + 1] == SP.RED and target == nil then target = s end
    end
    t.check(target ~= nil, "no Blue Space made red can be reached in one step")
    local count = players[0].redSpaces
    h.land_on(0, target)
    h.moved()
    t.eq(h.space_of(0), target, "the space P1 landed on")
    t.wait_until(function() return players[0].coins == 7 end, "P1 to lose 3 coins", 300)
    t.wait(30)
    t.eq(players[0].coins, 7, "P1's coins")
    t.eq(players[0].redSpaces, count + 1, "P1's Red Space count")
    t.screenshot("P1 on a Blue Space made red")
  end},
}

return M
