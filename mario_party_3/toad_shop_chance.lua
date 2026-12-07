-- How often a shop is Toad's rather than Baby Bowser's
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

M.chance = config.toad_chance or 0.5
local CODE = game.code(0x800ECEDC)

local S = saved {addresses = {}} -- Where each board's code decides (the scene, as text -> the addresses found)

function M.setup()
  on_exec(0x800ECEDC, M.shop_chance)
end

-- RNGPercentChance's return: on the board's call that decides the shop, Toad's with the chance
function M.shop_chance()
  if not game.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local addresses = S.addresses
  local key = tostring(game.data.currentScene)
  if addresses[key] == nil then addresses[key] = mem.find(0x0C03B3A7, 0x24040042, 0x00021400, 0x2C420001) end
  local call = gpr.ra - 8
  for _, a in ipairs(addresses[key]) do
    if a == call then
      gpr.v0 = random.float() < M.chance and 1 or 0
      return
    end
  end
end

return M
