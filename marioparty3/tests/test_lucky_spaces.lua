-- lucky_spaces: a quarter of the Blue Spaces become Lucky Spaces, drawn with their own picture; landing on one gives
-- 7-20 coins (or works as an Item Space) and counts for the Lucky Star; the hidden blocks are never on one
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game, players = h.data, h.game, h.players
local SP, LUCKY = game.SPACE, game.LUCKY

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

-- P1 opens the detailed results (START, once the final results have shown) and moves the cursor right to column 5,
-- with a screenshot, then on to the end. Returns the numbers drawn ({column = {player = number}}), Toad's description
-- of each column the cursor was on ({column = text}), and the first column shown at the end
local function detailed_results()
  local numbers, descriptions = {}, {}
  -- (the number's drawing, once it's picked: column s3, the player's data s0, the number a2)
  test.on_exec(0x8010772C, function()
    local c = gpr.s3 & 0xFFFFFFFF
    numbers[c] = numbers[c] or {}
    numbers[c][(gpr.s0 - game.PLAYERS) // game.PLAYER_SIZE] = gpr.a2 & 0xFFFF
  end)
  -- (Toad's descriptions, 0x1900 to 0x190F, of the column the cursor is on)
  h.capture_messages(function(id, text)
    if id >= 0x1900 and id < 0x1910 then descriptions[mem.s32(0x801097B0) + mem.s32(0x801097B4)] = text end
  end)
  h.steps("w400 START w60")
  for _ = 1, 5 do h.steps("stick:127,0 w30") end
  t.eq(mem.s32(0x801097B0) + mem.s32(0x801097B4), 5, "the cursor's column")
  t.wait(30)
  t.screenshot("the detailed results, column 5")
  for _ = 1, 12 do h.steps("stick:127,0 w20") end
  local last_first = mem.s32(0x801097B0)
  t.note("Descriptions: ", t.show(descriptions), "; column 5's numbers: ", t.show(numbers[5]), "; first at the end ",
         last_first)
  return {numbers = numbers, descriptions = descriptions, last_first = last_first}
end

M.tests = {
  -- The detailed results (START on the final results) have a Lucky Spaces column after Blue Spaces (column 5 of
  -- 14): each player's Lucky Space count, and Toad's description says Lucky Spaces; the columns scroll one further
  {name = "lucky_spaces.results_column", config = {lucky_spaces = true}, state = "mp3/end/final_results",
   seconds = 20, run = function()
    local counts = {2, 0, 5, 1}
    state_of("marioparty3").lucky_counts = counts
    local r = detailed_results()
    t.eq(r.descriptions[5] and r.descriptions[5]:find("Lucky Spaces", 1, true) ~= nil, true,
         "column 5's description (" .. tostring(r.descriptions[5]) .. ") names Lucky Spaces")
    for i = 0, 3 do t.eq(r.numbers[5][i], counts[i + 1], "P" .. (i + 1) .. "'s number in column 5") end
    t.eq(r.last_first, 10, "the first column shown at the end")
  end},

  -- (off: column 5 is the game's Red Spaces, and the columns scroll to 9)
  {name = "lucky_spaces.results_column_off", state = "mp3/end/final_results", seconds = 20, run = function()
    local r = detailed_results()
    t.check(not (r.descriptions[5] or ""):find("Lucky", 1, true), "column 5's description names Lucky Spaces")
    for i = 0, 3 do t.eq(r.numbers[5][i], players[i].redSpaces, "P" .. (i + 1) .. "'s number in column 5") end
    t.eq(r.last_first, 9, "the first column shown at the end")
  end},

  -- A quarter of the Blue Spaces are Lucky Spaces: Blue Spaces in the board's spaces, drawn from a list of their own
  -- with their texture
  {name = "lucky_spaces.chosen", config = {lucky_spaces = true}, state = "mp3/chilly/turn1", run = function()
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
    local cs = state_of("mp3_extra_spaces")
    t.wait_until(function() return cs.textures[LUCKY] ~= nil and cs.space_lists[LUCKY + 1] ~= nil end, "the drawing", 60)
    t.eq(#cs.space_lists[LUCKY + 1], #lucky, "the Lucky Spaces drawn")
    for _, s in ipairs({data.itemHiddenBlock, data.coinHiddenBlock, data.starHiddenBlock}) do
      t.check(h.extra_spaces()[s + 1] ~= LUCKY, "a hidden block is on Lucky Space " .. s)
    end
    t.wait_until(h.condition("msg=0x3002"), "P1's turn", 600)
    t.screenshot("Lucky Spaces")
  end},

  -- P1 (a computer) lands on a Lucky Space with coins only: 7, 10, 12, 15 or 20 coins, and the Lucky Space count
  {name = "lucky_spaces.coins", config = {lucky_spaces = true, lucky_space_item_chance = 0}, state = "mp3/chilly/turn1",
   seconds = 15, run = function()
    h.land_on(0, reachable_lucky())
    local coins, count = players[0].coins, game.lucky_space_count(0)
    h.moved()
    t.screenshot("P1 on a Lucky Space")
    t.wait_until(function() return players[0].coins ~= coins end, "P1's coins", 300)
    -- (the coins go up one at a time)
    local last, still = players[0].coins, 0
    t.wait_until(function()
      if players[0].coins == last then still = still + 1 else last, still = players[0].coins, 0 end
      return still >= 30
    end, "P1's coins to settle", 600)
    local got = players[0].coins - coins
    t.note("P1 got ", got, " coins")
    t.check(got == 7 or got == 10 or got == 12 or got == 15 or got == 20, "P1 got " .. got .. " coins")
    t.eq(game.lucky_space_count(0), count + 1, "P1's Lucky Space count")
  end},

  -- With items only, the Lucky Space works as an Item Space: the item event's visitor is picked (and no coins)
  {name = "lucky_spaces.item", config = {lucky_spaces = true, lucky_space_item_chance = 1}, state = "mp3/chilly/turn1",
   seconds = 15, run = function()
    local visitor = false
    test.on_exec(0x800FE478, function() visitor = true end)
    h.land_on(0, reachable_lucky())
    local coins = players[0].coins
    h.moved()
    t.wait_until(function() return visitor end, "the Item Space's visitor", 600)
    t.wait(60)
    t.eq(players[0].coins, coins, "P1's coins")
    t.screenshot("the Item Space's visitor")
  end},
}

return M
