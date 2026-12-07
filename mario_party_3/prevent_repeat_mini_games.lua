-- The mini-game roulette from a queue for each type, which skips blocked mini-games and doesn't repeat one until the
-- others came up (mario_party's mp_mini_game_roulette), on Mario Party 3's Party mode roulette. The blocked mini-games are this feature's setting.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
local shared = require "mp_mini_game_roulette"

local M = {}

-- The blocked mini-games (by number), from the setting's names
M.blocked = {}
for _, name in ipairs(config.blocked_mini_games or {}) do
  local g = game.MINI_GAME_NAMED[name]
  if g then M.blocked[g] = true end
end

local NOP = 0
-- The roulette's checks against repeats (branches back), made NOPs: the US code's words there
local REPEAT_CHECKS = game.code(0x800DFED4, 0x800DFF40, 0x800DFF64, 0x800DFF78)
local CODE = game.code(0x800DFE90, 0x800DF3C0, 0x800DF120)
local ROULETTE_SIZES = 0x80100E18 -- Each roulette's number of mini-games (u8), by the roulette (s2)

-- (superstars_mini_games' enabled())
local function superstars_on()
  return config.superstars_mini_games == true and (config.bingo_url or "") ~= ""
end

function M.setup()
  M.install()
end

-- (superstars_mini_games installs the roulette too when this feature is off)
function M.install()
  shared.install()
  on_exec(0x800DFE90, M.populate)
  on_exec(0x800DF3C0, M.forward)
end

-- Populate mini-game roulette: for each slot (s0) the game picks a mini-game (v0) and stores it. The instructions that
-- would pick again are made NOPs, and the scripts fill the whole roulette at the first slot: each slot gets the
-- scripts' mini-game.
function M.populate()
  if not game.is_party_board_scene() or not mp.known_code(NAME, CODE) then return end
  for _, w in ipairs(REPEAT_CHECKS) do
    if mem.u32(w[1]) == w[2] then mem.set_code(w[1], NOP) end -- (once each time the board code loads)
  end
  local slot = gpr.s0
  if slot == 0 then
    local type = game.mini_game_type(gpr.v0 & 0xFF)
    local count = mem.u8(ROULETTE_SIZES + gpr.s2)
    -- (superstars_mini_games fills it with Mario Party Superstars mini-games, if it's on and has some for the type)
    if not (superstars_on() and call("superstars_mini_games", "populate_roulette", type, count)) then
      -- (the roulette stops at the slot in v0 at 0x800DF120)
      shared.fill({register = "v0", type = type, games = game.mini_games_of(type), count = count,
                          land_on = 0x800DF120, roulette = game.data.miniGameRoulette, blocked = M.blocked})
    end
  end
  -- (past the roulette's 5 slots, the game's pick stays)
  if slot < 5 then gpr.v0 = game.data.miniGameRoulette[slot] end
end

-- The roulette doesn't jump backward
function M.forward()
  if game.is_party_board_scene() and mp.known_code(NAME, CODE) then gpr.v0 = 1 end
end

return M
