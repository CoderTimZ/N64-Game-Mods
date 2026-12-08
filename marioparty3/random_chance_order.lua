-- Chance Time's three blocks stop in an unbiased random order: the game's own order is random too, but some orders
-- come up more often than others
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"
local rrandom = require "rmg.random"

local M = {}
local CODE = game.code(0x80105B58)

function M.setup()
  on_exec(0x80105B58, M.order)
end

function M.order()
  if game.scene() ~= game.SCENE.CHANCE_TIME or not mp.known_code(NAME, CODE) then return end
  local order = rrandom.shuffle({0, 1, 2})
  for i = 1, 3 do game.data.chanceOrder[i - 1] = order[i] end
end

return M
