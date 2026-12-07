-- A Battle Space becomes a Blue Space once its battle is played: a custom space
-- (mp3_custom_spaces draws the spaces as they are, and keeps it blue for the rest of the game)
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
require "mp3_custom_spaces"

local M = {}
local CODE = game.code(0x800FC3C8)

function M.setup()
  on_exec(0x800FC3C8, M.battle_done)
end

-- The battle routine is done: v0 = 0 if the battle was cancelled (the roulette made it worth 0 coins)
function M.battle_done()
  if not game.is_board_scene() or gpr.v0 == 0 or not mp.known_code(NAME, CODE) then return end
  local index = game.data.currentSpaceIndex
  local spaces = saved_of("mp_custom_spaces").spaces
  if index >= #spaces or index >= game.data.spaceCount then return end
  spaces[index + 1] = game.SPACE.BLUE
  game.space(index).type = game.SPACE.BLUE
end

return M
