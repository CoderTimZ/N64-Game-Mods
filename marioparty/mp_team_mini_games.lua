-- A 2 vs 2 mini-game's teams are the settings' teams: when the game decides the
-- round's teams from the players' panel colors (at determine_teams), and the colors split every team, they're made
-- team against team: the Red Team's panels red, the Blue Team's blue (with everyone on one team, all one color: a
-- 4-player mini-game).
--
--   install(determine_teams, feature, words)  its address, from the game's feature's setup. feature, words (optional):
--       the feature's id and the known code's words where it hooks (mp.known_code: the hook does nothing on other code)
local mp = require "marioparty"

local M = {}

function M.install(determine_teams, feature, words)
  on_exec(determine_teams, M.determine_teams, feature, words)
end

function M.determine_teams(feature, words)
  if not mp.is_board_scene() or not mp.known_code(feature, words) then return end
  local panels = mp.game().panels
  local BLUE, RED = mp.PANEL_COLOR.BLUE, mp.PANEL_COLOR.RED
  for i = 0, 3 do
    local color = panels[i].color
    if color ~= BLUE and color ~= RED then return end
  end
  for i = 0, 3 do -- every team is split
    local split = false
    for _, t in ipairs(mp.teammates(i)) do
      if panels[t].color ~= panels[i].color then split = true end
    end
    if not split then return end
  end
  -- (everyone is on the Red or the Blue Team here: a player on their own has no teammate to be split from)
  local cached = state_of("marioparty").cached_color
  for i = 0, 3 do
    panels[i].color = mp.team(i) == mp.BLUE_TEAM and BLUE or RED
    cached[i + 1] = panels[i].color
  end
end

return M
