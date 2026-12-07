-- An Item Shop sometimes sells another game phase's or rank's items.
-- random_item_shop_rank_and_phase replaces it when both are on.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local CODE = game.code(0x800EEA50) -- (the rank function the shops call, whose return is hooked)
local PHASE = game.GAME_PHASE

-- The game phase and the player's rank the shop's items are for (once per visit)
local S = saved {phase = -1, rank = -1}

function M.setup()
  if config.random_item_shop_rank_and_phase then return end -- (replaced by it)
  on_read(game.data, "currentTurn", M.shop_opening)
  on_exec(0x800EEA50, M.shop_items)
end

-- The Item Shop reads the turn as it opens: a new visit
function M.shop_opening(turn)
  if not game.is_board_scene() or mem.u32(emu.pc() + 32) ~= 0x0C03B164 then return end -- Not the Item Shop
  S.phase = -1
  S.rank = -1
end

-- The player's rank (v0), with the phase in s1, for the Item Shop's stock: picked once a visit
function M.shop_items()
  if not game.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local ra = gpr.ra
  if mem.u32(ra + 12) ~= 0x00041840 or mem.u32(ra + 16) ~= 0x00641821 or mem.u32(ra + 20) ~= 0x00031880 or
     mem.u32(ra + 24) ~= 0x00651821 then
    return -- Not the Item Shop
  end
  if S.phase == -1 and S.rank == -1 then
    S.phase = gpr.s1
    S.rank = gpr.v0
    if random.int(1, 3) == 1 then
      if S.phase == PHASE.EARLY then S.phase = PHASE.MID
      elseif S.phase == PHASE.MID then S.phase = random.int(0, 1) == 0 and PHASE.EARLY or PHASE.END
      elseif S.phase == PHASE.END then S.phase = PHASE.MID end
    end
    if random.int(1, 3) == 1 then
      -- (another rank than the player's: of 1st-2nd in the middle phase, 1st-3rd in the end)
      if S.phase == PHASE.MID then
        local ranks = {0, 1}
        table.remove(ranks, math.min(S.rank, 1) + 1)
        S.rank = ranks[random.int(#ranks)]
      elseif S.phase == PHASE.END then
        local ranks = {0, 1, 2}
        table.remove(ranks, math.min(S.rank, 2) + 1)
        S.rank = ranks[random.int(#ranks)]
      end
    end
  end
  gpr.s1 = S.phase
  gpr.v0 = S.rank
end

return M
