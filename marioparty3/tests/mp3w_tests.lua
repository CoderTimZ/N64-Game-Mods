-- Mario Party 3's widescreen and sharper custom board maps tests (test mode: see rmg.test), for what the D plugin's
-- tests checked by hand (test/mp3test.d's explore steps, mapbg and screenshots): that the changes are the D plugin's,
-- the picture is wide, and custom boards' maps are made and shown. The runs (N64TEST_CONFIG):
--
--   ROM "Mario Party 3 (U) [!].z64", "widescreen=true;sharper_custom_board_maps=false":
--     ws_boot, ws_d_states (ws_boot first: it compares with the D plugin's states), maps_original_board
--   ROM "Mario Party 3 (U) [!].z64", "widescreen=false;sharper_custom_board_maps=true": ws_boot, maps_original_board
--   ROM "Mario Party 3 - Shiver Blossom Shore Fix.z64", each of widescreen on and off, with maps on and off:
--     sbs_board (from boot to the board's first turn, which it saves), sbs_map
local t = require "rmg.test"
local T = require "widescreen_tables"
local ws = require "widescreen"
local maps = require "sharper_custom_board_maps"

local M = {}

local PAD = t.PAD

-- The game's memory (see marioparty3.d)
local CURRENT_SCENE   = 0x800CE200 -- u32
local CURRENT_TURN    = 0x800CD05B -- u8
local CURRENT_PLAYER  = 0x800CD067 -- u8
local PLAYERS         = 0x800D1108 -- 0x38 bytes each: controller 0x02, flags 0x04 (1: computer)
local TITLE_SCREEN, START_BOARD = 122, 83
local OVERLAY_TABLE = 0x800962F4
local SLEEP = 0x8004F074                     -- HuPrcVSleep: every game process calls it, a safe point for game calls
local MALLOC, FREE, DMA = 0x80035934, 0x80035958, 0x8004DB14
local MAP_VIEW = 0x800D7F5C

-- The D plugin's states (made with its widescreen on, US ROM), and one made with its options off. In mp3-ws-finish
-- (a scene change) the temporary heap's allocation never returns (the game freezes), so its overlays aren't compared.
local D_STATES = {"TestStates/mp3-ws-board.st", "TestStates/mp3-ws-finish.st", "TestStates/mp3-ws-lucky-results.st",
                  "TestStates/mp3-ws-results.st", "TestStates/mp3-ws-sky.st"}
local NO_GAME_CALLS = {["TestStates/mp3-ws-finish.st"] = true}
-- The states are from D builds older than its last tables (Nov 23), and their board code differs in a few words: two
-- in 128 and in 129 that the D plugin's tables don't change (li a2, 160 and lui at, 0x4320, as the Chilly Waters
-- signatures move them) are moved there, and one word of 129 is 0
local KNOWN_D_DIFFERENCES = {[0x800E98A8] = true, [0x800F55D8] = true, [0x800E53C4] = true, [0x800F6F18] = true,
                             [0x80100D90] = true}
local STATE_CHILLY_TURN_1 = "TestStates/mp3-chilly-turn1.st"

-- Shiver Blossom Shore's background and map directories (the map made from its background is checked against
-- N64TEST_ARG's "mapcrc=<hex>": the CRC-32 of the map the D plugin's algorithm makes from the ROM)
local SBS_BACKGROUND, SBS_MAP_DIR = 3, 5

local function V() return test.vars() end
local function scene() return mem.u32(CURRENT_SCENE) end
local function is_board(s)
  s = s or scene()
  return (s >= 72 and s <= 77) or (s >= 91 and s <= 96)
end
local function hex(v) return string.format("%08X", v) end
local function arg_value(key)
  return string.match(t.arg() or "", key .. "=([^%s]+)")
end

-- --- Game calls from the tests (from HuPrcVSleep, a safe point), each a chain of handlers ---

function M.copy_allocated(buffer, rom, size)
  local v = test.vars()
  if v.copy_tries then test.log("(allocated " .. string.format("%08X", buffer) .. ")") end
  v.copy_buffer = buffer
  if buffer == 0 then
    v.copy_done = true
    return
  end
  start_call(DMA, {rom, buffer, size}, M.copy_done)
end

function M.copy_done() test.vars().copy_done = true end
function M.freed() test.vars().freed = true end

-- Copies `size` bytes of the ROM from `rom` to a new buffer in the temporary heap; returns it (or 0). Widescreen
-- doesn't see it as an overlay loading (main_changed off while it's copied).
local function copy_rom(rom, size)
  local v = V()
  v.copy_done, v.copy_buffer = false, 0
  local s = t.state().widescreen
  local main_changed = s and s.main_changed
  if s then s.main_changed = false end
  -- (tried again if it doesn't return: the process it was made from may have ended)
  for try = 1, 5 do
    local id = t.once(SLEEP, function()
      if try > 1 then t.note("(the copy's call starts, ra ", hex(gpr.ra), ")") end
      start_call(MALLOC, {size}, M.copy_allocated, rom, size)
    end)
    local start = test.frame()
    while not V().copy_done and test.frame() - start < 120 do t.wait() end
    if V().copy_done then break end
    V().copy_tries = true
    test.remove(id)
    t.note("The ROM's copy didn't return (try ", try, ", scene ", scene(), ")")
  end
  t.check(V().copy_done, "the ROM's copy didn't return")
  if s then t.state().widescreen.main_changed = main_changed end
  return V().copy_buffer
end

local function free(buffer)
  V().freed = false
  t.once(SLEEP, function() start_call(FREE, {buffer}, M.freed) end)
  t.wait_until(function() return V().freed end, "the buffer to be freed", 600)
end

-- --- Widescreen ---

local function overlay_entry(n)
  local e = OVERLAY_TABLE + n * 0x24
  local start, finish, address = mem.u32(e), mem.u32(e + 4), mem.u32(e + 8)
  return {start = start, finish = finish, address = address, code_end = mem.u32(e + 16),
          data_end = address + (finish - start)}
end

-- The addresses a patch changes (with a double's second word), sorted
local function patched_addresses(patch)
  local set = {}
  for _, m in ipairs(patch.moves) do
    for _, a in ipairs(m.at) do
      set[a & ~3] = true
      if m.kind == T.DOUBLE then set[(a & ~3) + 4] = true end
    end
  end
  for _, c in ipairs(patch.changes) do set[c.address] = true end
  local list = {}
  for a in pairs(set) do list[#list + 1] = a end
  table.sort(list)
  return list
end

-- The main code's patched words now
local function main_words()
  local words = {}
  for _, a in ipairs(patched_addresses(T.PATCH_FOR[T.MAIN])) do words[#words + 1] = {a, mem.u32(a)} end
  return words
end

-- Boots to the title screen: the main code's changes are made (or not, with widescreen off), and the picture
local function boot_test()
  t.wait_until(function() return scene() == TITLE_SCREEN end, "the title screen", 60 * 60)
  t.wait(180)
  local s = t.state().widescreen
  local main = T.PATCH_FOR[T.MAIN]
  local made, total = 0, #main.changes
  for _, c in ipairs(main.changes) do
    if (mem.u32(c.address) & c.mask) == c.to then made = made + 1 end
  end
  t.note("Main code: main_changed ", tostring(s and s.main_changed), ", changes made ", made, " of ", total)
  if config.widescreen then
    t.check(s.main_changed, "widescreen: the main code wasn't recognized")
    t.check(made == total, "widescreen: only " .. made .. " of the main code's " .. total .. " changes were made")
    V().main_words = main_words()
  else
    t.check(made < total // 2, "widescreen off, but the main code's changes were made")
  end
  t.screenshot("title (widescreen " .. tostring(config.widescreen) .. ")")
end

-- Compares an overlay loaded in memory (by the D plugin, patched) with the ROM's, patched here: every word of its code
-- and its patched data words. The ROM is copied (and patched) a chunk at a time: the temporary heap doesn't have room
-- for the bigger overlays. Returns whether its code is the same.
local CHUNK = 0x8000
local function compare_overlay(n, where)
  local e = overlay_entry(n)
  local patch = T.PATCH_FOR[n]
  local patched = patched_addresses(patch)
  local diffs, shown, data_diffs, data_shown, data_count = 0, {}, 0, {}, 0
  for from = e.address, e.data_end - 4, CHUNK do
    local to = math.min(from + CHUNK, e.data_end)
    -- (8 bytes more: a double's second word)
    local buffer = copy_rom(e.start + (from - e.address), math.min(to + 8, e.data_end) - from)
    if buffer == 0 then
      t.note("Overlay ", n, ": no room to copy it")
      return false
    end
    local offset = buffer - from
    ws.apply(patch, function(a) return a >= from and a < to end, offset)
    for a = from, math.min(to, e.code_end) - 4, 4 do
      local mine, theirs = mem.u32(a + offset), mem.u32(a)
      if mine ~= theirs then
        if KNOWN_D_DIFFERENCES[a] then
          shown[#shown + 1] = "(known) " .. hex(a) .. " " .. hex(mine) .. "/D " .. hex(theirs)
        else
          diffs = diffs + 1
          if #shown < 8 then shown[#shown + 1] = hex(a) .. " " .. hex(mine) .. "/D " .. hex(theirs) end
        end
      end
    end
    for _, a in ipairs(patched) do
      if a >= e.code_end and a >= from and a < to then
        data_count = data_count + 1
        local mine, theirs = mem.u32(a + offset), mem.u32(a)
        if mine ~= theirs then
          data_diffs = data_diffs + 1
          if #data_shown < 8 then data_shown[#data_shown + 1] = hex(a) .. " " .. hex(mine) .. "/D " .. hex(theirs) end
        end
      end
    end
    free(buffer)
  end
  t.note(where, ": overlay ", n, " at ", hex(e.address), ": code ", (e.code_end - e.address) // 4, " words, ",
         diffs, " differ ", table.concat(shown, ", "), "; patched data words ", data_count, ", ", data_diffs,
         " differ ", table.concat(data_shown, ", "))
  V().overlay_diffs = (V().overlay_diffs or 0) + diffs
  V().overlays_compared = (V().overlays_compared or 0) + 1
  return diffs == 0
end

-- Which overlay (with a patch) is loaded at an address: the one whose ROM's first 64 words are (nearly all) there
-- (the scene's first, then the ones near it, which a scene being left or loaded has: each copy is a game call, which
-- a scene change can end with its process)
local function overlay_at(address)
  local best, best_same = nil, 0
  local candidates, seen = {}, {}
  local current = scene()
  for d = 0, 130 do
    for _, n in ipairs({current - d, current + d}) do
      if n >= 0 and n <= 130 and not seen[n] then
        seen[n] = true
        candidates[#candidates + 1] = n
      end
    end
  end
  for _, n in ipairs(candidates) do
    if best_same >= 124 then break end
    local e = T.PATCH_FOR[n] and overlay_entry(n)
    if e and e.address == address and e.code_end - e.address >= 0x1000 then
      -- 64 words at its start and 64 in the middle of its code (overlays can start alike: 85 and 99, 128 to 130)
      local same = 0
      for _, at in ipairs({0, ((e.code_end - e.address) // 2) & ~3}) do
        local buffer = copy_rom(e.start + at, 256)
        if buffer ~= 0 then
          for k = 0, 63 do
            if mem.u32(buffer + k * 4) == mem.u32(address + at + k * 4) then same = same + 1 end
          end
          free(buffer)
        end
      end
      if same > best_same then best, best_same = n, same end
    end
  end
  if best_same < 112 then return nil end
  return best
end

-- The overlays loaded: the scene's (at 0x801059A0) and the board code's (128 to 130 at 0x800D6B70)
local function loaded_overlays()
  local list = {}
  for _, address in ipairs({0x801059A0, 0x800D6B70}) do
    local n = overlay_at(address)
    t.note("Overlay at ", hex(address), ": ", n or "none")
    if n then list[#list + 1] = n end
  end
  return list
end

local function d_states_test()
  local v = V()
  t.check(v.main_words, "run ws_boot first (it reads the main code's changes)")
  v.overlay_diffs = 0
  local main_diffs = 0
  for _, path in ipairs(D_STATES) do
    t.load_state(path)
    -- The main code: as the D plugin changed it
    local diffs, shown = 0, {}
    for _, w in ipairs(v.main_words) do
      local now = mem.u32(w[1])
      if now ~= w[2] then
        diffs = diffs + 1
        if #shown < 8 then shown[#shown + 1] = hex(w[1]) .. " " .. hex(w[2]) .. "/D " .. hex(now) end
      end
    end
    main_diffs = main_diffs + diffs
    t.note(path, ": scene ", scene(), ", main code's patched words ", #v.main_words, ", ", diffs, " differ ",
           table.concat(shown, ", "))
    -- The overlays, then the scripts' state as if they had made the changes (a D plugin's state has none), and the
    -- picture
    local adopted = {}
    for _, n in ipairs(NO_GAME_CALLS[path] and {} or loaded_overlays()) do
      if compare_overlay(n, path) then adopted[#adopted + 1] = n end
    end
    local s = t.state().widescreen
    s.main_changed = true
    for _, n in ipairs(adopted) do s.changed_overlays[overlay_entry(n).address] = n end
    -- (the end-of-game sky's extra tiles, drawn at the sides)
    v.extra_sky_tiles = 0
    local id = test.on_exec(0x800E7B8C, function()
      if saved_of("widescreen").extra_sky_tile then V().extra_sky_tiles = V().extra_sky_tiles + 1 end
    end)
    t.wait(90)
    test.remove(id)
    t.note(path, ": extra sky tiles drawn ", V().extra_sky_tiles)
    if path:find("sky") then t.check(V().extra_sky_tiles > 0, "the sky wasn't widened") end
    t.screenshot(path)
  end
  t.note("Main code differences ", main_diffs, ", overlays compared ", v.overlays_compared or 0,
         ", their code's differences ", v.overlay_diffs)
  t.check(v.overlay_diffs == 0, "the overlays' code isn't the D plugin's")
  t.check((v.overlays_compared or 0) >= 7, "too few overlays compared")
end

-- --- The maps ---

-- Waits for a human player's turn (on controller 1), pressing A now and then until it comes (for messages that wait
-- for a human's A, like Toad's introduction on turn 1)
local function wait_for_human_turn()
  local start = test.frame()
  t.wait_until(function()
    local p = mem.u8(CURRENT_PLAYER)
    local player = PLAYERS + p * 0x38
    if is_board() and p <= 3 and mem.u8(player + 4) & 1 == 0 and mem.u8(player + 2) == 0 then return true end
    t.hold(0, (test.frame() - start) % 90 < 10 and PAD.A or 0)
    return false
  end, "a human player's turn", 60 * 60 * 10)
  t.release(0)
  t.note("Turn ", mem.u8(CURRENT_TURN), ", P", mem.u8(CURRENT_PLAYER) + 1, "'s turn")
end

local function map_state() return t.state().sharper_custom_board_maps end

-- Presses Z until the map opens (MAP_VIEW runs); notes how many frames our map took to make (from then until it's
-- built: the game's map waits for it)
local function open_map()
  local v = V()
  v.map_views = v.map_views or 0
  local before = v.map_views
  local id = test.on_exec(MAP_VIEW, function()
    V().map_views = V().map_views + 1
    V().map_view_frame = test.frame()
  end)
  local start = test.frame()
  while V().map_views == before do
    t.check(test.frame() - start < 60 * 60, "the map didn't open")
    t.press(0, PAD.Z, 4)
    for _ = 1, 40 do
      if V().map_views ~= before then break end
      t.wait()
    end
  end
  test.remove(id)
  local s = map_state()
  local made = ""
  if config.sharper_custom_board_maps then
    t.wait_until(function() return not map_state().preparing end, "the map to be made", 1800)
    made = ", ours made in " .. (test.frame() - V().map_view_frame) .. " frames"
  end
  t.note("The map opens (", test.frame() - start, " frames after the first Z", made, ")")
  return start
end

-- The map's buffer's CRC-32 (its tiles), or nil
local function map_crc()
  local s = map_state()
  local m = s.maps[s.background_dir]
  if s.buffer == 0 or not m or m.columns == 0 then return nil end
  return ws.crc(s.buffer, s.buffer + m.columns * m.rows * 64 * 48 * 2)
end

-- After the map opens: our map is made (with the option on) and drawn; it's released when the map closes
local function check_map(label)
  local s = map_state()
  local start = test.frame()
  if config.sharper_custom_board_maps then
    t.wait_until(function() return not map_state().preparing end, "the map to be made", 1800)
    s = map_state()
    local m = s.maps[s.background_dir]
    t.note(label, ": background ", s.background_dir, " map ", s.map_dir, " (", m and m.width or "?", "x",
           m and m.height or "?", "), made in ", test.frame() - start, " frames, built ", tostring(s.built),
           ", buffer ", hex(s.buffer))
    t.check(s.built and s.buffer ~= 0, label .. ": the map wasn't made")
    t.wait(30)
    s = map_state()
    t.check(s.built_x ~= math.mininteger, label .. ": the map wasn't drawn")
    local c = map_crc()
    t.note(label, ": drawn at ", s.built_x, ",", s.built_y, ", tiles' CRC ", c and hex(c) or "none")
    local expected = tonumber(arg_value("mapcrc") or "", 16)
    if expected and s.background_dir == SBS_BACKGROUND then
      t.check(c == expected, label .. ": the map isn't the D plugin's algorithm's (" .. hex(c or 0) .. ")")
    end
  else
    t.wait(60)
    t.check(s == nil or s.buffer == 0, "the option is off, but a map was made")
  end
  t.screenshot(label)
  t.wait(120)
  t.screenshot(label .. ", 2 s later")
end

local function close_map(label)
  t.screenshot(label .. " (before B)")
  t.press(0, PAD.B, 4)
  t.wait(90)
  t.screenshot(label .. " (after B)")
  if config.sharper_custom_board_maps then
    t.wait_until(function() return map_state().buffer == 0 end, "the map's buffer to be freed", 600)
    t.note(label, ": the map's buffer is freed")
  end
  t.screenshot(label)
end

-- The D tests' button presses from boot to a new game of Chilly Waters (Shiver Blossom Shore's slot) with the
-- defaults (RMG-Test's TestLogs/mp3-20261124-171400.log): a button is held 10 frames and let go for 30, a stick
-- direction the same
local NEW_GAME_STEPS = "wait600 START wait200 START wait200 START wait200 A wait150 A wait150 A wait200 A wait60 A " ..
  "wait60 A wait120 stick:-80,0 wait60" .. string.rep(" A wait40", 37) .. " wait60 A wait40 A wait90 A wait90 A " ..
  "wait60 A wait60 A wait60 B wait60 B wait60 A wait60 stick:-80,0 wait60 A wait200 A wait90 A wait90 wait300" ..
  string.rep(" A wait90", 27)

local function run_steps(steps)
  local last = scene()
  local function watch(n)
    for _ = 1, n do
      t.wait()
      if scene() ~= last then
        if scene() == START_BOARD then V().saw_start_board = true end
        t.note("Scene ", last, " -> ", scene())
        last = scene()
      end
    end
  end
  for step in string.gmatch(steps, "%S+") do
    local frames = string.match(step, "^wait(%d+)$")
    local x, y = string.match(step, "^stick:(-?%d+),(-?%d+)$")
    if frames then
      watch(tonumber(frames))
    elseif x then
      t.hold(0, 0, tonumber(x), tonumber(y))
      watch(10)
      t.hold(0, 0)
      watch(30)
      t.release(0)
    else
      t.check(PAD[step], "unknown button " .. step)
      t.hold(0, PAD[step])
      watch(10)
      t.hold(0, 0)
      watch(30)
      t.release(0)
    end
  end
end

-- From boot to Shiver Blossom Shore's first turn (the D tests' presses, then A until the board, as their
-- untilboard), which it saves
local function sbs_board_test()
  run_steps(arg_value("steps") or NEW_GAME_STEPS)
  local started, on_board = V().saw_start_board or false, 0
  local start = test.frame()
  while on_board < 60 do
    local s = scene()
    if s == START_BOARD then started = true end
    on_board = (started and is_board(s) and mem.u8(CURRENT_TURN) >= 1) and on_board + 1 or 0
    t.hold(0, (on_board == 0 and test.frame() % 90 < 10) and PAD.A or 0)
    t.wait()
    if (test.frame() - start) % 1800 == 1799 then t.screenshot("untilboard, scene " .. s) end
    t.check(test.frame() - start < 60 * 60 * 15, "the board didn't start")
  end
  t.release(0)
  t.note("On the board: scene ", scene(), ", turn ", mem.u8(CURRENT_TURN))
  t.check(scene() == 72, "not Shiver Blossom Shore (Chilly Waters' slot): scene " .. scene())
  local w = t.state().widescreen
  if config.widescreen then
    t.check(w.main_changed, "widescreen: a custom board's main code wasn't recognized")
    -- Its overlay: the original boards' changes, found by signatures (the D plugin found 40 in this one)
    local e = overlay_entry(72)
    local buffer = copy_rom(e.start, e.finish - e.start)
    t.check(buffer ~= 0, "no room to copy overlay 72")
    local offset = buffer - e.address
    local found = ws.apply_signatures(e.address, e.code_end, true, offset) +
                  ws.apply_signatures(e.code_end, e.data_end, false, offset)
    local diffs = 0
    for a = e.address, e.code_end - 4, 4 do
      if mem.u32(a + offset) ~= mem.u32(a) then diffs = diffs + 1 end
    end
    free(buffer)
    t.note("Overlay 72 (custom): signatures found ", found, ", code words differing from what's loaded ", diffs)
    t.check(found == 40, "signatures found: " .. found .. " (40 expected)")
    t.check(diffs == 0, "the loaded overlay's code doesn't have the signatures' changes")
    t.check(w.changed_overlays[e.address] == -1, "a custom board's overlay counts as changed")
  end
  -- Who plays depends on the copy's save (the game remembers the last setup), so P4 is made the only human, on
  -- controller 1, and the others computers: a human's turn then starts after Toad's introduction and the computers'
  -- turns, whatever the save (with a human P1, P1's turn would start while the introduction waits for A)
  local parts = {}
  for p = 0, 3 do
    local a = PLAYERS + p * 0x38
    parts[#parts + 1] = string.format("P%d controller %d flags %02X", p + 1, mem.u8(a + 2), mem.u8(a + 4))
  end
  t.note("Players: ", table.concat(parts, ", "))
  local p4 = PLAYERS + 3 * 0x38
  if mem.u8(p4 + 2) ~= 0 or mem.u8(p4 + 4) & 1 ~= 0 then
    for p = 0, 2 do
      local a = PLAYERS + p * 0x38
      if mem.u8(a + 2) == 0 then mem.set_u8(a + 2, mem.u8(p4 + 2)) end -- (P4's controller instead)
      mem.set_u8(a + 4, mem.u8(a + 4) | 1)
    end
    mem.set_u8(p4 + 2, 0)
    mem.set_u8(p4 + 4, mem.u8(p4 + 4) & ~1)
    t.note("(P4 made the human on controller 1)")
  end
  t.screenshot("Shiver Blossom Shore, turn 1")
  t.save_state("TestStates/mp3w-sbs-turn1-ws-" .. tostring(config.widescreen) .. ".st")
end

-- The map on Shiver Blossom Shore: made, drawn, freed; made again after a save state made while it's being made
local function sbs_map_test()
  t.load_state("TestStates/mp3w-sbs-turn1-ws-" .. tostring(config.widescreen) .. ".st")
  wait_for_human_turn()
  t.wait(120)
  t.screenshot("before the map")
  open_map()
  check_map("map")
  close_map("map closed")
  if not config.sharper_custom_board_maps then return end
  -- Again, with a state saved while it's shown, loaded after the map was closed: shown from the state's memory
  open_map()
  check_map("map (again)")
  t.save_state("TestStates/mp3w-sbs-map-shown.st")
  close_map("map closed (again)")
  t.load_state("TestStates/mp3w-sbs-map-shown.st")
  t.wait(30)
  local s = map_state()
  t.check(s.buffer ~= 0 and maps.buffer_valid(s), "the loaded state's map isn't there")
  local c = map_crc()
  t.note("Loaded with the map shown: buffer ", hex(s.buffer), ", tiles' CRC ", c and hex(c) or "none")
  t.screenshot("map (loaded)")
  close_map("map closed (loaded)")
end

-- An original board's map: the game's own (Chilly Waters, from the D tests' state, made with widescreen off)
local function maps_original_board_test()
  if config.widescreen then
    t.note("(skipped: the state is made with widescreen off)")
    return
  end
  t.load_state(STATE_CHILLY_TURN_1)
  wait_for_human_turn()
  t.wait(120)
  -- Whether the temporary heap has room for the buffer the ROM is read through (it doesn't in this state: then
  -- neither the D plugin nor the port can read the background when the map opens, and the game's map is drawn)
  V().room = nil
  t.once(SLEEP, function()
    local b = call_game(MALLOC, {0x10000})
    V().room = b ~= 0
    if b ~= 0 then call_game(FREE, {b}) end
  end)
  t.wait_until(function() return V().room ~= nil end, "the temporary heap's check", 120)
  t.wait(10)
  open_map()
  t.wait(120)
  local s = map_state()
  if config.sharper_custom_board_maps then
    local m = s.maps[s.background_dir]
    t.note("Chilly Waters: background ", s.background_dir, ", map ", s.map_dir, ", known ", tostring(m ~= nil),
           ", custom ", tostring(m and m.columns ~= 0))
    if V().room then
      t.check(m and m.columns == 0, "an original board's background wasn't recognized")
    else
      t.note("(no 64 KB free in the temporary heap: the background isn't read, as in the D plugin)")
      t.check(m == nil or m.columns == 0, "an original board's background counted as a custom board's")
    end
    t.check(s.buffer == 0, "a map was made for an original board")
  end
  t.screenshot("Chilly Waters' map")
  close_map("Chilly Waters' map closed")
end

M.tests = {
  {name = "ws_boot", run = boot_test, timeout = 60 * 60 * 2},
  {name = "ws_d_states", run = d_states_test, timeout = 60 * 60 * 5},
  {name = "maps_original_board", run = maps_original_board_test, timeout = 60 * 60 * 10},
  {name = "sbs_board", run = sbs_board_test, timeout = 60 * 60 * 20},
  {name = "sbs_map", run = sbs_map_test, timeout = 60 * 60 * 20},
}

return M
