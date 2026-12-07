-- Configured characters: a player with a character set in the settings
-- (character_1 .. character_4, "Any" for none) is always that character: the game reads it whenever it reads theirs,
-- and can't change it. Two players can be the same character (Chance Time still picks two players: see
-- mp_chance_time_fix).
--
--   install()  from the game's feature's setup
local mp = require "mario_party"

local M = {}

-- The character set for player i (0..3), or -1
function M.configured(i)
  return mp.character_named(config["character_" .. (i + 1)])
end

function M.install()
  local players = mp.game().players
  for i = 0, 3 do
    local c = M.configured(i)
    if c ~= -1 then
      players[i].character = c
      on_read(players[i], "character", M.keep_character, c)
      on_write(players[i], "character", M.keep_character, c)
    end
  end
end

function M.keep_character(character, c)
  if mp.is_known_version() then return c end
end

-- A save state has the characters it was made with in memory (the reads still get the configured ones): they're set
-- again, as at the start, so what reads memory directly (Chance Time's fix) sees them too. (Otherwise, with a state
-- made before the setting, Chance Time could pick one player twice, which Mario Party 2 never gets out of.)
function M.on_state_loaded(restored)
  if not mp.is_known_version() then return end
  local players = mp.game().players
  for i = 0, 3 do
    local c = M.configured(i)
    if c ~= -1 then players[i].character = c end
  end
end

return M
