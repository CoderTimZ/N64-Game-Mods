-- The shot's percentages: the meet area's and the power's, as the game would use them (putts always show 100%),
-- lowered in the rain, and the power bar at the shot's actual power
local NAME = ...
local game = require "mario_golf_64"
local rmath = require "rmg.math"

local M = {}

function M.setup() game.on_layout_known(NAME, M.start) end

function M.start()
  local layout = game.layout()
  on_exec(layout.lieText, M.adjust_percentage)
  on_exec(layout.lieTextDraw, M.move_text)
  for _, a in ipairs(layout.shotDistance) do on_exec(a, M.shot_power) end
end

-- The HUD's sprintf(g_PrintBuffer, "%3d-%3d", ...) of the lie's percentages: a1 is the format, a2 and a3 the
-- percentages. It prints one percentage instead, with a format of its own until sprintf returned.
function M.adjust_percentage()
  local rain = game.is_raining()
  if game.shot().clubType == game.PUTTER then
    gpr.a2 = rmath.round((rain and 0.80 or 1) * 100)
  else
    gpr.a2 = rmath.round((rain and 0.95 or 1) * (0.25 * gpr.a2 + 0.75 * gpr.a3))
  end
  local format = gpr.a1
  local old = mem.string(format)
  mem.set_string(format, "%3d%%")
  on_exec_once(game.layout().lieTextDone, M.restore_format, format, old)
end

function M.restore_format(format, old)
  mem.set_string(format, old)
end

-- A bit to the right (a1 is the x of the DrawShadowedText that draws it)
function M.move_text()
  gpr.a1 = gpr.a1 + 15
end

-- The actual shot power (v0 is GetSelectedShotDistance()'s result, before the HUD prints it)
function M.shot_power()
  local power = game.shot_power()
  if power ~= 0 then gpr.v0 = (gpr.v0 * power & 0xFFFFFFFF) // 30 end
end

return M
