-- Computer players' shots are hit close to the perfect impact point rather than exactly on it: exactly on it about two
-- thirds of the time, and almost always within one step of it (after auto_swing, so it wins for computer players)
local NAME = ...
local game = require "mario_golf_64"
local rmath = require "rmg.math"

local M = {}

function M.setup() game.on_layout_known(NAME, M.start) end

function M.start()
  on_exec(game.layout().impact, M.cpu_swing)
end

function M.cpu_swing()
  if not game.at_impact() then return end
  local shot = game.shot()
  if shot.playerId >= 4 or game.current_player().cpu == 0 then return end
  local offset = rmath.round(random.normal() * 0.5)
  game.set_impact_frame(rmath.clamp(60 + offset, 0, 69))
end

return M
