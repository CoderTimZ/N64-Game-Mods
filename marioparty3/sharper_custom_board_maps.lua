-- sharper_custom_board_maps: sharper zoomed-out maps for custom boards made with PartyPlanner64 (Mario Party 3, US): the
-- map (Z on a turn) is the board's background shrunk to 640x480 (from 1152x864 for most boards, averaging the area
-- each pixel covers) instead of PartyPlanner64's 320x240 copy, drawn in the same place: 2 texels for each of the
-- 320x240 pixels. It's made from the background the board uses this turn, so boards whose background changes (like
-- Seasonal Woodland's seasons, PartyPlanner64's "additional backgrounds") get a matching map. It looks sharper when the
-- emulator renders above the N64's resolution.
--
-- The original boards' maps are drawn by hand (their routes and arrows over a darkened background), so they're kept.
-- A custom board is told apart by its background's tiles: PartyPlanner64 writes them compressed with the game's type
-- 3 (sliding window) compression, while the original boards' are HVQ.
--
-- How the game draws a board: the board code (overlay 128) shows a background from the HVQ file system, a directory
-- of 64x48 tiles (an info file: tile width, height, columns, rows; an HVQ-MPS file; then the tiles, from the bottom
-- row up), keeping the ones on the screen in a cache and drawing each one with func_800E76EC(gfx, texture, x, y) (two
-- texture rectangles: rows 0 to 31 and 32 to 47). The board's setup, func_800F89D0(background, board definition, map),
-- names the background's directory and the map's. The zoomed-out map (func_800D7F5C) switches the background shown
-- to the map's directory, drawn the same way (its 5 x 5 tiles 1:1), and back when it's closed.
--
-- The background's tiles are read (copied from the ROM by the game, a chunk at a time) each time the map is opened,
-- so the game does the same whether the map was made before or not; each tile is decompressed as it's copied, into
-- the host's cache (outside the state: never saved or rolled back), and the map is made from them once they're all
-- there (image.shrink) and kept in the cache too, which is only ever what the ROM makes.
local game = require "marioparty3"

local M = {}

local s16, s32 = game.s16, game.s32
local unpack, byte = string.unpack, string.byte

local TILE_W, TILE_H = 64, 48
local TILE_BYTES = TILE_W * TILE_H * 2
local MAP_W, MAP_H = 320, 240 -- Where the game draws the map
local MAP_SCALE = 2           -- The map is made twice that size (640x480)

-- Overlay 128 (the board code), recognized by its call to the HVQ decoder (jal func_800698E8) and its setup's start
local DECODE_CALL, SETUP = 0x800E6E58, 0x800F89D0
local DECODE_CALL_WORD, SETUP_WORD = 0x0C01A63A, 0x27BDFFE0
-- The HVQ file system's ROM offset: a lui/addiu pair in overlay 128 (where PartyPlanner64 changes it too)
local HVQ_FS_HI, HVQ_FS_LO = 0x800D6B70 + 0x1304A, 0x800D6B70 + 0x13052
-- The draw call in the tile loop (func_800E76EC: a0 = the display list pointer's address, a2 = x; y << 16 is in a3,
-- shifted in the delay slot), s0 = the tile's cache entry (its ROM offset at 16), and the instruction after the call
local DRAW_CALL, AFTER_DRAW = 0x800E8B80, 0x800E8B88
-- The zoomed-out map (func_800D7F5C): it shows the map's directory (MAP_DIR) instead of the board's background (the
-- one shown, SHOWN_DIR), and the background again when it's closed
local MAP_VIEW, MAP_DIR, SHOWN_DIR = 0x800D7F5C, 0x80102700, 0x80105990

local MALLOC, FREE = game.TEMP_ALLOC, game.TEMP_FREE -- HuMemMemoryAllocTemp, HuMemMemoryFreeTemp
local DMA = game.COPY_ROM                           -- (ROM, address, size), returns once it's copied
local BUFFER = 0x10000                              -- The ROM is copied through a buffer this big

local MAGIC = 0x4D50334D -- "MP3M"
local MARKER = 16        -- Before the tiles (keeping them 16-byte aligned)

-- After the tiles: the viewport, the projection and modelview matrices, the vertices (8 for each tile), and the
-- display list (its commands: the setup, 17 for each tile, the restoring and the end)
local VIEWPORT, PROJECTION, MODELVIEW, VERTICES = 0, 16, 80, 144
local SETUP_COMMANDS, TILE_COMMANDS, END_COMMANDS = 12, 17, 6

local function overlay128() return mem.u32(DECODE_CALL) == DECODE_CALL_WORD and mem.u32(SETUP) == SETUP_WORD end

-- A 32-bit word at any address (the ROM's bytes copied to the buffer may be at an odd one)
local function u32_at(a) return (unpack(">I4", mem.bytes(a, 4))) end

-- A shrunk background: its size in 64x48 tiles and in pixels (columns 0 for a background that isn't a custom board's)
local function map_size(columns, rows)
  local width, height = math.min(columns * TILE_W, MAP_W * MAP_SCALE), math.min(rows * TILE_H, MAP_H * MAP_SCALE)
  return {columns = (width + TILE_W - 1) // TILE_W, rows = (height + TILE_H - 1) // TILE_H, width = width,
          height = height}
end

local S = state {
  ready = false,              -- The map's directory is known (prepared_map_dir)
  prepared_map_dir = 0,
  background_dir = 0, map_dir = 0,
  map_tiles = {0, 0},         -- The map's tiles' ROM range
  map_columns = 0, map_rows = 0,
  map_tile_indices = {},      -- ROM offset -> the map's tile
  maps = {}, -- The backgrounds seen, by directory (columns 0 for one that isn't a custom board's)
  -- While the directories and tiles are read (see prepare()): whether the map is made too (build), the buffer the
  -- ROM is copied to, the file system's ROM offset, the directory being read, and the next of its tiles
  preparing = false, build = false,
  rom_buffer = 0,
  fs = 0,
  reading = nil,
  next_tile = 0,
  -- The map's tiles and display list in the N64's memory, while the map is shown (after a marker)
  buffer = 0,
  buffer_stamp = 0,
  buffer_dir = 0,             -- The background they're from
  built = false,              -- Whether its tiles are all made
  map_drawn = false,          -- Whether a map tile was drawn since (so a board tile is the map closing)
  built_x = math.mininteger, built_y = math.mininteger, -- The map's position the display list is for
  display_list = 0,
}

-- --- Reading the backgrounds ---

-- Copies `size` bytes of the ROM from `rom` (rounded down to 2) to the buffer (see rom_at()), then handler(...)
local function copy_rom(s, rom, size, handler, ...)
  local aligned = rom & ~1
  -- (at least 2: a size from tiles out of order can be below that)
  start_call(DMA, {aligned, s.rom_buffer, math.max(2, math.min(size + (rom - aligned), BUFFER))}, handler, ...)
end

-- Where copy_rom() put the ROM's bytes from `rom`
local function rom_at(s, rom) return s.rom_buffer + (rom & 1) end

-- The directory's files (from 0: the info, the HVQ-MPS, the tiles, and its end)
local function tile(r, i) return r.files[3 + i] end
local function tile_end(r, i) return r.files[4 + i] end

-- Done reading: the buffer is freed, and the game goes on
local function finish(s)
  s.reading = nil
  s.next_tile = 0
  call_game(FREE, {s.rom_buffer})
  s.rom_buffer = 0
  s.preparing, s.build = false, false
end

-- A directory of the file system (at `fs` in the ROM): where the file system's table says it is, its own table of
-- files, then its first file (the info: its columns and rows of tiles)
local function read_directory(s, index, background)
  copy_rom(s, s.fs, 4 + 4 * (index + 2), M.table_copied, index, background)
end

-- Reads the file system's table, the map's directory, then (for a background not seen yet, or to make the map) the
-- background's directory and, for a custom board, its tiles (making the map from them, with `build`), through a
-- buffer the ROM is copied to. Started from a hook at the start of a function (the board's setup, the map's), which
-- goes on once they're read. Each copy waits for the game (about 20 frames in all to make a map), so each step is a
-- game call's handler.
local function prepare(build)
  S.preparing, S.build = true, build
  S.fs = ((mem.u16(HVQ_FS_HI) << 16) + s16(mem.u16(HVQ_FS_LO))) & 0xFFFFFFFF
  S.rom_buffer = call_game(MALLOC, {BUFFER})
  if S.rom_buffer == 0 then
    S.preparing, S.build = false, false
    return
  end
  -- (the map's directory again only if it changed: a custom board's map is made each time it's opened)
  if build and S.ready and S.prepared_map_dir == S.map_dir then return read_directory(S, S.background_dir, true) end
  read_directory(S, S.map_dir, false)
end

function M.table_copied(_, index, background)
  S.reading = {rom = (S.fs + u32_at(rom_at(S, S.fs) + 4 + 4 * index)) & 0xFFFFFFFF, files = {}, columns = 0, rows = 0}
  copy_rom(S, S.reading.rom, 0x800, M.directory_copied, background)
end

function M.directory_copied(_, background)
  local r = S.reading
  local d = rom_at(S, r.rom)
  local count = math.min(u32_at(d), 0x1F0)
  for i = 0, count - 1 do r.files[i + 1] = (r.rom + u32_at(d + 4 + 4 * i)) & 0xFFFFFFFF end
  if #r.files < 3 then return finish(S) end -- (not a background's)
  copy_rom(S, r.files[1], 16, M.info_copied, background)
end

-- The map's directory, then the background's if it isn't known yet or the map is made
function M.info_copied(_, background)
  local r = S.reading
  local info = rom_at(S, r.files[1])
  r.columns, r.rows = u32_at(info + 8), u32_at(info + 12)
  -- (not a background's; with no tiles either)
  if #r.files < 3 + r.columns * r.rows or r.columns * r.rows == 0 then return finish(S) end
  if background then return copy_rom(S, tile(r, 0), 4, M.first_tile_copied) end

  S.map_columns, S.map_rows = r.columns, r.rows
  S.map_tile_indices = {}
  for i = 0, S.map_columns * S.map_rows - 1 do S.map_tile_indices[tile(r, i)] = i end
  S.map_tiles = {tile(r, 0), tile_end(r, S.map_columns * S.map_rows - 1)}
  S.prepared_map_dir = S.map_dir
  S.ready = true
  local known = S.maps[S.background_dir]
  if known and (not S.build or known.columns == 0) then return finish(S) end
  read_directory(S, S.background_dir, true)
end

-- A stock board needs no per-tile callback. Even a custom board only
-- replaces tiles while it owns a map buffer.
local function tile_hook()
  if S.buffer ~= 0 and not S.tile_hook then
    S.tile_hook = on_exec(DRAW_CALL, M.tile_drawn)
  elseif S.buffer == 0 and S.tile_hook then
    remove_hook(S.tile_hook)
    S.tile_hook = nil
  end
end

function M.on_state_loaded() tile_hook() end

-- Puts the map's tiles' room in the N64's memory (zeros), with room for the display list after them
local function release(s)
  local start = s.buffer - MARKER
  local valid = M.buffer_valid(s)
  s.buffer = 0
  tile_hook()
  if not valid then return end
  mem.set_u32(start, 0)
  call_game(FREE, {start})
end

local function display_list_size(map)
  return VERTICES + map.columns * map.rows * 8 * 16 +
         (SETUP_COMMANDS + map.columns * map.rows * TILE_COMMANDS + END_COMMANDS) * 8
end

local function allocate(s, map)
  if s.buffer ~= 0 then release(s) end
  local tiles = map.columns * map.rows * TILE_BYTES
  local b = call_game(MALLOC, {MARKER + tiles + display_list_size(map)})
  if b == 0 then return false end
  s.buffer_stamp = s.buffer_stamp + 1
  mem.set_u32(b, MAGIC)
  mem.set_u32(b + 4, s.buffer_stamp)
  s.buffer = b + MARKER
  tile_hook()
  s.buffer_dir = s.background_dir
  s.display_list = s.buffer + tiles
  s.built, s.map_drawn = false, false
  s.built_x, s.built_y = math.mininteger, math.mininteger
  return true
end

function M.buffer_valid(s)
  local start = s.buffer - MARKER
  return mem.valid(start) and mem.u32(start) == MAGIC and mem.u32(start + 4) == s.buffer_stamp
end

-- The background's tiles from next_tile, a chunk (as many as fit in the buffer) at a time
local function copy_tiles(s)
  local r = s.reading
  local count = r.columns * r.rows
  local start = tile(r, s.next_tile) & ~1
  local last = s.next_tile
  while last + 1 < count and tile_end(r, last + 1) - start <= BUFFER do last = last + 1 end
  local finish_at = math.min(tile_end(r, last), start + BUFFER)
  copy_rom(s, start, finish_at - start, M.tiles_copied, start, last, finish_at)
end

function M.first_tile_copied()
  local r = S.reading
  if u32_at(rom_at(S, tile(r, 0))) ~= 3 then -- HVQ: an original board
    S.maps[S.background_dir] = {columns = 0, rows = 0, width = 0, height = 0}
    return finish(S)
  end
  local map = S.maps[S.background_dir]
  if not map or map.columns == 0 then
    map = map_size(r.columns, r.rows)
    S.maps[S.background_dir] = map
  end
  if not S.build or not allocate(S, map) then return finish(S) end
  S.next_tile = 0
  copy_tiles(S)
end

-- --- Making the map ---

-- A type 3 file (u32 3, u32 size, then the data compressed with the sliding window method): its bytes (from 1), and
-- its size (bytes past what the data made are 0)
local function decompress(file)
  local length = #file
  if length < 8 then return {}, 0 end
  local size = unpack(">I4", file, 5)
  local output, n = {}, 0
  local s = 9
  local command, bits = 0, 0
  while n < size and s <= length do
    if bits == 0 then
      if s + 3 > length then break end
      command = unpack(">I4", file, s)
      s = s + 4
      bits = 32
    end
    if command & 0x80000000 ~= 0 then
      if s > length then break end
      n = n + 1
      output[n] = byte(file, s)
      s = s + 1
    else
      if s + 1 > length then break end
      local b1, b2 = byte(file, s, s + 1)
      s = s + 2
      local offset = ((b1 & 0xF) << 8 | b2) + 1
      local count = b1 >> 4
      if count == 0 then
        if s > length then break end
        count = byte(file, s) + 0x12
        s = s + 1
      else
        count = count + 2
      end
      for _ = 1, count do
        n = n + 1
        output[n] = offset < n and output[n - offset] or 0
      end
    end
    command = (command << 1) & 0xFFFFFFFF
    bits = bits - 1
  end
  return output, size
end

-- The cache's keys: a background's map (by the file system's and its directory's ROM offsets), and a decompressed
-- tile (by its ROM offset)
local function map_key(s) return string.format("mp3map:%X:%X", s.fs, s.reading.rom) end
local function tile_key(rom) return string.format("mp3map:tile:%X", rom) end

-- A tile's pixels (64x48 RGBA5551, big-endian) from its file: the decompressed bytes, and 0x0001 for pixels past
-- the file's size
local function tile_pixels(file)
  local bytes, size = decompress(file)
  local whole = math.min(size // 2, TILE_W * TILE_H)
  local parts = {}
  for i = 1, whole * 2, 4096 do
    local j = math.min(i + 4095, whole * 2)
    for k = i, j do if bytes[k] == nil then bytes[k] = 0 end end
    parts[#parts + 1] = string.char(table.unpack(bytes, i, j))
  end
  parts[#parts + 1] = string.rep("\0\1", TILE_W * TILE_H - whole)
  return table.concat(parts)
end

-- The pixels (RGBA5551) with their alpha bit set: image.shrink averages it, and a few of a
-- PartyPlanner64 background's pixels have it clear (64 bits at a time: 4 pixels)
local OPAQUE_FORMAT = ">" .. string.rep("i8", 64)
local function opaque(pixels)
  local parts = {}
  local whole = #pixels // 512 * 512
  for i = 1, whole, 512 do
    local v = {unpack(OPAQUE_FORMAT, pixels, i)}
    for k = 1, 64 do v[k] = v[k] | 0x0001000100010001 end
    parts[#parts + 1] = string.pack(OPAQUE_FORMAT, table.unpack(v, 1, 64))
  end
  for i = whole + 1, #pixels - 1, 2 do parts[#parts + 1] = string.pack(">I2", unpack(">I2", pixels, i) | 1) end
  return table.concat(parts)
end

-- The map's tiles (64x48 RGBA5551, big-endian, from the top left, row by row; 0 past its size), from the
-- background's decompressed tiles in the cache (nil if one isn't there: a save state from another run of the
-- emulator was loaded while they were read): the background, row by row, shrunk to the map's size (each new pixel
-- the average of the area it covers, with the pixels at its edges weighted by how much of them it covers), opaque
local function make_map(s, map)
  local r = s.reading
  local tiles = {}
  for t = 0, r.columns * r.rows - 1 do
    tiles[t] = cache.get(tile_key(tile(r, t)))
    if tiles[t] == nil then return nil end
  end
  local rows, n = {}, 0
  for row = 0, r.rows - 1 do -- (from the top: the directory's tiles go from the bottom row up)
    local first = (r.rows - 1 - row) * r.columns
    for y = 0, TILE_H - 1 do
      local o = y * TILE_W * 2
      for column = 0, r.columns - 1 do
        n = n + 1
        rows[n] = string.sub(tiles[first + column], o + 1, o + TILE_W * 2)
      end
    end
  end
  local width, height = r.columns * TILE_W, r.rows * TILE_H
  local shrunk = opaque(image.shrink(table.concat(rows), width, height, map.width, map.height))
  local out, zeros = {}, string.rep("\0", TILE_W * 2)
  n = 0
  for row = 0, map.rows - 1 do
    for column = 0, map.columns - 1 do
      local x = column * TILE_W
      local w = math.min(TILE_W, map.width - x)
      for y = row * TILE_H, row * TILE_H + TILE_H - 1 do
        n = n + 1
        if y < map.height then
          local o = (y * map.width + x) * 2
          out[n] = string.sub(shrunk, o + 1, o + w * 2) .. string.rep("\0", (TILE_W - w) * 2)
        else
          out[n] = zeros
        end
      end
    end
  end
  return table.concat(out)
end

-- Tiles next_tile to last are in the buffer (the ROM's bytes from start to end): decompressed into the cache (unless
-- the map is there already), then the next chunk. Once they're all read, the map is made (or taken from the cache)
-- and put in the buffer. If the map was closed since (or a save state without the buffer was loaded), it's no longer
-- made.
function M.tiles_copied(_, start, last, finish_at)
  local r = S.reading
  if S.buffer == 0 or not M.buffer_valid(S) then return finish(S) end
  local count = r.columns * r.rows
  local key = map_key(S)
  if cache.get(key) == nil then
    local data = rom_at(S, start)
    for t = S.next_tile, last do
      local from, to = tile(r, t), math.min(tile_end(r, t), finish_at)
      cache.set(tile_key(from), tile_pixels(to > from and mem.bytes(data + (from - start), to - from) or ""))
    end
  end
  S.next_tile = last + 1
  if S.next_tile < count then return copy_tiles(S) end

  local map = S.maps[S.background_dir]
  local tiles = cache.get(key)
  if tiles == nil then
    tiles = make_map(S, map)
    if tiles == nil then return finish(S) end
    cache.set(key, tiles)
    for t = 0, count - 1 do cache.set(tile_key(tile(r, t)), nil) end
    log.info(string.format("Mario Party 3: made the zoomed-out map of background %d (%dx%d)", S.background_dir,
                           map.width, map.height))
  end
  mem.write_bytes(S.buffer, tiles)
  S.built = true
  finish(S)
end

-- --- Drawing the map ---

-- Where the display list's commands start
local function commands(s, map) return s.display_list + VERTICES + map.columns * map.rows * 8 * 16 end

-- A number cut towards zero
local function trunc(v) return v >= 0 and math.floor(v) or math.ceil(v) end

-- The display list drawing the map's tiles over the 320x240 the game's map covers, at (x, y), as textured
-- triangles: unlike texture rectangles, which some emulators draw at the N64's resolution (like Parallel's "native
-- resolution TEX_RECT"), they're drawn at the emulator's. Positions are in 1/4 pixels (VTX), mapped to the screen
-- by an orthographic projection and a viewport covering 0 to 1024 pixels (wider than any screen, which clips them).
-- Each tile's two parts (rows 0 to 31 and 32 to 47, as the game loads them: a tile doesn't fit in the texture
-- memory) are loaded and drawn in turn, filtered bilinearly and clamped at their edges. The game sets its own
-- viewport, projection and modes after the background, so only the background pass's texture modes are restored at
-- the end.
local function build_display_list(s, map, x, y)
  s.built_x, s.built_y = x, y
  local data = {}  -- The viewport, matrices and vertices (from display_list), then the commands
  local cmds = {}
  local function command(w0, w1) cmds[#cmds + 1] = string.pack(">I4I4", w0 & 0xFFFFFFFF, w1 & 0xFFFFFFFF) end
  local function halves(...)
    local t = {...}
    for i, v in ipairs(t) do t[i] = v & 0xFFFF end
    data[#data + 1] = string.pack(">" .. string.rep("I2", #t), table.unpack(t))
  end
  local function physical(a) return a & 0x1FFFFFFF end

  -- The viewport: scale and translation (x, y, z, 0) in 1/4 pixels, 512 pixels: x and y from 0 to 1024
  halves(2048, 2048, 511, 0, 2048, 2048, 511, 0)
  -- A 4x4 matrix in 16.16 fixed point (integer parts, then fractions), row by row, for row vectors (in 1/65536)
  local function matrix(values)
    local integers, fractions = {}, {}
    for i, v in ipairs(values) do integers[i], fractions[i] = v // 0x10000, v & 0xFFFF end
    halves(table.unpack(integers))
    halves(table.unpack(fractions))
  end
  -- x (1/4 pixels) to x / 2048 - 1, y to 1 - y / 2048: the viewport makes those x / 4 and y / 4 pixels
  matrix({32, 0, 0, 0,  0, -32, 0, 0,  0, 0, 65536, 0,  -65536, 65536, 0, 65536})
  matrix({65536, 0, 0, 0,  0, 65536, 0, 0,  0, 0, 65536, 0,  0, 0, 0, 65536})

  command(0xE7000000, 0)                                       -- gDPPipeSync
  command(0xDC080008, physical(s.display_list + VIEWPORT))     -- gSPViewport
  command(0xDA380007, physical(s.display_list + PROJECTION))   -- gSPMatrix (projection, load)
  command(0xDA380003, physical(s.display_list + MODELVIEW))    -- gSPMatrix (modelview, load)
  command(0xD9000000, 0)                                       -- gSPLoadGeometryMode(0): no z-buffer, culling, lighting
  command(0xD7000002, 0xFFFFFFFF)                              -- gSPTexture (on, scale 1)
  command(0xE3000A01, 0)                                       -- gDPSetCycleType(G_CYC_1CYCLE)
  command(0xE3001201, 0x2000)                                  -- gDPSetTextureFilter(G_TF_BILERP)
  command(0xE3000C00, 0x80000)                                 -- gDPSetTexturePersp(G_TP_PERSP): the RSP's
                                                               -- texture coordinates are always perspective's
  command(0xFCFFFFFF, 0xFFFCF279)                              -- gDPSetCombineMode(G_CC_DECALRGBA)
  command(0xE200001C, 0x00552248)                              -- The background's render mode
  command(0xE7000000, 0)                                       -- gDPPipeSync

  local scale_x, scale_y = MAP_W / map.width, MAP_H / map.height
  local vertex = s.display_list + VERTICES
  for row = 0, map.rows - 1 do
    for column = 0, map.columns - 1 do
      local texture = s.buffer + (row * map.columns + column) * TILE_BYTES
      local first = vertex
      -- Its 8 vertices: the corners of its two parts, with their texture coordinates (10.5 fixed point, half a
      -- texel in, for the bilinear filter's texel centers)
      for part = 0, 1 do
        local top, height = part * 32, part == 1 and 16 or 32
        local x0 = trunc((x + column * TILE_W * scale_x) * 4 + 0.5)
        local x1 = trunc((x + (column + 1) * TILE_W * scale_x) * 4 + 0.5)
        local y0 = trunc((y + (row * TILE_H + top) * scale_y) * 4 + 0.5)
        local y1 = trunc((y + (row * TILE_H + top + height) * scale_y) * 4 + 0.5)
        for corner = 0, 3 do
          local right, below = corner == 1 or corner == 2, corner >= 2
          halves(right and x1 or x0, below and y1 or y0, 0, 0, (right and TILE_W or 0) * 32 - 16,
                 (below and height or 0) * 32 - 16, 0xFFFF, 0xFFFF)
          vertex = vertex + 16
        end
      end
      command(0x01008010, physical(first))                     -- gSPVertex(first, 8, 0)
      for part = 0, 1 do
        local top, height = part * 32, part == 1 and 16 or 32
        local clamp = 0x00080200                               -- Clamped (no mirroring or masks) in s and t
        command(0xFD100000, physical(texture + top * TILE_W * 2))                     -- gDPSetTextureImage (RGBA16)
        command(0xF5100000, 0x07000000 | clamp)                                      -- gDPSetTile (load)
        command(0xE6000000, 0)                                                       -- gDPLoadSync
        command(0xF3000000, 0x07000000 | (TILE_W * height - 1) << 12 | 0x080)       -- gDPLoadBlock
        command(0xE7000000, 0)                                                       -- gDPPipeSync
        command(0xF5102000, clamp)                                                   -- gDPSetTile (render)
        command(0xF2000000, 63 << 14 | (height - 1) << 2)                            -- gDPSetTileSize (0..63, 0..h-1)
        local v = part * 4 * 2                                                       -- Vertex indices (times 2)
        command(0x06000000 | v << 16 | (v + 2) << 8 | (v + 4), (v << 16) | (v + 4) << 8 | (v + 6)) -- gSP2Triangles
      end
    end
  end

  -- The background pass's modes again (for the game's tiles drawn after this)
  command(0xE7000000, 0)                                       -- gDPPipeSync
  command(0xE3001201, 0x3000)                                  -- Its texture filter
  command(0xE3000C00, 0)                                       -- Its texture perspective (off)
  command(0xD9FFFFFF, 0x00220401)                              -- Its geometry mode
  command(0xE7000000, 0)                                       -- gDPPipeSync
  command(0xDF000000, 0)                                       -- gSPEndDisplayList
  mem.write_bytes(s.display_list, table.concat(data) .. table.concat(cmds))
end

-- --- Hooks ---

-- The board's setup (overlay 128): note the background and map, and whether the background is a custom board's
function M.board_set_up()
  if not overlay128() then return end
  local background, map = gpr.a0, gpr.a2
  if background > 0xFF or map > 0xFF or S.preparing then return end
  S.background_dir, S.map_dir = background, map
  prepare(false)
end

-- Opening the map: the background it's for is the one shown (the setup's, or another a board's code chose since).
-- This also covers a save state loaded since the setup. A custom board's map is made here (about 20 frames).
function M.map_opened()
  if not overlay128() or S.preparing then return end
  local background, map = mem.u32(SHOWN_DIR), mem.u32(MAP_DIR)
  if background > 0xFF or map > 0xFF then return end
  local known = S.maps[background]
  if S.ready and S.prepared_map_dir == map and known and known.columns == 0 then
    S.background_dir = background
    return
  end
  S.background_dir, S.map_dir = background, map
  prepare(true)
end

-- Drawing the map's tiles: our map instead (once, at its top left tile), or the game's until ours is ready
function M.tile_drawn()
  if not overlay128() or not S.ready then return end
  local entry = gpr.s0
  if not mem.valid(entry) then return end
  local rom = mem.u32(entry + 16)
  local map_tile = rom >= S.map_tiles[1] and rom < S.map_tiles[2]
  if not map_tile then
    if S.buffer ~= 0 and S.map_drawn then release(S) end -- Back to the board
    return
  end
  local map = S.maps[S.background_dir]
  if not map or map.columns == 0 then return end -- Not a custom board's: the game's map
  if S.buffer ~= 0 and not M.buffer_valid(S) then S.buffer = 0; tile_hook() end -- (a save state without it was loaded)
  if S.buffer == 0 or S.buffer_dir ~= S.background_dir then return end
  S.map_drawn = true
  if not S.built then return end -- The game's tile, until ours is made
  -- Which map tile this is (the directory's tiles go from the bottom row up), and so where the map is
  local index = S.map_tile_indices[rom] or 0
  local column, row = index % S.map_columns, S.map_rows - 1 - index // S.map_columns
  local x, y = s16(gpr.a2) - column * TILE_W, s32(gpr.a3) // 0x10000 - row * TILE_H
  if column == 0 and row == 0 then
    if x ~= S.built_x or y ~= S.built_y then build_display_list(S, map, x, y) end
    local gfx = gpr.a0
    local p = mem.u32(gfx)
    mem.set_u32(p, 0xDE000000)                -- gSPDisplayList
    mem.set_u32(p + 4, commands(S, map))
    mem.set_u32(gfx, p + 8)
  end
  emu.jump(AFTER_DRAW)
end

-- For tests: makes the map from another background (as the board's setup does), from a safe point in the game's
-- code (an exec hook)
function M.use_background(background, map)
  if not overlay128() or S.preparing then return end
  S.background_dir, S.map_dir = background, map
  prepare(true)
end

function M.setup()
  on_exec(SETUP, M.board_set_up)
  on_exec(MAP_VIEW, M.map_opened)
end

return M
