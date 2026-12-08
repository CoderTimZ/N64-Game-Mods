-- uniform_random_targets: the game's random player picks (func_800EF0D8, which favors the leader) pick each player
-- equally, and Boo's "random" steal picks equally among the opponents with something to steal
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, game = h.data, h.players, h.game

local PICKS = 1200

-- Ranks made different (stars 1, 0, 3, 2: P3 leads), then the pick called PICKS times, not the current player (1) or
-- anyone (0): the count of each player picked
local function picks(not_current)
  for i, s in ipairs({1, 0, 3, 2}) do
    players[i - 1].stars = s
    players[i - 1].coins = 10
  end
  t.wait(2)
  local counts, done = {[0] = 0, 0, 0, 0}, false
  t.once(h.SLEEP, function()
    for _ = 1, PICKS do
      local r = call_game(0x800EF0D8, {not_current and 1 or 0}) & 3
      counts[r] = counts[r] + 1
    end
    done = true
  end)
  t.wait_until(function() return done end, "the picks", 60)
  t.note(string.format("P%d's turn, %s: %d %d %d %d", data.currentPlayerIndex + 1,
                       not_current and "not them" or "anyone",
                       counts[0], counts[1], counts[2], counts[3]))
  return counts
end

local function near(count, expected, slack) return math.abs(count / PICKS - expected) <= slack end

-- --- Boo ---

-- The board's Boo code that reads the "random" target (see the feature)
local BOO_TARGET_CODE = {0x50400005, 0x2610FFFF, 0x82E2000F, 0x14620004, 0x00101080, 0x2610FFFF, 0x0601FFF1,
                         0x00101080, 0x03A21021, 0x9452007A, 0x24110001}
local COINS, STARS = {60, 0, 10, 10}, {1, 1, 3, 2}

M.states = {
  -- P1 uses a Boo Bell on turn 1 (everyone's a computer): Boo's first message (0x6200). Boo's menus come next: coins
  -- or stars (0x80107BB4, ~30 frames later), then whom (0x80107BD4). Ranks: P3 (3 stars), P4 (2), P1 (1 star, 60
  -- coins), P2 (1 star, no coins). Boo's options are set by now: Steal Stars needs an opponent with a star
  {name = "mp3/uniform_random_targets/boo", from = "mp3/chilly/turn1", version = 2, make = function()
    for i = 0, 3 do
      h.set_cpu(i, true)
      players[i].coins = COINS[i + 1]
      players[i].stars = STARS[i + 1]
    end
    players[0].items[0] = game.ITEM.BOO_BELL
    t.wait_until(h.condition("msg=0x6200"), "Boo", 60 * 30)
  end},
}

-- Waits for the call of a menu at addr, and for it to show
local function menu(addr, what)
  local called = false
  t.once(addr, function() called = true end)
  t.wait_until(function() return called end, what, 60 * 10)
  t.wait(30)
end

-- From Boo, `count` times (the feature's numbers seeded differently): P1 (a human now) steals coins or stars from
-- "Your Choice" (Boo picks). The count of steals from each player
local function boo_steals(stars, count)
  local stolen = {[0] = 0, 0, 0, 0}
  for n = 1, count do
    t.load("mp3/uniform_random_targets/boo")
    test.seed("uniform_random_targets", 900 + n)
    h.set_cpu(0, false, 0)
    local found = mem.find(table.unpack(BOO_TARGET_CODE))
    t.check(#found == 1, "Boo's target code found " .. #found .. " times")
    local from = -1
    t.once(found[1] + 8 * 4 + 8, function() from = gpr.s2 end)
    menu(0x80107BB4, "Boo's coins or stars")
    if stars then t.press(0, t.PAD.DOWN) end
    t.press(0, t.PAD.A)
    menu(0x80107BD4, "Boo's whom")
    for _ = 1, 4 do t.press(0, t.PAD.DOWN) end
    if n == 1 then t.screenshot("Your Choice") end
    t.press(0, t.PAD.A)
    t.wait_until(function() return from >= 0 end, "Boo's target", 60 * 10)
    stolen[from & 3] = stolen[from & 3] + 1
  end
  t.note(string.format("Boo's %s steals from P1-P4: %d %d %d %d", stars and "star" or "coin", stolen[0], stolen[1],
                       stolen[2], stolen[3]))
  return stolen
end

M.tests = {
  {name = "uniform_random_targets.anyone", config = {uniform_random_targets = true}, state = "mp3/chilly/turn1",
   run = function()
    local c = picks(false)
    for i = 0, 3 do t.check(near(c[i], 0.25, 0.05), "P" .. (i + 1) .. " picked " .. c[i] .. " times") end
  end},

  {name = "uniform_random_targets.not_current", config = {uniform_random_targets = true}, state = "mp3/chilly/turn1",
   run = function()
    local c = picks(true)
    local current = data.currentPlayerIndex
    t.eq(c[current], 0, "the current player's picks")
    for i = 0, 3 do
      if i ~= current then t.check(near(c[i], 1 / 3, 0.06), "P" .. (i + 1) .. " picked " .. c[i] .. " times") end
    end
  end},

  -- Coins: P2 has none, so P3 and P4 are equally likely (the game always picks the lowest-ranked with coins, P4)
  {name = "uniform_random_targets.boo_coins", config = {uniform_random_targets = true},
   state = "mp3/uniform_random_targets/boo", seconds = 30, run = function()
    local c = boo_steals(false, 10)
    t.check(c[0] == 0 and c[1] == 0, "a steal from P1 or P2")
    t.check(c[2] >= 2 and c[3] >= 2, "P3 and P4 aren't both picked")
  end},

  -- Stars: the opponents all have one, so each is equally likely (the game favors the leader)
  {name = "uniform_random_targets.boo_stars", config = {uniform_random_targets = true},
   state = "mp3/uniform_random_targets/boo", seconds = 30, run = function()
    local c = boo_steals(true, 12)
    t.eq(c[0], 0, "steals from P1")
    for i = 1, 3 do t.check(c[i] >= 2, "P" .. (i + 1) .. " picked " .. c[i] .. " times") end
  end},

  -- (the control: the game's coin steals all hit P4)
  {name = "uniform_random_targets.boo_off", state = "mp3/uniform_random_targets/boo", seconds = 30, run = function()
    local c = boo_steals(false, 3)
    t.eq(c[3], 3, "the game's steals from P4")
  end},

  -- (the control: the game favors the leader, P3)
  {name = "uniform_random_targets.off", state = "mp3/chilly/turn1", run = function()
    local c = picks(false)
    t.check(c[2] / PICKS > 0.30 and c[1] / PICKS < 0.20, "the game's picks don't favor the leader")
  end},
}

return M
