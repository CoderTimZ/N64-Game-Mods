-- save_state_before_each_player_turn (a package setting): a save state at the start of each player's turn, player
-- n's in slot n. P1's turn on Chilly Waters goes by (a roll of 1) with a marker in memory (P4's most coins, a number
-- of this run's), then P2's turn starts; slot 2's state, loaded, is P2's turn with the marker.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players = h.data, h.players

local SLOT_2 = "Save/State/Mario Party 3 (U) [!]-76A8BBC8.st2"

M.tests = {
  {name = "save_state_before_each_player_turn.slot", config = {save_state_before_each_player_turn = true},
   state = "mp3/chilly/turn1", run = function()
    local marker = 100 + math.floor(test.clock() * 1000) % 800
    t.wait(5)
    players[3].maxCoins = marker
    h.force_roll(1)
    t.wait_until(function() return data.currentPlayerIndex == 1 end, "P2's turn", 1200)
    t.wait(10)
    t.check(test.exists(SLOT_2), "there's no " .. SLOT_2)
    players[3].maxCoins = 0
    data.currentPlayerIndex = 3
    t.load_state(SLOT_2)
    t.eq(data.currentPlayerIndex, 1, "whose turn slot 2 has")
    t.eq(players[3].maxCoins, marker, "the marker in slot 2 (made in this run)")
  end},
}

return M
