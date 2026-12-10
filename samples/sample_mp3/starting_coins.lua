-- Extra Starting Coins: every player has config.starting_coins_amount coins as the party starts (the board's opening),
-- and the 10 the game gives everyone on top
local mp3 = require "marioparty3"

local M = {}

function M.setup()
  on_write(mp3.data, "currentScene", M.scene_changed)
end

function M.scene_changed(scene)
  if scene ~= mp3.SCENE.START_BOARD or not mp3.is_known_version() then return end
  for i = 0, 3 do
    mp3.players[i].coins = config.starting_coins_amount
  end
end

return M
