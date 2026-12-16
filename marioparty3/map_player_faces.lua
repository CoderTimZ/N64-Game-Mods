-- MBMapFullMain draws each player's line from a corner label to the projected center of their space.
-- Move its start, colored background and face together. Keep the exact center for the angle and length.
local NAME = ...
local game = require "marioparty3"
local mp = require "mp_lib"
local M = {}

local OPEN, CENTER, ICON, LINES, DONE = 0x800D7F5C, 0x800D8108, 0x800D8238, 0x800D8324, 0x800D84D4
local BAR, SCALE, FACE, LABEL = 0x800D7A9C, 0x800D7B30, 0x800D8410, 0x800D8494
local PROJECT = 0x800E9940 -- MBCamera3Dto2D(Vec *coords, float *xy)
local ANGLE = 0x800D7AF0 -- MBVecAngleGet, before the game measures the same vector for the length
local CODE = game.code(OPEN, CENTER, ICON, LINES, DONE, BAR, ANGLE, SCALE, FACE, LABEL, PROJECT)
local ORIGIN_X, ORIGIN_Y = 0x801007F4, 0x801007FC -- Four s16s each
local HALF = 10 -- The label background shrunk to fit the face
local MIN_DISTANCE = 24 -- Map pixels between the centers of the face and its space
local S = state {}

-- A two-pixel grid. Mark where a face centered on a cell would touch an obstacle, and separately
-- where a line would cross one. Lower costs let a line pass through a busy area if necessary.
local function cell(x, y) return (y // 2) * 256 + x // 2 end

local function mark(grid, x, y, w, h, cost)
  for row = math.max(0, (y - h) // 2), math.min(119, (y + h) // 2) do
    for col = math.max(0, (x - w) // 2), math.min(211, (x + w) // 2) do
      local key = row * 256 + col
      grid[key] = math.max(grid[key] or 0, cost or 200)
    end
  end
end

local function reserve(faces, lines, x, y, w, h)
  mark(faces, x, y, w + HALF + 1, h + HALF + 1)
  mark(lines, x, y, w, h)
end

-- Try nearby cells first. Prefer short, clear pointers, allowing the final few pixels to enter
-- the player's own space. Reserve each chosen face and line before placing the next player.
local function place(faces, lines, width, tx, ty)
  local best, bx, by = math.huge
  for radius = 18, width, 2 do
    if radius * radius > best then break end
    local function try(dx, dy)
      local x, y = tx + dx, ty + dy
      local score = dx * dx + dy * dy
      -- Keep enough of the pointer visible even when the closest spot is on a diagonal.
      if score < MIN_DISTANCE * MIN_DISTANCE then return end
      -- Leave room for the face even with overscan cropped.
      if score >= best or x < 27 or x > width - 27 or y < 23 or y > 217 or faces[cell(x, y)] then return end
      for d = 8, radius - 2, 2 do
        score = score + (lines[cell(tx + dx * d // radius, ty + dy * d // radius)] or 0)
        if score >= best then return end
      end
      if score < best then best, bx, by = score, x, y end
    end
    for offset = -radius, radius - 2, 2 do
      try(offset, -radius)
      try(radius, offset)
      try(-offset, radius)
      try(-radius, -offset)
    end
  end
  if not bx then return end
  -- A line through a previous marker would disappear behind its colored background.
  mark(faces, bx, by, 2 * HALF + 1, 2 * HALF + 1)
  mark(lines, bx, by, HALF, HALF, 4000)
  local dx, dy = bx - tx, by - ty
  local length = math.max(math.abs(dx), math.abs(dy))
  for d = 6, length, 2 do
    local x, y = tx + dx * d // length, ty + dy * d // length
    mark(lines, x, y, 2, 2)
    mark(faces, x, y, HALF, HALF)
  end
  return bx, by
end

function M.open()
  if game.is_party_board_scene() and mp.known_code(NAME, CODE) then S.icons, S.centers = {}, {} end
end

-- MBCamera3Dto2D just projected the player's current space. Save both coordinates before
-- MBMapFullMain truncates them to whole pixels for its corner labels.
function M.center()
  if S.centers then S.centers[gpr.s4 + 1] = {mem.f32(gpr.sp + 0x18), mem.f32(gpr.sp + 0x1C)} end
end

-- The map's own icons (shops, gates, star, etc.) after their individual position offsets.
function M.icon()
  if S.icons then S.icons[#S.icons + 1] = {game.s16(gpr.s5), game.s16(gpr.s2)} end
end

function M.layout()
  if not S.icons then return end
  local icons = S.icons
  S.icons = nil
  local width = config.widescreen and call("widescreen", "changed", 128) and game.SCREEN_WIDTH or game.OLD_SCREEN_WIDTH
  local faces, lines = {}, {}
  reserve(faces, lines, width // 2, 216, 32, 16) -- Select / Back
  for _, icon in ipairs(icons) do reserve(faces, lines, icon[1], icon[2], 14, 14) end
  for _, center in ipairs(S.centers) do
    reserve(faces, lines, math.floor(center[1]), math.floor(center[2]), 5, 4)
  end

  -- Reuse MBMapFullMain's projected xy after the last icon. The map's own camera handles custom
  -- boards, map scale and widescreen, just as it did for the line endpoints.
  local xy = gpr.sp + 0x18
  for i = 0, game.data.spaceCount - 1 do
    local space = game.data.spaces + i * game.SPACE_SIZE
    local kind = mem.u8(space + 1)
    if kind ~= game.SPACE.INVISIBLE and kind ~= game.SPACE.INVIS_2 then
      call_game(PROJECT, {space + 8, xy})
      reserve(faces, lines, math.floor(mem.f32(xy)), math.floor(mem.f32(xy + 4)), 5, 4)
    end
  end

  S.corners = mem.bytes(ORIGIN_X, 16)
  for player, center in ipairs(S.centers) do
    local i = (player - 1) * 2
    local x, y = place(faces, lines, width, math.floor(center[1] + 0.5), math.floor(center[2] + 0.5))
    if x then
      mem.set_u16(ORIGIN_X + i, x)
      mem.set_u16(ORIGIN_Y + i, y)
    end
  end
end

-- Keep sprite 1 behind the face so the game's red/blue selection flash applies to both it and the line.
function M.bar()
  if S.corners then call_game(0x800551D8, {gpr.a0, 1, mem.f32_bits(0.24), mem.f32_bits(1)}) end -- HuSprScaleSet
end

-- MBMapFullLinePosFix has the player's byte offset in s1 and the pointer vector at sp+0x10.
function M.aim()
  if not S.corners then return end
  local i = gpr.s1
  local center = S.centers[i // 2 + 1]
  mem.set_f32(gpr.sp + 0x10, center[1] - mem.s16(ORIGIN_X + i))
  mem.set_f32(gpr.sp + 0x18, center[2] - mem.s16(ORIGIN_Y + i))
end

function M.scale() if S.corners then gpr.a2 = mem.f32_bits(0.30) end end

-- Undo the face's -30 offset before the delay slot shifts a2 right by 16. Hide the name sprite.
function M.face() if S.corners then gpr.a2 = gpr.a2 + (30 << 16) end end
function M.label() if S.corners then gpr.a2 = gpr.a2 | 0x8000 end end

function M.done()
  if not S.corners then return end
  mem.write_bytes(ORIGIN_X, S.corners)
  S.corners, S.centers = nil, nil
end

function M.setup()
  on_exec(OPEN, M.open)
  on_exec(CENTER, M.center)
  on_exec(ICON, M.icon)
  on_exec(LINES, M.layout)
  on_exec(BAR, M.bar)
  on_exec(ANGLE, M.aim)
  on_exec(SCALE, M.scale)
  on_exec(FACE, M.face)
  on_exec(LABEL, M.label)
  on_exec(DONE, M.done)
end

return M
