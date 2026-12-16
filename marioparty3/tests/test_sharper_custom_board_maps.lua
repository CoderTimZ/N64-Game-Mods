-- Original and PartyPlanner64 boards use the current background for the 640x480 zoomed-out map.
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

local function press_z()
  local opened = false
  test.on_exec(MAP_VIEW, function() opened = true end)
  h.steps("Z")
  t.wait_until(function() return opened end, "the map to open", 120)
  t.wait_until(function() return not maps() or not maps().preparing end, "the map to finish loading", 600)
  t.wait(60)
end

local function open_map(before)
  h.set_cpu(0, false)
  h.steps("until:msg=0x3002 w60")
  if before then before() end
  press_z()
end

-- The map made from a background (640x480: 10x10 tiles), drawn, and closed (B)
local function check_map(background, label)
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
    check_map(shown, "Seasonal Woodland's map (background " .. shown .. ")")
  end},

  -- The board shows another season's background than its own (as Seasonal Woodland's code does when the season
  -- changes): the map is made from that one
  {name = "sharper_custom_board_maps.season", config = {sharper_custom_board_maps = true}, rom = ROM,
   state = "mp3/sharper_custom_board_maps/sw_turn1", seconds = 20, run = function()
    local other
    for _, b in ipairs(SEASONS) do if b ~= mem.u32(SHOWN_DIR) and not other then other = b end end
    t.note("The board shows background ", mem.u32(SHOWN_DIR), "; changed to ", other)
    open_map(function() mem.set_u32(SHOWN_DIR, other) end)
    check_map(other, "Seasonal Woodland's map (background " .. other .. ")")
  end},

  -- Off: the board's own map (PartyPlanner64's 320x240 copy)
  {name = "sharper_custom_board_maps.off", rom = ROM, state = "mp3/sharper_custom_board_maps/sw_turn1",
   seconds = 20, run = function()
    open_map()
    t.check(maps() == nil, "the feature is off, but it has state")
    t.screenshot("Seasonal Woodland's own map")
  end},

  -- An original board uses the game's HVQ decoder.
  {name = "sharper_custom_board_maps.original_board", config = {sharper_custom_board_maps = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    local shown = mem.u32(SHOWN_DIR)
    open_map()
    check_map(shown, "Chilly Waters' map")
    local stamp = maps().buffer_stamp
    press_z()
    t.eq(maps().buffer_stamp, stamp, "the same background was decoded again")
    check_map(shown, "Chilly Waters' map reopened")
  end},

  -- Widescreen moves the main heap when the game boots.
  {name = "sharper_custom_board_maps.widescreen",
   config = {sharper_custom_board_maps = true, widescreen = true, map_player_faces = true},
   frames = 60 * 60 * 20, seconds = 240, run = function()
    test.reset()
    shared_steps({"mp3/castle", "mp3/setup", "mp3/characters", "mp3/settings_ok", "mp3/chilly/opening", "mp3/chilly/turn1"})
    t.check(state_of("widescreen").main_changed, "widescreen didn't load")
    local shown = mem.u32(SHOWN_DIR)
    open_map()
    check_map(shown, "Chilly Waters' map in widescreen")
  end},
}

return M
