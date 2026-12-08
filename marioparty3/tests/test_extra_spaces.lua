-- extra_spaces: Blue Spaces become other kinds, up to each kind's ratio of the board's solid spaces, and land as them;
-- the hidden blocks are moved to Blue Spaces
local t = require "rmg.test"
local h = require "mp3_test"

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
  -- A quarter of the solid spaces are Red Spaces and a fifth Item Spaces (Chilly Waters has fewer of its own), and
  -- the extra spaces are the board's
  {name = "extra_spaces.ratios", config = CONFIG, state = "mp3/chilly/turn1", run = function()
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
    t.wait_until(h.condition("msg=0x3002"), "P1's turn", 600)
    t.screenshot("extra spaces")
  end},

  -- The hidden blocks are on Blue Spaces, each on its own
  {name = "extra_spaces.hidden_blocks", config = CONFIG, state = "mp3/chilly/turn1", run = function()
    h.extra_spaces()
    t.wait(2)
    local blocks = {data.itemHiddenBlock, data.coinHiddenBlock, data.starHiddenBlock}
    t.note("Hidden blocks on spaces ", t.show(blocks))
    for k, s in ipairs(blocks) do
      t.check(s < data.spaceCount and h.space_type(s) == SP.BLUE, "hidden block " .. k .. " is on space " .. s ..
              ", not a Blue Space")
    end
    t.check(blocks[1] ~= blocks[2] and blocks[2] ~= blocks[3] and blocks[1] ~= blocks[3], "two blocks share a space")
  end},

  -- P1 (a computer) rolls 1 onto a Blue Space made red, and loses a Red Space's 3 coins (the player's chain position
  -- after a move isn't the space they landed on: the coins tell)
  {name = "extra_spaces.lands", config = CONFIG, state = "mp3/chilly/turn1", seconds = 15, run = function()
    local spaces = h.extra_spaces()
    local target
    for _, s in ipairs(h.reachable_spaces(SP.RED)) do
      if spaces[s + 1] == SP.RED and target == nil then target = s end
    end
    t.check(target ~= nil, "no Blue Space made red can be reached in one step")
    h.land_on(0, target)
    local coins = players[0].coins
    t.wait_until(function() return players[0].coins ~= coins end, "P1's coins to change", 1800)
    -- (the coins go down one at a time)
    t.wait_until(function() return players[0].coins == coins - 3 end, "P1 to lose 3 coins", 120)
    t.wait(30)
    t.eq(players[0].coins, coins - 3, "P1's coins")
    t.screenshot("P1 on a Blue Space made red")
  end},
}

return M
