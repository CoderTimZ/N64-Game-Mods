-- A human's controller plays for their computer teammates (mp_lib's mp_team_control), except in the game setup
-- and the final results
local game = require "marioparty3"
local shared = require "mp_lib.mp_team_control"

local M = {}

function M.setup() shared.install(M.disabled) end

-- (also on other versions of the game)
function M.disabled()
  local scene = game.scene()
  return scene == -1 or scene == game.SCENE.GAME_SETUP or scene == game.SCENE.FINAL_RESULTS
end

return M
