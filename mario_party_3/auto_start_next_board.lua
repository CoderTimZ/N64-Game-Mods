-- After the final results, the next board starts, with the same players and settings
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local SCENE = game.SCENE
local CODE = game.code(0x80048228)

function M.setup()
  mp.check_code_at_boot("auto_start_next_board", CODE)
  on_exec(0x80048228, M.next_scene)
end

-- The next scene (a0): instead of the castle grounds' transition after the final results, the next board, as a new
-- game (the players' coins, stars, items and stats as at the start)
function M.next_scene()
  if gpr.a0 ~= SCENE.TRANSITION or game.scene() ~= SCENE.FINAL_RESULTS then return end
  if not mp.known_code("auto_start_next_board", CODE) then return end
  gpr.a0 = SCENE.CHILLY_WATERS_BOARD + (game.data.currentBoard + 1) % 6
  gpr.a1 = 0
  for i = 0, 3 do
    local p = game.players[i]
    p.coins = 0
    p.stars = 0
    for k = 0, 2 do p.items[k] = game.ITEM.NONE end
    p.miniGameCoins = 0
    p.maxCoins = 0
    p.happeningSpaces = 0
    p.redSpaces = 0
    p.blueSpaces = 0
    p.chanceSpaces = 0
    p.bowserSpaces = 0
    p.battleSpaces = 0
    p.itemSpaces = 0
    p.bankSpaces = 0
    p.gameGuySpaces = 0
  end
end

return M
