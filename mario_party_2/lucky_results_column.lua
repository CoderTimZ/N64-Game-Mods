-- The detailed results' Lucky Spaces column, which lucky_spaces installs: the
-- detailed results (the final results' Start screen) get a Lucky Spaces column after Blue Spaces. The screen shows 4 of
-- its 12 columns at a time (FIRST = the first one shown, CURSOR = the cursor in them), each with a header icon (sprites
-- 1-12), each player's number in a text window (11 windows: Bank Spaces shares Stars', which is never shown with it,
-- and the game changes its text as the screen scrolls), and Toad's description of the cursor's column. With the Lucky
-- Spaces column there are 13: from Red Spaces on, column c is the game's column c - 1. Its icon is a 14th sprite, made
-- from the Blue Spaces icon, and its numbers share Coins' window, which is never shown with it either.
local mp = require "mario_party"
local game = require "mario_party_2"

local M = {}

local LUCKY, COLUMNS = 5, 13
local FIRST, CURSOR = 0x8010848C, 0x80108490
local ICONS = 0x80108AA6       -- The icons' sprite group (s16)
local WINDOWS = 0x80108AE0     -- The columns' text windows (s32 each)
local TEXTS = 0x80108B10       -- Their numbers' text: 32 bytes per column, 8 per row
local RANKS = 0x800F8CE4       -- Each row's player (s16 each), from 1st
local SCALES = 0x801084F4      -- Each column's icon scale (f32 each)
local WINDOW_DATA = 0x800F920C -- Pointer to the windows' data, 636 bytes each

-- The Lucky Spaces column's icon (asset): the Blue Spaces icon (16x16 pixels, a byte each, a palette index) with a
-- white four-leaf clover. Its pixels (256 bytes, for 0x2C in the icon file) then its palette (66 RGBA5551 colors, for
-- 0x12C).
local ICON = asset("lucky_results_icon.ci8")
local ICON_PIXELS, ICON_PALETTE = ICON:sub(1, 256), ICON:sub(257)

-- The Lucky Spaces column's description: the Blue Spaces one (message 0x611) for Lucky Spaces, padded to an even
-- length
local DESCRIPTION = "\x0BNumber of times player\nlanded on \x02\x0FLucky Spaces\x16\x19\x85\n\x1A\x1A\x1A\x1A\x2B \xFE" ..
                    " Back to Last Screen\0\0\0"

local S = saved {
  lucky_icon = -1,               -- The Lucky Spaces icon's sprite animation, freed with the others
  window_shows_lucky = false,    -- Coins' window has the Lucky Spaces numbers
  lucky_description = false,     -- The description being shown is the Lucky Spaces column's (Blue's message, changed)
  lucky_description_loading = false,
  loading_id = 0,                -- The message being loaded
}

function M.install()
  on_exec(0x80103EDC, M.icon_group)
  on_exec(0x80103F5C, M.make_icon)
  on_exec(0x80104004, M.set_up_icon)
  on_exec(0x80104430, M.free_icon)
  on_exec_done(0x80102C44, M.hide_icons)
  on_exec(0x80102C84, M.show_icon)
  on_exec(0x80102D1C, M.show_icon)
  on_exec(0x80102CCC, M.icon_scale)
  on_exec(0x80102DC4, M.show_window)
  on_exec(0x80102EB4, M.windows_filled)
  on_exec(0x8010361C, M.windows_changed)
  on_exec_done(0x801042A8, M.scroll_right)
  on_exec(0x80102BF0, M.right_arrow)
  on_exec(0x80102E58, M.description)
  on_exec(0x80068CD4, M.message_loading)
  on_exec(0x80068CE8, M.message_length)
  on_exec(0x80068D10, M.message_text)
end

-- The US version's words where it hooks (see mp.known_code): the results screen's (its overlay's), the message
-- loader's, and the functions it calls. The column is off (lucky_spaces' warning names it) where any isn't.
local FEATURE = "lucky_spaces (its results column)"
local CODE = {
  {0x80103EDC, 0x0C01FE9B}, {0x80103F5C, 0x0C005E00}, {0x80104004, 0x0000A021}, {0x80104430, 0x3C048011},
  {0x80102C44, 0x2A22000C}, {0x80102C84, 0x0C0208F7}, {0x80102D1C, 0x0C0206B4}, {0x80102CCC, 0xC4420000},
  {0x80102DC4, 0x0C0235BC}, {0x80102EB4, 0x27BDFFC8}, {0x8010361C, 0x27BDFFD8}, {0x801042A8, 0x28620008},
  {0x80102BF0, 0x14620007}, {0x80102E58, 0x0C022433},
  {0x80068CD4, 0x27BDFFE0}, {0x80068CE8, 0x97A40014}, {0x80068D10, 0x02001021},
  {0x80082800, 0x27BDFBB8}, {0x8008218C, 0x27BDFFE8}, {0x8008225C, 0x27BDFFE8}, {0x80082384, 0x00042400},
  {0x80082418, 0x00042400}, {0x80081AD0, 0x00042400}, {0x80082340, 0x00042400}, {0x8008221C, 0x27BDFFE8},
  {0x80082660, 0x27BDFFD8}, {0x80089308, 0x27BDFFD8}, {0x800890CC, 0x27BDFFD8},
}

local function results_screen()
  return game.data.currentScene == game.SCENE.FINAL_RESULTS and mp.known_code(FEATURE, CODE)
end

local function s32(v)
  v = v & 0xFFFFFFFF
  return v >= 0x80000000 and v - 0x100000000 or v
end

local function s16(v)
  v = v & 0xFFFF
  return v >= 0x8000 and v - 0x10000 or v
end

-- For column c: the game's column (Lucky Spaces: Blue's), its text window, and its icon's sprite
local function column(c) return c < LUCKY and c or c == LUCKY and 4 or c - 1 end
local function window(c) return c < LUCKY and c or c == LUCKY and 1 or c == COLUMNS - 1 and 0 or c - 1 end
local function sprite(c) return c == LUCKY and COLUMNS or column(c) + 1 end
local function shown_column(slot) return mem.s32(FIRST) + slot end

-- The icons: a sprite group of 14 instead of 13 (func_8007FA6C(count, ...))
function M.icon_group()
  if results_screen() and gpr.a0 == 13 then gpr.a0 = 14 end
end

-- Each icon's file is loaded, made a sprite animation (func_80082800), then freed (DataClose, a0 = s3). Before the
-- Blue Spaces icon's (s4 = 4) is freed, its pixels and palette become the Lucky Spaces icon's, and it's made an
-- animation again.
function M.make_icon()
  if not results_screen() or gpr.s4 ~= 4 then return end
  local file = gpr.s3
  mem.write_bytes(file + 0x2C, ICON_PIXELS)
  mem.write_bytes(file + 0x12C, ICON_PALETTE)
  S.lucky_icon = s16(call_game(0x80082800, {file}))
end

-- After the 12 icons, sprite 13 gets the Lucky Spaces icon, set up like the others: its animation (func_8008218C), then
-- func_8008225C, its priority (func_80082384), its attributes (func_80082418), its position (func_80081AD0, the first
-- slot's), its scale (func_80082340, 1 like the space icons') and func_8008221C
function M.set_up_icon()
  local icon = S.lucky_icon
  if not results_screen() or icon < 0 then return end
  local group = mem.s16(ICONS) & 0xFFFFFFFF
  call_game(0x8008218C, {group, COLUMNS, icon, 0})
  call_game(0x8008225C, {group, COLUMNS, 1})
  call_game(0x80082384, {group, COLUMNS, 15})
  call_game(0x80082418, {group, COLUMNS, 0x9000})
  call_game(0x80081AD0, {group, COLUMNS, mem.s16(0x801084A4) & 0xFFFFFFFF, mem.s16(0x801084A6) & 0xFFFFFFFF})
  call_game(0x80082340, {group, COLUMNS, 0x3F800000, 0x3F800000})
  call_game(0x8008221C, {group, COLUMNS, 0})
end

-- The screen frees the icons' animations (func_80082660), then the group: the Lucky Spaces icon's too
function M.free_icon()
  if not results_screen() or S.lucky_icon < 0 then return end
  call_game(0x80082660, {S.lucky_icon})
  S.lucky_icon = -1
end

-- Showing the icons: all 13 are hidden, then the 4 shown are shown and positioned (a1 = the column's sprite, scaled by
-- the game column's scale)
function M.hide_icons()
  if results_screen() then gpr.v0 = gpr.s1 < COLUMNS and 1 or 0 end
end

function M.show_icon()
  if results_screen() then gpr.a1 = sprite(shown_column(s32(gpr.s1))) end
end

function M.icon_scale()
  if results_screen() then gpr.v0 = SCALES + 4 * column(shown_column(s32(gpr.s1))) end
end

-- Showing the numbers: the 4 shown columns' windows are shown and positioned (s0 = the column's window entry)
function M.show_window()
  if results_screen() then gpr.s0 = WINDOWS + 4 * window(shown_column(s32(gpr.s1))) end
end

-- Coins' window has Coins' numbers while it can be shown (the first column shown is 0 or 1), and Lucky Spaces'
-- otherwise. The game fills the windows (func_80102EB4) when the screen opens, and changes Stars' window to Bank's and
-- back (func_8010361C) before showing the columns. The numbers are each row's text ("%3d", spaces as code 0x1A) for
-- func_80089308 (window, text, row), then the window shows them again (its data + 76 = 8, then
-- func_800890CC(window, 0x61B, 8, 4)).
function M.windows_filled()
  if results_screen() then S.window_shows_lucky = false end
end

function M.windows_changed()
  if not results_screen() then return end
  local lucky = mem.s32(FIRST) >= 2
  if lucky == S.window_shows_lucky then return end
  S.window_shows_lucky = lucky
  for row = 0, 3 do
    local player = mem.s16(RANKS + row * 2)
    local value
    if lucky then
      value = (player >= 0 and player < 4) and game.lucky_space_count(player) or 0
    else
      value = mem.s16(0x800FD2C8 + player * 0x34) -- Coins
    end
    local text = string.format("%3d", value):gsub(" ", "\x1A") .. "\0"
    mem.write_bytes(TEXTS + 32 + row * 8, text)
  end
  local id = mem.s32(WINDOWS + 4)
  for row = 0, 3 do call_game(0x80089308, {id & 0xFFFFFFFF, TEXTS + 32 + row * 8, row}) end
  mem.set_u16(mem.u32(WINDOW_DATA) + id * 636 + 76, 8)
  call_game(0x800890CC, {id & 0xFFFFFFFF, 0x61B, 8, 4})
end

-- Scrolling: the first column shown goes up to 9 instead of 8 (moving right, 0x801042A8 checks it's below 8), and the
-- right arrow hides at 9 (0x80102BF0 compares it with 8)
function M.scroll_right()
  if results_screen() then gpr.v0 = s32(gpr.v1) < COLUMNS - 4 and 1 or 0 end
end

function M.right_arrow()
  if results_screen() then gpr.v0 = COLUMNS - 4 end
end

-- Toad's description of the cursor's column (func_800890CC, a1 = message 0x60D + the game's column): the Lucky Spaces
-- column shows the Blue Spaces message (0x611), changed as it's loaded. Every message is loaded by ID through
-- func_80068CD4(id), which reads it from ROM into a newly allocated buffer of its length.
function M.description()
  if not results_screen() then return end
  local c = mem.s32(FIRST) + mem.s32(CURSOR)
  S.lucky_description = c == LUCKY
  gpr.a1 = 0x60D + column(c)
end

function M.message_loading()
  S.loading_id = gpr.a0 & 0xFFFF
end

-- 20(sp) = length; next, it allocates and reads that many bytes
function M.message_length()
  if not results_screen() or not S.lucky_description or S.loading_id ~= 0x611 then return end
  mem.set_u16(gpr.sp + 20, #DESCRIPTION)
  S.lucky_description_loading = true
end

-- s0 = the buffer, read
function M.message_text()
  if not S.lucky_description_loading then return end
  S.lucky_description_loading = false
  mem.write_bytes(gpr.s0, DESCRIPTION)
end

return M
