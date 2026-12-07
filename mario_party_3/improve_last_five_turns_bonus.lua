-- The Last Five Turns event's bonus is never Baby Bowser or Whomp, and its present is 10 to 30 coins
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local LAST_FIVE_TURNS = game.SCENE.LAST_FIVE_TURNS
local CODE = game.code(0x80107260, 0x80106A80, 0x80106ED4, 0x80106EF4)

-- In LAST_FIVE_TURNS, with its US code
local function active() return game.scene() == LAST_FIVE_TURNS and mp.known_code(NAME, CODE) end

local S = saved {bonus = 20} -- The present's coins

function M.setup()
  on_exec(0x80107260, M.no_baby_bowser_or_whomp) -- Prevent Baby Bowser
  on_exec(0x80106A80, M.no_baby_bowser_or_whomp) -- Prevent Whomp
  on_exec(0x80106ED4, M.choose_prize)
  on_exec_done(0x80106EF4, M.apply_prize)
  game.on_message_text(NAME, M.change_message)
end

function M.no_baby_bowser_or_whomp()
  if active() then gpr.v0 = 1 end
end

local PRIZES = {10, 20, 20, 20, 30, 30}

function M.choose_prize()
  if active() then S.bonus = PRIZES[random.int(#PRIZES)] end
end

function M.apply_prize()
  if active() then gpr.a1 = S.bonus end
end

-- Last Five Turns: the present for the predicted winner
function M.change_message(id, text)
  if id ~= 0x4308 or not active() then return text end
  return game.window_text("And to <1>, our predicted\nwinner, we award a\npresent of <YELLOW><OUTLINE>" ..
                          S.bonus .. " coins<NO_OUTLINE><RESET><YELLOW>!")
end

return M
