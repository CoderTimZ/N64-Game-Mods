-- When the swing meter reaches its end without the impact press, the shot is hit close to the perfect impact point
-- instead: exactly on it about half the time, and within one step of it about 95% of the time
local NAME = ...
local game = require "mario_golf_64"
local rmath = require "rmg.math"

local M = {}

function M.setup() game.on_layout_known(NAME, M.start) end

function M.start()
  on_exec(game.layout().impact, M.swing)
end

function M.swing()
  if game.at_impact() and game.shot().powerCursor == 69 then
    local offset = rmath.round(random.normal() * 0.75)      -- 0 ~ 50%, <=1 ~ 95%, <=2 ~ 99.9%, <=3 ~ 100.0%
    game.set_impact_frame(rmath.clamp(60 + offset, 0, 69))
  end
end

return M
