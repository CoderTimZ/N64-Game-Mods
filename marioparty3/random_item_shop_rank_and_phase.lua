-- An Item Shop's stock and its Item Bag's items are for a random rank and game phase, instead of the player's rank and
-- how far into the game it is. The phase is that of a random turn, so each
-- phase is as likely as the turns it covers. Each visit picks once, for both.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"

local M = {}
local CODE = game.code(0x800EEA50) -- (the rank function the shops call, whose return is hooked)

local S = state {phase = -1, rank = -1} -- The visit's phase and rank (-1 until the shop asks for them)

function M.setup()
  on_read(game.data, "currentTurn", M.shop_opening)
  on_exec(0x800EEA50, M.shop_items)
end

-- The Item Shop reads the turn as it opens: a new visit
function M.shop_opening(turn)
  if not game.is_board_scene() or mem.u32(emu.pc() + 32) ~= 0x0C03B164 then return end -- Not the Item Shop
  S.phase = -1
  S.rank = -1
end

-- The phase BoardGetTurnTier gives for a turn
function M.phase_of(turn)
  local d = game.data
  local row = d.totalTurns // 5 - 2
  if row < 0 or row >= 9 then row = 0 end
  for i = 0, 1 do
    if d.gamePhaseTable[row * 3 + i] > turn then return i end
  end
  return game.GAME_PHASE.END
end

-- Each board's shop reads table[phase][rank] right after the call, with the phase in s1 for the stock and in s0 for
-- the Item Bag
function M.shop_items()
  if not game.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local ra = gpr.ra
  local stock = mem.u32(ra + 12) == 0x00041840 and mem.u32(ra + 16) == 0x00641821 and
                mem.u32(ra + 20) == 0x00031880 and mem.u32(ra + 24) == 0x00651821
  local bag = mem.u32(ra) == 0x00108080 and mem.u32(ra + 4) == 0x8FAD008C and mem.u32(ra + 8) == 0x020D8021 and
              mem.u32(ra + 12) == 0x02028021
  if not stock and not bag then return end
  if S.phase == -1 then
    S.phase = M.phase_of(random.int(1, math.max(game.data.totalTurns, 1)))
    S.rank = random.int(0, 3)
  end
  if stock then gpr.s1 = S.phase else gpr.s0 = S.phase end
  gpr.v0 = S.rank
end

return M
