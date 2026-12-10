-- extra_spaces: Blue Spaces become other kinds, up to each kind's ratio of the board's solid spaces, are kept through
-- save states, and land as their kind (a ! Space made from a Blue Space starts Chance Time)
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local data, game, players = h.data, h.game, h.players
local SP = game.SPACE

local CONFIG = {extra_spaces = true, red_space_ratio = 0.25, chance_space_ratio = 0.1}
local SLOT_9 = "Save/State/Mario Party (U) [!]-8BC27121.st9"

-- The board's spaces once the custom ones are assigned (the spaces' first render, after the state loads)
local function extras()
  t.wait_until(function() return #state_of("mp_lib.mp_extra_spaces").spaces == data.spaceCount end, "the extra spaces", 60)
  return state_of("mp_lib.mp_extra_spaces").spaces
end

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

local function board_types()
  local types = {}
  for i = 0, data.spaceCount - 1 do types[i + 1] = h.space_type(i) end
  return types
end

-- (half away from zero, as the feature rounds)
local function round(x) return math.floor(x + 0.5) end

M.tests = {
  -- A quarter of the solid spaces are Red Spaces and a tenth ! Spaces (DK's has fewer Red Spaces of its own, and no
  -- ! Spaces), and the extra spaces are the board's
  {name = "extra_spaces.ratios", config = CONFIG, state = "mp1/dk/turn1", run = function()
    local spaces = extras()
    local counts, solid = type_counts()
    t.note("Solid spaces ", solid, ": red ", counts[SP.RED] or 0, ", chance ", counts[SP.CHANCE] or 0, ", blue ",
           counts[SP.BLUE] or 0)
    t.eq(counts[SP.RED], round(solid * 0.25), "the Red Spaces")
    t.eq(counts[SP.CHANCE], round(solid * 0.1), "the ! Spaces")
    for i = 0, data.spaceCount - 1 do
      local c = spaces[i + 1]
      if (c == SP.RED or c == SP.CHANCE) and h.space_type(i) ~= c then
        t.fail("space " .. i .. " is custom " .. c .. " but the board has it as " .. h.space_type(i))
      end
    end
    t.wait(60)
    t.screenshot("extra spaces")
  end},

  -- (the control: the board's own spaces)
  {name = "extra_spaces.off", state = "mp1/dk/turn1", run = function()
    t.wait(5)
    local counts = type_counts()
    t.eq(counts[SP.CHANCE], nil, "the ! Spaces")
  end},

  -- A save state (the emulator's, slot 9) made after the assignment, loaded once the extra spaces were forgotten,
  -- has them back, and the board's spaces are as they were. (A marker in memory, P4's most coins, tells the state is
  -- this run's.)
  {name = "extra_spaces.save_state", config = CONFIG, state = "mp1/dk/turn1", run = function()
    local spaces = extras()
    t.wait(2)
    local marker = 100 + math.floor(test.clock() * 1000) % 800
    players[3].maxCoins = marker
    local saved, types = t.show(spaces), board_types()
    emu.save_state(9)
    t.wait(30)
    t.check(test.exists(SLOT_9), "there's no " .. SLOT_9)
    for k = 1, #spaces do spaces[k] = SP.BLUE end
    players[3].maxCoins = 0
    t.load_state(SLOT_9)
    t.wait(2)
    t.eq(players[3].maxCoins, marker, "the marker in slot 9 (made in this run)")
    t.eq(t.show(state_of("mp_lib.mp_extra_spaces").spaces), saved, "the extra spaces after loading the state")
    t.eq(board_types(), types, "the board's spaces after loading the state")
  end},

  -- P1 (a computer) rolls 1 onto a Blue Space made a ! Space: Chance Time starts, and P1's ! Space count goes up
  {name = "extra_spaces.chance_time", config = CONFIG, state = "mp1/dk/turn1", seconds = 20, run = function()
    local spaces = extras()
    local target
    for _, s in ipairs(h.reachable_spaces(SP.CHANCE)) do
      if spaces[s + 1] == SP.CHANCE and target == nil then target = s end
    end
    t.check(target ~= nil, "no Blue Space made a ! Space can be reached in one step")
    h.land_next_on(0, target)
    t.wait_until(function() return data.currentScene == game.SCENE.CHANCE_TIME end, "Chance Time", 1800)
    t.eq(players[0].chanceSpaces, 1, "P1's ! Spaces")
    t.wait(150)
    t.screenshot("Chance Time from a Blue Space made a ! Space")
  end},
}

return M
