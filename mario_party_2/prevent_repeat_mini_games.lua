-- The mini-game roulette from a queue for each type, which skips blocked mini-games and doesn't repeat one until the
-- others came up (mario_party's mp_mini_game_roulette), on Mario Party 2's roulette. The blocked mini-games are this feature's setting.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"
local shared = require "mp_mini_game_roulette"

local M = {}

-- The blocked mini-games (by number), from the setting's names
M.blocked = {}
for _, name in ipairs(config.blocked_mini_games or {}) do
  local g = game.MINI_GAME_NAMED[name]
  if g then M.blocked[g] = true end
end

local NOP = 0
local ROULETTE_SIZES = 0x800CBD10 -- Each roulette's number of mini-games (u8), by the roulette's type (s2)

-- The US version's words where it hooks (see mp.known_code), the roulette's landing, and the instructions it makes NOPs
-- (as they are before)
local CODE = {{0x8004AFA8, 0xA022F6C0}, {0x8004A4A8, 0x3042000F}, {0x8004A1FC, 0xA242004E}}
local PICKS_AGAIN = {{0x8004AFEC, 0x1490FFE2}, {0x8004B044, 0x1462FFCC}, {0x8004B0F0, 0x00400008},
                     {0x8004B140, 0x1040FF8D}}

-- Whether the code is the US version's (the instructions made NOPs: as they were, or NOPs)
local function known_code()
  if not mp.known_code(NAME, CODE) then return false end
  for _, w in ipairs(PICKS_AGAIN) do
    if mem.u32(w[1]) ~= NOP and not mp.known_code(NAME, {w}) then return false end
  end
  return true
end

function M.setup()
  mp.check_code_at_boot(NAME, CODE)
  mp.check_code_at_boot(NAME, PICKS_AGAIN)
  shared.install()
  on_exec(0x8004AFA8, M.populate)
  on_exec(0x8004A4A8, M.forward)
end

-- Populate mini-game roulette: for each slot (s0) the game picks a mini-game (v0) and stores it. The instructions that
-- would pick again (a duplicate, one played recently...) are made NOPs, and the scripts fill the whole roulette at the
-- first slot: each slot gets the scripts' mini-game.
function M.populate()
  if not mp.is_board_scene() or not known_code() then return end
  for _, w in ipairs(PICKS_AGAIN) do mem.set_code(w[1], NOP) end
  local slot = gpr.s0
  if slot == 0 then
    local type = game.mini_game_type(gpr.v0 & 0xFF)
    -- (the roulette stops at the slot in v0 at 0x8004A1FC)
    shared.fill({register = "v0", type = type, games = game.mini_games_of(type),
                        count = mem.u8(ROULETTE_SIZES + gpr.s2), land_on = 0x8004A1FC,
                        roulette = game.data.miniGameRoulette, blocked = M.blocked})
  end
  -- (past the roulette's 5 slots, the game's pick stays)
  if slot < 5 then gpr.v0 = game.data.miniGameRoulette[slot] end
end

-- The roulette doesn't jump backward
function M.forward()
  if mp.is_board_scene() and known_code() then gpr.v0 = 1 end
end

return M
