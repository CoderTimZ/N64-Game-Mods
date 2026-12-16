-- Original and PartyPlanner64 boards use the current background for the 640x480 zoomed-out map.
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local ROM = "mp3_seasonal_woodland"
local MAP_VIEW = 0x800D7F5C  -- The zoomed-out map (func_800D7F5C)
local SHOWN_DIR = 0x80105990 -- The background shown: its directory in the HVQ file system
-- CRCs of all 640x480 pixels from the previous on-demand implementation (Lua for the seasons).
local MAP_CRC = {[3] = 2609928136, [35] = 2700489426, [36] = 3636752299}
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
  local ready = maps() and maps().built and maps().workspace ~= 0 and maps().buffer_dir == mem.u32(SHOWN_DIR)
  test.on_exec(MAP_VIEW, function() opened = test.frame() end)
  h.steps("Z")
  t.wait_until(function() return opened end, "the map to open", 120)
  t.wait_until(function() return not maps() or not maps().preparing end, "the map to finish loading", 600)
  local elapsed = test.frame() - opened
  t.note("Map opened at frame ", opened, ", prepared in ", elapsed, " frames")
  if ready then t.check(elapsed <= 4, "the prepared map was slow to open") end
  t.wait(60)
end

local function prebuilt()
  local s = maps()
  t.check(s.built and not s.preparing, "the map wasn't ready before Z")
  t.eq(s.buffer, 0, "the map is still active before Z")
  t.eq(s.buffer_dir, mem.u32(SHOWN_DIR), "the prepared map's background")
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
  if MAP_CRC[background] then
    t.eq(hash.crc32(mem.bytes(s.buffer, 640 * 480 * 2)), MAP_CRC[background], "map pixels")
  end
  t.eq(s.buffer_dir, background, "the made map's background")
  t.check(s.built_x ~= math.mininteger, "the map wasn't drawn")
  t.screenshot(label)
  h.steps("B w60")
  t.eq(maps().buffer, 0, "the map's buffer after it closed")
end

M.tests = {
  -- The game decodes every tile before Z and reuses the finished map on the second opening.
  {name = "sharper_custom_board_maps.map", config = {sharper_custom_board_maps = true}, rom = ROM,
   state = "mp3/sharper_custom_board_maps/sw_turn1", seconds = 20, run = function()
    local shown = mem.u32(SHOWN_DIR)
    local decoded = 0
    test.on_exec(0x800E6CF8, function()
      if maps().preparing and gpr.a1 == maps().buffer then decoded = decoded + 1 end
    end)
    t.note("The board shows background ", shown)
    t.check(shown == 35 or shown == 36 or shown == 37, "the board shows background " .. shown .. ", not a season's")
    open_map(prebuilt)
    check_map(shown, "Seasonal Woodland's map (background " .. shown .. ")")
    press_z()
    check_map(shown, "Seasonal Woodland's map reopened")
    t.eq(decoded, 18 * 18, "native type 3 tile decodes")
  end},

  -- The board owns the allocation until the round ends.
  {name = "sharper_custom_board_maps.close", config = {sharper_custom_board_maps = true}, rom = ROM,
   state = "mp3/sharper_custom_board_maps/sw_turn1", seconds = 45, frames = 9000, run = function()
    h.all_cpu()
    h.force_roll(1)
    t.wait_until(function() return maps().built end, "the prepared map", 400)
    local buffer = maps().board_buffer
    t.check(buffer and buffer ~= 0, "no map allocation")
    local freed = false
    test.on_exec(h.game.TEMP_FREE, function() if gpr.a0 == buffer then freed = true end end)
    t.wait_until(function() return freed end, "freeing the map when leaving the board", 8000)
    t.check(not maps().board_buffer and not maps().built, "map outlived its board")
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
    open_map(prebuilt)
    check_map(shown, "Chilly Waters' map")
    local stamp = maps().buffer_stamp
    press_z()
    t.eq(maps().buffer_stamp, stamp, "the same background was decoded again")
    check_map(shown, "Chilly Waters' map reopened")
  end},

  -- Request the map from a game process while the decoder is still working.
  {name = "sharper_custom_board_maps.early", config = {sharper_custom_board_maps = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    local feature = require "sharper_custom_board_maps"
    t.wait_until(function() return maps().next_tile > 20 end, "background decoding", 180)
    local stamp = maps().buffer_stamp
    t.once(0x800F24B4, function() -- A player process returning from HuPrcVSleep
      t.check(maps().prefetch, "map already finished before the early request")
      feature.map_opened()
    end)
    t.wait_until(function() return maps().built and maps().buffer ~= 0 end, "the early map", 600)
    t.eq(maps().buffer_stamp, stamp, "the early request restarted decoding")
  end},

  -- No chance to prepare the map, as when loading an old state with the camera already stationary.
  {name = "sharper_custom_board_maps.cold", config = {sharper_custom_board_maps = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    local dir = 0x80102700
    local map = mem.u32(dir)
    mem.set_u32(dir, 0)
    open_map(function()
      t.check(not maps().built and not maps().preparing, "map was prepared")
      mem.set_u32(dir, map)
    end)
    check_map(3, "Chilly Waters' map on demand")
  end},

  -- Widescreen moves the main heap when the game boots.
  {name = "sharper_custom_board_maps.widescreen",
   config = {sharper_custom_board_maps = true, widescreen = true, map_player_faces = true},
   frames = 60 * 60 * 20, seconds = 240, run = function()
    test.reset()
    shared_steps({"mp3/castle", "mp3/setup", "mp3/characters", "mp3/settings_ok", "mp3/chilly/opening", "mp3/chilly/turn1"})
    t.check(state_of("widescreen").main_changed, "widescreen didn't load")
    local shown = mem.u32(SHOWN_DIR)
    open_map(prebuilt)
    check_map(shown, "Chilly Waters' map in widescreen")
  end},
}

return M
