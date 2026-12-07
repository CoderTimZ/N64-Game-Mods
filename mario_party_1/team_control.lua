-- A human's controller plays for their computer teammates (mario_party's mp_team_control), except in the game setup
-- and the final results
local game = require "mario_party_1"
local shared = require "mp_team_control"

local M = {}

function M.setup() shared.install(M.disabled) end

function M.disabled()
  local scene = game.data.currentScene
  return scene == game.SCENE.GAME_SETUP or scene == game.SCENE.FINAL_RESULTS_2
end

return M
