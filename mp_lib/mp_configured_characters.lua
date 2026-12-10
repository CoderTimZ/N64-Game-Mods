-- Configured characters: a player with a character set in the settings
-- (character_1 .. character_4, "Any" for none) is always that character: the game reads it whenever it reads theirs,
-- and can't change it. The setting is by player: player n is the n-th panel on the board, after the turn order. Two
-- players can be the same character only if two settings name it (Chance Time still picks two players: see
-- mp_chance_time_fix); the others are different characters, none of them a set one.
--
-- The turn order (Mario Party 1, 2) moves the players' data around, past the hooks on their characters: memory then
-- has the players' characters moved too, a set player's among them, while reading a set player still gives the set
-- one (so a set character would show twice, and one of the others not at all). Memory is put right after each frame,
-- and when a state loads: a set player's character is set again, and the player it moved to gets the character the
-- set player had in memory instead. A player without a set character who has a set one otherwise (the game wrote it)
-- gets another: one the game gave a set player, one the players had at the last frame, or the first one nobody is.
-- (The game can write another player that one later: the two without set characters then have the same one, and the
-- one that was given one gets another again.)
--
--   install()  from the game's feature's setup
local mp = require "mp_lib"

local M = {}

local S = state {
  given = {},   -- The characters the game last wrote to set players (and didn't keep), the latest last
  players = {}, -- The players' characters at the end of the last frame they were all different (player i at i + 1)
  replaced = {}, -- Whether player i (at i + 1) has a character given here, instead of the game's
}

-- The character set for player i (0..3), or -1
function M.configured(i)
  return mp.character_named(mp.game_config()["character_" .. (i + 1)])
end

local function any_configured()
  for i = 0, 3 do
    if M.configured(i) ~= -1 then return true end
  end
  return false
end

-- Whether c is a set player's character
local function is_set(c)
  for i = 0, 3 do
    if M.configured(i) == c then return true end
  end
  return false
end

local function playable(c)
  local g = mp.game()
  if g.is_playable then return g.is_playable(c) end
  return c >= 0 and c <= g.last_character
end

function M.install()
  if not any_configured() then return end
  local players = mp.game().players
  for i = 0, 3 do
    local c = M.configured(i)
    if c ~= -1 then
      players[i].character = c
      on_read(players[i], "character", M.keep_character, c)
    end
    on_write(players[i], "character", M.character_written, i)
  end
  on_frame(M.frame)
end

function M.keep_character(character, c)
  if mp.is_known_version() then return c end
end

-- A character for player i (who has none set), instead of a set one: one the game gave a set player (the latest
-- first), one the players had at the last frame, or any, that isn't set and no other player has; nil if none is.
-- (The scripts read memory: a set player's character there is the set one, once put right.)
function M.replacement(i)
  local players = mp.game().players
  local function free(c)
    if c == nil or not playable(c) or is_set(c) then return false end
    for j = 0, 3 do
      if j ~= i and players[j].character == c then return false end
    end
    return true
  end
  for k = #S.given, 1, -1 do
    local c = S.given[k]
    if free(c) then
      table.remove(S.given, k)
      return c
    end
  end
  for k = 1, 4 do
    if free(S.players[k]) then return S.players[k] end
  end
  for c = 0, mp.game().last_character do
    if free(c) then return c end
  end
  return nil
end

-- The game writes player i's character: a set player's stays (the one the game gave is kept for another player); a
-- player without one gets another character than a set one
function M.character_written(character, i)
  if not mp.is_known_version() then return end
  local c = M.configured(i)
  if c ~= -1 then
    if character ~= c and playable(character) then
      local given = S.given
      given[#given + 1] = character
      if #given > 4 then table.remove(given, 1) end
    end
    return c
  end
  S.replaced[i + 1] = is_set(character)
  if is_set(character) then return M.replacement(i) end
end

-- Puts the characters in memory right (see the top)
function M.put_right()
  local players = mp.game().players
  for i = 0, 3 do
    local c = M.configured(i)
    local old = players[i].character
    if c ~= -1 and old ~= c then
      players[i].character = c
      local moved_to
      for j = 0, 3 do
        if moved_to == nil and M.configured(j) == -1 and players[j].character == c then moved_to = j end
      end
      if moved_to and playable(old) and not is_set(old) then
        players[moved_to].character = old
      elseif playable(old) then
        S.given[#S.given + 1] = old
      end
    end
  end
  for i = 0, 3 do
    if M.configured(i) == -1 and is_set(players[i].character) then
      local r = M.replacement(i)
      if r then players[i].character = r end
      S.replaced[i + 1] = true
    end
  end
  -- (two players without set characters with the same one: the one given one, or else the latter, gets another)
  for i = 0, 3 do
    for j = i + 1, 3 do
      if M.configured(i) == -1 and M.configured(j) == -1 and players[i].character == players[j].character then
        local k = (S.replaced[i + 1] and not S.replaced[j + 1]) and i or j
        local r = M.replacement(k)
        if r then
          players[k].character = r
          S.replaced[k + 1] = true
        end
      end
    end
  end
end

-- Each frame: memory put right, and the players' characters, while they're all different
function M.frame()
  if not mp.is_known_version() then return end
  M.put_right()
  local players, seen, now = mp.game().players, {}, {}
  for i = 0, 3 do
    local c = players[i].character
    if not playable(c) or seen[c] then return end
    seen[c] = true
    now[i + 1] = c
  end
  S.players = now
end

-- A save state has the characters it was made with in memory: they're put right, so what reads memory directly
-- (Chance Time's fix) sees the set ones too. (Otherwise, with a state made before the setting, Chance Time could pick
-- one player twice, which Mario Party 2 never gets out of.)
function M.on_state_loaded(restored)
  if not mp.is_known_version() or not any_configured() then return end
  M.put_right()
end

return M
