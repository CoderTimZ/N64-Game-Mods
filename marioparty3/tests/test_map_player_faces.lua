local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local function check_map(label, positions)
  h.set_cpu(0, false)
  h.steps("until:msg=0x3002 w60")
  if positions then
    local blue = h.reachable_spaces(h.game.SPACE.BLUE)
    if positions == "spread" then
      for i = 1, 3 do h.put(i, h.find_reachable(blue[#blue * i // 3])) end
    else
      for i = 0, 3 do h.put(i, h.find_reachable(blue[#blue // 3])) end
    end
  end
  local corners = mem.bytes(0x801007F4, 16)
  local faces, targets, groups, labels = {}, {}, {}, 0
  test.on_exec(0x800D7A88, function()
    groups[#groups + 1] = mem.u32(0x800CDD70 + gpr.a0 * 4)
    faces[#faces + 1] = {gpr.a2, gpr.a3}
  end)
  test.on_exec(0x800D8410, function()
    t.eq({gpr.a2 >> 16, gpr.a3}, faces[gpr.a1 + 1], "face and pointer origin")
  end)
  test.on_exec(0x800D8494, function()
    if gpr.a2 & 0x8000 ~= 0 then labels = labels + 1 end
  end)
  local spaces = {}
  test.on_exec(0x800D84D4, function()
    local xy = gpr.sp + 0x18
    for i = 0, 3 do
      call_game(0x800E9940, {h.data.spaces + h.space_of(i) * h.game.SPACE_SIZE + 8, xy})
      targets[i + 1] = {mem.f32(xy), mem.f32(xy + 4)}
    end
    for i = 0, h.data.spaceCount - 1 do
      if h.game.is_solid(h.space_type(i)) then
        call_game(0x800E9940, {h.data.spaces + i * h.game.SPACE_SIZE + 8, xy})
        spaces[#spaces + 1] = {mem.f32(xy), mem.f32(xy + 4), i}
      end
    end
  end)
  h.steps("Z")
  t.wait_until(function() return labels == 4 end, "the four names to be hidden", 600)
  t.wait(45)
  t.screenshot(label)
  t.note("faces ", t.show(faces), " targets ", t.show(targets))
  t.eq(#faces, 4, "number of markers")
  t.check(#spaces > 0, "no spaces projected")
  t.eq(mem.bytes(0x801007F4, 16), corners, "restored corners")
  local function check_colors()
    local selected = mem.s16(0x80102AA8)
    for i, group in ipairs(groups) do
      local bar = mem.u32(group + 0x14)
      t.eq(mem.u8(bar + 0x28), i == selected + 1 and 255 or 0, "background red")
      t.eq(mem.u8(bar + 0x2A), i == selected + 1 and 0 or 255, "background blue")
    end
  end
  check_colors()
  for i, f in ipairs(faces) do
    local line, bar = mem.u32(groups[i] + 0x10), mem.u32(groups[i] + 0x14)
    t.eq({mem.f32(bar + 0x48), mem.f32(bar + 0x4C)}, f, "background and face position")
    t.check(mem.f32(bar + 0x50) < 0.3 and mem.f32(bar + 0x50) > 0.2, "background width")
    -- The line sprite is 32 pixels long at scale 1. Zero degrees points down and 90 points right.
    local length, angle = 32 * mem.f32(line + 0x54), math.rad(mem.f32(line + 0x58))
    t.check(math.abs(mem.f32(line + 0x50) - 0.30) < 0.001, "pointer width")
    t.check(length >= 23.25, "pointer too short") -- Placement rounds each axis to the nearest pixel.
    local x, y = mem.f32(line + 0x48) + length * math.sin(angle), mem.f32(line + 0x4C) + length * math.cos(angle)
    t.check(math.abs(x - targets[i][1]) < 0.1 and math.abs(y - targets[i][2]) < 0.1, "pointer misses player " .. i)
    local dx, dy = f[1] - targets[i][1], f[2] - targets[i][2]
    t.check(dx * dx + dy * dy < 90 * 90, "face far from player " .. i)
    t.check(f[1] >= 26 and f[1] <= 294 and f[2] >= 22 and f[2] <= 218, "face clipped at the edge")
    for _, p in ipairs(spaces) do
      t.check(math.abs(f[1] - p[1]) >= 15 or math.abs(f[2] - p[2]) >= 14, "background covers space " .. p[3])
    end
    for j = 1, i - 1 do
      t.check(math.abs(f[1] - faces[j][1]) >= 21 or math.abs(f[2] - faces[j][2]) >= 21, "overlapping backgrounds")
    end
  end
  local selected = mem.s16(0x80102AA8)
  h.steps("RIGHT w20")
  t.check(mem.s16(0x80102AA8) ~= selected, "selection didn't move")
  check_colors()
  h.steps("B w60")
end

M.tests = {
  {name = "map_player_faces.together", config = {map_player_faces = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    check_map("Players sharing the start")
  end},
  {name = "map_player_faces.spread", config = {map_player_faces = true, sharper_custom_board_maps = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    check_map("Players around Chilly Waters", "spread")
  end},
  {name = "map_player_faces.crowded", config = {map_player_faces = true},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    check_map("Players sharing a blue space", "crowded")
  end},
  {name = "map_player_faces.custom", config = {map_player_faces = true, sharper_custom_board_maps = true},
   state = "mp3/sharper_custom_board_maps/sw_turn1", rom = "mp3_seasonal_woodland", seconds = 20, run = function()
    check_map("Players sharing the start in Seasonal Woodland")
  end},
}

return M
