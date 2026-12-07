-- Chance Time's outcomes replaced by others
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local CODE = game.code(0x8010D190)

-- Each outcome's replacement (by number), from the settings
M.replacement = {}
for prize = 0, 8 do
  local choice = config["chance_prize_" .. game.CHANCE_PRIZE_KEYS[prize]:lower()]
  for other = 0, 8 do
    if game.CHANCE_PRIZE_NAMES[other] == choice then M.replacement[prize] = other end
  end
end

function M.setup()
  on_exec_done(0x8010D190, M.prize)
end

-- The outcome picked (v0)
function M.prize()
  if game.scene() ~= game.SCENE.CHANCE_TIME or not mp.known_code(NAME, CODE) then return end
  local replacement = M.replacement[game.s32(gpr.v0)]
  if replacement then gpr.v0 = replacement end
end

return M
