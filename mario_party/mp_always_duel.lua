-- A duel always happens (Mario Party 2 and 3): the game decides whether one does at check
-- (v0).
--
--   install(check, feature, words)  its address, from the game's feature's setup. feature, words (optional): the
--       feature's id and the known code's words where it hooks (mp.known_code: the hook does nothing on other code)
local mp = require "mario_party"

local M = {}

function M.install(check, feature, words)
  on_exec(check, M.duel, feature, words)
end

function M.duel(feature, words)
  if mp.is_board_scene() and mp.known_code(feature, words) then gpr.v0 = 1 end
end

return M
