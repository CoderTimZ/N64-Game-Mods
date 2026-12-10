-- sharper_custom_board_maps: a PartyPlanner64 board's zoomed-out map (Z on a turn) is made from the background it
-- shows, 640x480 (2 texels for each of the 320x240 pixels), and drawn instead of the board's own; it's freed when the
-- map closes. Seasonal Woodland (a PartyPlanner64 board in Chilly Waters' slot) has its own states; on an original
-- board (Chilly Waters) the game's map is kept.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local ROM = "mp3_seasonal_woodland"
local MAP_VIEW = 0x800D7F5C  -- The zoomed-out map (func_800D7F5C)
local SHOWN_DIR = 0x80105990 -- The background shown: its directory in the HVQ file system
-- Seasonal Woodland's season backgrounds (18x18 tiles of 64x48; 37 is winter, 36 autumn): which one the board
-- shows comes from the game's random numbers
local SEASONS = {35, 36, 37}

-- The shared recipes' steps (their states are the US ROM's: these are made again on Seasonal Woodland's), in order
local shared_steps = require("mp3_states").make

M.states = {
  -- Seasonal Woodland's game setup, as Toad asks "Are these settings OK?" (the shared recipes' steps from boot: the
  -- board is in Chilly Waters' slot)
  {name = "mp3/sharper_custom_board_maps/sw_settings_ok", version = 1, make = function()
    shared_steps({"mp3/castle", "mp3/setup", "mp3/characters", "mp3/settings_ok"})
  end},
  -- Seasonal Woodland's first turn, just before it starts (as mp3/chilly/turn1: P1's turn starts with message
  -- 0x3002)
  {name = "mp3/sharper_custom_board_maps/sw_turn1", from = "mp3/sharper_custom_board_maps/sw_settings_ok", version = 1,
   make = function()
    shared_steps({"mp3/chilly/opening", "mp3/chilly/turn1"})
  end},
}

local function maps() return state_of("sharper_custom_board_maps") end

-- P1 (made human) opens the zoomed-out map with Z as their turn starts (before(): just before Z), and it's shown a
-- second
local function open_map(before)
  h.set_cpu(0, false)
  local opened = false
  test.on_exec(MAP_VIEW, function() opened = true end)
  h.steps("until:msg=0x3002 w60")
  if before then before() end
  h.steps("Z")
  t.wait_until(function() return opened end, "the map to open", 120)
  t.wait(60)
end

-- The map made from a background (640x480: 10x10 tiles), drawn, and freed when the map closes (B)
local function check_custom_map(background, label)
  local s = maps()
  t.check(not s.preparing, "the map is still being made")
  t.eq(s.background_dir, background, "the map's background")
  local m = s.maps[background]
  t.check(m ~= nil, "background " .. background .. " wasn't read")
  t.eq({m.columns, m.rows, m.width, m.height}, {10, 10, 640, 480}, "the map's size (tiles, pixels)")
  t.check(s.built and s.buffer ~= 0, "the map wasn't made")
  t.eq(s.buffer_dir, background, "the made map's background")
  t.check(s.built_x ~= math.mininteger, "the map wasn't drawn")
  t.screenshot(label)
  h.steps("B w60")
  t.eq(maps().buffer, 0, "the map's buffer after it closed")
end

M.tests = {
  -- Turn 1's map: made from the season's background the board shows, drawn, freed
  {name = "sharper_custom_board_maps.map", config = {sharper_custom_board_maps = true}, rom = ROM,
   state = "mp3/sharper_custom_board_maps/sw_turn1", seconds = 20, run = function()
    local shown = mem.u32(SHOWN_DIR)
    t.note("The board shows background ", shown)
    t.check(shown == 35 or shown == 36 or shown == 37, "the board shows background " .. shown .. ", not a season's")
    open_map()
    check_custom_map(shown, "Seasonal Woodland's map (background " .. shown .. ")")
  end},

  -- The board shows another season's background than its own (as Seasonal Woodland's code does when the season
  -- changes): the map is made from that one
  {name = "sharper_custom_board_maps.season", config = {sharper_custom_board_maps = true}, rom = ROM,
   state = "mp3/sharper_custom_board_maps/sw_turn1", seconds = 20, run = function()
    local other
    for _, b in ipairs(SEASONS) do if b ~= mem.u32(SHOWN_DIR) and not other then other = b end end
    t.note("The board shows background ", mem.u32(SHOWN_DIR), "; changed to ", other)
    open_map(function() mem.set_u32(SHOWN_DIR, other) end)
    check_custom_map(other, "Seasonal Woodland's map (background " .. other .. ")")
  end},

  -- Off: the board's own map (PartyPlanner64's 320x240 copy)
  {name = "sharper_custom_board_maps.off", rom = ROM, state = "mp3/sharper_custom_board_maps/sw_turn1",
   seconds = 20, run = function()
    open_map()
    t.check(maps() == nil, "the feature is off, but it has state")
    t.screenshot("Seasonal Woodland's own map")
  end},

  -- An original board (Chilly Waters, its background HVQ): the game's map is kept, none is made. (The feature reads
  -- the background through a 64 KB buffer from the temporary heap; without room, it isn't read, and the game's map
  -- is drawn.)
  {name = "sharper_custom_board_maps.original_board", config = {sharper_custom_board_maps = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    open_map()
    local s = maps()
    local m = s.maps[s.background_dir]
    local buffer = h.game_call(h.game.TEMP_ALLOC, {0x10000}, "the allocation")
    if buffer ~= 0 then h.game_call(h.game.TEMP_FREE, {buffer}, "the free") end
    t.note("Chilly Waters: background ", s.background_dir, ", known ", m ~= nil, ", custom ",
           m ~= nil and m.columns ~= 0, "; room for the buffer: ", buffer ~= 0)
    if buffer ~= 0 then
      t.check(m ~= nil and m.columns == 0, "the original board's background wasn't recognized as one")
    else
      t.check(m == nil or m.columns == 0, "the original board's background counted as a custom board's")
    end
    t.eq(s.buffer, 0, "the map's buffer")
    t.screenshot("Chilly Waters' own map")
  end},
}

return M
