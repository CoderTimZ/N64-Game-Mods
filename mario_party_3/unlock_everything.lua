-- Every mini-game, the Super Hard computer level and Waluigi's Island are unlocked, without changing the save
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local CODE = game.code(0x80035C00)

function M.setup()
  mp.check_code_at_boot("unlock_everything", CODE)
  on_exec_done(0x80035C00, M.mini_games)
  on_read(0x800CC158, "u8", M.super_hard)
  on_read(0x800CC159, "u8", M.waluigis_island)
end

-- The mini-games' flags (0x800CC0DE - 0x800CC0E5), as the game loads one (lbu a0)
function M.mini_games()
  if game.is_us() and mp.known_code("unlock_everything", CODE) then gpr.a0 = gpr.a0 | 0xFF end
end

-- Super Hard and Waluigi's Island are bits in the save's flags (GwCommon.flag[5] and [6]), which are made to read as
-- set. Not for the code that changes other flags in those bytes (_SetFlag and _ClearFlag read, change and write back
-- the whole byte) or that writes the save (the saveEncode and saveload code), so the unlocks never become part of the
-- save.
local function keeps_save(pc)
  return (pc >= 0x80035EF4 and pc < 0x80035F98)  -- _SetFlag, _ClearFlag
      or (pc >= 0x8004F290 and pc < 0x80050F50)  -- saveEncode, saveload
end

function M.super_hard(flags)
  if game.is_us() and not keeps_save(emu.pc()) then return flags | 0x20 end
end

function M.waluigis_island(flags)
  if game.is_us() and not keeps_save(emu.pc()) then return flags | 0x02 end
end

return M
