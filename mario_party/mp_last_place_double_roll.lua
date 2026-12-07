-- The player in last place rolls twice (Mario Party 2 and 3): the game reads how
-- many dice blocks they hit from data.numberOfRolls.
--
--   install()  from the game's feature's setup
local mp = require "mario_party"

local M = {}

function M.install()
  on_read(mp.game().data, "numberOfRolls", M.double_roll)
end

function M.double_roll(rolls)
  local g = mp.game()
  if not mp.is_board_scene() or g.data.currentTurn <= 1 then return end
  if mp.is_in_last_place(mp.current_player()) and rolls < 2 then return 2 end
end

return M
