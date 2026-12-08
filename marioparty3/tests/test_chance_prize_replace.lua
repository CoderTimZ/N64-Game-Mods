-- chance_prize_replace: Chance Time's outcomes become the ones set (here 1 Star becomes 20 Coins). The prize block's
-- faces are set as Chance Time starts, so the tests start with it.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game = h.data, h.game

-- Chance Time's prize block faces (copied from its table, by "lbu v0, 0(v0)" at 0x8010D190, which the feature
-- replaces) are all made 1 Star, the outcome replaced
local FACE_LOAD, FACE_LOAD_CODE = 0x8010D190, 0x90420000
local config = {chance_prize_replace = true, chance_prize_stars_1 = "20 Coins"}

local function stars_1_faces()
  test.on_exec(FACE_LOAD, function()
    if data.currentScene == game.SCENE.CHANCE_TIME and mem.u32(FACE_LOAD) == FACE_LOAD_CODE then
      mem.set_u8(gpr.v0, game.CHANCE_PRIZE.STARS_1)
    end
  end)
end

-- The prize the prize block stops on
local function prize()
  stars_1_faces()
  -- (as Chance Time starts, it still has the last one, until it's reset to -1)
  t.wait_until(function() return data.chancePrize == -1 end, "the prize's reset", 120)
  t.wait_until(function() return data.chancePrize >= 0 end, "the prize", 60 * 30)
  return data.chancePrize
end

M.tests = {
  {name = "chance_prize_replace.replaced", config = config, state = "mp3/chance_time/start", seconds = 20,
   run = function()
    local p = prize()
    t.eq(game.CHANCE_PRIZE_NAMES[p], "20 Coins", "the prize")
    t.wait(30)
    t.screenshot("the prize")
  end},

  -- (the control: the game's prize is 1 Star)
  {name = "chance_prize_replace.off", state = "mp3/chance_time/start", seconds = 20, run = function()
    t.eq(game.CHANCE_PRIZE_NAMES[prize()], "1 Star", "the game's prize")
  end},
}

return M
