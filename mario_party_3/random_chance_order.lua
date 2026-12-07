-- Chance Time's three blocks stop in a random order
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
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
