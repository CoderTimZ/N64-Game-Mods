-- Chance Time with players of the same character: Chance Time picks its two players by
-- character, so with two players of the same character it could pick the wrong one, or the same player twice. The
-- game finds the player for the first and second character at pick_first and pick_second (a0): these pick a player
-- with that character who isn't the other one instead (data.chancePlayer1 and chancePlayer2 have them).
--
--   install(pick_first, pick_second, feature, words)  from the game's feature's setup. feature, words (optional): the
--       feature's id and the known code's words where it hooks (mp.known_code: the hooks do nothing on other code)
local mp = require "mario_party"

local M = {}

function M.install(pick_first, pick_second, feature, words)
  on_exec(pick_first, M.first, feature, words)
  on_exec(pick_second, M.second, feature, words)
end

function M.first(feature, words)
  local g = mp.game()
  if g.data.currentScene == g.SCENE.CHANCE_TIME and mp.known_code(feature, words) then
    M.pick(g.data.chancePlayer1, g.data.chancePlayer2)
  end
end

function M.second(feature, words)
  local g = mp.game()
  if g.data.currentScene == g.SCENE.CHANCE_TIME and mp.known_code(feature, words) then
    M.pick(g.data.chancePlayer2, g.data.chancePlayer1)
  end
end

-- A random player with the character who isn't player `other` (none: a0 stays the game's). Each block's byte holds
-- 0xFF until it stops, then its character, which the game turns into the player's index at once (in the same code,
-- where these hooks are): so `other` is the player the other block already picked, or 0xFF (no one yet).
function M.pick(character, other)
  local players, choices = mp.game().players, {}
  for i = 0, 3 do
    if players[i].character == character and i ~= other then choices[#choices + 1] = i end
  end
  if #choices > 0 then gpr.a0 = choices[random.int(#choices)] end
end

return M
