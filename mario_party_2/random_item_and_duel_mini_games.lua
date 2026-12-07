-- Random item and duel mini-games: Item Spaces and duels play a random
-- board's mini-game (from a queue of boards for each, which doesn't repeat one until the others came up), rather than
-- the board's own
local mp = require "mario_party"
local game = require "mario_party_2"
local rrandom = require "rmg.random"

local M = {}

-- The blocked mini-games (by number), from the setting's names
M.blocked = {}
for _, name in ipairs(config.blocked_item_and_duel_mini_games or {}) do
  local g = game.MINI_GAME_NAMED[name]
  if g then M.blocked[g] = true end
end

local BOARDS = {0, 1, 2, 3, 4, 5}

local S = saved {
  item_queue = {},  -- The boards for Item Space mini-games (a shuffle stream; empty: none yet)
  duel_queue = {},  -- ... and for duels
  duel_board = -1,  -- The board chosen for the duel, until its mini-game is unlocked (-1: none)
}

function M.setup()
  on_write(game.data, "currentScene", M.clear_queues)
  on_read(game.data, "currentBoard", M.pick_board)
end

function M.clear_queues(scene)
  if scene ~= game.SCENE.START_BOARD then return end
  S.item_queue = {}
  S.duel_queue = {}
end

local function not_blocked(games)
  return function(b) return not M.blocked[games[b]] end
end

-- The duel's board is read twice: first to start its mini-game, then to unlock it (in the mini-game flags at
-- 0x800F8C7C, for the mini-game lists): both get the board chosen for it. (The queues start on the first read of the
-- board, wherever it is.)
function M.pick_board(board)
  if not mp.is_board_scene() then return end
  local pc = emu.pc()

  if pc == 0x80064594 then -- Unlock the duel mini-game
    local chosen = S.duel_board
    S.duel_board = -1
    if chosen >= 0 then return chosen end
    return
  end

  if rrandom.stream_empty(S.duel_queue) then S.duel_queue = rrandom.stream(BOARDS) end
  if rrandom.stream_empty(S.item_queue) then S.item_queue = rrandom.stream(BOARDS) end

  -- Skips the boards whose mini-game is blocked (unless all of them are)
  if pc == 0x80064574 then -- Start the duel mini-game
    local b = rrandom.stream_next(S.duel_queue, not_blocked(game.DUEL_MINI_GAMES))
    S.duel_board = b
    return b
  elseif pc == 0x80066428 then -- Start the Item Space mini-game
    return rrandom.stream_next(S.item_queue, not_blocked(game.ITEM_MINI_GAMES))
  end
end

return M
