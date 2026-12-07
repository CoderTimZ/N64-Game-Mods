-- Teammates share coins and stars: a player's coins, stars and most coins go to their
-- teammates in the scenes that change scores, unless the scene locks or disables that.
--
--   install(o)  from the game's feature's setup. o.locked() and o.disabled() (optional: the feature's functions):
--               whether teammates' scores stay as they are (like a Chance Time between teammates), and whether scores
--               change in a way syncing teammates would count twice. o.boo: the game has data.booRoutinePtr (Mario
--               Party 2 and 3), the board's Boo routine, which is hooked while the board runs so Boo can't steal from
--               the player's team.
local mp = require "mario_party"

local M = {}

local S = saved {
  boo_routine = 0, -- The Boo routine hooked now (its address), or 0
  boo_hook = 0,    -- ... and its hook's id
}

local feature -- What install got (read-only once the game starts)

local function locked() return feature.locked ~= nil and feature.locked() end
local function disabled() return feature.disabled ~= nil and feature.disabled() end

function M.install(o)
  feature = o
  local g = mp.game()
  for i = 0, 3 do
    on_write(g.players[i], "coins", M.coins_written, i)
    on_write(g.players[i], "stars", M.stars_written, i)
    on_write(g.players[i], "maxCoins", M.max_coins_written, i)
  end
  on_write(g.data, "currentPlayerIndex", M.turn_started)
  if o.boo then
    M.boo = true
    on_write(g.data, "booRoutinePtr", M.boo_routine_written)
    on_write(g.data, "currentScene", M.boo_scene_changed)
  end
end

function M.coins_written(coins, i)
  if not mp.is_score_scene() then return end
  local players = mp.game().players
  if locked() then return players[i].coins end
  if disabled() then return end
  for _, t in ipairs(mp.teammates(i)) do players[t].coins = coins end
end

function M.stars_written(stars, i)
  if not mp.is_score_scene() then return end
  local players = mp.game().players
  if locked() then return players[i].stars end
  if disabled() then return end
  for _, t in ipairs(mp.teammates(i)) do players[t].stars = stars end
end

function M.max_coins_written(maxCoins, i)
  if not mp.is_score_scene() then return end
  local players = mp.game().players
  if locked() then return players[i].maxCoins end
  for _, t in ipairs(mp.teammates(i)) do players[t].maxCoins = maxCoins end
end

-- A player's turn starts: their teammates get their coins and stars
function M.turn_started(index)
  if not mp.is_board_scene() or index < 0 or index >= 4 then return end
  local players = mp.game().players
  for _, t in ipairs(mp.teammates(index)) do
    players[t].coins = players[index].coins
    players[t].stars = players[index].stars
  end
end

-- Boo can't steal from the player's own team. The board's Boo routine (where data.booRoutinePtr points, hooked while
-- the board runs) takes everyone's teammates' coins and stars away until it returns.

-- (also as the game starts, when it isn't a board scene: nothing to do then)
function M.boo_routine_written(routine)
  if not mem.valid(routine) or routine == S.boo_routine or not mp.is_board_scene() then return end
  if S.boo_routine ~= 0 then remove_hook(S.boo_hook) end
  S.boo_hook = on_exec(routine, M.boo_routine_started)
  S.boo_routine = routine
end

function M.boo_routine_started()
  local i = mp.current_player()
  if i == nil then return end
  local players = mp.game().players
  for _, t in ipairs(mp.teammates(i)) do
    players[t].coins = 0
    players[t].stars = 0
  end
  on_exec_once(gpr.ra, M.boo_routine_returned)
end

function M.boo_routine_returned()
  local i = mp.current_player()
  if i == nil then return end
  local players = mp.game().players
  for _, t in ipairs(mp.teammates(i)) do
    players[t].coins = players[i].coins
    players[t].stars = players[i].stars
  end
end

-- A save state without the scripts' state (made before team scores were on) can be on a board
-- whose Boo routine was set before it: it's hooked then
function M.on_state_loaded(restored)
  if M.boo and not restored then M.boo_routine_written(mp.game().data.booRoutinePtr) end
end

function M.boo_scene_changed(scene)
  if mp.is_board_scene(scene) or S.boo_routine == 0 then return end
  remove_hook(S.boo_hook)
  S.boo_routine = 0
  S.boo_hook = 0
end

return M
