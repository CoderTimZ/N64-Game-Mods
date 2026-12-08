-- enhanced_taunts: on the board, a human player pressing L alone (or D-pad Right...) plays their character's voice
-- (PlaySFX(sound, player)); a computer's controller doesn't
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local game = h.game
local SFX = game.SFX

-- P1 a human (controller 1) or a computer, the others computers; then presses a button on controller 1 and returns
-- the PlaySFX calls with one of the voices, as {sound, player}
local function press(button, p1_human)
  h.all_cpu()
  if p1_human then h.set_cpu(0, false, 0) end
  local voices = {}
  for _, s in pairs(SFX) do voices[s] = true end
  local played = {}
  test.on_exec(game.PLAY_SFX, function()
    if voices[gpr.a0] then played[#played + 1] = {gpr.a0, gpr.a1} end
  end)
  -- (the game reads the controllers a little after the board loads: 0x80009A1C stores a read's new presses)
  local reads = 0
  test.on_exec(0x80009A1C, function() reads = reads + 1 end)
  t.wait_until(function() return reads > 0 end, "the controllers' reading", 300)
  t.press(0, button)
  t.wait(10)
  return played
end

M.tests = {
  {name = "enhanced_taunts.taunt", config = {enhanced_taunts = true}, state = "mp3/chilly/turn1", run = function()
    t.eq(press(t.PAD.L, true), {{SFX.TAUNT, 0}}, "the voices played")
  end},

  {name = "enhanced_taunts.dpad_right", config = {enhanced_taunts = true}, state = "mp3/chilly/turn1", run = function()
    t.eq(press(t.PAD.RIGHT, true), {{SFX.BEING_CHOSEN, 0}}, "the voices played")
  end},

  -- A computer's controller plays nothing
  {name = "enhanced_taunts.not_computers", config = {enhanced_taunts = true}, state = "mp3/chilly/turn1",
   run = function()
    t.eq(press(t.PAD.L, false), {}, "the voices played")
  end},

  -- (the control: without the feature, L plays nothing)
  {name = "enhanced_taunts.off", state = "mp3/chilly/turn1", run = function()
    t.eq(press(t.PAD.L, true), {}, "the voices played")
  end},
}

return M
