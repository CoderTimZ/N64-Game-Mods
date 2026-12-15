-- Test inputs for MP3's board dice. Let the game draw each face, award
-- doubles, add the dice and start the walk. Never edit the walk counter.
local t = require "rmg.test"
local game = require "marioparty3"
local h = require "marioparty3.mp3_test"
local M = {}

function M.roll(player, faces)
  if type(faces) == "number" then faces = {faces} end
  local nextDie = 1
  local hook
  -- End of func_800DBC2C, just before the sprite is made. This includes
  -- poison dice and the game's preselected doubles as well as plain rolls.
  hook = test.on_exec(0x800DBE48, function()
    if gpr.s1 ~= player or not game.is_board_scene(game.scene()) then return end
    local entry = 0x800CDBD0 + player * 0x4C
    -- A Warp Block uses the same sprite routine with a blank face.
    if mem.u8(entry + 10) == 5 then return end
    local index = mem.u8(entry + 8)
    local face = faces[nextDie]
    t.eq(index, nextDie - 1, "board die index")
    t.check(face >= 1 and face <= (mem.u8(entry + 10) == 3 and 3 or 10), "legal board die")
    mem.set_u8(entry + 5 + index, face)
    t.note("DIE ",player+1," ",nextDie," ",face)
    nextDie = nextDie + 1
    if nextDie > #faces then test.remove(hook) end
  end)
end

function M.land(player, space, faces)
  M.roll(player, faces or 1)
  local hook
  hook = test.on_exec(h.STEP, function()
    if game.data.currentPlayerIndex ~= player then return end
    test.remove(hook)
    h.move_before(player, space)
  end)
end

return M
