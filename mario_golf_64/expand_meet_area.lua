-- Every club's meet area (the swing meter's sweet spot) halfway towards the same size, so the differences between
-- clubs (and so between characters) are halved
local NAME = ...
local game = require "mario_golf_64"

local M = {}

function M.setup() game.on_layout_known(NAME, M.start) end

function M.start()
  local clubs = game.clubs()
  for i = 0, #clubs - 1 do on_read(clubs[i], "meetArea", M.expand) end
end

function M.expand(meetArea)
  return meetArea // 2 + 59
end

return M
