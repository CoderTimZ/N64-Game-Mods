-- The bingo page's player panels: sends players to it (mp.send_player_info) when their
-- stars, coins, panel color or computer flag change, and around mini-games. Make it the game's last feature: hooks at
-- one address run in the order they're set, so these see the values the game's other hooks leave. A game with items
-- adds them in its own hooks.
--
--   install()  from the game's feature's setup
local mp = require "mario_party"

local M = {}

function M.install()
  local g = mp.game()
  for i = 0, 3 do
    on_write(g.players[i], "stars", M.stars_changed, i)
    on_write(g.players[i], "coins", M.coins_changed, i)
    on_write(g.panels[i], "color", M.panel_color_changed, i)
    on_write(g.players[i], "flags", M.cpu_flag_changed, i)
  end
  on_write(g.data, "currentScene", M.mini_game_scene_changed)
end

-- (each change is in memory before it's sent, as the game is about to store it)
function M.stars_changed(stars, i)
  local p = mp.game().players[i]
  if not mp.is_score_scene() or stars == p.stars then return end
  p.stars = stars
  mp.send_player_info(i)
end

function M.coins_changed(coins, i)
  local p = mp.game().players[i]
  if not mp.is_score_scene() or coins == p.coins then return end
  p.coins = coins
  mp.send_player_info(i)
end

function M.panel_color_changed(color, i)
  local cached = saved_of("mario_party").cached_color
  if not mp.is_board_scene() or color == mp.game().panels[i].color or color == cached[i + 1] or
     color > mp.PANEL_COLOR.GREEN then
    return
  end
  cached[i + 1] = color
  mp.send_player_info(i)
end

function M.cpu_flag_changed(flags, i)
  local p = mp.game().players[i]
  if not mp.is_board_scene() or (flags & 1) == (p.flags & 1) then return end
  p.flags = flags
  mp.send_player_info(i)
end

function M.mini_game_scene_changed(scene)
  local g = mp.game()
  local current = g.data.currentScene
  if current == g.SCENE.MINI_GAME_RESULTS then
    for i = 1, 4 do saved_of("mario_party").cached_color[i] = mp.PANEL_COLOR.NONE end
  end
  if current == g.SCENE.MINI_GAME_RESULTS or mp.is_mini_game_scene(scene) or scene == g.SCENE.MINI_GAME_RULES then
    for i = 0, 3 do mp.send_player_info(i) end
  end
end

return M
