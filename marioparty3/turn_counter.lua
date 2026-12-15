-- The turn counter : a frameless window at the top center of
-- the board screen, between the top players' panels, made the way the board makes its button hints (func_800E1F70).
-- Its text is message MESSAGE (one the board never shows), which change_message replaces while the counter loads it,
-- so the game keeps its own copy.
--
-- It's shown on the board, except while the pause menu is open, and lowered while the scrolling map is (the game
-- pauses for its other menus too, like the item screen and the full map, so 0x800D6A90 can't tell them apart).
-- Whenever what it should show changes (its text or place, or showing it at all), its window is closed and another
-- made. That's at most a few times a turn, and simpler than changing a window.
--
-- It's kept up from inside a game process (HuPrcVSleep), one call to the game at a time. Windows go away when the game
-- closes them, or all at once when the board does, and their numbers are reused, so a window only counts as the counter
-- while it still has the sprite group it was made with (window + 108).
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"

local M = {}

local MESSAGE = 0x2A0D
-- (the main code it calls and hooks, and the board code it hooks)
local CODE = game.code(0x8004F074, 0x8005F364, 0x8005A9AC, 0x80060394, 0x8005A968, 0x8005BDFC, 0x8005BEE0, 0x8005B63C,
                       0x8005B43C, 0x80035934, 0x80035958, 0x800F1EC8, 0x8010067C)
local s16 = game.s16
local check_code = mem.word_check and mem.word_check(CODE)
local screen_width = config.widescreen and game.SCREEN_WIDTH or game.OLD_SCREEN_WIDTH

-- HuPrcVSleep runs once per process. Sample the scene, turn pair, window
-- system and the font advances that can affect the counter in one call.
local function display_reader()
  local text = mp.format_text("<YELLOW>0123456789 / <RESET>")
  local ranges = {{0x800CE200, 4}, {0x800CD05A, 2}, {0x800A2150, 1}, {0x800CC69C, 4}}
  for i = 1, #text do ranges[#ranges + 1] = {0x800A2194 + text:byte(i), 1} end
  if mem.reader then return mem.reader(ranges) end
  return function()
    local bytes = {}
    for i, r in ipairs(ranges) do bytes[i] = mem.bytes(r[1], r[2]) end
    return table.concat(bytes)
  end
end
local display = display_reader()

local S = state {
  counter = -1,   -- Its window
  group = 0,      -- Its sprite group
  shown = "",     -- Its text (markup)
  shown_x = 0,    -- Where it is
  shown_y = 0,
  loading = nil,  -- Text (markup) being loaded (in make), or nil
  covered = 0,    -- Screens open that it's hidden for
  lowered = 0,    -- Screens open that it's lowered for
  busy = false,   -- Making it (see make)
  slot = 0,       -- The window it takes (see measured)
}

function M.on_state_loaded()
  -- Recheck the window on the first sleep after a disk load. Rollback
  -- restores the whole state, including the sample, without this callback.
  S.display, S.font, S.turns = nil, nil, nil
end

function M.setup()
  game.on_message_text(NAME, M.change_message)
  on_exec_done(0x8004F074, M.maintain)
  on_exec(0x8005F364, M.window_closed)
  on_write(game.data, "currentScene", M.scene_changed)
  on_exec(0x800F1EC8, M.pause_opened)
  on_exec(0x8010067C, M.map_opened)
end

function M.change_message(id, text)
  local loading = S.loading
  if id == MESSAGE and loading ~= nil then return mp.format_text("<CLEAR>" .. loading .. "<NUL><NUL>") end
  return text
end

-- HuPrcVSleep, after "addiu sp, sp, ..."
function M.maintain()
  if S.busy then return end
  local y = S.lowered > 0 and 40 or 15
  if S.counter >= 0 and S.covered == 0 and y == S.shown_y and S.width == screen_width
      and S.display == display() and game.window_group(S.counter) == S.group then return end
  if mem.u32(0x8004F074) & 0xFFFF0000 ~= 0x27BD0000 then return end -- HuPrcVSleep isn't "addiu sp, sp, ..."
  if not game.is_board_scene(mem.u32(0x800CE200)) or mem.u8(0x800A2150) == 0 then return end -- Not on the board, or no windows set up
  if not (check_code and check_code()) and not mp.known_code(NAME, CODE) then return end

  local exists = S.counter >= 0 and game.window_group(S.counter) == S.group
  if not exists then S.counter = -1 end
  S.display = nil

  -- What it should show. The text is centered on the screen (320 pixels wide, or 424 in widescreen, so the same way as
  -- a 5-pixel "/" on pixels 158-162 or 210-214): func_8005A968 takes the window's left side, and the text starts 4
  -- pixels right of it. The text is from 4 lines above y to 6 below: level with the top players' panels, or on the
  -- scrolling map, below its up arrow (down to line 31).
  local d = game.data
  local wanted = d.currentTurn >= 1 and S.covered == 0
  local text = "<YELLOW>" .. d.currentTurn .. " / " .. d.totalTurns .. "<RESET>"
  local x = (screen_width + 1 - game.message_text_width(text)) // 2 - 4

  if exists then
    if wanted and text == S.shown and x == S.shown_x and y == S.shown_y then
      S.display, S.width = display(), screen_width
      return
    end
    local w = S.counter
    S.counter = -1
    call_game(0x8005F364, {w}) -- Closed; made again later if it's wanted
    return
  end
  if not wanted then return end
  S.busy = true
  M.make(text, x, y)
end

-- func_80060394(1, short[2]* size, message) measures the window the text needs (padding included), and
-- func_8005A968(x, y, w, h, 0, 0) makes it, with (x, y) its top left. Measuring it and setting it load the message,
-- which the game waits for.
function M.make(text, x, y)
  local size = mp.malloc_temp(4)
  if not mem.valid(size) then
    S.busy = false
    return
  end
  S.loading = text -- Replaces the message while it's measured and set
  start_call(0x80060394, {1, size, MESSAGE}, M.measured, text, x, y, size)
end

function M.measured(result, text, x, y, size)
  local width, height = mem.s16(size), mem.s16(size + 2)
  mp.free_temp(size)
  -- func_8005A968 takes the first free window from 2 up (window + 94 is -1 when free). Custom board events can update a
  -- window by its number (like Thwomp Toll's window 2), so the counter takes the last free one instead, which leaves
  -- the game's windows the numbers they'd have without it.
  S.slot = 0
  for i = 15, 2, -1 do
    if mem.s16(game.window_address(i) + 94) == -1 then
      S.slot = i
      break
    end
  end
  if S.slot ~= 0 then on_exec_once(0x8005A9AC, M.take_slot) end -- After the search starts at 2
  local w = s16(call_game(0x8005A968, {x, y, width, height, 0, 0}))
  call_game(0x8005BDFC, {w, 0})          -- Text appears at once, not letter by letter
  call_game(0x8005BEE0, {w, 0})          -- No window frame or background
  call_game(0x8005B63C, {w, 0, 0x20000}) -- Outlined text
  start_call(0x8005B43C, {w, MESSAGE, -1, -1}, M.made, text, x, y, w)
end

function M.made(result, text, x, y, w)
  S.loading = nil
  S.counter = w
  S.group = game.window_group(w)
  S.shown = text
  S.shown_x = x
  S.shown_y = y
  S.busy = false
end

function M.take_slot() gpr.fp = S.slot end

-- func_8005F364 (close window, a0 = window)
function M.window_closed()
  if s16(gpr.a0) == S.counter then S.counter = -1 end
end

-- The board's windows go away with it
function M.scene_changed(scene)
  if scene == game.data.currentScene then return end
  S.counter = -1
  S.covered = 0
  S.lowered = 0
end

-- Hidden while the pause menu is open (MBPauseCreate), and lowered below the up arrow while the scrolling map is
-- (MBMapScrollExec): they return once it's closed
function M.pause_opened()
  if not game.is_party_board_scene() then return end
  S.covered = S.covered + 1
  on_exec_once(gpr.ra, M.pause_closed)
end

function M.pause_closed()
  if S.covered > 0 then S.covered = S.covered - 1 end
end

function M.map_opened()
  if not game.is_party_board_scene() then return end
  S.lowered = S.lowered + 1
  on_exec_once(gpr.ra, M.map_closed)
end

function M.map_closed()
  if S.lowered > 0 then S.lowered = S.lowered - 1 end
end

return M
