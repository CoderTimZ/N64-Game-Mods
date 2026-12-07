-- Random bonus stars (mario_party's mp_random_bonus), with Mario Party 1's stats and bonus star messages
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_1"
local shared = require "mp_random_bonus"

local M = {}
local SCENE, B = game.SCENE, game.BONUS

-- The bonus stars that can be picked, and their names: the settings' (an empty name: never picked)
M.names = {}
for b = 0, 8 do
  local name = config["bonus_" .. game.BONUS_KEYS[b]:lower()]
  if name ~= nil and name ~= "" then M.names[b] = name end
end

local S = saved {
  message_id = 0,     -- The message being loaded
  replacement = nil,  -- ... and the bonus star text (game bytes) loaded instead
}

-- The US version's code where the hooks are: the message loader's and the text window's (the main code), and where
-- each bonus scene's code (overlays, one for each scene, at the same addresses) loads the stats (see mario_party's
-- known_code)
local MAIN_WORDS = {{0x8005B7E8, 0x27BDFFE0}, {0x8005B7EC, 0xAFBF001C}, {0x8005B7FC, 0x97A40014},
                    {0x8005B800, 0x0C00EDA9}, {0x8005B824, 0x02001021}, {0x8005B828, 0x8FBF001C},
                    {0x8004D930, 0x27BDFFD8}, {0x8004D934, 0xAFBF0020}}
M.FINISH_WORDS = {
  [SCENE.FINISH_BOARD] = {{0x800F828C, 0x846332D4}, {0x800F82D0, 0x842232D4}, {0x800F8648, 0x846332D6},
                      {0x800F868C, 0x842232D6}, {0x800F8A04, 0x806332D8}, {0x800F8A48, 0x802232D8}},
  [SCENE.FINISH_BOARD_NO_STARS] = {{0x800F8454, 0x846332D4}, {0x800F8498, 0x842232D4}, {0x800F87E0, 0x846332D6},
                               {0x800F8824, 0x842232D6}, {0x800F8B6C, 0x806332D8}, {0x800F8BB0, 0x802232D8}},
}

-- Whether the bonus scene's code (and the main code the hooks use) is the US version's
local function known()
  return mp.known_code(NAME, MAIN_WORDS) and mp.known_code(NAME, M.FINISH_WORDS[game.data.currentScene])
end

function M.setup()
  -- Where the game loads a player's stat (by its index in s3) for each of its 3 bonus stars, into v1 and then v0
  local loads = {}
  for scene, slots in pairs({
    [SCENE.FINISH_BOARD] = {{0x800F828C, 0x800F82D0}, {0x800F8648, 0x800F868C}, {0x800F8A04, 0x800F8A48}},
    [SCENE.FINISH_BOARD_NO_STARS] = {{0x800F8454, 0x800F8498}, {0x800F87E0, 0x800F8824}, {0x800F8B6C, 0x800F8BB0}},
  }) do
    for slot, pair in ipairs(slots) do
      loads[#loads + 1] = {pair[1], scene, slot - 1, true}
      loads[#loads + 1] = {pair[2], scene, slot - 1, false}
    end
  end
  mp.check_code_at_boot(NAME, MAIN_WORDS)
  shared.install({bonuses = M.bonuses, stat = M.stat}, loads, true, "s3", game.BONUS_KEYS, NAME, M.FINISH_WORDS)
  on_exec(0x8005B7E8, M.message_loading)
  on_exec(0x8005B7FC, M.message_length)
  on_exec(0x8005B824, M.message_text)
  on_exec(0x8004D930, M.window_width)
end

-- (for mp_random_bonus)
function M.bonuses()
  local list = {}
  for b = 0, 8 do
    if M.names[b] then list[#list + 1] = b end
  end
  return list
end

function M.stat(i, type)
  return game.bonus_stat(i, type)
end

local function bonus()
  return saved_of("mp_random_bonus").bonus
end

-- Every message is loaded by ID through func_8005B7E8(id), which reads it from ROM into a newly allocated buffer of
-- its length. Loading a different length and writing the bonus star text into that buffer replaces the message with
-- nothing else to manage: the game frees the buffer itself.
function M.message_loading()
  S.message_id = gpr.a0 & 0xFFFF
end

-- 16(sp) = ROM address, 20(sp) = length; next, it allocates and reads that many bytes
function M.message_length()
  if not game.is_bonus_scene() or #bonus() < 3 or not known() then return end
  local text = M.message(S.message_id)
  S.replacement = text
  if text == nil then return end
  if #text % 2 == 1 then
    text = text .. "\0"
    S.replacement = text
  end
  mem.set_u16(gpr.sp + 20, #text)
end

-- s0 = the buffer
function M.message_text()
  if S.replacement == nil then return end
  mem.write_bytes(gpr.s0, S.replacement)
  S.replacement = nil
end

-- The bonus star windows (at 30, 42) are sized for the game's own text, 15 to 18 wide: make them all 18, the widest
-- the game uses there, so other stars' names fit
local function short(v)
  v = v & 0xFFFF
  return v >= 0x8000 and v - 0x10000 or v
end

function M.window_width() -- CreateTextWindow(x, y, w, h)
  if not game.is_bonus_scene() or #bonus() < 3 or not known() then return end
  if short(gpr.a0) ~= 30 or short(gpr.a1) ~= 42 then return end
  if short(gpr.a2) < 18 then gpr.a2 = 18 end
end

-- Mario Party 1's colors aren't FORMATTING's (which are Mario Party 3's), so these are the codes Mario Party 1's own
-- messages use for each: 0x03 for Red Spaces, 0x04 for the Coin Star and Bowser Spaces, 0x05 for ? Spaces, ! Spaces
-- and Mushroom Spaces, and 0x06 for the Game Star, Blue Spaces and Mini-Game Spaces. 0x08 ends a color.
local COLORS = {[B.MINI_GAME] = "CYAN", [B.COIN] = "MAGENTA", [B.HAPPENING] = "GREEN", [B.RED] = "RED",
                [B.BLUE] = "CYAN", [B.MINI_GAME_SPACE] = "CYAN", [B.CHANCE] = "GREEN", [B.MUSHROOM] = "GREEN",
                [B.BOWSER] = "MAGENTA"}

-- What the winner did, after "who " (two lines)
local DESCRIPTIONS = {
  [B.MINI_GAME] = "collected the most Coins\nin Mini-Games",
  [B.COIN] = "held the most Coins\nat one time",
  [B.HAPPENING] = "landed on the most\n<GREEN>? Spaces<WHITE>",
  [B.RED] = "landed on the most\n<RED>Red Spaces<WHITE>",
  [B.BLUE] = "landed on the most\n<CYAN>Blue Spaces<WHITE>",
  [B.MINI_GAME_SPACE] = "landed on the most\n<CYAN>Mini-Game Spaces<WHITE>",
  [B.CHANCE] = "landed on the most\n<GREEN>! Spaces<WHITE>",
  [B.MUSHROOM] = "landed on the most\n<GREEN>Mushroom Spaces<WHITE>",
  [B.BOWSER] = "landed on the most\n<MAGENTA>Bowser Spaces<WHITE>",
}

-- Text (game bytes) for the bonus star messages, or nil for other messages. Each bonus star has 5 messages (264, 269,
-- 274): the award, then the winner, or a 2-, 3- or 4-way tie. The lines and line counts follow the game's own
-- messages, which have to fit fixed-size windows. Mario Party 1's text uses 0x10 for spaces.
function M.message(id)
  if id < 264 or id > 278 then return nil end
  local i = (id - 264) // 5
  local b = bonus()[i + 1]
  local star = "<" .. COLORS[b] .. ">" .. M.names[b] .. " Star"
  local case = (id - 264) % 5
  local text
  if case == 0 then
    text = ({"First", "Next", "Last"})[i + 1] .. ", the " .. star .. "<WHITE>.\nThis award goes to the player\nwho " ..
           DESCRIPTIONS[b] .. "."
  elseif case == 1 then
    text = "The " .. star .. "<WHITE> goes to\n<CYAN><1><WHITE>!"
  elseif case == 2 then
    text = "Oh!  This time, there are two\n" .. star .. "s<WHITE>.\n<CYAN><1><WHITE> and <CYAN><2><WHITE>!"
  elseif case == 3 then
    text = "Oh!  This time, we have\nthree " .. star .. "s<WHITE>.\n<CYAN><1><WHITE>, <CYAN><2><WHITE>,\n" ..
           "and also <CYAN><3><WHITE>!"
  else
    text = "Why, this time all four\nplayers are " .. star .. "s<WHITE>!\nWhich means,\n<RED>There is no winner!"
  end
  return (mp.format_text(text .. "<END><NUL>"):gsub(" ", "\x10"))
end

return M
