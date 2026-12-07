-- Players go by their bingo cards' names (mario_party's bingo_card_name), in their characters' colors (TEXT_COLORS).
-- A character's name by itself, maybe in a color, is the player's: the game shows these
-- alone and inserts them into other messages as <1>-<5>, so changing them covers player names everywhere without
-- touching any other text. Then the message's colors (text_color) become the window's color codes.
--
-- The colors in a window: text has only 4 bits per pixel, so a window shows only the 16 colors of its palette (at the
-- start of its struct): color code n is entry n, and entry n + 7 its darker edge. Codes 0x02-0x07 are the ones text
-- can change to, so a color the palette doesn't have replaces one of those that the text doesn't use. Each message
-- gets its colors anew: setting a window's message first undoes the colors from its previous one, since windows are
-- used again for other text (like the mini-game help's pages) without being made again. Then the names in the
-- message, and in its arguments (<1>-<5>), get their colors.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

-- The US version's code where the hooks are and that they call (see mario_party's known_code)
local CODE = game.code(0x8005AF8C, 0x8005B43C, 0x8006022C, 0x8005B6BC, 0x8005C060)

local S = saved {
  message_window = -1, -- The window whose message is being set, or -1
  name_color = 0,      -- The game's color for a name given as text (see name_message_id), or 0
  window_colors = {},  -- By window: {used = {[code] = true}, changed, before, value = {[entry] = ...}}
  palette_changed = {}, -- By window: true (see copy_text_palette_if_changed)
  dark_args = {},      -- By window: the arguments its message shows dark (bit n: <n + 1>, see dark_args_in)
}

function M.setup()
  mp.check_code_at_boot(NAME, CODE)
  game.on_message_text(NAME, M.change_message)
  on_exec(0x8005AF8C, M.window_created)
  on_exec(0x8005B43C, M.message_setting)
  on_exec(0x8006022C, M.arg_measuring)
  on_exec(0x8005B6BC, M.arg_setting)
end

local function known()
  return game.is_us() and mp.known_code(NAME, CODE)
end

-- --- Game text ---

-- Whether game text shown is the character name `name`. Some messages have names in capitals (0x1C00-0x1C5F,
-- 0x5200-0x5207), so case is ignored; game text isn't always valid UTF-8, so bytes are compared.
local function same_name(shown, name)
  return #shown == #name and shown:upper() == name:upper()
end

-- Whether a message inserts arguments (<1>-<5>: codes 0x11-0x15). Byte by byte: game text isn't UTF-8.
function M.has_args(text)
  return text:find("[\17-\21]") ~= nil
end

-- The arguments a message shows dark (bit n: <n + 1>): ones it puts right after color 1, as menus do for players who
-- can't be chosen. A custom board's menu can gray its names that way rather than in the names themselves (Shiver
-- Blossom Shore's Bowser's Curse House, for players who already have the curse).
function M.dark_args_in(text)
  local dark, color = 0, 0
  for i = 1, #text do
    local c = text:byte(i)
    if c >= 0x01 and c <= 0x08 then
      color = c
    elseif c == 0x19 then -- <RESET>
      color = 0
    elseif c >= 0x11 and c <= 0x15 and color == 0x01 then
      dark = dark | 1 << (c - 0x11)
    end
  end
  return dark
end

-- Game text at an address, up to its end
local function text_at(address) return mem.string(address, 4096) end

-- A character's name by itself (after <CLEAR>, maybe in a color and with a <RESET>): the player's bingo name, in the
-- character's color instead of the message's own. Without a <RESET>: inserted as an argument, the window switches back
-- to the color before it (see color_arg). A name the game showed dark (a player who can't be chosen) stays dark.
local function player_name(text)
  if #text < 2 or text:byte(1) ~= 0x0B then return text end
  local first, last = 2, #text
  while last >= first and text:byte(last) == 0x00 do last = last - 1 end
  local nuls = text:sub(last + 1)
  if last >= first and text:byte(last) == 0x19 then last = last - 1 end -- <RESET>
  if last >= first and text:byte(first) >= 0x01 and text:byte(first) <= 0x08 then first = first + 1 end -- A color
  local shown = text:sub(first, last)
  local name_color = S.name_color
  for c = 0, 7 do
    if same_name(shown, mp.CHARACTER_NAMES[c]) then
      if name_color ~= 0 then
        local plain = game.bingo_plain_name(c)
        if plain then return "\x0B" .. string.char(name_color) .. mp.format_text(plain) .. nuls end
      end
      local name = game.bingo_name(c, false)
      if name then return "\x0B" .. mp.format_text(name) .. nuls end
    end
  end
  return text
end

-- --- Windows' colors ---

local function colors_of(w)
  local all = S.window_colors
  if all[w] == nil then all[w] = {used = {}, changed = {}, before = {}, value = {}} end
  return all[w]
end

-- Palette entry i of window w (RGBA5551)
local function palette_entry(w, i) return game.window_address(w) + i * 2 end

-- Undoes the colors in window w (but ones the game has replaced since), for its next message
local function reset_colors(w)
  local wc = colors_of(w)
  for i = 0, 15 do
    if wc.changed[i] then
      wc.changed[i] = false
      if mem.u16(palette_entry(w, i)) == wc.value[i] then -- (not replaced by the game)
        mem.set_u16(palette_entry(w, i), wc.before[i])
        S.palette_changed[w] = true
      end
    end
  end
  wc.used = {}
end

-- Marks the color codes in game text as used in window w, so the names' colors don't replace them
local function mark_used(w, text)
  if text == nil then return end
  local wc = colors_of(w)
  local i = 1
  while i <= #text do
    local c = text:byte(i)
    if c == 0x18 then
      i = i + 1 -- <SKIP_NEXT> and its byte
    elseif c >= 0x02 and c <= 0x07 then
      wc.used[c] = true
    end
    i = i + 1
  end
end

-- The color code (0x02-0x07) showing color in window w, changing one that isn't in use if none does
local function color_code(w, color)
  local wc = colors_of(w)
  for n = 2, 7 do
    if mem.u16(palette_entry(w, n)) == color then
      wc.used[n] = true
      return n
    end
  end

  -- The window's own colors aren't in its text as codes: its default text color (window + 35, as code - 1; white in
  -- board dialogs, but not in others, like Chance Time's speech bubbles), current color (+ 34) and outline color (+ 51)
  local address = game.window_address(w)
  local own = {}
  for _, o in ipairs({35, 34, 51}) do own[mem.u8(address + o) + 1] = true end

  for _, n in ipairs({6, 2, 4, 3, 5, 7}) do -- Cyan first: the game's English text never uses it
    if not wc.used[n] and not own[n] then
      -- Its edge, as the game makes them (func_8005FC80 area): 30% of the color at half brightness, 70% of the
      -- window's background (window + 45, + 46, + 47: red, green, blue)
      local edge = 1
      for k, shift in ipairs({11, 6, 1}) do
        local dark = ((color >> shift) & 31) // 2 << 3
        local background = mem.u8(address + 44 + k)
        local mixed = (3 * dark + 7 * background) // 10
        edge = edge | math.min(255, mixed) >> 3 << shift
      end
      for i, value in pairs({[n] = color, [n + 7] = edge}) do
        if not wc.changed[i] then
          wc.changed[i] = true
          wc.before[i] = mem.u16(palette_entry(w, i))
        end
        wc.value[i] = value
        mem.set_u16(palette_entry(w, i), value)
      end
      S.palette_changed[w] = true -- (copied to the text sprite once the message is set)
      wc.used[n] = true
      return n
    end
  end
  log.warn("Window " .. w .. " has no text color left for " .. color)
  return (mem.u8(address + 35) + 1) & 0xFF -- The window's default text color
end

-- A message for window w: its colors (text_color) become color codes, which keeps its length (<SKIP_NEXT> 'n' -> the
-- code, then 0x09, which does nothing). The game's own codes in it are kept.
local function colorize(w, text)
  mark_used(w, text)
  local parts, from, i = {}, 1, 1
  while i <= #text do
    if text:byte(i) == 0x18 and i + 1 <= #text then
      local n = text:byte(i + 1) - 48
      if n >= 0 and n < 8 then
        parts[#parts + 1] = text:sub(from, i - 1) .. string.char(color_code(w, game.TEXT_COLORS[n]), 0x09)
        from = i + 2
      end
      i = i + 2
    else
      i = i + 1
    end
  end
  if from == 1 then return text end
  parts[#parts + 1] = text:sub(from)
  return table.concat(parts)
end

-- colorize() for text in memory that has character colors (the scripts' own messages, a custom board's menus)
local function colorize_in_place(w, address)
  local text = text_at(address)
  mark_used(w, text) -- Its own colors, even with no character colors in it (like a custom board's star price)
  if not text:find("\x18", 1, true) then return end
  mem.write_bytes(address, colorize(w, text))
end

-- The text of window w's argument n (<1>-<5>), as loaded (nil if none)
local function arg_text(w, n)
  local p = mem.u32(game.window_address(w) + 184 + n * 4)
  if not mem.valid(p) then return nil end
  return mem.string(p, 256)
end

-- Shows window w's argument n in the color of the first character color (text_color) in it, if any. An argument can
-- have its own color (window + 178 + n, as color code - 1; -1 for none): the window draws it in that color, then goes
-- back to the color before it. func_8005B6BC resets it.
local function color_arg(w, n)
  if n < 0 or n >= 5 then return end
  local dark = S.dark_args[w] or 0
  if dark & (1 << n) ~= 0 then
    -- Dark in its message: in the message's color, with no color of its own (0xFF, as the game leaves it). It may
    -- have had one from the window's message before, when the game set the arguments.
    mem.set_u8(game.window_address(w) + 178 + n, 0xFF)
    return
  end
  local text = arg_text(w, n)
  if text == nil then return end
  local i = text:find("\x18", 1, true)
  if i == nil or i + 1 > #text then return end
  local c = text:byte(i + 1) - 48
  if c < 0 or c >= 8 then return end
  mem.set_u8(game.window_address(w) + 178 + n, (color_code(w, game.TEXT_COLORS[c]) - 1) & 0xFF)
end

-- A window's text sprite draws with a copy of its palette, which may be shared with other windows until the game
-- gives it one of its own. func_8005C060(window, color - 1, r, g, b) sets a color of the window's palette, then gives
-- its text sprite a new copy of the whole palette, so calling it with a color the palette already has makes that
-- copy, with the names' colors in it. (Writing to the sprite's palette directly could change shared ones.)
local function copy_text_palette_if_changed(w)
  local changed = S.palette_changed
  if not changed[w] then return end
  changed[w] = nil
  local color = mem.u16(palette_entry(w, 2)) -- Color 2, as it is
  call_game(0x8005C060, {w, 1, ((color >> 11) & 31) << 3, ((color >> 6) & 31) << 3, ((color >> 1) & 31) << 3})
end

-- The game passes some window arguments as pointers to text instead of message IDs (like the names in the duel
-- opponent menu, message 0x5C00). If one is just a character's name (maybe colored), this is the ID of that
-- character's name message (0x1B10 + character), which goes through change_message; otherwise 0.
-- Menus show players who can't be chosen (yourself, or someone with nothing to take) in color 1, which is dark
-- (enabled ones are white, color 8). That color is kept in name_color for change_message, until the caller is done.
local function name_message_id(p)
  S.name_color = 0
  if not mem.valid(p) then return 0 end
  local text = mem.string(p, 32)
  local first, last = 1, #text
  if last >= first and text:byte(first) == 0x0B then first = first + 1 end
  if last >= first and text:byte(last) == 0x19 then last = last - 1 end -- <RESET>
  local color = 0
  if last >= first and text:byte(first) >= 0x01 and text:byte(first) <= 0x08 then -- A color
    color = text:byte(first)
    first = first + 1
  end
  local shown = text:sub(first, last)
  for c = 0, 7 do
    if same_name(shown, mp.CHARACTER_NAMES[c]) then
      if not game.bingo_name(c) then return 0 end
      if color == 0x01 then S.name_color = color end
      return 0x1B10 + c
    end
  end
  return 0
end

-- --- The message changer ---

function M.change_message(id, text)
  if S.message_window >= 0 and M.has_args(text) then S.dark_args[S.message_window] = M.dark_args_in(text) end
  text = player_name(text)
  -- Last Five Turns: the standings. The game shows first and last place outlined, in yellow and red; with the bingo
  -- names in their own colors, they're plain like second and third place.
  if (id == 0x4301 or id == 0x4304) and not empty(session_of("mario_party").card_names) then
    text = game.window_text(id == 0x4301 and "<1> is first!" or "And <1> is in last place.")
  end
  if S.message_window >= 0 then return colorize(S.message_window, text) end
  return text
end

-- --- The hooks ---

-- Window creation (func_8005AF84 area): the window has just copied the text palette (0x800A2174) to the start of its
-- struct, so it has none of the names' colors
function M.window_created()
  if not known() then return end
  local w = game.s32(gpr.s1 - game.window_address(0)) // game.WINDOW_SIZE
  S.window_colors[w] = nil
end

-- func_8005B43C (set window message, a0 = window, a1 = message ID or pointer). The previous message's colors are
-- undone, then the message's names get colors as it's loaded (change_message), then its arguments' (color_arg, when
-- it returns). Codes in the arguments are the game's, so they're kept.
function M.message_setting()
  if not known() then return end
  local w = game.s16(gpr.a0)
  reset_colors(w)
  S.dark_args[w] = nil
  for n = 0, 4 do mark_used(w, arg_text(w, n)) end
  if gpr.a1 >= 0x80000000 then -- Text instead of a message ID (the scripts' own, or a custom board's menu)
    S.dark_args[w] = M.dark_args_in(text_at(gpr.a1))
    colorize_in_place(w, gpr.a1)
  end
  S.message_window = w
  on_exec_once(gpr.ra, M.message_set, w) -- (back in the caller, where the game can be called)
end

function M.message_set(w)
  S.message_window = -1
  for n = 0, 4 do color_arg(w, n) end
  copy_text_palette_if_changed(w)
end

-- func_8006022C (measure a window message argument, a0 = message ID or pointer, a1 = argument), which sizes the
-- window: a name given as text is measured as the message it's replaced with (see arg_setting)
function M.arg_measuring()
  if not known() then return end
  local id = name_message_id(gpr.a0)
  if id ~= 0 then gpr.a0 = id end
  on_exec_once(gpr.ra, M.arg_measured)
end

function M.arg_measured()
  S.name_color = 0
end

-- func_8005B6BC (set window message argument, a0 = window, a1 = message ID or pointer, a2 = argument). Arguments are
-- usually set before the message, which colors them again, but some may come after it.
function M.arg_setting()
  if not known() then return end
  local id = name_message_id(gpr.a1)
  if id ~= 0 then gpr.a1 = id end -- A name given as text: loaded as a message
  on_exec_once(gpr.ra, M.arg_set, game.s16(gpr.a0), game.s8(gpr.a2))
end

function M.arg_set(w, n)
  S.name_color = 0
  color_arg(w, n)
  copy_text_palette_if_changed(w)
end

return M
