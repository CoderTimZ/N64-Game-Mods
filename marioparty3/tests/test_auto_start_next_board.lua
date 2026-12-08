-- auto_start_next_board: after the final results, the next board starts as a new game, with the same players
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, SCENE, PAD = h.data, h.players, h.SCENE, t.PAD

-- (the final results, as they start, P1 human)
local STATE = "mp3/end/final_results"

-- A on controller 1 (10 frames of every 30) until the final results end
local function leave_results()
  local start = test.frame()
  t.wait_until(function()
    t.hold(0, (test.frame() - start) % 30 < 10 and PAD.A or 0)
    return data.currentScene ~= SCENE.FINAL_RESULTS
  end, "the final results' end", 900)
  t.release(0)
end

local STATS = {"coins", "stars", "miniGameCoins", "maxCoins", "happeningSpaces", "redSpaces", "blueSpaces",
               "chanceSpaces", "bowserSpaces", "battleSpaces", "itemSpaces", "bankSpaces", "gameGuySpaces"}

M.tests = {
  -- Chilly Waters' results lead to Deep Bloober Sea's opening, turn 1, the players' scores and stats reset (and their
  -- characters kept)
  {name = "auto_start_next_board.next", config = {auto_start_next_board = true}, state = STATE, frames = 2400,
   seconds = 30, run = function()
    local board = data.currentBoard
    local characters = {}
    for i = 0, 3 do characters[i] = players[i].character end
    leave_results()
    t.eq(h.scene_name(data.currentScene), h.scene_name(SCENE.CHILLY_WATERS_BOARD + (board + 1) % 6), "the next scene")
    for i = 0, 3 do
      for _, stat in ipairs(STATS) do t.eq(players[i][stat], 0, "P" .. (i + 1) .. "'s " .. stat) end
      t.eq(players[i].items[0], h.game.ITEM.NONE, "P" .. (i + 1) .. "'s first item")
    end
    t.wait_until(function() return data.currentBoard == (board + 1) % 6 end, "the next board", 900)
    t.wait(300)
    t.screenshot("the next board's opening")
    t.eq(data.currentTurn, 1, "the turn")
    for i = 0, 3 do t.eq(players[i].character, characters[i], "P" .. (i + 1) .. "'s character") end
  end},

  -- (off: the castle grounds' transition)
  {name = "auto_start_next_board.off", state = STATE, frames = 1200, seconds = 20, run = function()
    leave_results()
    t.eq(h.scene_name(data.currentScene), "TRANSITION", "the next scene")
  end},
}

return M
