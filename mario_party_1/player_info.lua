-- The bingo page's player panels (mario_party's mp_player_info), sent to the bingo
-- site (mario_party's send_message).
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_1"
local shared = require "mp_player_info"

local M = {}

function M.setup()
  shared.install()
  on_exec(0x800FB158, M.final_results_sent)
end

-- The US version's final results code where the hook is (an overlay: see mario_party's known_code)
local WORDS = {{0x800FB158, 0x0C018D54}, {0x800FB15C, 0x24040002}}

-- The bingo page gets the players' stars with the bonus stars, which the final results add (in the loop ending here)
-- outside the scenes where star changes are sent
function M.final_results_sent()
  if game.data.currentScene == game.SCENE.FINAL_RESULTS and mp.known_code(NAME, WORDS) then
    for i = 0, 3 do mp.send_player_info(i) end
  end
end

return M
