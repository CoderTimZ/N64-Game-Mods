-- A human player pressing one of some buttons by itself plays their character's voice
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

local BT, SFX = game.BUTTON, game.SFX
local CODE = game.code(0x80009A1C, game.PLAY_SFX)
local VOICES = {
  [BT.L] = SFX.TAUNT, [BT.D_R] = SFX.BEING_CHOSEN, [BT.D_L] = SFX.GETTING_AN_ITEM, [BT.D_D] = SFX.WINNING_A_STAR,
  [BT.D_U] = SFX.WINNING_A_MINI_GAME, [BT.C_R] = SFX.DESPAIR_1, [BT.C_L] = SFX.DESPAIR_2,
  [BT.C_D] = SFX.LOSING_A_MINI_GAME, [BT.C_U] = SFX.LOSING_A_MINI_GAME,
}

function M.setup()
  mp.check_code_at_boot("enhanced_taunts", CODE)
  on_exec_done(0x80009A1C, M.button_pressed)
end

-- The game stores a controller's (t0) new presses (v0) in data.buttons: a button pressed alone plays a voice
function M.button_pressed()
  if gpr.v0 == 0 or not game.is_us() or game.data.totalTurns == 0 then return end
  local port = gpr.t0
  if port >= 4 then return end -- (not a controller)
  local sfx = VOICES[game.data.buttons[port]]
  if sfx == nil or not mp.known_code("enhanced_taunts", CODE) then return end
  for i = 0, 3 do
    if game.players[i].controller == port then
      if game.players[i].flags & 1 == 0 then call_game(game.PLAY_SFX, {sfx, i}) end
      return
    end
  end
end

return M
