-- The final results stay until someone presses A and Z together
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

local A, Z = 0x80, 0x20 -- (in the input's buttons)
local CODE = game.code(0x80109348)

local S = saved {input = {0, 0, 0, 0}} -- Each controller's last input (port p at p + 1)

function M.setup()
  on_input(M.input)
  on_exec(0x80109348, M.proceed)
end

function M.input(port, buttons)
  if port >= 0 and port < 4 then S.input[port + 1] = buttons end
end

function M.proceed()
  if game.scene() ~= game.SCENE.FINAL_RESULTS or not mp.known_code(NAME, CODE) then return end
  local pressed = 0
  for _, buttons in ipairs(S.input) do
    if buttons & A ~= 0 and buttons & Z ~= 0 then pressed = 1 end
  end
  gpr.v0 = pressed
end

return M
