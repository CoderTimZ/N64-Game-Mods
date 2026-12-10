-- lucky_spaces: a quarter of the Blue Spaces become Lucky Spaces, drawn with their own picture; landing on one gives
-- 7-20 coins (or an item) and counts for the Lucky Star instead of the Blue one; the hidden blocks are never on one
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local data, game, players = h.data, h.game, h.players
local SP, LUCKY, ITEM = game.SPACE, game.LUCKY, game.ITEM

local function lucky_spaces()
  local list = {}
  for k, c in ipairs(h.extra_spaces()) do
    if c == LUCKY then list[#list + 1] = k - 1 end
  end
  return list
end

-- A Lucky Space a player can be moved one step onto
local function reachable_lucky()
  local spaces = h.extra_spaces()
  for _, s in ipairs(h.reachable_spaces(SP.BLUE)) do
    if spaces[s + 1] == LUCKY then return s end
  end
  t.fail("no Lucky Space can be reached in one step")
end

-- P1 (a computer) rolls 1 onto a Lucky Space; P1's coins and counts before
local function land_on_lucky()
  local s = reachable_lucky()
  local before = {coins = players[0].coins, lucky = game.lucky_space_count(0), blue = players[0].blueSpaces}
  h.land_on(0, s)
  h.moved()
  t.eq(h.space_of(0), s, "the space P1 landed on")
  return before
end

-- P2 made human (with only computers, the final results go by themselves), Start on the results (from frame 300 they
-- take it): the detailed results' icon group's size
local function detailed_results()
  local group
  test.on_exec(0x80103EDC, function() if data.currentScene == h.SCENE.FINAL_RESULTS then group = gpr.a0 end end)
  h.set_cpu(1, false, 0)
  t.wait(320)
  t.press(0, t.PAD.START, 5)
  t.wait_until(function() return group ~= nil end, "the detailed results", 300)
  return group
end

M.tests = {
  -- A quarter of the Blue Spaces are Lucky Spaces (Blue Spaces in the board's spaces), drawn with their texture; the
  -- hidden blocks aren't on one
  {name = "lucky_spaces.chosen", config = {lucky_spaces = true}, state = "mp2/western/turn1", run = function()
    local lucky = lucky_spaces()
    local blue = 0
    for i = 0, data.spaceCount - 1 do
      if h.space_type(i) == SP.BLUE then blue = blue + 1 end
    end
    t.note(#lucky, " Lucky Spaces of ", blue, " Blue Spaces: ", t.show(lucky))
    t.eq(#lucky, math.floor(blue * 0.25 + 0.5), "the Lucky Spaces")
    for _, s in ipairs(lucky) do
      t.check(h.space_type(s) == SP.BLUE, "Lucky Space " .. s .. " isn't a Blue Space in the board's spaces")
    end
    t.wait_until(function() return state_of("mp2_extra_spaces").lucky_texture ~= 0 end, "the Lucky Space texture", 60)
    -- (with the game's hidden blocks on, a block put on a Lucky Space moves off it)
    h.hidden_blocks_on()
    data.coinHiddenBlock = lucky[1]
    data.starHiddenBlock = lucky[2]
    t.wait(3)
    for _, s in ipairs({data.coinHiddenBlock, data.starHiddenBlock}) do
      t.check(h.extra_spaces()[s + 1] ~= LUCKY, "a hidden block is on Lucky Space " .. s)
    end
    t.wait(60)
    t.screenshot("Lucky Spaces")
  end},

  -- With coins only: 7, 10, 12, 15 or 20 coins, the Lucky Space count and not the Blue Space count
  {name = "lucky_spaces.coins", config = {lucky_spaces = true, lucky_space_item_chance = 0},
   state = "mp2/western/turn1",
   run = function()
    local before = land_on_lucky()
    t.wait_until(function() return players[0].coins ~= before.coins end, "P1's coins", 300)
    -- (the coins go up one at a time)
    local last, still = players[0].coins, 0
    t.wait_until(function()
      if players[0].coins == last then still = still + 1 else last, still = players[0].coins, 0 end
      return still >= 30
    end, "P1's coins to settle", 600)
    t.screenshot("P1 on a Lucky Space")
    local got = players[0].coins - before.coins
    t.note("P1 got ", got, " coins")
    t.check(got == 7 or got == 10 or got == 12 or got == 15 or got == 20, "P1 got " .. got .. " coins")
    t.eq(game.lucky_space_count(0), before.lucky + 1, "P1's Lucky Space count")
    t.eq(players[0].blueSpaces, before.blue, "P1's Blue Space count")
  end},

  -- With items only: P1 gets an item, and no coins
  {name = "lucky_spaces.item", config = {lucky_spaces = true, lucky_space_item_chance = 1}, state = "mp2/western/turn1",
   run = function()
    players[0].item = ITEM.NONE
    local before = land_on_lucky()
    t.wait_until(function() return players[0].item ~= ITEM.NONE end, "P1's item", 600)
    t.note("P1 got ", h.item_name(players[0].item))
    t.wait(30)
    t.screenshot("P1's item from a Lucky Space")
    t.eq(players[0].coins, before.coins, "P1's coins")
    t.eq(game.lucky_space_count(0), before.lucky + 1, "P1's Lucky Space count")
  end},

  -- The detailed results (Start, at the final results, with a human player: P2) have a Lucky Spaces column: its icon
  -- makes the icon group 14 sprites (0x80103EDC, a0; 13 without it). Right scrolls to it.
  {name = "lucky_spaces.results_column", config = {lucky_spaces = true}, state = "mp2/final_results", run = function()
    local counts = state_of("lucky_spaces").counts
    for k, n in ipairs({5, 2, 9, 0}) do counts[k] = n end
    t.eq(detailed_results(), 14, "the icon group's sprites")
    t.wait(60)
    for _ = 1, 6 do
      t.press(0, t.PAD.RIGHT, 10)
      t.wait(30)
    end
    t.screenshot("the Lucky Spaces column")
  end},

  -- (the control: 13 sprites)
  {name = "lucky_spaces.results_column_off", state = "mp2/final_results", run = function()
    t.eq(detailed_results(), 13, "the icon group's sprites")
  end},
}

return M
