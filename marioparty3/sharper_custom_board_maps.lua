-- sharper_custom_board_maps: sharper zoomed-out maps for original and PartyPlanner64 boards (Mario Party 3, US). The
-- map (Z on a turn) is the board's background shrunk to 640x480 (from 1152x864 for most boards, averaging the area
-- each pixel covers) instead of the 320x240 map, drawn in the same place: 2 texels for each of the
-- 320x240 pixels. It's made from the background the board uses this turn, so boards whose background changes (like
-- Seasonal Woodland's seasons, PartyPlanner64's "additional backgrounds") get a matching map. It looks sharper when the
-- emulator renders above the N64's resolution.
--
-- The game's background thread decodes both PartyPlanner64's type 3 (sliding window) tiles and the original
-- boards' HVQ tiles. Let it make the map whenever there are no visible tiles queued.
--
-- How the game draws a board: the board code (overlay 128) shows a background from the HVQ file system, a directory
-- of 64x48 tiles (an info file: tile width, height, columns, rows; an HVQ-MPS file; then the tiles, from the bottom
-- row up), keeping the ones on the screen in a cache and drawing each one with func_800E76EC(gfx, texture, x, y) (two
-- texture rectangles: rows 0 to 31 and 32 to 47). The board's setup, func_800F89D0(background, board definition, map),
-- names the background's directory and the map's. The zoomed-out map (func_800D7F5C) switches the background shown
-- to the map's directory, drawn the same way (its 5 x 5 tiles 1:1), and back when it's closed.
--
-- The game copies chunks of tiles from ROM. The host cache holds the decoded pixels for image.shrink, but is
-- outside save states and rollback, so only a finished map still in N64 memory lets us skip game calls.
local game = require "marioparty3"

local M = {}

local s16, s32 = game.s16, game.s32
local unpack = string.unpack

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
-- The background decoder's osRecvMesg, its input queue and its OSThread priority.
local RECEIVE, QUEUE, PRIORITY = 0x800E6E20, 0x80104880, 0x80103EC4
local SET_PRIORITY, VSLEEP = 0x8007CA10, 0x8004F074
local DRAW_BACKGROUND, CLOSE_BACKGROUND, TEMP_RESET = 0x800E86CC, 0x800E66E0, 0x8003592C

local HVQS, DECODE = 0x48565153, 0x800698E8 -- "HVQS", hvqMpsDecode1(data, pixels, stride, work)
local SLIDE = 0x800E6CF8 -- PartyPlanner64 type 3: (size word followed by compressed bytes, pixels, output size)
local MALLOC, FREE = game.TEMP_ALLOC, game.TEMP_FREE
local DMA = game.COPY_ROM                           -- (ROM, address, size), returns once it's copied
local BUFFER = 0x10000                              -- The ROM is copied through a buffer this big
local PERM_HEAP, TEMP_HEAP = 0x800B1A10, 0x800B1A20
local STOCK_HEAP, EXPANSION = 0x80140000, 0x80400000

local MAGIC = 0x4D50334D -- "MP3M"
local MARKER = 16        -- Before the tiles (keeping them 16-byte aligned)

-- After the tiles: the viewport, the projection and modelview matrices, the vertices (8 for each tile), and the
-- display list (its commands: the setup, 17 for each tile, the restoring and the end)
local VIEWPORT, PROJECTION, MODELVIEW, VERTICES = 0, 16, 80, 144
local SETUP_COMMANDS, TILE_COMMANDS, END_COMMANDS = 12, 17, 6

local function overlay128() return mem.u32(DECODE_CALL) == DECODE_CALL_WORD and mem.u32(SETUP) == SETUP_WORD end

-- A 32-bit word at any address (the ROM's bytes copied to the buffer may be at an odd one)
local function u32_at(a) return (unpack(">I4", mem.bytes(a, 4))) end

-- A shrunk background: its size in 64x48 tiles and in pixels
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
  maps = {}, -- The backgrounds seen, by directory
  preparing = false,
  prefetch = false,           -- Using the background decoder between its own tiles
  workspace = 0,              -- Room for the ROM buffer and map, or 0 for per-opening allocations
  board_buffer = nil,         -- PartyPlanner64's allocation for this board scene (0 if unavailable)
  rom_buffer = 0,
  fs = 0,
  reading = nil,
  next_tile = 0,
  -- The map's tiles and display list in the N64's memory, while preparing or showing the map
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
  if s.prefetch then
    s.prefetch = false
    s.buffer = 0 -- Leave the completed map in place for the first opening.
  end
  s.reading = nil
  s.next_tile = 0
  if s.workspace == 0 then call_game(FREE, {s.rom_buffer}) end
  s.rom_buffer = 0
  s.preparing = false
end

-- A directory of the file system (at `fs` in the ROM): where the file system's table says it is, its own table of
-- files, then its first file (the info: its columns and rows of tiles)
local function read_directory(s, index, background)
  copy_rom(s, s.fs, 4 + 4 * (index + 2), M.table_copied, index, background)
end

-- The original temporary heap is only 96 KB. Use the unused Expansion Pak, or the space the main heap left
-- when widescreen moved it there. PartyPlanner64 enlarges the temporary heap into that space (the lui a1 at
-- startup and at the heap reset), so keep allocating from that heap on those ROMs.
local function workspace()
  local heap = mem.u32(PERM_HEAP)
  if heap == STOCK_HEAP then
    return EXPANSION
  elseif heap == EXPANSION and mem.u16(0x80035502) == 1 and mem.u16(0x800489D6) == 1 then
    return STOCK_HEAP
  end
  return S.board_buffer or 0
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

-- The map's directory, then the background's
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
  read_directory(S, S.background_dir, true)
end

-- Only intercept tile draws while the map has a buffer.
local function tile_hook()
  if S.buffer ~= 0 and not S.prefetch and not S.tile_hook then
    S.tile_hook = on_exec(DRAW_CALL, M.tile_drawn)
  elseif S.buffer == 0 and S.tile_hook then
    remove_hook(S.tile_hook)
    S.tile_hook = nil
  end
end

function M.on_state_loaded() tile_hook() end

-- Leave the prepared map in place. Only free buffers allocated for a single opening.
local function release(s)
  local start = s.buffer - MARKER
  local valid = M.buffer_valid(s)
  s.buffer = 0
  tile_hook()
  if not valid or s.workspace ~= 0 then return end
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
  local b = s.workspace ~= 0 and s.workspace + BUFFER or call_game(MALLOC, {MARKER + tiles + display_list_size(map)})
  if b == 0 then return false end
  s.buffer = b + MARKER
  tile_hook()
  s.map_drawn = false
  s.buffer_stamp = s.buffer_stamp + 1
  mem.set_u32(b, MAGIC)
  mem.set_u32(b + 4, s.buffer_stamp)
  s.buffer_dir = s.background_dir
  s.display_list = s.buffer + tiles
  s.built = false
  s.built_x, s.built_y = math.mininteger, math.mininteger
  return true
end

function M.buffer_valid(s, buffer)
  local start = (buffer or s.buffer) - MARKER
  return mem.valid(start) and mem.u32(start) == MAGIC and mem.u32(start + 4) == s.buffer_stamp
end

local function prepare(background, map, prefetch)
  if not mem.valid(EXPANSION) then return end
  local w = workspace()
  if prefetch and w == 0 then return end
  S.background_dir, S.map_dir, S.workspace = background, map, w
  local known = S.ready and S.prepared_map_dir == map
  if known and w ~= 0 and S.built and S.buffer_dir == background and M.buffer_valid(S, w + BUFFER + MARKER) then
    if not prefetch then
      S.buffer, S.map_drawn = w + BUFFER + MARKER, false
      tile_hook()
    end
    return
  end
  S.rom_buffer = w ~= 0 and w or call_game(MALLOC, {BUFFER})
  if S.rom_buffer == 0 then return end
  S.preparing, S.prefetch = true, prefetch
  S.fs = ((mem.u16(HVQ_FS_HI) << 16) + s16(mem.u16(HVQ_FS_LO))) & 0xFFFFFFFF
  if known then return read_directory(S, background, true) end
  read_directory(S, map, false)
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
  local format = u32_at(rom_at(S, tile(r, 0)))
  if format ~= 3 and format ~= HVQS then return finish(S) end
  r.hvq = format == HVQS
  local map = map_size(r.columns, r.rows)
  S.maps[S.background_dir] = map
  if not allocate(S, map) then return finish(S) end
  S.next_tile = 0
  copy_tiles(S)
end

-- --- Making the map ---

-- The cache's keys: a background's map (by the file system's and its directory's ROM offsets), and a decompressed
-- tile (by its ROM offset)
local function map_key(s) return string.format("mp3map:%X:%X", s.fs, s.reading.rom) end
local function tile_key(rom) return string.format("mp3map:tile:%X", rom) end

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

-- Give visible tiles priority. A null message at the head of the queue stops the
-- decoder on a scene change, so abandon any remaining work before the thread exits.
local function decoder_busy()
  if mem.u32(QUEUE + 8) == 0 then return false end
  if S.prefetch and mem.u32(QUEUE + 24 + 4 * mem.u32(QUEUE + 12)) == 0 then finish(S) end
  return true
end

-- Both game decoders write into the first tile of the empty map buffer. HVQ uses the next tile
-- for its 0x300 bytes of scratch space. Always make the same game calls, even with a warm host cache.
function M.tile_decoded(_, start, last, finish_at)
  local r = S.reading
  cache.set(tile_key(tile(r, S.next_tile)), mem.bytes(S.buffer, TILE_BYTES))
  S.next_tile = S.next_tile + 1
  M.tiles_copied(nil, start, last, finish_at)
end

-- Decode the current ROM chunk one tile at a time, then fetch the next chunk. Once all tiles are
-- decoded, assemble the map (or reuse its cached pixels) and put it in the buffer.
function M.tiles_copied(_, start, last, finish_at)
  local r = S.reading
  if S.buffer == 0 or not M.buffer_valid(S) then return finish(S) end
  local count = r.columns * r.rows
  if S.next_tile <= last then
    if S.prefetch then
      if decoder_busy() then
        if S.prefetch then r.pending = {start, last, finish_at} end
        return
      end
      -- The game boosts the decoder during camera moves. Drop back below the game thread for our work.
      if mem.u32(PRIORITY) > 1 then
        return start_call(SET_PRIORITY, {0, 1}, M.tiles_copied, start, last, finish_at)
      end
    end
    local from, to = tile(r, S.next_tile), tile_end(r, S.next_tile)
    if from < start or to > finish_at or to - from < 8 then return finish(S) end
    local src = rom_at(S, start) + from - start
    if r.hvq then
      return start_call(DECODE, {src + 4, S.buffer, TILE_W, S.buffer + TILE_BYTES}, M.tile_decoded, start, last, finish_at)
    end
    if mem.u32(SLIDE) ~= 0x24840004 or u32_at(src) ~= 3 or u32_at(src + 4) ~= TILE_BYTES then return finish(S) end
    return start_call(SLIDE, {src + 4, S.buffer, TILE_BYTES}, M.tile_decoded, start, last, finish_at)
  end
  if S.next_tile < count then return copy_tiles(S) end

  local key = map_key(S)
  local map = S.maps[S.background_dir]
  local tiles = cache.get(key)
  if tiles == nil then
    tiles = make_map(S, map)
    if tiles == nil then return finish(S) end
    cache.set(key, tiles)
    log.info(string.format("Mario Party 3: made the zoomed-out map of background %d (%dx%d)", S.background_dir,
                           map.width, map.height))
  end
  for t = 0, count - 1 do cache.set(tile_key(tile(r, t)), nil) end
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

-- The temporary heap is shared. Allocate on the game thread before it requests visible tiles,
-- never from the decoder. Keep one workspace until MBBackClose, including across map openings.
local max_map = map_size(MAP_W * MAP_SCALE // TILE_W, MAP_H * MAP_SCALE // TILE_H)
local BOARD_BYTES = BUFFER + MARKER + max_map.columns * max_map.rows * TILE_BYTES + display_list_size(max_map)

function M.background_drawn()
  if S.board_buffer ~= nil or not overlay128() or not game.is_party_board_scene() then return end
  S.board_buffer = 0
  if not mem.valid(EXPANSION) or mem.u32(PERM_HEAP) ~= EXPANSION or workspace() ~= 0 then return end
  -- The heap is a circular list. Only borrow from an expanded heap with enough free space
  -- at its end to leave the game's entire original 96 KB available after the allocation.
  local heap = mem.u32(TEMP_HEAP)
  if not mem.valid(heap + 8) then return end
  local tail = mem.u32(heap + 8)
  if mem.valid(tail + 5) and mem.u8(tail + 4) == 0xA5 and mem.u8(tail + 5) == 0
      and mem.u32(tail) >= BOARD_BYTES + 16 + 0x18000 then
    S.board_buffer = call_game(MALLOC, {BOARD_BYTES})
  end
end

function M.heap_reset()
  if S.board_buffer and S.board_buffer ~= 0 then
    S.workspace, S.buffer, S.built = 0, 0, false
    tile_hook()
  end
  S.board_buffer = nil
end

function M.background_closed()
  if not overlay128() then return end
  if S.board_buffer and S.board_buffer ~= 0 then call_game(FREE, {S.board_buffer}) end
  M.heap_reset()
end

-- Just before osRecvMesg, on the decoder's own thread so its HVQ tables are never used concurrently.
function M.decoder_idle()
  if not overlay128() or mem.u32(RECEIVE) ~= 0x0C01F01C or decoder_busy() then return end
  if S.prefetch then
    local p = S.reading.pending
    S.reading.pending = nil
    return M.tiles_copied(nil, p[1], p[2], p[3])
  end
  if S.preparing or S.buffer ~= 0 or not game.is_party_board_scene() or not mem.valid(EXPANSION) then return end
  local background, map = mem.u32(SHOWN_DIR), mem.u32(MAP_DIR)
  if background == map or background > 0xFF or map == 0 or map > 0xFF then return end
  -- The original boards use directory triples. PartyPlanner64 also has additional backgrounds.
  local original = background >= 3 and background <= 18 and background % 3 == 0 and map == background + 2
  if not original and not game.custom_board() then return end
  prepare(background, map, true)
end

-- Opening the map: the background it's for is the one shown (the setup's, or another a board's code chose since).
function M.map_opened()
  if not overlay128() then return end
  -- An early Z must let the decoder finish before the game switches to the map's HVQ tables.
  if S.prefetch then return start_call(VSLEEP, {}, M.map_opened) end
  if S.preparing then return end
  local background, map = mem.u32(SHOWN_DIR), mem.u32(MAP_DIR)
  if background > 0xFF or map > 0xFF then return end
  prepare(background, map, false)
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
  if not map or map.columns == 0 then return end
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
  prepare(background, map, false)
end

function M.setup()
  on_exec(DRAW_BACKGROUND, M.background_drawn)
  on_exec(CLOSE_BACKGROUND, M.background_closed)
  on_exec_done(TEMP_RESET, M.heap_reset)
  on_exec(RECEIVE, M.decoder_idle)
  on_exec(MAP_VIEW, M.map_opened)
end

return M
