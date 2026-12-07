-- The mini-game roulette from a queue for each type, which skips blocked mini-games and doesn't repeat one until the
-- others came up (mario_party's mp_mini_game_roulette), on Mario Party 1's roulette. The blocked mini-games are this feature's setting.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_1"
local shared = require "mp_mini_game_roulette"

local M = {}

-- The blocked mini-games (by number), from the setting's names
M.blocked = {}
for _, name in ipairs(config.blocked_mini_games or {}) do
  local g = game.MINI_GAME_NAMED[name]
  if g then M.blocked[g] = true end
end

-- The US version's code where the hooks are, where the roulette lands and where populate jumps to (see mario_party's
-- known_code)
local WORDS = {{0x80043AC4, 0xA0226454}, {0x80043AC8, 0x1A00000F}, {0x80043060, 0x3042000F}, {0x80043064, 0x14400009},
               {0x80042DB0, 0xA243004E}, {0x80043C90, 0x0C01BAE0}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install()
  on_exec(0x80043AC4, M.populate)
  on_exec(0x80043060, M.forward)
end

-- Populate mini-game roulette (func_8004388C). For each slot it picks a random mini-game of the type (s2) and stores
-- it here (slot s0), then picks again if it's a duplicate, recently played, or needs more coins than players have. The
-- scripts fill every slot themselves, so they skip all of that: picking again would throw their choice away (or never
-- end).
function M.populate()
  if not mp.is_board_scene() or gpr.s2 > game.MINI_GAME_TYPE.ONE_PLAYER or not mp.known_code(NAME, WORDS) then
    return
  end
  if gpr.s0 == 0 then
    local type = gpr.s2
    -- (the roulette, func_80042BAC, stores the slot it will stop on at 0x80042DB0, in v1)
    shared.fill({register = "v1", type = type, games = game.mini_games_of(type),
                        count = game.data.miniGameRouletteSizes[type], land_on = 0x80042DB0,
                        roulette = game.data.miniGameRoulette, blocked = M.blocked})
  end
  emu.jump(0x80043C90) -- Show the slot's mini-game
end

-- The roulette doesn't jump backward
function M.forward()
  if mp.is_board_scene() and mp.known_code(NAME, WORDS) then gpr.v0 = 1 end
end

return M
