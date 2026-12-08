-- The board without its black bars: the board crops its 3D view (camera 0) with a scissor of (16, 12) to
-- (304, 228), a black border 16 pixels wide at the sides and 12 high at the top and bottom, and its wipes move that
-- scissor's edges in. CameraScissorSet(camera, rect) copies the rect to the camera; this widens the copy, where an
-- edge is the border's, to the screen's edge. The game's rect stays as it is, so the wipes work as before (only their
-- edges that are still the border's reach the screen's).
--
--   install(ret, offset, rect, right, feature, words)  from the game's feature's setup. ret: CameraScissorSet's
--       "jr ra" (the delay slot stores the bottom edge, f0, at camera + offset + 12; v0 is the camera, a1 the rect);
--       offset: the camera's scissor (left, top, right, bottom floats); rect: the board's rect; right: the screen's
--       width (the border's right edge is 16 less). feature, words: the feature's id and the known code's words where
--       it hooks (mp.known_code)
local mp = require "mp_lib"

local M = {}

local LEFT, TOP, BOTTOM, SCREEN_HEIGHT = 16, 12, 228, 240

function M.install(ret, offset, rect, right, feature, words)
  on_exec(ret, M.widen, offset, rect, right, feature, words)
end

function M.widen(offset, rect, right, feature, words)
  if gpr.a0 ~= 0 or gpr.a1 ~= rect or not mp.known_code(feature, words) then return end
  local x1, y1, x2, y2 = mem.f32(rect), mem.f32(rect + 4), mem.f32(rect + 8), mem.f32(rect + 12)
  if x1 >= x2 or y1 >= y2 then return end -- (closed: a wipe's end)
  local camera = gpr.v0 + offset
  if x1 == LEFT then mem.set_f32(camera, 0) end
  if y1 == TOP then mem.set_f32(camera + 4, 0) end
  if x2 == right - LEFT then mem.set_f32(camera + 8, right) end
  if y2 == BOTTOM then fpr.f0 = SCREEN_HEIGHT end
end

return M
