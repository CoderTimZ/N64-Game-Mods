-- The spaces the features change for the custom_spaces, lucky_spaces,
-- reveal_hidden_blocks and single_use_battle_spaces features (each loads this module; its setup runs with any of them
-- on): Blue Spaces turned into other kinds (mario_party's mp_custom_spaces: custom_spaces' ratios) or Lucky Spaces
-- (lucky_spaces), used Battle Spaces turned blue (single_use_battle_spaces), and the hidden blocks, kept off Lucky
-- Spaces and drawn gold on the last turns (reveal_hidden_blocks). Lucky Spaces and the revealed blocks are drawn with
-- textures of their own; landing on a Lucky Space gives more coins than a Blue Space, or works as an Item Space.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
local shared = require "mp_custom_spaces"

local M = {}
local SP, LUCKY, HIDDEN = game.SPACE, game.LUCKY, game.HIDDEN
local SCENE = game.SCENE
-- The board code it hooks (and the temporary heap's), and the main code
local BOARD_CODE = game.code(0x800EAC70, 0x800EA6F4, 0x800EA4F0, 0x800EA838, 0x800EA8AC, 0x800EA970, 0x800EAA3C,
                             0x800EADB8, 0x800FD774, 0x800FE258, 0x800FE29C, 0x800FE478, 0x80035934, 0x80035958)
local MAIN_CODE = game.code(0x800364A0, 0x8003592C)

-- On a board, with its US code
local function board() return game.is_board_scene() and mp.known_code(NAME, BOARD_CODE) end

-- The settings: the ratios, in increasing order of space type, the Lucky Spaces' ratio
-- and item chance, and the turns the hidden blocks are shown on
M.ratios = {}
if config.custom_spaces then
  for _, r in ipairs({{SP.RED, "red"}, {SP.HAPPENING, "happening"}, {SP.CHANCE, "chance"}, {SP.ITEM, "item"},
                      {SP.BANK, "bank"}, {SP.BATTLE, "battle"}, {SP.BOWSER, "bowser"}, {SP.GAME_GUY, "game_guy"}}) do
    local ratio = config[r[2] .. "_space_ratio"] or 0
    if ratio > 0 then M.ratios[#M.ratios + 1] = {r[1], ratio} end
  end
end
M.lucky_ratio = config.lucky_spaces and (config.lucky_space_ratio or 0) or 0
M.item_chance = config.lucky_space_item_chance or 0.333
M.reveal_turns = config.reveal_hidden_blocks and (config.reveal_hidden_blocks_on_remaining_turns or 0) or 0

-- Whether the game has custom spaces (then Lucky Spaces work, and the hidden blocks are moved off
-- them), and whether the spaces are drawn by their types as they are now (also with single_use_battle_spaces)
M.custom = #M.ratios > 0 or M.lucky_ratio > 0 or M.reveal_turns > 0
M.drawn = M.custom or config.single_use_battle_spaces == true

M.options = {ratios = M.ratios, lucky_ratio = M.lucky_ratio, LUCKY = LUCKY, is_solid = game.is_solid, BLUE = SP.BLUE,
             keep = {[SP.STAR] = true}, min_type = SP.START, max_type = SP.GAME_GUY}

-- The textures (assets: 32x32 pixels, 4 bytes each, red, green, blue, alpha): a Lucky Space, and the gold space (a
-- revealed hidden block)
local LUCKY_SPACE_TEXTURE = asset("lucky_space.rgba")
local GOLD_SPACE_TEXTURE = asset("gold_space.rgba")

local S = saved {
  space_lists = {}, -- Each type's spaces, as drawn (type t at t + 1; see draw_spaces)
  -- The textures, on the board's temporary heap (0: none). A save state made without these features has none: they're
  -- made when the spaces are next drawn.
  lucky_texture = 0,
  gold_texture = 0,
  board_names = {}, -- The boards' names, as the castle grounds show them (see current_board_name)
}

function M.setup()
  if not M.drawn then return end
  shared.install()
  on_exec_done(0x800EAC70, M.draw_spaces)
  on_exec(0x800EA6F4, M.render_spaces)
  if not M.custom then return end
  on_write(game.data, "currentScene", M.board_names_cleared)
  on_exec(0x800364A0, M.read_board_names)
  on_exec_done(0x8003592C, M.temp_heap_made)
  on_exec(0x800EA4F0, M.high_res_map)
  for _, a in ipairs({0x800EA838, 0x800EA8AC, 0x800EA970, 0x800EAA3C}) do on_exec_done(a, M.select_space_texture) end
  on_exec(0x800EADB8, M.drawn_types)
  on_exec(0x800FD774, M.count_lucky_space)
  on_exec(0x800FE258, M.lucky_space_item)
  on_exec(0x800FE29C, M.lucky_space_coins)
  on_exec(0x800FE478, M.lucky_space_visitor)
  for _, field in ipairs({"itemHiddenBlock", "coinHiddenBlock", "starHiddenBlock"}) do
    on_write(game.data, field, M.hidden_block_placed)
  end
end

-- Space i's custom value (CUSTOM_SPACE.DEFAULT if none)
function M.get(i) return shared.get(i) end

local function is_lucky(i)
  return saved_of("mp_custom_spaces").spaces[i + 1] == LUCKY
end

-- --- Drawing ---

-- The game draws the spaces from lists of each type's spaces (func_800EAC70 gives the space s2 of type s3), made when
-- the board loads, so a space changed since would still be drawn as it was: they're drawn by their types as they are
-- now instead (with Lucky Spaces and revealed hidden blocks as types of their own)
function M.draw_spaces()
  if not board() then return end
  local type, n = gpr.s3, gpr.s2
  if type == SP.BLUE and n == 0 then
    local lists = {}
    for t = 1, HIDDEN + 1 do lists[t] = {} end
    local d = game.data
    local reveal = M.reveal_turns > 0 and mp.remaining_turns() <= M.reveal_turns
    for i = 0, d.spaceCount - 1 do
      local t = game.space(i).type
      if t == SP.BLUE and reveal and (i == d.itemHiddenBlock or i == d.coinHiddenBlock or i == d.starHiddenBlock) then
        t = HIDDEN
      elseif t == SP.BLUE and is_lucky(i) then
        t = LUCKY
      end
      if t >= 0 and t <= HIDDEN then table.insert(lists[t + 1], i & 0xFF) end
    end
    S.space_lists = lists
  end
  local list = S.space_lists[type + 1]
  gpr.a0 = (list ~= nil and list[n + 1]) or 0xFF
end

-- The space render function: the custom spaces the board doesn't have yet are picked, and the hidden blocks moved
-- off the spaces they can't be on
function M.render_spaces()
  if not board() then return end
  if mem.valid(game.data.spaces) then shared.assign(M.options) end
  if not M.custom then return end
  local d = game.data
  if not M.valid_hidden_index(d.itemHiddenBlock, "item") then d.itemHiddenBlock = M.random_hidden_index() end
  if not M.valid_hidden_index(d.coinHiddenBlock, "coin") then d.coinHiddenBlock = M.random_hidden_index() end
  if not M.valid_hidden_index(d.starHiddenBlock, "star") then d.starHiddenBlock = M.random_hidden_index() end
  M.make_textures()
end

-- --- The textures ---

local function make_texture(texture)
  local ptr = mp.malloc_temp(#texture + 0x10)
  if not mem.valid(ptr) then return 0 end -- (no room for it)
  mem.write_bytes(ptr + 0x10, texture)
  return ptr
end

-- Finish making the temp heap: the board's textures (also made when the spaces are drawn without them: a save
-- state made without them would draw Lucky Spaces with no texture)
function M.temp_heap_made()
  S.lucky_texture = 0
  S.gold_texture = 0
  if board() and mp.known_code(NAME, MAIN_CODE) then M.make_textures() end
end

function M.make_textures()
  if S.lucky_texture == 0 then S.lucky_texture = make_texture(LUCKY_SPACE_TEXTURE) end
  if M.reveal_turns > 0 and S.gold_texture == 0 then S.gold_texture = make_texture(GOLD_SPACE_TEXTURE) end
end

-- Force high res space textures on the full map view
function M.high_res_map()
  if board() then gpr.a0 = 0 end
end

function M.select_space_texture()
  if not board() then return end
  local type = gpr.s3
  if type == LUCKY then gpr.v0 = S.lucky_texture
  elseif type == HIDDEN then gpr.v0 = S.gold_texture end
end

-- The types drawn: the game's and the custom ones
function M.drawn_types()
  if board() then gpr.v0 = gpr.s3 <= HIDDEN and 1 or 0 end
end

-- --- The hidden blocks ---

function M.board_names_cleared(scene)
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
function M.current_board_name()
  local scene = game.scene()
  if not game.is_board_scene(scene) then return nil end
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
  if is_lucky(index) then return false end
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

-- --- Landing on a Lucky Space ---

-- Whether the current player is on a Lucky Space
local function on_lucky_space()
  if not board() then return false end
  local i = game.data.currentSpaceIndex
  return i < game.data.spaceCount and is_lucky(i) and game.space(i).type == SP.BLUE
end

-- Increment the Lucky Space count instead of the Blue Space count (v0)
function M.count_lucky_space()
  if not on_lucky_space() then return end
  gpr.v0 = (gpr.v0 - 1) & 0xFFFFFFFF
  local p = mp.current_player()
  if p == nil then return end -- (not a player)
  local counts = saved_of("mario_party_3").lucky_counts
  counts[p + 1] = counts[p + 1] + 1
end

-- Trigger the Lucky Space: an Item Space, with the item chance
function M.lucky_space_item()
  if on_lucky_space() and random.float() < M.item_chance then gpr.v0 = SP.ITEM end
end

-- Give extra coins on a Lucky Space (s0: a Blue Space's 3, or 6 on the last turns)
function M.lucky_space_coins()
  if not on_lucky_space() then return end
  local coins = gpr.s0
  if coins == 3 then
    local choices = {7, 10, 12, 15, 20}
    gpr.s0 = choices[random.int(#choices)]
  elseif coins == 6 then
    local choices = {12, 15, 20}
    gpr.s0 = choices[random.int(#choices)]
  end
end

-- An Item Space's visitor on a Lucky Space: Toad or Baby Bowser, equally likely
function M.lucky_space_visitor()
  if on_lucky_space() then gpr.v0 = random.int(0, 1) end
end

return M
