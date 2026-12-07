-- Every 5th turn's mini-game gives twice the coins: a message announces it as the
-- turn starts, and the mini-game results read each player's coins doubled
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

local INTERVAL = 5
local CODE = game.code_of(game.code(0x800FEF1C), game.GLOBAL_MESSAGE_CODE)

function M.setup()
  for i = 0, 3 do
    on_read(game.players[i], "gameCoinsMain", M.double_coins)
    on_read(game.players[i], "gameCoinsExtra", M.double_coins)
  end
  on_exec_done(0x800FEF1C, M.turn_started)
end

function M.double_coins(amount)
  if game.scene() ~= game.SCENE.MINI_GAME_RESULTS then return end
  if (game.data.currentTurn - 1) % INTERVAL == 0 then return (amount * 2) & 0xFFFF end
end

function M.turn_started()
  if not game.is_board_scene() or game.data.currentTurn % INTERVAL ~= 0 then return end
  if not mp.known_code(NAME, CODE) then return end
  game.show_global_message("          Bonus Mini-Game!\n\n" ..
                                  "                 <YELLOW><COIN_OUTLINE> × 2<RESET>", 0x15)
end

return M
