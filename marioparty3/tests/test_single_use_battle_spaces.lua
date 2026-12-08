-- single_use_battle_spaces: a Battle Space becomes a Blue Space once a battle is played on it (in the game and in the
-- extra spaces); a battle the roulette cancels (0 coins) leaves it a Battle Space
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local game = h.game
local SP = game.SPACE

local BATTLE_AMOUNTS = 0x80101E44 -- u16[5]: the battle roulette's coin amounts (0 cancels the battle)
local BATTLE_DONE = 0x800FC3C8    -- The battle routine is done (v0 = 0: cancelled)

local function set_battle_amounts(amount)
  for k = 0, 4 do mem.set_u16(BATTLE_AMOUNTS + k * 2, amount) end
end

-- The Battle Space P1 lands on
local function battle_space()
  local target = h.reachable_spaces(SP.BATTLE)[1]
  t.check(target ~= nil, "no Battle Space can be reached in one step")
  return target
end

M.states = {
  -- P1 (a computer; everyone is) has rolled 1 on turn 1 onto a Battle Space: the move's end, before the battle
  {name = "mp3/single_use_battle_spaces/landed", from = "mp3/chilly/turn1", version = 1, make = function()
    h.all_cpu()
    h.land_on(0, battle_space())
    h.moved()
  end},
}

-- From P1 on the Battle Space, the battle's amounts all made `amount`: the space, and a function telling whether the
-- battle routine is done (and its v0)
local function battle(amount)
  h.extra_spaces()
  local target = battle_space()
  set_battle_amounts(amount)
  local done
  test.on_exec(BATTLE_DONE, function() if game.is_board_scene() then done = gpr.v0 end end)
  return target, function() return done end
end

M.tests = {
  -- A battle the roulette makes worth 0 coins is cancelled: the space stays a Battle Space
  {name = "single_use_battle_spaces.cancelled", config = {single_use_battle_spaces = true},
   state = "mp3/single_use_battle_spaces/landed", seconds = 15, run = function()
    local target, done = battle(0)
    t.wait_until(function() return done() ~= nil end, "the battle routine", 3000)
    t.eq(done(), 0, "the battle routine's result (cancelled)")
    t.wait(2)
    t.eq(h.space_type(target), SP.BATTLE, "the space's type")
    t.check(h.extra_spaces()[target + 1] ~= SP.BLUE, "the extra spaces have the space as a Blue Space")
  end},

  -- A battle for 10 coins: as the battle routine ends (before the battle's mini-game), the space is a Blue Space, in
  -- the game and in the extra spaces (which keep it for the rest of the game)
  {name = "single_use_battle_spaces.used", config = {single_use_battle_spaces = true},
   state = "mp3/single_use_battle_spaces/landed", seconds = 15, run = function()
    local target, done = battle(10)
    t.wait_until(function() return done() ~= nil end, "the battle routine", 3000)
    t.check(done() ~= 0, "the battle was cancelled")
    t.wait(2)
    t.eq(h.space_type(target), SP.BLUE, "the space's type")
    t.eq(h.extra_spaces()[target + 1], SP.BLUE, "the space's custom type")
    t.wait_until(function() return not game.is_board_scene() end, "the battle's mini-game", 600)
  end},
}

return M
