-- MP3 custom spaces. The board keeps its native space types for
-- movement, minigame colours and events. Use register_type to supply
-- a texture and landing behavior for a share of the Blue Spaces.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"
local shared = require "mp_lib.mp_extra_spaces"

local M = {}
local SP, LUCKY, HIDDEN = game.SPACE, game.LUCKY, game.HIDDEN
local SCENE = game.SCENE
-- The board code it hooks (and the temporary heap's), and the main code
local BOARD_CODE = game.code(0x800EAC70, 0x800EA6F4, 0x800EA4F0, 0x800EA838, 0x800EA8AC, 0x800EA970, 0x800EAA3C,
                             0x800EA830, 0x800EA834, 0x800EAC60, 0x800EAC64, 0x800EADB4, 0x800EADB8, 0x800EADBC,
                             0x800EADC0, 0x800FD774, 0x800FE258, 0x800FE29C, 0x800FE478, 0x80035934, 0x80035958)
local MAIN_CODE = game.code(0x800364A0, 0x8003592C)

-- On a board, with its US code
local check_code = mem.word_check and mem.word_check(game.code_of(game.MAIN_CODE, BOARD_CODE))
local gpr, blue = gpr, SP.BLUE
local u8, u16, u32 = mem.u8, mem.u16, mem.u32
local first_party, last_party = SCENE.CHILLY_WATERS_BOARD, SCENE.WALUIGIS_ISLAND_BOARD
local first_duel, last_duel = SCENE.GATE_GUY_BOARD, SCENE.BACKTRACK_BOARD
local function board()
  local scene = u32(0x800CE200)
  if not ((scene >= first_party and scene <= last_party) or (scene >= first_duel and scene <= last_duel)) then return false end
  if check_code and check_code() then return true end
  return game.is_us() and mp.known_code(NAME, BOARD_CODE)
end

-- The game and board events can change space types at any time. The
-- custom assignments change only on assignment or a single-use battle.
local stride = game.SPACE_SIZE
local function space_types()
  local at, count = u32(0x80105214) + 1, u16(0x80105210)
  if mem.column then return mem.column(at, count, stride) end
  local bytes = {}
  for i = 1, count do bytes[i] = string.char(mem.u8(at + (i - 1) * stride)) end
  return table.concat(bytes)
end

-- Ordinary conversions run in order of space type before registered types.
M.ratios = {}
if config.extra_spaces then
  for _, r in ipairs({{SP.RED, "red"}, {SP.HAPPENING, "happening"}, {SP.CHANCE, "chance"}, {SP.ITEM, "item"},
                      {SP.BANK, "bank"}, {SP.BATTLE, "battle"}, {SP.BOWSER, "bowser"}, {SP.GAME_GUY, "game_guy"}}) do
    local ratio = config[r[2] .. "_space_ratio"] or 0
    if ratio > 0 then M.ratios[#M.ratios + 1] = {r[1], ratio} end
  end
end
-- Register at module load so setup sees every package before allocating
-- ids. Names are stable across saves. The numbers are local to this game.
local definitions, ids, by_type = {}, {}, {}
local LEGACY_LUCKY = "marioparty3.lucky_spaces"
local last_type = HIDDEN
local LISTS, ROW = 0x801012C4, 128
local textures, formats, size

function M.register_type(def)
  assert(type(def) == "table" and type(def.name) == "string" and #def.name > 0, "space type needs a name")
  assert(not definitions[def.name], "duplicate space type " .. def.name)
  assert(type(def.texture) == "string" and #def.texture == 32 * 32 * 4, "expected a 32x32 RGBA texture")
  assert(type(def.ratio) == "number" and def.ratio >= 0 and def.ratio <= 1, "ratio must be between 0 and 1")
  for _, event in ipairs({"on_land", "on_count", "on_coins", "on_visitor"}) do
    assert(def[event] == nil or type(def[event]) == "function", event .. " must be a function")
  end
  definitions[def.name] = def
end

function M.type_id(name) return ids[name] end

local function resolve_types()
  local names = {}
  for name in pairs(definitions) do names[#names + 1] = name end
  table.sort(names)
  -- Row 16 is reserved for old Lucky assignments, 17 is a visual
  -- overlay. Other packages never choose or depend on row numbers.
  for _, name in ipairs(names) do
    local t = LUCKY
    if name ~= LEGACY_LUCKY then
      last_type = last_type + 1
      t = last_type
    end
    ids[name], by_type[t] = t, definitions[name]
  end
  assert(last_type < 128, "too many custom space types")
  textures = (last_type + 1) * ROW
  formats = textures + (last_type + 1) * 4
  size = formats + last_type + 1
  for t = LUCKY, last_type do
    local def = by_type[t]
    if def and def.ratio > 0 then
      M.options.blue_ratios[#M.options.blue_ratios + 1] = {t, def.ratio}
    end
  end
  M.custom = #M.ratios > 0 or #M.options.blue_ratios > 0 or M.reveal_turns > 0
  M.drawn = M.custom or config.single_use_battle_spaces == true
end

M.reveal_turns = config.reveal_hidden_blocks and (config.reveal_hidden_blocks_on_remaining_turns or 0) or 0
M.options = {ratios = M.ratios, blue_ratios = {}, is_solid = game.is_solid, BLUE = SP.BLUE,
             keep = {[SP.STAR] = true}, min_type = SP.START, max_type = SP.GAME_GUY}
local GOLD_SPACE_TEXTURE = asset("gold_space.rgba")

local S = state {
  space_lists = {},
  textures = {},
  type_names = {},
  board_names = {},
}

-- Disk saves may come from another set of mods. Rollback restores the
-- same set with the same ids, and never needs this translation.
local function bind_types(restored)
  local names = {}
  for t = LUCKY, last_type do
    if by_type[t] then names[t] = by_type[t].name end
  end
  if restored then
    local spaces = state_of("mp_lib.mp_extra_spaces").spaces
    for i = 1, #spaces do
      local old = spaces[i]
      if old >= LUCKY then
        local name = S.type_names[old] or (old == LUCKY and LEGACY_LUCKY)
        spaces[i] = ids[name] or mp.EXTRA_SPACE.LOCKED
      end
    end
  end
  S.type_names = names
end

-- Invalidate derived lists when a mod changes an assignment, including
-- when a Battle Space turns blue without changing the board number.
function M.assignments_changed()
  S.assigned_types, S.draw_types, S.checked_blocks, S.sample = nil, nil, nil, nil
end

function M.on_state_loaded()
  -- A disk save can have different packages, ids and texture bytes.
  -- Keep any in-flight return hook, but do not resume old custom rows.
  S.active = false
  S.space_lists = {}
  local remapped = {}
  for old, ptr in pairs(S.textures) do
    local t = old == HIDDEN and HIDDEN or ids[S.type_names[old]]
    if t and mem.valid(ptr) and mem.valid(ptr + 0x100F) then
      remapped[t] = ptr
      mem.write_bytes(ptr + 0x10, t == HIDDEN and GOLD_SPACE_TEXTURE or by_type[t].texture)
    end
  end
  S.textures = remapped
  bind_types(true)
  M.assignments_changed()
  S.draw_key, S.assigned = nil, nil -- caches from earlier versions
end

function M.setup()
  resolve_types()
  bind_types(false)
  on_exec(0x800EADC0, M.end_draw)
  if not M.drawn then return end
  shared.install()
  on_exec(0x800EA6F4, M.render_spaces)
  on_exec(0x800EA830, M.begin_draw)
  on_exec_done(0x8003592C, M.temp_heap_made)
  on_write(game.data, "currentScene", M.board_names_cleared)
  if not M.custom then return end
  on_exec(0x800364A0, M.read_board_names)
  on_exec(0x800EA4F0, M.high_res_map)
  if #M.options.blue_ratios > 0 then
    on_exec(0x800FD774, M.count_space)
    on_exec(0x800FE258, M.land)
    on_exec(0x800FE29C, M.coins)
    on_exec(0x800FE478, M.visitor)
  end
  for _, field in ipairs({"itemHiddenBlock", "coinHiddenBlock", "starHiddenBlock"}) do
    on_write(game.data, field, M.hidden_block_placed)
  end
end

-- Space i's custom value (EXTRA_SPACE.DEFAULT if none)
function M.get(i) return shared.get(i) end

local function is_custom(i)
  return by_type[shared.get(i)] ~= nil
end

-- --- Drawing ---

-- Each hidden block is an unsigned 16-bit index.
local function blocks()
  return (u16(0x800CC4E4) << 32) | (u16(0x800CE1C4) << 16) | u16(0x800D124E)
end

-- The native renderer (0x800EAC5C) reads 128 bytes per type, terminated
-- by FF. Board events can change a space after the game made its lists.
local function native_matches(at, lists)
  if not mem.valid(at) or not mem.valid(at + 16 * 128 - 1) then return false end
  for t = blue, SP.GAME_GUY do
    local list = lists[t + 1]
    if #list >= 128 or mem.bytes(at + t * 128, #list + 1) ~= string.char(table.unpack(list)) .. "\255" then
      return false
    end
  end
  return true
end

-- Allocate a row for every type followed by texture pointers and
-- texture formats. Only the custom types use the latter two tables.
local function valid_buffer(p)
  return p and mem.valid(p) and mem.valid(p + size - 1)
end

-- A custom board can have too many spaces of one type for a row. Only
-- that unusual case needs to override the individual byte loads.
local function slow_lists(needed)
  if needed and not S.overflow_hook then
    S.overflow_hook = on_exec_done(0x800EAC70, M.draw_space)
  elseif not needed and S.overflow_hook then
    remove_hook(S.overflow_hook)
    S.overflow_hook = nil
  end
end

function M.draw_space()
  if not S.original or not board() then return end
  local list = S.space_lists[gpr.s3 + 1]
  gpr.a0 = list and list[gpr.s2 + 1] or 0xFF
end

-- This point is after every early return. A save or rollback in the
-- middle of the pass restores the pointer, registers and S.original
-- together. Preserve the original lists for the rest of the game.
function M.begin_draw()
  if not S.active or not board() then return end
  local original = u32(LISTS)
  if original ~= S.draw_at or not mem.valid(original) or original == S.buffer then return end
  S.original = original
  mem.set_u32(LISTS, S.buffer)
end

-- After the native loop reaches type 16, resume it once for each
-- nonempty custom type. s7 indexes our texture pointers. sp+6C holds
-- the format table (0 means a full 32x32 RGBA image). Give the game
-- an actual entry for every custom type, then restore its stack slot.
function M.end_draw()
  if not S.original then return end
  local slot = gpr.sp + 0x6C
  if u32(LISTS) == S.buffer then
    local t = gpr.s3
    if S.active and t >= LUCKY then
      while t <= last_type and (not S.space_lists[t + 1] or #S.space_lists[t + 1] == 0) do t = t + 1 end
      if t <= last_type then
        if not S.formats then
          S.formats = u32(slot)
          mem.set_u32(slot, S.buffer + formats)
        end
        gpr.s3, gpr.v0 = t, t * 4
        gpr.s7 = S.buffer + textures
        emu.jump(0x800EA834)
        return
      end
    end
    mem.set_u32(LISTS, S.original)
  end
  if S.formats then
    mem.set_u32(slot, S.formats)
    S.formats = nil
  end
  S.original = nil
end

local function texture(t)
  local pixels = t == HIDDEN and GOLD_SPACE_TEXTURE or by_type[t].texture
  local ptr = S.textures[t]
  if not ptr then
    ptr = mp.malloc_temp(#pixels + 0x10)
    if not mem.valid(ptr) then return nil end
    S.textures[t] = ptr
    mem.write_bytes(ptr + 0x10, pixels)
  end
  return ptr
end

-- Only rebuild on assignment, layout, heap or visible-block changes.
local function prepare_lists(types, reveal)
  local at = u32(LISTS)
  if types == S.draw_types and reveal == S.draw_blocks and at == S.draw_at then return end
  S.draw_at, S.draw_types, S.draw_blocks = at, types, reveal
  local lists = {}
  for t = 1, last_type + 1 do lists[t] = {} end
  local extra = state_of("mp_lib.mp_extra_spaces").spaces
  local item, coin, star
  if reveal then
    item, coin, star = reveal >> 32, (reveal >> 16) & 0xFFFF, reveal & 0xFFFF
  end
  for i = 0, #types - 1 do
    local t = types:byte(i + 1)
    if t > SP.GAME_GUY then t = -1 end
    if t == blue then
      if i == item or i == coin or i == star then t = HIDDEN
      elseif by_type[extra[i + 1]] then t = extra[i + 1] end
    end
    if t >= 0 then table.insert(lists[t + 1], i & 0xFF) end
  end
  S.active = false
  local custom, any = {}, false
  for t = LUCKY, last_type do
    if #lists[t + 1] > 0 then custom[t + 1], any = lists[t + 1], true end
  end
  if not any and native_matches(at, lists) then
    slow_lists(false)
    S.space_lists = {}
    return
  end

  if not valid_buffer(S.buffer) or (S.capacity or 0) < size then
    S.buffer = mp.malloc_temp(size)
    S.capacity = size
  end
  if not valid_buffer(S.buffer) then
    S.draw_types = nil -- retry when memory is available
    return
  end
  local rows, overflow = {}, false
  for t = 0, last_type do
    local list = lists[t + 1]
    if #list >= ROW then overflow = true end
    local n = math.min(#list, ROW - 1)
    rows[t + 1] = string.char(table.unpack(list, 1, n)) .. string.rep("\255", ROW - n)
    if custom[t + 1] then
      local ptr = texture(t)
      if not ptr then
        S.draw_types = nil
        return
      end
      mem.set_u32(S.buffer + textures + t * 4, ptr)
    end
  end
  mem.write_bytes(S.buffer, table.concat(rows))
  mem.write_bytes(S.buffer + formats, string.rep("\0", last_type + 1))
  slow_lists(overflow)
  S.space_lists, S.active = overflow and lists or custom, true
end

local function validate_blocks(d, name)
  if not M.valid_hidden_index(d.itemHiddenBlock, "item") then d.itemHiddenBlock = M.random_hidden_index() end
  if not M.valid_hidden_index(d.coinHiddenBlock, "coin") then d.coinHiddenBlock = M.random_hidden_index() end
  if not M.valid_hidden_index(d.starHiddenBlock, "star") then d.starHiddenBlock = M.random_hidden_index() end
  -- Cache only a valid layout. On very small boards the random search
  -- may have no candidate, so an unsuccessful placement must be retried.
  if M.valid_hidden_index(d.itemHiddenBlock, "item") and M.valid_hidden_index(d.coinHiddenBlock, "coin") and
      M.valid_hidden_index(d.starHiddenBlock, "star") then
    S.checked_blocks = blocks()
    S.checked_name = name
  else
    S.checked_blocks = nil
  end
end

-- Compare all fixed inputs in one call. The variable-length column
-- also catches changes from board events, even at the same address.
local sample = mem.reader and mem.reader({
  {0x800CE200, 4}, {0x800CD059, 3}, {0x80105210, 2}, {0x80105214, 4}, {LISTS, 4},
  {0x800CC4E4, 2}, {0x800CE1C4, 2}, {0x800D124E, 2},
})

-- The space render function: the extra spaces the board doesn't have yet are picked, and the hidden blocks moved
-- off the spaces they can't be on
function M.render_spaces()
  if S.sample and sample and S.sample == sample() and check_code and check_code() and S.draw_types == space_types() then
    return
  end
  S.sample = nil
  if not board() then return end
  local d = game.data
  local types
  if mem.valid(u32(0x80105214)) then
    types = space_types()
    if types ~= S.assigned_types or u8(0x800CD059) ~= shared.board() then
      shared.assign(M.options)
      M.assignments_changed()
      -- If assignment changed the source types, check again next pass.
      local actual = space_types()
      if types == actual then S.assigned_types = types end
      types = actual
    end
  end
  if not M.custom then
    if types then prepare_lists(types) end
    return
  end
  local name = M.current_board_name(u32(0x800CE200))
  if not types or blocks() ~= S.checked_blocks or name ~= S.checked_name then
    validate_blocks(d, name)
  end
  if types then
    local hidden = M.reveal_turns > 0 and u8(0x800CD05A) - u8(0x800CD05B) + 1 <= M.reveal_turns
    prepare_lists(types, hidden and blocks() or nil)
    if sample and S.draw_types and S.assigned_types and S.checked_blocks then S.sample = sample() end
  end
end

-- The temporary heap has just been reset.
function M.temp_heap_made()
  if not mp.known_code(NAME, MAIN_CODE) then return end
  S.textures = {}
  S.buffer, S.draw_types, S.active, S.sample = nil, nil, false, nil
end

-- Force high res space textures on the full map view
function M.high_res_map()
  if board() then gpr.a0 = 0 end
end

-- --- The hidden blocks ---

function M.board_names_cleared(scene)
  S.space_lists, S.draw_types, S.active, S.sample = {}, nil, false, nil
  if scene == SCENE.CASTLE_GROUNDS then S.board_names = {} end
end

-- The castle grounds' board names (12: the Party and Duel mode boards'), after "Not bad at all."
function M.read_board_names()
  if game.scene() ~= SCENE.CASTLE_GROUNDS or #S.board_names > 0 or not mp.known_code(NAME, MAIN_CODE) then return end
  local result = mem.find(0x0A4E6F74, 0x20626164, 0x20617420, 0x616C6C85, 0x19FF0000) -- "Not bad at all."
  if #result == 0 then return end
  local c = result[1] + 20
  local names = {}
  for _ = 1, 12 do
    local skipped = 0
    while mem.valid(c) and mem.u8(c) <= 0x1F and skipped < 256 do
      c = c + 1
      skipped = skipped + 1
    end
    local name = {}
    while mem.valid(c) and mem.u8(c) >= 0x20 and #name < 256 do
      name[#name + 1] = string.char(mem.u8(c))
      c = c + 1
    end
    names[#names + 1] = mp.unformat_text(table.concat(name))
  end
  S.board_names = names
end

-- The current board's name (nil if not on a board)
function M.current_board_name(scene)
  if not scene then
    scene = game.scene()
    if not game.is_board_scene(scene) then return nil end
  end
  local index
  if scene <= SCENE.WALUIGIS_ISLAND_BOARD then
    index = scene - SCENE.CHILLY_WATERS_BOARD
  else
    index = scene - SCENE.GATE_GUY_BOARD + 6
  end
  return S.board_names[index + 1] or "N/A"
end

-- Luma's Playground (a custom board) keeps its hidden blocks where it puts them
local function lumas_playground_hidden_index(index)
  if M.current_board_name() ~= "Luma's Playground" then return false end
  return index == 0xFFFF or index == 98 or index == 103 or index == 107
end

-- Whether a hidden block can be on a space: a Blue Space that isn't a Lucky Space or another block's (exclude: the
-- block being placed, "item", "coin" or "star")
function M.valid_hidden_index(index, exclude)
  if lumas_playground_hidden_index(index) then return true end
  local d = game.data
  if index >= d.spaceCount then return false end
  if game.space(index).type ~= SP.BLUE then return false end
  if is_custom(index) then return false end
  if exclude ~= "item" and index == d.itemHiddenBlock then return false end
  if exclude ~= "coin" and index == d.coinHiddenBlock then return false end
  if exclude ~= "star" and index == d.starHiddenBlock then return false end
  return true
end

function M.random_hidden_index()
  local selection = {}
  for i = 0, game.data.spaceCount - 1 do
    if M.valid_hidden_index(i) and not lumas_playground_hidden_index(i) then
      selection[#selection + 1] = i
    end
  end
  if #selection == 0 then return 0xFFFF end
  return selection[random.int(#selection)]
end

-- Wherever the game places a hidden block, it's placed on a random space it can be on instead
function M.hidden_block_placed(index)
  if not game.is_board_scene() or lumas_playground_hidden_index(index) then return end
  return M.random_hidden_index()
end

-- The board, CPU and minigame colour logic still see Blue Spaces.
-- Dispatch custom behavior at the game's count and landing decisions.
local function landed()
  if not board() then return end
  local i = game.data.currentSpaceIndex
  if i >= game.data.spaceCount or game.space(i).type ~= blue then return end
  return by_type[shared.get(i)], i
end

function M.count_space()
  local def, i = landed()
  if def and def.on_count and def.on_count(i, mp.current_player()) then
    gpr.v0 = (gpr.v0 - 1) & 0xFFFFFFFF
  end
end

function M.land()
  local def, i = landed()
  if not def or not def.on_land then return end
  local t = def.on_land(i, mp.current_player())
  if t ~= nil then
    assert(t == SP.BLUE or t == SP.ITEM or t == SP.RED, "expected a Blue, Red or Item landing")
    gpr.v0 = t
  end
end

function M.coins()
  local def, i = landed()
  if def and def.on_coins then
    local coins = def.on_coins(i, mp.current_player(), gpr.s0)
    if coins ~= nil then gpr.s0 = coins end
  end
end

function M.visitor()
  local def, i = landed()
  if def and def.on_visitor then
    local visitor = def.on_visitor(i, mp.current_player())
    if visitor ~= nil then gpr.v0 = visitor end
  end
end

return M
