-- Maple's clubs (28 to 41) go 8% further, and their shots (power and normal) are 12.5% faster
local NAME = ...
local game = require "mario_golf_64"

local M = {}

function M.setup() game.on_layout_known(NAME, M.start) end

function M.start()
  local clubs = game.clubs()
  for i = 28, 41 do
    on_read(clubs[i], "distance", M.longer)
    on_read(clubs[i], "powerSpeed", M.faster)
    on_read(clubs[i], "normalSpeed", M.faster)
  end
end

-- (the host cuts the result towards zero)
function M.longer(distance) return distance * 1.08 end
function M.faster(speed) return speed * 1.125 end

return M
