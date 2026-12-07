-- The detailed results' Lucky Spaces column, which lucky_spaces installs: the
-- detailed results (the final results' Start screen) get a Lucky Spaces column after Blue Spaces. The screen shows 4 of
-- its 13 columns at a time (6 in widescreen; FIRST = the first one shown, CURSOR = the cursor in them), each with a
-- header icon, each player's number (the top one in blue) and Toad's description of the cursor's column. With the Lucky
-- Spaces column there are 14: from Red Spaces on, column c is the game's column c - 1. The Lucky Spaces column's icon
-- is a 14th sprite, made from the Blue Spaces icon.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

local LUCKY, COLUMNS = 5, 14
local FIRST, CURSOR = 0x801097B0, 0x801097B4
local ICONS = 0x801099EC -- The icons' sprite group

-- The Lucky Spaces column's icon (asset): the Blue Spaces icon (4 bits a pixel) with a clover: its pixels (128 bytes,
-- for 0x2C in the icon file) then its palette (32 bytes, for 0xAC)
local ICON = asset("lucky_results_icon.ci4")
local ICON_PIXELS, ICON_PALETTE = ICON:sub(1, 128), ICON:sub(129, 160)

local S = saved {
  lucky_icon = -1,           -- The Lucky Spaces icon's sprite animation
  lucky_description = false, -- The description being loaded is the Lucky Spaces column's (Blue's message, changed)
}

function M.install()
  on_exec(0x80108148, M.icon_group)
  on_exec(0x80108194, M.icon_loaded)
  on_exec(0x80108208, M.icons_made)
  on_exec_done(0x80107534, M.icons_hidden)
  on_exec(0x80107568, M.icon_shown)
  on_exec(0x801075A0, M.icon_shown)
  on_exec(0x8010766C, M.number)
  on_exec(0x80107668, M.top_numbers)
  on_exec_done(0x8010941C, M.scroll_right)
  for _, a in ipairs({0x80109428, 0x80108910, 0x80109554}) do on_exec(a, M.last_column) end
  on_exec(0x801089E4, M.description)
  game.on_message_text(NAME, M.change_message)
end

-- The final results' code it hooks and jumps to, and the main code it calls
local CODE = game.code(0x80108148, 0x80108194, 0x8010820C, 0x80107534, 0x80107568, 0x801075A0, 0x8010766C, 0x80107668,
                       0x8010772C, 0x80109420, 0x80109428, 0x80108910, 0x80109554, 0x801089E4, 0x80055810, 0x80055024,
                       0x80055294, 0x800553A8)

-- The final results, with their US code
local function results_screen()
  return game.scene() == game.SCENE.FINAL_RESULTS and mp.known_code(NAME, CODE)
end
local function column(c) return c < LUCKY and c or c - 1 end -- The game's column for column c (not LUCKY)
local function icon_sprite(c) return c == LUCKY and COLUMNS - 1 or column(c) end

-- The first column shown at the end
local function last()
  local wide = config.widescreen and call("widescreen", "changed", game.SCENE.FINAL_RESULTS)
  return COLUMNS - (wide and 6 or 4)
end

-- A player's number in column c >= LUCKY (the game's own columns from Red Spaces on are space counts)
local OFFSETS = {0x2D, 0x2C, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x34} -- Red, ?, !, ... Game Guy
local function value(player, c)
  if c == LUCKY then return game.lucky_space_count(player) end
  local offset = OFFSETS[column(c) - LUCKY + 1]
  if player < 0 or player >= 4 or offset == nil then return 0 end
  return mem.s8(game.PLAYERS + player * game.PLAYER_SIZE + offset)
end

-- The icons: a sprite group of 14 instead of 13 (func_800F4528(count, ...))
function M.icon_group()
  if results_screen() and gpr.a0 == 13 then gpr.a0 = COLUMNS end
end

-- Each icon's file is loaded, made a sprite animation (HuSprAnimRead), then freed (DataClose, a0 = s2). Before the
-- Blue Spaces icon's (s3 = 4) is freed, its pixels and palette become the Lucky Spaces icon's, and it's made an
-- animation again.
function M.icon_loaded()
  if not results_screen() or gpr.s3 ~= 4 then return end
  mem.write_bytes(gpr.s2 + 0x2C, ICON_PIXELS)
  mem.write_bytes(gpr.s2 + 0xAC, ICON_PALETTE)
  S.lucky_icon = game.s16(call_game(0x80055810, {gpr.s2}))
end

-- After the 13 icons, the 14th sprite gets the Lucky Spaces icon, set up like the others (func_80055024 sets a
-- sprite's animation, func_80055294 its priority, func_800553A8 its attributes). Its animation goes in the group's
-- list, which frees it with the group.
function M.icons_made()
  if not results_screen() or S.lucky_icon < 0 then return end
  local group = mem.u32(ICONS)
  local id = mem.s16(group + 10)
  mem.set_u16(mem.u32(group + 12) + (COLUMNS - 1) * 2, S.lucky_icon)
  call_game(0x80055024, {id, COLUMNS - 1, S.lucky_icon, 0})
  call_game(0x80055294, {id, COLUMNS - 1, 80})
  call_game(0x800553A8, {id, COLUMNS - 1, 0xC000})
  S.lucky_icon = -1
end

-- Showing the icons: all 14 are hidden, then the 4 shown are shown and positioned (a1 = the column's sprite)
function M.icons_hidden()
  if results_screen() then gpr.v0 = gpr.s3 < COLUMNS and 1 or 0 end
end

function M.icon_shown()
  if results_screen() then gpr.a1 = icon_sprite(game.s16(gpr.s0)) end
end

-- The numbers: for column s3 and the player whose data is s0, the game picks the number (a2) and its digits (s1), then
-- continues at 0x8010772C. Before that, it gets which players have the column's top number, shown in blue, from
-- func_80106B94 (a bit for each place, from 1st; none if everyone has it).
function M.number()
  local c = game.s32(gpr.s3)
  if not results_screen() or c < LUCKY then return end
  gpr.a2 = value((gpr.s0 - game.PLAYERS) // game.PLAYER_SIZE, c)
  gpr.s1 = 2
  emu.jump(0x8010772C)
end

-- Back from func_80106B94, with v0 = the bits
function M.top_numbers()
  local c = game.s32(gpr.s3)
  if not results_screen() or c < LUCKY then return end
  local values, top = {}, nil
  for place = 0, 3 do
    values[place] = value(game.data.finalPlayerRankOrder[place], c)
    if top == nil or values[place] > top then top = values[place] end
  end
  local bits = 0
  for place = 0, 3 do
    if values[place] == top then bits = bits | (1 << place) end
  end
  gpr.v0 = bits == 0xF and 0 or bits
end

-- Scrolling: the first column shown goes up to 10 instead of 9 (moving right, 0x8010941C checks it's below 10, and
-- 0x80109428 makes it 9 if not), and the right arrow hides at 10 (0x80108910 and 0x80109554 compare it with 9). In
-- widescreen, 6 columns are shown: up to 8 instead of 7.
function M.scroll_right()
  if results_screen() then gpr.v0 = mem.s32(FIRST) < last() + 1 and 1 or 0 end
end

function M.last_column()
  if results_screen() then gpr.v0 = last() end
end

-- Toad's description of the cursor's column (func_8005B43C, a1 = message 0x1900 + the game's column): the Lucky Spaces
-- column shows the Blue Spaces message, changed as it's loaded
function M.description()
  if not results_screen() then return end
  local c = mem.s32(FIRST) + mem.s32(CURSOR)
  S.lucky_description = c == LUCKY
  if c >= LUCKY then gpr.a1 = 0x1900 + (c == LUCKY and 4 or column(c)) end
end

function M.change_message(id, text)
  if id ~= 0x1904 or not S.lucky_description then return text end
  S.lucky_description = false
  return (text:gsub("Blue Spaces", "Lucky Spaces"))
end

return M
