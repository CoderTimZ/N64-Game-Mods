-- The board map's scroll speed, times a multiplier: the map view's scroll speed is f12
-- at scroll.
--
--   install(scroll, multiplier, feature, words)  from the game's feature's setup (a multiplier of 1 changes nothing: no
--       hook). feature, words (optional): the feature's id and the known code's words where it hooks (mp.known_code)
local mp = require "mario_party"

local M = {}

function M.install(scroll, multiplier, feature, words)
  if multiplier ~= 1.0 then on_exec(scroll, M.faster, multiplier, feature, words) end
end

function M.faster(multiplier, feature, words)
  if mp.is_board_scene() and mp.known_code(feature, words) then fpr.f12 = fpr.f12 * multiplier end
end

return M
