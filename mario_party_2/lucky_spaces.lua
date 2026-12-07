-- Lucky Spaces: landing on one gives a random item (lucky_space_item_chance, if the
-- player has room) or more coins than a Blue Space, and counts for the Lucky Star. mp2_custom_spaces makes them and draws
-- them; the detailed results' Lucky Spaces column is lucky_results_column's.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"
local spaces = require "mp2_custom_spaces"
local column = require "lucky_results_column"
local rrandom = require "rmg.random"

local M = {}
local SP, ITEM = game.SPACE, game.ITEM

M.item_chance = config.lucky_space_item_chance or 0.5

-- The items a Lucky Space gives, by how far into the game it is (the first, middle and last third of the turns)
local function weights(w)
  local t = {}
  for k, item in ipairs({ITEM.MUSHROOM, ITEM.SKELETON_KEY, ITEM.PLUNDER_CHEST, ITEM.BOWSER_BOMB, ITEM.DUELING_GLOVE,
                         ITEM.WARP_BLOCK, ITEM.GOLDEN_MUSHROOM, ITEM.BOO_BELL, ITEM.BOWSER_SUIT, ITEM.MAGIC_LAMP}) do
    t[item] = w[k]
  end
  return t
end
M.ITEM_WEIGHTS_EARLY = weights({22, 9, 7, 4, 7, 15, 12, 8, 10, 6})
M.ITEM_WEIGHTS_MID = weights({18, 10, 9, 4, 9, 10, 15, 9, 9, 7})
M.ITEM_WEIGHTS_END = weights({13, 8, 7, 4, 12, 7, 18, 13, 7, 11})

-- The board's item shop event routine starts with these words
local ITEM_SHOP_ROUTINE = {
  0x27BDFF90, 0xAFBF0068, 0xAFB50064, 0xAFB40060,
  0xAFB3005C, 0xAFB20058, 0xAFB10054, 0xAFB00050,
  0x3C148010, 0x269493A8, 0x0C01770F, 0x2404FFFF,
  0x0040A821, 0x3C038010, 0x846393C6, 0x24020004,
  0x10620169, 0x2404FFFF, 0x2405FFFF, 0x0C01775A,
}

-- The US version's words where it hooks (see mp.known_code), with mp2_custom_spaces' (which draws the spaces)
local CODE = {{0x80065AA4, 0xA242002E}, {0x800557C8, 0x8C510020}, {0x80066318, 0x0C01328D}, {0x800662F0, 0x144000AF},
              {0x800557F0, 0x1040002C}, table.unpack(spaces.CODE)}
-- ... and the item shop routine's, where it hooks and jumps (offsets in the routine)
local SHOP_CODE = {{0x048, 0x2405FFFF}, {0x06C, 0x3C048010}, {0x10C, 0x2842000A}, {0x404, 0x24040001},
                   {0x414, 0x82020000}, {0x418, 0x00021080}}

local S = saved {
  counts = {0, 0, 0, 0},   -- Each player's Lucky Space count (player i at i + 1)
  shop_routines = {},      -- Each board scene's item shop event routine (by the scene as text; 0: none found)
  shop_routine = 0,        -- The one giving the item now
  skip_coins_hook = 0,     -- The hooks of a Lucky Space's item (on_exec_once; 0: none)
  look_hook = 0,
  message_hook = 0,
  give_hook = 0,
}

function M.setup()
  if M.lucky_ratio() <= 0 then return end
  mp.check_code_at_boot(NAME, CODE)
  on_write(game.data, "currentScene", M.clear_counts)
  on_exec(0x80065AA4, M.count_lucky_space)
  on_exec_done(0x800557C8, M.lucky_space_event)
  on_exec(0x80066318, M.lucky_coins)
  column.install()
end

function M.lucky_ratio() return spaces.lucky_ratio end

-- A new game starts the counts again (as a board starts)
function M.clear_counts(scene)
  if scene == game.SCENE.START_BOARD then S.counts = {0, 0, 0, 0} end
end

-- Whether a player is on a Lucky Space
local function on_lucky_space(i)
  local s = game.space_index(i)
  return s >= 0 and s < game.data.spaceCount and game.space(s).type == SP.BLUE and spaces.is_lucky(s)
end

-- Increment the Lucky Space count (instead of the Blue Space count, v0)
function M.count_lucky_space()
  local i = mp.current_player()
  if not mp.is_board_scene() or not on_lucky_space(i) or not mp.known_code(NAME, CODE) then return end
  gpr.v0 = gpr.v0 - 1
  local counts = S.counts
  counts[i + 1] = counts[i + 1] + 1
end

-- A space's events run (s0 = the space, s3 = the activation, s1 = its event, if it has one): a Lucky Space gives an item
-- by running the board's item shop event on it, with the shop's look and message skipped and a random item given.
-- Otherwise the Blue Space's coins (more of them: see lucky_coins).
function M.lucky_space_event()
  if not mp.is_board_scene() then return end
  local d = game.data
  local space = gpr.s0
  if space >= d.spaceCount or game.space(space).type ~= SP.BLUE then return end
  if gpr.s3 ~= 3 then return end
  if gpr.s1 ~= 0 then return end -- The space already has an event defined
  if not spaces.is_lucky(space) or not mp.known_code(NAME, CODE) then return end
  if game.items_full(mp.current_player()) or random.float() >= M.item_chance then return end -- Give coins

  S.skip_coins_hook = on_exec_once(0x800662F0, M.skip_coins)
  on_exec_once(gpr.ra, M.lucky_space_event_done)

  local scene = tostring(d.currentScene)
  if S.shop_routines[scene] == nil then
    local found = mem.find(table.unpack(ITEM_SHOP_ROUTINE))[1] or 0
    if found ~= 0 then -- (a custom board's routine that starts the same but isn't the US version's: as none found)
      local words = {}
      for k, w in ipairs(SHOP_CODE) do words[k] = {found + w[1], w[2]} end
      if not mp.known_code(NAME .. " (its items)", words) then found = 0 end
    end
    S.shop_routines[scene] = found
  end
  local routine = S.shop_routines[scene]
  -- (no shop found: no coins and no item)
  if routine == 0 then return end

  local event
  for i = 0, d.spaceCount - 1 do
    local e = game.space(i).eventPtr
    if mem.valid(e) and mem.u32(e + 4) == routine then event = e; break end
  end
  if event == nil then return end
  gpr.s1 = event

  on_exec_once(0x800557F0, M.run_shop_event)
  S.shop_routine = routine
  on_exec_once(routine, M.shop_started)
end

function M.skip_coins() -- Skip giving coins
  gpr.v0 = 1
  S.skip_coins_hook = 0
end

function M.lucky_space_event_done()
  if S.skip_coins_hook ~= 0 then remove_hook(S.skip_coins_hook) end
  S.skip_coins_hook = 0
end

function M.run_shop_event() gpr.v0 = 3 end

function M.shop_started()
  local routine = S.shop_routine
  S.look_hook = on_exec_once(routine + 0x048, M.skip_shop_look)
  S.message_hook = on_exec_once(routine + 0x10C, M.skip_shop_message)
  S.give_hook = on_exec_once(routine + 0x414, M.give_item)
  on_exec_once(gpr.ra, M.shop_done)
end

function M.skip_shop_look() -- Skip the look at the shop animation
  S.look_hook = 0
  emu.jump(S.shop_routine + 0x06C)
end

function M.skip_shop_message() -- Skip the message box
  S.message_hook = 0
  emu.jump(S.shop_routine + 0x404)
end

-- Give a random item
function M.give_item()
  S.give_hook = 0
  emu.jump(S.shop_routine + 0x418)
  local d = game.data
  local weights
  if d.currentTurn <= d.totalTurns // 3 then
    weights = M.ITEM_WEIGHTS_EARLY
  elseif d.currentTurn <= d.totalTurns * 2 // 3 then
    weights = M.ITEM_WEIGHTS_MID
  else
    weights = M.ITEM_WEIGHTS_END
  end
  local item = rrandom.weighted(weights)
  gpr.v0 = item
  local i = mp.current_player()
  if i == nil then return end
  if config.carry_three_items and saved_of("carry_three_items") then
    local items = saved_of("carry_three_items").items[i + 1]
    items[#items + 1] = item
  else
    game.players[i].item = item
  end
end

function M.shop_done()
  for _, k in ipairs({"look_hook", "message_hook", "give_hook"}) do
    if S[k] ~= 0 then remove_hook(S[k]) end
    S[k] = 0
  end
end

-- Give extra coins on a Lucky Space (s0)
function M.lucky_coins()
  if not mp.is_board_scene() or not on_lucky_space(mp.current_player()) or not mp.known_code(NAME, CODE) then
    return
  end
  local choices = mp.remaining_turns() <= 5 and {12, 15, 20} or {7, 10, 12, 15, 20}
  gpr.s0 = choices[random.int(#choices)]
end

return M
