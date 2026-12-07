-- The custom spaces, for the custom_spaces, lucky_spaces and reveal_hidden_blocks
-- features (each loads this module; its setup runs with any of them on): some Blue Spaces become other kinds
-- (mario_party's mp_custom_spaces: custom_spaces' ratios) or Lucky Spaces (lucky_spaces), drawn with textures of their
-- own, and the hidden blocks, kept off Lucky Spaces and drawn gold on the last turns (reveal_hidden_blocks).
local mp = require "mario_party"
local game = require "mario_party_2"
local shared = require "mp_custom_spaces"

local M = {}
local SP, LUCKY, HIDDEN = game.SPACE, game.LUCKY, game.HIDDEN

-- The settings: the ratios, in increasing order of space type, the Lucky Spaces' ratio,
-- and the turns the hidden blocks are shown on
M.ratios = {}
if config.custom_spaces then
  for _, r in ipairs({{SP.RED, "red"}, {SP.HAPPENING, "happening"}, {SP.CHANCE, "chance"}, {SP.ITEM, "item"},
                      {SP.BANK, "bank"}, {SP.BATTLE, "battle"}, {SP.BOWSER, "bowser"}}) do
    local ratio = config[r[2] .. "_space_ratio"] or 0
    if ratio > 0 then M.ratios[#M.ratios + 1] = {r[1], ratio} end
  end
end
M.lucky_ratio = config.lucky_spaces and (config.lucky_space_ratio or 0) or 0
M.reveal_turns = config.reveal_hidden_blocks and (config.reveal_hidden_blocks_on_remaining_turns or 0) or 0

-- Whether the game has custom spaces (then the hidden blocks are kept off Lucky Spaces too)
M.active = #M.ratios > 0 or M.lucky_ratio > 0 or M.reveal_turns > 0

M.options = {ratios = M.ratios, lucky_ratio = M.lucky_ratio, LUCKY = LUCKY, is_solid = game.is_solid, BLUE = SP.BLUE,
             keep = {[SP.STAR] = true, [SP.BLACK_STAR] = true}, min_type = SP.START, max_type = SP.BABY_BOWSER}

-- The textures (assets: 32x32 pixels, 4 bytes each, red, green, blue, alpha): a Lucky Space, and the gold space (a
-- revealed hidden block: the Blue Space texture, recolored gold)
local LUCKY_SPACE_TEXTURE = asset("lucky_space.rgba")
local GOLD_SPACE_TEXTURE = asset("gold_space.rgba")

-- The US version's words where it hooks (see mp.known_code), and the temporary heap's functions. Where any isn't, the
-- features that use this module are off (each with its warning): no spaces change, and none are drawn differently.
M.CODE = {{0x80077AA8, 0x00008021}, {0x800540B0, 0x27BDFFD8}, {0x80054460, 0x8C820000}, {0x8005448C, 0x8C820000},
          {0x80054474, 0xC4540000}, {0x800546B4, 0x92220001}, {0x80054810, 0x1440FF0F}, {0x800542FC, 0x27BDFF48},
          {0x80040E74, 0x27BDFFE8}, {0x80040E98, 0x27BDFFE8}}
local FEATURES = {}
for _, f in ipairs({"custom_spaces", "lucky_spaces", "reveal_hidden_blocks"}) do
  if config[f] then FEATURES[#FEATURES + 1] = f end
end

-- Whether the code is the US version's (with a warning for each feature that uses this module, the first time it isn't)
function M.known_code()
  local known = true
  for _, f in ipairs(FEATURES) do known = mp.known_code(f, M.CODE) and known end
  return known
end

local S = saved {
  -- The custom spaces' textures, in the board's temporary heap (0: none). They're made with the heap, and their
  -- addresses are state, which save states have (as they have the heap). A save state that has none (made without
  -- these features) gets them when the spaces are next drawn.
  lucky_texture = 0,
  gold_texture = 0,
  allocating = false,
  code_known = false, -- Whether the code is the US version's, as the spaces were last drawn (for the hooks within)
}

function M.setup()
  if not M.active then return end
  for _, f in ipairs(FEATURES) do mp.check_code_at_boot(f, M.CODE) end
  shared.install()
  on_exec_done(0x80077AA8, M.temp_heap_made)
  on_write(game.data, "coinHiddenBlock", M.coin_block_placed)
  on_write(game.data, "starHiddenBlock", M.star_block_placed)
  on_exec(0x800540B0, M.high_res_textures)
  on_exec_done(0x80054460, M.space_texture)
  on_exec_done(0x8005448C, M.space_texture)
  on_exec_done(0x80054474, M.space_scale)
  on_exec_done(0x800546B4, M.space_type)
  on_exec(0x80054810, M.space_types)
  on_exec(0x800542FC, M.render_spaces)
end

-- Whether space i is a Lucky Space
function M.is_lucky(i)
  return i >= 0 and saved_of("mp_custom_spaces").spaces[i + 1] == LUCKY
end

-- Finish making the temp heap
function M.temp_heap_made()
  S.lucky_texture = 0
  S.gold_texture = 0
  if mp.is_board_scene() and M.known_code() then M.allocate_textures() end
end

local function make_texture(texture)
  local ptr = mp.malloc_temp(#texture + 0x10)
  if not mem.valid(ptr) then return 0 end -- (no room for it)
  mem.write_bytes(ptr + 0x10, texture)
  return ptr
end

function M.allocate_textures()
  if S.allocating then return end
  local needLucky = S.lucky_texture == 0
  local needGold = M.reveal_turns > 0 and S.gold_texture == 0
  if not needLucky and not needGold then return end
  S.allocating = true
  if needLucky then S.lucky_texture = make_texture(LUCKY_SPACE_TEXTURE) end
  if needGold then S.gold_texture = make_texture(GOLD_SPACE_TEXTURE) end
  S.allocating = false
end

-- The hidden blocks (Coin and Star): the game places each on a Blue Space it picks (func_80064DA8), picking again
-- while the space is -1. Like Mario Party 3, they're kept off Lucky Spaces, so a revealed block never hides one.
local function hidden_blocks_on() return game.data.flags9 & 0x40 ~= 0 end

local function hidden_block_allowed(i, other)
  local d = game.data
  if i < 0 or i >= d.spaceCount or i == other or game.space(i).type ~= SP.BLUE or M.is_lucky(i) then
    return false
  end
  for j = 0, math.min(d.noHiddenBlockSpaceCount, 16) - 1 do
    if d.noHiddenBlockSpaces[j] == i then return false end
  end
  return true
end

local function any_allowed(other)
  for i = 0, game.data.spaceCount - 1 do
    if hidden_block_allowed(i, other) then return true end
  end
  return false
end

-- A block on a space that isn't allowed moves to a random one that is (field: coinHiddenBlock or starHiddenBlock)
local function move_hidden_block(field, other)
  local d = game.data
  local block = d[field]
  if block < 0 or hidden_block_allowed(block, other) then return end
  local choices = {}
  for i = 0, d.spaceCount - 1 do
    if hidden_block_allowed(i, other) then choices[#choices + 1] = i end
  end
  if #choices > 0 then d[field] = choices[random.int(#choices)] end
end

-- A space it picks that isn't allowed becomes -1, so it picks again (if any space is allowed: if none is, it would
-- never stop)
local function reject_hidden_block(block, other)
  if not mp.is_board_scene() or block < 0 or hidden_block_allowed(block, other) then return end
  if any_allowed(other) then return -1 end
end

function M.coin_block_placed(block) return reject_hidden_block(block, game.data.starHiddenBlock) end
function M.star_block_placed(block) return reject_hidden_block(block, game.data.coinHiddenBlock) end

local function revealed(i)
  local d = game.data
  return mp.remaining_turns() <= M.reveal_turns and hidden_blocks_on() and
         (i == d.coinHiddenBlock or i == d.starHiddenBlock)
end

-- Force high res space textures on the full map view
function M.high_res_textures()
  if mp.is_board_scene() and M.known_code() then gpr.a0 = 0 end
end

-- The space render function (func_800542FC) draws each type s4 in turn (0x80054810 loops while it's below 18), with
-- that type's texture (0x80054460, 0x8005448C), at its scale (f20, from a table of 18 for the board's view), each space
-- s2 whose type (0x800546B4) is s4. Lucky Spaces and revealed hidden blocks are drawn as types of their own, after the
-- game's, with their own textures at a Blue Space's scale.
function M.space_texture()
  if not mp.is_board_scene() or not S.code_known then return end
  local type = gpr.s4
  if type == LUCKY then gpr.v0 = S.lucky_texture
  elseif type == HIDDEN then gpr.v0 = S.gold_texture end
end

-- f20 = the scale, from the table at 108(sp)
function M.space_scale()
  if gpr.s4 < LUCKY or not mp.is_board_scene() or not S.code_known then return end
  fpr.f20 = mem.f32(mem.u32(gpr.sp + 108) + 4 * SP.BLUE)
end

-- (each space's type, for each type drawn: about 2000 times a frame)
function M.space_type()
  if gpr.v0 ~= SP.BLUE or not S.code_known or not mp.is_board_scene() then return end
  local i = gpr.s2
  if revealed(i) then
    gpr.v0 = HIDDEN
  elseif saved_of("mp_custom_spaces").spaces[i + 1] == LUCKY then
    gpr.v0 = LUCKY
  end
end

function M.space_types()
  if mp.is_board_scene() and S.code_known then gpr.v0 = gpr.s4 <= HIDDEN and 1 or 0 end
end

-- Space render function
function M.render_spaces()
  if not mp.is_board_scene() then return end
  S.code_known = M.known_code()
  if not S.code_known then return end
  if mem.valid(game.data.spaces) then shared.assign(M.options) end
  if hidden_blocks_on() then
    move_hidden_block("coinHiddenBlock", game.data.starHiddenBlock)
    move_hidden_block("starHiddenBlock", game.data.coinHiddenBlock)
  end
  M.allocate_textures() -- (allocating stops it calling back into itself)
end

return M
