-- A human's controller plays for their computer teammates (mp_lib's mp_team_control), except in the game setup
-- and the final results
local game = require "marioparty2"
local shared = require "mp_lib.mp_team_control"

local M = {}

function M.setup() shared.install(M.disabled) end

function M.disabled()
  local scene = game.data.currentScene
  return scene == game.SCENE.GAME_SETUP or scene == game.SCENE.FINAL_RESULTS
end

return M
