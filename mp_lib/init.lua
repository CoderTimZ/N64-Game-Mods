-- Mario Party: what the Mario Party games' packages share (require "mp_lib"); its shared features are this
-- package's mp_* modules.
--
-- A game's package (marioparty1, marioparty2, marioparty3) lists this package in its manifest's requires
-- ("mp_lib"), and its init.lua registers the game as it loads, with mp.register(game, ...), where game is its own
-- module table (the game's addresses and data) and ... its module's name (the package's folder). This package's code
-- then reads the game through it, and the game's settings (below) with config_of(that folder). Its fields:
--
--   game.data            globals{} view: currentScene, currentTurn, totalTurns, currentPlayerIndex, currentBoard,
--                        spaceCount, spaces (the space array's address), and what the game's features need (Chance
--                        Time's chancePlayer1/2, booRoutinePtr, numberOfRolls...)
--   game.players         array(PlayerData, 4): character ("s8"), flags (bit 0: a computer), controller, coins, stars,
--                        maxCoins, as the game has them; game.PLAYER_SIZE: a PlayerData's size
--   game.panels          array(PlayerPanel, 4): color (PANEL_COLOR); game.PANEL_SIZE: a PlayerPanel's size
--   game.RANDOM_BYTE_RETURN  the jr ra of the game's random byte routine (every random number the game uses comes
--                        from it): what it returns is always the scripts' random byte, which every netplay machine has
--                        the same (the game's own seed in RDRAM is left as the game has it)
--   game.SCENE           the game's scenes by name (START_BOARD, CHANCE_TIME, MINIGAME_RULES, MINIGAME_RESULTS, ...)
--   game.is_board_scene(scene), game.is_score_scene(scene), game.is_minigame_scene(scene)
--   game.last_character  the last character a player can be (DK in Mario Party 1 and 2, DAISY in 3)
--   game.temp_heap       {alloc = address, free = address} of the game's temporary heap functions, or nil
--   game.add_player_items(i, message)  (optional) adds a player's items to their bingo message
--   game.is_known_version()  (optional) whether the game's code is the version the package is for (see
--                        mp.is_known_version); a game that has it makes its scene tests false on other versions
--   game.name            (optional) the game's name, for warnings ("Mario Party")
--
-- Players are numbered 0..3 here (as the game does), in arguments, state and the game's arrays.
--
-- Settings every game's manifest has, with these ids (a manifest is plain data, so each game spells them out):
--   save_state_before_each_player_turn  (package setting, toggle) a save state in slot 1-4 at the start of each
--                                       player's turn
--   team_mario, team_luigi, ...         (package settings in a "Teams" group: "team_" and each of CHARACTER_NAMES in
--                                       lowercase, a choice of "No Team", "Blue Team" or "Red Team") each
--                                       character's team
--   connect_to_bingo, bingo_url         (a feature and its text setting; the manifest's server = "bingo_url")
--   character_1 .. character_4          (the configured_characters feature's, choices "Any" or CHARACTER_NAMES)
--
-- Its interface, what other packages (yours or someone else's) can rely on: the API below and what it asks of a game
-- (above). It only grows, and each time it does, the manifest's version goes up (a package that needs the addition
-- requires {"mp_lib", version = N}). The shared mp_* modules' own APIs are for this repository's game packages,
-- and can change with them.
--
-- The API (mp = require "mp_lib"):
--   Data:     mp.CHARACTER (by name: MARIO = 0 ...; UNDEFINED = -1), mp.CHARACTER_NAMES[c] ("Mario"), mp.CHARACTER_KEYS[c]
--             ("MARIO"), mp.character_named(text) (a setting's choice: its value, or -1), mp.PANEL_COLOR,
--             mp.PANEL_COLOR_NAMES, mp.EXTRA_SPACE (DEFAULT = -2, LOCKED = -1)
--   v2: mp_lib.mp_extra_spaces.assign accepts blue_ratios (see mp_extra_spaces.lua).
--   Text:     mp.format_text(markup) (game bytes), mp.unformat_text(bytes), mp.game_name(name), mp.FORMATTING
--   Numbers:  mp.whole(x) (x, or the whole number it nearly is), mp.apportion(total, dist)
--   Players:  mp.game(), mp.is_cpu(i), mp.current_player() (0..3, or nil), mp.team(i) (mp.RED_TEAM, mp.BLUE_TEAM, or
--             a team of their own), mp.team_members(i),
--             mp.teammates(i), mp.is_ahead_of(i, j), mp.is_in_4th_place(i), mp.is_in_last_place(i),
--             mp.remaining_turns(), mp.player_at(address), mp.is_board_scene([scene]), mp.is_score_scene([scene]),
--             mp.is_minigame_scene([scene]), mp.is_known_version()
--   Calls:    mp.malloc_temp(size), mp.free_temp(address) (call_game: from exec hooks)
--   Code:     mp.known_code(feature, words): whether the code in memory is the known version's where a feature
--             hooks it or jumps to: words is a list of {address, word}, the known version's instruction words there
--             (nil: true). A package that matches ROM hacks by name (PartyPlanner64 boards) has its features' hooks
--             into code call it (after their scene checks, for overlays: other overlays load at the same addresses)
--             and do nothing when it's false. The first time it's false for a feature (feature: its id), a warning
--             (log.warn) says the feature is off there; once per feature (until a save state without the scripts'
--             state loads). mp.check_code_at_boot(feature, words), from a feature's setup: the same check as the game
--             boots (at its entry point, 0x80000400: the main code is in memory then), so main code's warning comes
--             at once.
--   Bingo:    mp.bingo_on() (connect_to_bingo on, with an address: the other bingo features do nothing without it),
--             mp.send_message(message) (a table: sent to the bingo site as JSON with server.send),
--             mp.send_player_info(i), mp.bingo_card(c) (the card a character plays on, or nil),
--             mp.bingo_card_name(c) (the name of that card for the game's text, or nil). RMG connects while
--             connect_to_bingo is on. What the site sends (the server's messages, on every netplay machine at
--             the same frame) comes through mp.server_message (this package's on_message): "cards" (kept in
--             the state: loading a save state brings back the save's) and "player-override" (a bingo admin's
--             correction of a player's character, coins, stars and items, which changes the game). The game can have game.is_playable(c) (the characters a player can be;
--             default 0..last_character) and game.override_items(i, names) (sets a player's items from a
--             correction's item names, or returns false, changing nothing, if they aren't valid; default: only none).
--   Each player's turn (on its own, every frame): a save state first if save_state_before_each_player_turn is on, and
--   the bingo page's turn message (see M.turn_frame).
--
-- The shared features, each a module the game's feature module requires and installs from its setup (their hooks are
-- then the game's feature's, in the manifest's order): mp_configured_characters, mp_team_scores,
-- mp_team_duels, mp_team_battles, mp_team_minigames, mp_team_control, mp_last_place_double_roll, mp_always_duel,
-- mp_map_scroll_speed, mp_chance_time_fix, mp_random_bonus, mp_minigame_roulette, mp_extra_spaces, mp_player_info,
-- mp_bingo_ranking. Each has its API at its top. Where a game changes what a shared feature does, its feature module
-- passes its own functions to install (team scores' locked and disabled, say).
local json = require "rmg.json"

local M = {}

-- --- Characters, panels ---

M.CHARACTER = {UNDEFINED = -1, MARIO = 0, LUIGI = 1, PEACH = 2, YOSHI = 3, WARIO = 4, DK = 5, WALUIGI = 6, DAISY = 7}
M.CHARACTER_KEYS = {[-1] = "UNDEFINED", [0] = "MARIO", "LUIGI", "PEACH", "YOSHI", "WARIO", "DK", "WALUIGI", "DAISY"}
M.CHARACTER_NAMES = {[0] = "Mario", "Luigi", "Peach", "Yoshi", "Wario", "DK", "Waluigi", "Daisy"}

-- A character setting's choice ("Mario", ...; "Any" or anything else is no character: -1)
function M.character_named(text)
  for c = 0, 7 do
    if M.CHARACTER_NAMES[c] == text then return c end
  end
  return -1
end

M.PANEL_COLOR = {NONE = 0, BLUE = 1, RED = 2, GREEN = 4}
M.PANEL_COLOR_NAMES = {[0] = "NONE", "BLUE", "RED", [4] = "GREEN"}

-- The extra spaces' own values (mp_extra_spaces): a space left to the game (the board's own type, or a Blue Space
-- not picked yet), and a Blue Space that stays blue
M.EXTRA_SPACE = {DEFAULT = -2, LOCKED = -1}

-- --- Numbers ---

-- x, or the whole number it's within a billionth of (decimal fractions add up only nearly: 0.1 + 0.2 + 0.7 is a
-- little over 1, 10 * 0.7 a little over 7)
function M.whole(x)
  local w = math.floor(x + 0.5)
  if math.abs(x - w) < 1e-9 then return w + 0.0 end
  return x
end
local whole = M.whole

-- Splits total (a whole number) as the fractions dist say: every rounding of each share
-- up or down (the same way for equal fractions), the one that leaves the least over (then the smallest error). A list
-- of whole numbers, one per fraction. dist's fractions must be >= 0 and add up to at most 1.
function M.apportion(total, dist)
  local sum = 0
  for _, e in ipairs(dist) do
    if e < 0 then error("apportion: a fraction below 0", 2) end
    sum = sum + e
  end
  if whole(sum) > 1.0 then error("apportion: fractions add up to more than 1", 2) end
  local d = {}
  for i, e in ipairs(dist) do d[i] = e end
  d[#d + 1] = 1.0 - whole(sum)
  local unrounded, unique = {}, {}
  for i, e in ipairs(d) do
    unrounded[i] = whole(total * e)
    unique[#unique + 1] = e
  end
  table.sort(unique)
  local u = {}
  for _, e in ipairs(unique) do
    if #u == 0 or u[#u] ~= e then u[#u + 1] = e end
  end
  local bit = {}
  for i, e in ipairs(d) do
    for k, v in ipairs(u) do
      if v == e then bit[i] = k - 1; break end
    end
  end
  local result, remaining, err = {}, math.maxinteger, math.huge
  for combo = 0, (1 << #u) - 1 do
    local rounded, roundedSum = {}, 0
    for i, value in ipairs(unrounded) do
      local up = (combo >> bit[i]) & 1 == 1
      rounded[i] = math.tointeger(up and math.ceil(value) or math.floor(value))
      roundedSum = roundedSum + rounded[i]
    end
    if roundedSum <= total then
      local r = total - roundedSum
      local e = 0.0
      for i, value in ipairs(rounded) do e = e + math.abs(value - unrounded[i]) end
      if r < remaining or (r == remaining and e < err) then
        result = {}
        for i = 1, #rounded - 1 do result[i] = rounded[i] end
        remaining, err = r, e
      end
    end
  end
  return result
end

-- --- Text ---

-- The game's text codes and the markup for them (Mario Party 3's; Mario Party 1's colors differ: see its package)
M.FORMATTING = {
  {0x00, "<NUL>"},
  -- Text colors (palette at 0x800A2174). Text has a 1-pixel drop shadow, except in black.
  {0x01, "<BLACK>"}, {0x02, "<BLUE>"}, {0x03, "<RED>"}, {0x04, "<MAGENTA>"}, {0x05, "<GREEN>"}, {0x06, "<CYAN>"},
  {0x07, "<YELLOW>"}, {0x08, "<WHITE>"},
  {0x0B, "<CLEAR>"},         -- Clears the window and starts again at the top left
  {0x0C, "<CHOICE>"},        -- Start of a selectable choice
  {0x0D, "<CHOICE_END>"},    -- End of a selectable choice
  {0x0E, "<TAB>"},           -- Moves to the next tab stop
  {0x0F, "<OUTLINE>"},       -- Outlines the text (in black by default)
  {0x10, "<SPACE>"},         -- Same as a space (4 pixels)
  {0x11, "<1>"}, {0x12, "<2>"}, {0x13, "<3>"}, {0x14, "<4>"}, {0x15, "<5>"},
  {0x16, "<NO_OUTLINE>"},
  {0x17, "<SHORT_NEWLINE>"}, -- New line, moving down only a quarter of a line
  {0x18, "<SKIP_NEXT>"},     -- Skips the next byte (no other effect)
  {0x19, "<RESET>"},         -- Default text color
  {0x1A, "<WIDE_SPACE>"},    -- 10-pixel space
  -- Icons: frames of mainfs file 0x34. 0x2D-0x2F are past the end of the icon table; don't use them.
  {0x21, "<A>"}, {0x22, "<B>"}, {0x23, "<C_UP>"}, {0x24, "<C_RIGHT>"}, {0x25, "<C_LEFT>"}, {0x26, "<C_DOWN>"},
  {0x27, "<Z>"}, {0x28, "<STICK>"}, {0x29, "<COIN>"}, {0x2A, "<STAR>"}, {0x2B, "<START>"}, {0x2C, "<R>"},
  -- Glyphs: mainfs file 0x2C (10x12, 4-bit) from code 0x30 on; advance widths at 0x800A2194
  {0x3A, "<COIN_OUTLINE>"}, {0x3B, "<STAR_OUTLINE>"},
  {0x3C, "+"}, {0x3D, "-"}, {0x3E, "×"}, {0x3F, "→"}, {0x5B, "\""}, {0x5C, "'"}, {0x5D, "("}, {0x5E, ")"},
  {0x5F, "/"}, {0x7B, ":"}, {0x7C, "%"}, {0x7D, "·"}, {0x7E, "&"},
  {0x80, "゛"}, {0x81, "゜"}, -- Japanese leftovers; 0x80/0x81 are drawn over the previous character
  {0x82, ","}, {0x83, "。"}, {0x84, "—"}, {0x85, "."}, {0x86, "_"},
  {0x91, "Ä"}, {0x92, "Ö"}, {0x93, "Ü"}, {0x94, "ß"}, {0x95, "À"}, {0x96, "Á"}, {0x97, "È"}, {0x98, "É"},
  {0x99, "Ì"}, {0x9A, "Í"}, {0x9B, "Ò"}, {0x9C, "Ó"}, {0x9D, "Ù"}, {0x9E, "Ú"}, {0x9F, "Ñ"},
  {0xA0, "<BIG_0>"}, {0xA1, "<BIG_1>"}, {0xA2, "<BIG_2>"}, {0xA3, "<BIG_3>"}, {0xA4, "<BIG_4>"},
  {0xA5, "<BIG_5>"}, {0xA6, "<BIG_6>"}, {0xA7, "<BIG_7>"}, {0xA8, "<BIG_8>"}, {0xA9, "<BIG_9>"},
  {0xC0, "“"}, {0xC1, "”"}, {0xC2, "!"}, {0xC3, "?"}, {0xC4, "⁉"}, {0xC5, "‼"}, {0xC6, "¿"}, {0xC7, "¡"},
  {0xD1, "à"}, {0xD2, "â"}, {0xD3, "ä"}, {0xD4, "ç"}, {0xD5, "è"}, {0xD6, "é"}, {0xD7, "ê"}, {0xD8, "ë"},
  {0xD9, "î"}, {0xDA, "ï"}, {0xDB, "ô"}, {0xDC, "ö"}, {0xDD, "ù"}, {0xDE, "û"}, {0xDF, "ü"}, {0xE0, "á"},
  {0xE1, "ì"}, {0xE2, "í"}, {0xE3, "ò"}, {0xE4, "ó"}, {0xE5, "ú"}, {0xE6, "ñ"},
  {0xFE, "…"},
  {0xFF, "<END>"},           -- Waits for A, showing the ▼ glyph
}

-- (FORMATTING's entries by their markup's first byte, the longest first, then in FORMATTING's order; and each code's
-- markup)
local BY_FIRST_BYTE, MARKUP = {}, {}
for i, f in ipairs(M.FORMATTING) do
  local b = f[2]:byte(1)
  BY_FIRST_BYTE[b] = BY_FIRST_BYTE[b] or {}
  table.insert(BY_FIRST_BYTE[b], {code = f[1], text = f[2], order = i})
  MARKUP[f[1]] = f[2]
end
for _, list in pairs(BY_FIRST_BYTE) do
  table.sort(list, function(a, b)
    if #a.text ~= #b.text then return #a.text > #b.text end
    return a.order < b.order
  end)
end

-- The UTF-8 character at i of s: its code point and its length (an invalid byte: nil and 1)
local function decodeAt(s, i)
  local c = s:byte(i)
  local n = c < 0x80 and 1 or c >= 0xF0 and c < 0xF8 and 4 or c >= 0xE0 and 3 or c >= 0xC2 and c < 0xE0 and 2 or 0
  if n == 0 then return nil, 1 end
  if n == 1 then return c, 1 end
  local cp = c & (0x7F >> n)
  for k = 1, n - 1 do
    local b = s:byte(i + k)
    if b == nil or b & 0xC0 ~= 0x80 then return nil, 1 end
    cp = cp << 6 | (b & 0x3F)
  end
  return cp, n
end

-- Game text (bytes) for text in the plugin's markup: FORMATTING's tags and characters become their codes, and other
-- ASCII is kept as it is (letters, digits, space, and control bytes like "\n"). Other characters have no glyph, so
-- they become "?". (A byte that isn't UTF-8 becomes "?" too.)
function M.format_text(text)
  local out, i = {}, 1
  while i <= #text do
    local match
    for _, f in ipairs(BY_FIRST_BYTE[text:byte(i)] or {}) do
      if text:sub(i, i + #f.text - 1) == f.text then
        match = f
        break
      end
    end
    if match then
      out[#out + 1] = string.char(match.code)
      i = i + #match.text
    else
      local c, n = decodeAt(text, i)
      out[#out + 1] = (c ~= nil and c < 0x80) and string.char(c) or "\xC3" -- "?"
      i = i + n
    end
  end
  return table.concat(out)
end

-- The markup for game text (bytes): the reverse of format_text(). Bytes with no meaning in FORMATTING are kept if
-- they're ASCII, and become "?" otherwise (so the result is valid UTF-8).
function M.unformat_text(bytes)
  local out = {}
  for i = 1, #bytes do
    local b = bytes:byte(i)
    out[i] = MARKUP[b] or (b < 0x80 and string.char(b) or "?")
  end
  return table.concat(out)
end

-- (letters with marks the font doesn't have, and the letter without them, for game_name: Latin-1 and Latin
-- Extended-A, where most names' accented letters are)
local BASE_LETTERS = {}
do
  local groups = {
    A = "ÀÁÂÃÄÅĀĂĄ", a = "àáâãäåāăą", C = "ÇĆĈĊČ", c = "çćĉċč", D = "Ď", d = "ď", E = "ÈÉÊËĒĔĖĘĚ",
    e = "èéêëēĕėęě", G = "ĜĞĠĢ", g = "ĝğġģ", H = "Ĥ", h = "ĥ", I = "ÌÍÎÏĨĪĬĮİ", i = "ìíîïĩīĭį", J = "Ĵ", j = "ĵ",
    K = "Ķ", k = "ķ", L = "ĹĻĽ", l = "ĺļľ", N = "ÑŃŅŇ", n = "ñńņň", O = "ÒÓÔÕÖŌŎŐ", o = "òóôõöōŏő", R = "ŔŖŘ",
    r = "ŕŗř", S = "ŚŜŞŠ", s = "śŝşš", T = "ŢŤ", t = "ţť", U = "ÙÚÛÜŨŪŬŮŰŲ", u = "ùúûüũūŭůűų", W = "Ŵ", w = "ŵ",
    Y = "ÝŶŸ", y = "ýÿŷ", Z = "ŹŻŽ", z = "źżž",
  }
  for base, letters in pairs(groups) do
    for _, cp in utf8.codes(letters) do BASE_LETTERS[cp] = base end
  end
end

-- The glyphs of the font that are characters (not tags, not the Japanese marks drawn over the previous character)
local GLYPHS = {}
for _, f in ipairs(M.FORMATTING) do
  if f[1] >= 0x30 and f[1] ~= 0x80 and f[1] ~= 0x81 and f[2]:sub(1, 1) ~= "<" then GLYPHS[f[2]] = true end
end

local NAME_REPLACEMENTS = {
  ["~"] = "-", ["="] = "-", ["–"] = "-", ["<"] = "(", ["["] = "(", ["{"] = "(", [">"] = ")", ["]"] = ")", ["}"] = ")",
  ["\\"] = "/", ["|"] = "/", [";"] = ":", ["*"] = "×", ["`"] = "'", ["‘"] = "'", ["’"] = "'", ["´"] = "'",
  ["\t"] = " ", ["\n"] = " ", ["\r"] = " ",
}

-- Markup showing a player's name as closely as the game's font can: without tags (so "<1>" is just text), and with
-- characters the font has no glyph for replaced by similar ones, or by "?". The result goes through format_text().
function M.game_name(name)
  local out, i = {}, 1
  while i <= #name do
    local cp, n = decodeAt(name, i)
    local c = name:sub(i, i + n - 1)
    i = i + n
    if cp == nil then
      out[#out + 1] = "?"
    elseif (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A) or (cp >= 0x30 and cp <= 0x39) or cp == 0x20 or
           GLYPHS[c] then
      out[#out + 1] = c
    elseif NAME_REPLACEMENTS[c] then
      out[#out + 1] = NAME_REPLACEMENTS[c]
    else
      out[#out + 1] = BASE_LETTERS[cp] or "?"
    end
  end
  return table.concat(out)
end

-- --- The game ---

local game, game_package -- (the game's package's init module, and its folder: see mp.register)

function M.register(g, package)
  game, game_package = g, package
end

function M.game() return game end

-- The game package's settings (mp_lib has none of its own: config, here, would be mp_lib's)
function M.game_config() return config_of(game_package) end

-- Whether the game's code is the version its package is for: a package that matches every ROM with the game's name
-- (Mario Party 3's, for custom boards) registers game.is_known_version(), and on other versions the shared features do
-- nothing (its is_board_scene and the other scene tests are false there, which keeps most of them off)
function M.is_known_version()
  return game.is_known_version == nil or game.is_known_version()
end

function M.is_board_scene(scene) return game.is_board_scene(scene or game.data.currentScene) end
function M.is_score_scene(scene) return game.is_score_scene(scene or game.data.currentScene) end
function M.is_minigame_scene(scene) return game.is_minigame_scene(scene or game.data.currentScene) end

function M.is_cpu(i) return game.players[i].flags & 1 ~= 0 end

-- The player whose turn it is (0..3), or nil
function M.current_player()
  local i = game.data.currentPlayerIndex
  if i >= 0 and i < 4 then return i end
  return nil
end

-- The player whose data or panel an address is in, or nil
function M.player_at(address)
  for i = 0, 3 do
    local p, q = addr_of(game.players[i]), addr_of(game.panels[i])
    if address >= p and address < p + game.PLAYER_SIZE then return i end
    if address >= q and address < q + game.PANEL_SIZE then return i end
  end
  return nil
end

-- A player's team: the team their character is on (team_<character>). A player whose character is on No Team, or
-- isn't one (as before the game sets them), is on a team of their own.
M.RED_TEAM, M.BLUE_TEAM = 1, 2
local TEAMS = {["Red Team"] = M.RED_TEAM, ["Blue Team"] = M.BLUE_TEAM}

function M.team(i)
  local c = game.players[i].character
  local name = c >= 0 and c <= 7 and M.CHARACTER_NAMES[c]
  return name and TEAMS[M.game_config()["team_" .. name:lower()]] or -1 - i
end

-- The players on a player's team (themself included), and their teammates, in order
function M.team_members(i)
  local team, members = M.team(i), {}
  for j = 0, 3 do
    if M.team(j) == team then members[#members + 1] = j end
  end
  return members
end

function M.teammates(i)
  local team, mates = M.team(i), {}
  for j = 0, 3 do
    if j ~= i and M.team(j) == team then mates[#mates + 1] = j end
  end
  return mates
end

function M.is_ahead_of(i, j)
  local p, o = game.players[i], game.players[j]
  if p.stars == o.stars then return p.coins > o.coins end
  return p.stars > o.stars
end

-- Whether everyone else is ahead of the player
function M.is_in_4th_place(i)
  if i == nil then return false end
  for j = 0, 3 do
    if j ~= i and not M.is_ahead_of(j, i) then return false end
  end
  return true
end

-- Whether the player is ahead of nobody
function M.is_in_last_place(i)
  if i == nil then return false end
  for j = 0, 3 do
    if j ~= i and M.is_ahead_of(i, j) then return false end
  end
  return true
end

function M.remaining_turns()
  return game.data.totalTurns - game.data.currentTurn + 1
end

-- Memory on the game's temporary heap (size as a 16-bit number, as the game takes it), and back: game calls, so from
-- exec hooks (or what goes on after a game call)
function M.malloc_temp(size)
  if not game.temp_heap then error("this game has no temporary heap set up", 2) end
  return call_game(game.temp_heap.alloc, {size & 0xFFFF})
end

function M.free_temp(address)
  if not game.temp_heap then error("this game has no temporary heap set up", 2) end
  call_game(game.temp_heap.free, {address})
end

-- --- The bingo page ---

local S = state {
  current_player_turn = 0,  -- The turn and player last seen (see turn_frame)
  cached_color = {0, 0, 0, 0}, -- Each player's panel color last sent to the bingo page (1-based: player i at i + 1)
  unknown_code = {}, -- The features warned about unknown code (see known_code): [feature] = true
  -- The bingo cards, as the bingo site last sent them, and each character's name on them. The site sends them
  -- whenever the scripts connect: loading a save state brings back the save's until it sends them again.
  cards = {},      -- {name, formatted_name, bingos, squares, characters = {c, ...}}, in the site's order
  card_names = {}, -- By character key ("MARIO"): game_name() of the formatted name of the character's card
}

-- --- The game's code ---

-- Whether the words are in memory (see the API above), with a warning the first time they aren't for the feature
function M.known_code(feature, words)
  if words == nil then return true end
  for _, w in ipairs(words) do
    if mem.u32(w[1]) ~= w[2] then
      local warned = S.unknown_code
      if not warned[feature] then
        warned[feature] = true
        log.warn(string.format("%s: %s is off where it hooks this ROM's code: at %08X it isn't the known version's " ..
                               "(%08X, not %08X)", game and game.name or "Mario Party", feature, w[1], mem.u32(w[1]),
                               w[2]))
      end
      return false
    end
  end
  return true
end

-- From a feature's setup: known_code as the game boots
function M.check_code_at_boot(feature, words)
  on_exec(0x80000400, M.code_at_boot, feature, words)
end

function M.code_at_boot(feature, words)
  M.known_code(feature, words)
end

-- --- The bingo site ---

-- Whether Connect to Bingo is on, with an address. The bingo features need it: without it they do nothing (no cards,
-- no Superstars minigames), even with cards kept in a save state from a connected game.
function M.bingo_on()
  local c = M.game_config()
  return c.connect_to_bingo == true and (c.bingo_url or "") ~= ""
end

-- A message for the bingo page (a table, sent as JSON). In netplay only the host
-- sends it, once its frame is final; while there's no connection, it's dropped (the site sends its cards when the
-- scripts connect).
function M.send_message(message)
  server.send(json.encode(message))
end

-- Sends a player (0..3) to the bingo page for its player panels
function M.send_player_info(i)
  local p = game.players[i]
  local message = {
    type = "player",
    player = i + 1,
    chr = M.CHARACTER_KEYS[p.character] or "UNDEFINED",
    stars = p.stars,
    coins = p.coins,
    color = M.PANEL_COLOR_NAMES[S.cached_color[i + 1]] or "NONE",
    cpu = M.is_cpu(i),
  }
  if game.add_player_items then game.add_player_items(i, message) end
  M.send_message(message)
end

-- The card a character (its number) plays on: the first with it (a table: name, formatted_name, bingos, squares,
-- characters), or nil (none, no cards yet, or bingo_on() is false)
function M.bingo_card(c)
  if not M.bingo_on() then return nil end
  for _, card in ipairs(S.cards) do
    for _, k in ipairs(card.characters) do
      if k == c then return card end
    end
  end
  return nil
end

-- The name of a character's card, as markup for format_text (game_name() of its formatted name), or nil (as
-- bingo_card)
function M.bingo_card_name(c)
  if not M.bingo_on() then return nil end
  local key = c ~= -1 and M.CHARACTER_KEYS[c]
  return key and S.card_names[key] or nil
end

-- (a message's fields: a field that's missing keeps its default, and one of another type
-- makes the message invalid, an error that server_message reports)
local function integer_field(m, key, default)
  local v = m[key]
  if v == nil then return default end
  if type(v) == "boolean" then return v and 1 or 0 end
  if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then error(key .. ": not a number", 0) end
  v = v < 0 and math.ceil(v) or math.floor(v) -- (cut towards zero)
  return math.tointeger(math.max(-2147483648, math.min(2147483647, v)))
end

local function text_field(m, key, default)
  local v = m[key]
  if v == nil then return default end
  if type(v) ~= "string" then error(key .. ": not text", 0) end
  return v
end

local function list_field(m, key)
  local v = m[key]
  if v == nil then return {} end
  if type(v) ~= "table" or v == json.null then error(key .. ": not a list", 0) end
  local list = {}
  for i, e in ipairs(v) do list[i] = e end
  return list
end

local function object(v, what)
  if type(v) ~= "table" or v == json.null then error(what .. ": not an object", 0) end
  return v
end

-- A character in a message: its name ("MARIO") or its number
local function character_value(v, what)
  if type(v) == "number" and math.type(v) == "integer" then return v end
  if type(v) == "string" and M.CHARACTER[v] then return M.CHARACTER[v] end
  error(what .. ": not a character: " .. tostring(v), 0)
end

-- The cards message: {"type": "cards", "cards": [{"name", "formattedName", "bingos", "squares", "characters"}]}.
-- A card's name has the characters it plays (like "MARIO LUIGI" or "YOSHIDK"): each of them goes by the card's
-- formatted name.
function M.receive_cards(message)
  local cards, names = {}, {}
  for i, c in ipairs(list_field(message, "cards")) do
    object(c, "cards")
    local card = {name = text_field(c, "name", ""), formatted_name = text_field(c, "formattedName", ""),
                  bingos = integer_field(c, "bingos", 0), squares = integer_field(c, "squares", 0), characters = {}}
    for k, ch in ipairs(list_field(c, "characters")) do card.characters[k] = character_value(ch, "characters") end
    cards[i] = card
  end
  for _, card in ipairs(cards) do
    local name, at = card.name:upper(), 1
    while at <= #name do
      local found -- (the longest name it starts with)
      for c = 0, 7 do
        local key = M.CHARACTER_KEYS[c]
        if name:sub(at, at + #key - 1) == key and (found == nil or #key > #found) then found = key end
      end
      if found then
        names[found] = M.game_name(card.formatted_name)
        at = at + #found
      else
        at = at + 1 -- (a byte: no character's name starts inside another's)
      end
    end
  end
  S.cards, S.card_names = cards, names
end

local function is_playable(c)
  if game.is_playable then return game.is_playable(c) end
  return c >= 0 and c <= game.last_character
end

-- A bingo admin's correction of a player (the bingo page's player panels), fixing a mistake: {"type":
-- "player-override", "player" (1-4), "chr" (a character's name), "stars", "coins", "items" (item names, without
-- NONE, in slot order)}. It sets the player's character, coins, stars and items in the game (the character is just
-- the game's: one set in configured_characters still wins), and their teammates' coins and stars with team_scores,
-- then sends every player to the bingo page. Every netplay machine applies it at the same frame.
function M.override_player(message)
  local o = {player = integer_field(message, "player", 0), chr = text_field(message, "chr", ""),
             stars = integer_field(message, "stars", 0), coins = integer_field(message, "coins", 0), items = {}}
  for k, item in ipairs(list_field(message, "items")) do
    if type(item) ~= "string" then error("items: not text", 0) end
    o.items[k] = item
  end
  if o.player < 1 or o.player > 4 then return log.warn("Ignoring override for player " .. o.player) end
  local i = o.player - 1
  local p = game.players[i]
  local items = "[" .. table.concat(o.items, ", ") .. "]"

  local chr = M.CHARACTER[o.chr]
  if chr == nil or not is_playable(chr) then
    return log.warn("Ignoring override for P" .. o.player .. ": invalid character " .. o.chr)
  end
  if o.coins < 0 or o.coins > 999 then
    return log.warn("Ignoring override for P" .. o.player .. ": invalid coins " .. o.coins)
  end
  if o.stars < 0 or o.stars > 99 then
    return log.warn("Ignoring override for P" .. o.player .. ": invalid stars " .. o.stars)
  end
  local valid
  if game.override_items then
    valid = #o.items <= 3 and game.override_items(i, o.items)
  else
    valid = #o.items == 0
  end
  if not valid then return log.warn("Ignoring override for P" .. o.player .. ": invalid items " .. items) end

  local old = p.character
  p.character = chr
  p.coins = o.coins
  p.stars = o.stars
  if p.maxCoins < p.coins then p.maxCoins = p.coins end
  if M.game_config().team_scores then
    for _, j in ipairs(M.teammates(i)) do
      local t = game.players[j]
      t.coins = p.coins
      t.stars = p.stars
      if t.maxCoins < t.coins then t.maxCoins = t.coins end
    end
  end

  log.info("Bingo admin override for P" .. o.player .. ": " .. M.CHARACTER_KEYS[chr] ..
           (chr ~= old and " (was " .. (M.CHARACTER_KEYS[old] or tostring(old)) .. ")" or "") .. ", " .. o.stars ..
           " stars, " .. o.coins .. " coins, items " .. items)
  for j = 0, 3 do M.send_player_info(j) end
end

-- What the bingo site sends (this package's on_message handler): the cards and the corrections. A message that isn't
-- valid changes nothing (an error in the log); other types are for the games' features.
function M.server_message(text)
  local message, problem = json.decode(text)
  if message == nil then return log.error("Mario Party: the server's message isn't JSON (" .. problem .. ")") end
  if type(message) ~= "table" or message == json.null or type(message.type) ~= "string" then
    return log.error("Mario Party: the server's message has no type: " .. text:sub(1, 60))
  end
  local ok, problem = pcall(function()
    if message.type == "cards" then
      M.receive_cards(message)
    elseif message.type == "player-override" then
      M.override_player(message)
    end
  end)
  if not ok then
    log.error("Mario Party: the server's " .. message.type .. " message isn't valid: " .. tostring(problem))
  end
end

-- --- Each player's turn ---

-- Each player's turn on the board: a save state first if save_state_before_each_player_turn is on (in slot 1-4, the
-- player's; in netplay the runtime saves on the host only), and the bingo page's turn message
function M.turn_frame()
  if not M.is_board_scene() then return end
  local d = game.data
  local turn = d.currentTurn + d.currentPlayerIndex / 4
  if turn == S.current_player_turn then return end
  S.current_player_turn = turn
  if M.game_config().save_state_before_each_player_turn and d.currentPlayerIndex < 4 then
    emu.save_state(d.currentPlayerIndex + 1)
  end
  M.send_message({type = "turn", currentTurn = turn, totalTurns = d.totalTurns})
end

function M.setup()
  if game then
    on_exec(game.RANDOM_BYTE_RETURN, M.random_byte)
    on_frame(M.turn_frame)
    on_message(M.server_message)
  end
end

-- The game's random numbers are the scripts': as its random byte routine returns, the byte it returns is a new random
-- byte instead (which every netplay machine has the same)
function M.random_byte()
  if M.is_known_version() then gpr.v0 = random.int(0, 255) end
end

return M
