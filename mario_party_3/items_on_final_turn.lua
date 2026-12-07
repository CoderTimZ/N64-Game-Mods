-- Item Spaces and the shops still give items on the final turn: where they read the
-- turn to check it isn't the last, they read the one before
local game = require "mario_party_3"

local M = {}

function M.setup()
  on_read(game.data, "currentTurn", M.final_turn)
end

function M.final_turn(turn)
  if not game.is_board_scene() or turn ~= game.data.totalTurns then return end
  local pc = emu.pc()
  if (pc == 0x800FE420 and mem.u32(pc) == 0x82830003) or -- Item Space
     mem.u32(pc + 32) == 0x0C036783 or  -- Toad's shop
     mem.u32(pc + 32) == 0x0C03B164 then -- Item Shop
    return (turn - 1) & 0xFF
  end
end

return M
