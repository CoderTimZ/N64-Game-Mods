-- In M.P.I.Q., a player who answers wrong can't answer again, unless all four are out
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local CODE = game.code(0x8010B5B4)

function M.setup()
  on_exec(0x8010B5B4, M.jump)
end

-- v0: whether the player can't jump in (answer)
function M.jump()
  if game.scene() ~= game.SCENE.MPIQ or not mp.known_code(NAME, CODE) then return end
  local noJump = game.data.mpiqNoJump
  local allNoJump = noJump[0] ~= 0 and noJump[1] ~= 0 and noJump[2] ~= 0 and noJump[3] ~= 0
  if gpr.v0 == 0 and not allNoJump then
    gpr.v0 = 1 -- Prevent jumping
  elseif gpr.v0 == 1 and allNoJump then
    gpr.v0 = 0 -- Allow jumping
  end
end

return M
