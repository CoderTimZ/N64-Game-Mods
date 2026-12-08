-- player_info: the bingo page's player panels get a player's changes (test mode keeps what the scripts send: test.sent)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local players, SPACE = h.players, h.game.SPACE

-- P1 (a computer) rolls 1 onto a Blue Space: 3 coins, and a blue panel. The "player" messages sent then, by player
-- (1-4)
local function land_on_blue()
  h.move_before(0, h.reachable_spaces(SPACE.BLUE)[1])
  h.force_roll(1)
  h.sent()
  t.wait_until(function() return players[0].coins == 13 end, "P1's 3 coins", 1200)
  t.wait(30)
  local _, by_player = h.sent()
  return by_player
end

M.tests = {
  {name = "player_info.blue_space", config = h.bingo{player_info = true}, state = "mp3/chilly/turn1", run = function()
    local p1 = land_on_blue()[1]
    t.check(p1 ~= nil, "P1 wasn't sent")
    t.eq(p1.coins, 13, "P1's coins sent")
    t.eq(p1.color, "BLUE", "P1's panel color sent")
    t.eq(p1.chr, h.mp.CHARACTER_KEYS[players[0].character], "P1's character sent")
    t.eq(p1.itemSlots, 3, "P1's item slots sent")
  end},

  -- (the control: nothing is sent)
  {name = "player_info.off", config = h.bingo(), state = "mp3/chilly/turn1", run = function()
    for i in pairs(land_on_blue()) do t.fail("P" .. i .. " was sent") end
  end},
}

return M
