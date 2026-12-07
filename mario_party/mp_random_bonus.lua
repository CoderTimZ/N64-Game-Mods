-- Random bonus stars: 3 random bonus stars instead of the game's, from the ones someone
-- has a stat for (if 3 do; else from all of them). When the board ends (in a bonus scene), the game loads each
-- player's stat for its i-th bonus star (with the player's index in a register, into v1 or v0): these hooks change it
-- to the player's stat for the bonus star picked instead.
--
--   install(o, loads, after_load, register, names)  from the game's feature's setup. o: the feature's functions,
--       bonuses() (the bonus star types that can be picked, as numbers, in increasing order) and stat(i, type) (player
--       i's stat for one: the most wins; a whole number). loads: a list of {address, scene, slot (0..2), in_v1};
--       after_load: whether the stat is loaded by the instruction at the address (an on_exec_done hook) or after it;
--       register: the one with the player's index ("s3"...); names: each type's name for the log ([type] =
--       "MINI_GAME"...). feature, words (optional, after names): the feature's id and the known code's words where the
--       stats are loaded, by scene ([scene] = {{address, word}, ...}: mp.known_code; the stats stay the game's on other
--       code).
--   saved_of("mp_random_bonus").bonus: the bonus stars picked, in the game's order (when there are 3 or more)
local mp = require "mario_party"
local rrandom = require "rmg.random"

local M = {}

local S = saved {bonus = {}}

local game -- The feature's functions (read-only once the game starts)

function M.install(o, loads, after_load, register, names, feature, words)
  game = o
  local scenes = {}
  for _, l in ipairs(loads) do scenes[#scenes + 1] = l[2] end
  on_write(mp.game().data, "currentScene", M.pick_bonus, scenes, names)
  -- (in increasing order of address)
  local sorted = {}
  for _, l in ipairs(loads) do sorted[#sorted + 1] = l end
  table.sort(sorted, function(a, b) return a[1] < b[1] end)
  for _, l in ipairs(sorted) do
    local hook = after_load and on_exec_done or on_exec
    hook(l[1], M.replace_stat, l[2], l[3], l[4], register, feature, words)
  end
end

-- The bonus scene starts: picks the bonus stars
function M.pick_bonus(scene, scenes, names)
  local isBonusScene = false
  for _, s in ipairs(scenes) do
    if s == scene then isBonusScene = true end
  end
  if not isBonusScene then return end
  local all = game.bonuses()
  local bonus = {}
  for _, b in ipairs(all) do
    local someone = false
    for i = 0, 3 do
      if game.stat(i, b) > 0 then someone = true end
    end
    if someone then bonus[#bonus + 1] = b end
  end
  if #bonus < 3 then
    bonus = {}
    for k, b in ipairs(all) do bonus[k] = b end
  end
  if #bonus >= 3 then
    rrandom.shuffle(bonus)
    log.info("Bonus Stars: [" .. names[bonus[1]] .. ", " .. names[bonus[2]] .. ", " .. names[bonus[3]] .. "]")
  end
  S.bonus = bonus
end

function M.replace_stat(scene, slot, in_v1, register, feature, words)
  local bonus = S.bonus
  if mp.game().data.currentScene ~= scene or #bonus < 3 or not mp.known_code(feature, words and words[scene]) then
    return
  end
  local i = gpr[register]
  if i >= 4 then return end -- (not a player)
  local value = game.stat(i, bonus[slot + 1])
  if in_v1 then gpr.v1 = value else gpr.v0 = value end
end

return M
