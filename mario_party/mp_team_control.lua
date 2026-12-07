-- A player's controller plays for their teammates: a player whose teammate is human and on
-- a lower-numbered controller gets that controller's input (and isn't a computer).
--
--   install(disabled)  from the game's feature's setup. disabled(): the feature's function, whether everyone has to
--                      press buttons themselves (in some scenes).
local mp = require "mario_party"

local M = {}

local S = saved {last_input = {0, 0, 0, 0}} -- Each controller's input as the game last read it (port p at p + 1)

local disabled -- What install got (read-only once the game starts)

function M.install(f)
  disabled = f
  on_input(M.input)
end

function M.input(port, buttons)
  if not disabled() then
    local players = mp.game().players
    local p
    for i = 0, 3 do
      if players[i].controller == port then p = i; break end
    end
    if p ~= nil then
      local team = mp.team(p)
      for t = 0, 3 do
        if mp.team(t) == team and players[t].controller < port and not mp.is_cpu(t) then
          players[p].flags = players[p].flags & ~1 -- Not a computer
          buttons = S.last_input[players[t].controller + 1]
          break
        end
      end
    end
  end
  S.last_input[port + 1] = buttons
  return buttons
end

return M
