-- Carry three items: players carry up to three items (computers one). The game's own
-- slot stays empty: its reads get the item it's after, and its writes go to the player's items.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"

local M = {}
local ITEM = game.ITEM
local NONE = ITEM.NONE

local S = saved {items = {{}, {}, {}, {}}} -- Each player's items (player i at i + 1), in the order the menu shows them

-- The US version's words where it hooks (see mp.known_code), and where the game reads the items for the Bowser Bomb
-- check and the player panel's icon
local CODE = {{0x8005600C, 0x27BDFFE8}, {0x8006661C, 0x1440004E}, {0x8004E984, 0x8022D2D9}, {0x8005EEA8, 0x8022D2D9}}

function M.setup()
  mp.check_code_at_boot(NAME, CODE)
  on_write(game.data, "currentScene", M.clear_items)
  for i = 0, 3 do
    on_write(game.players[i], "item", M.item_written, i)
    on_read(game.players[i], "item", M.item_read, i)
  end
  on_write(game.data, "itemMenuOpen", M.item_menu_written)
  on_exec(0x8005600C, M.key_declined)
  on_exec(0x8006661C, M.clear_bowser_bombs)
end

local function index_of(list, item)
  for k, v in ipairs(list) do
    if v == item then return k end
  end
  return nil
end

-- A new game starts without items
function M.clear_items(scene)
  if scene == game.SCENE.START_BOARD then S.items = {{}, {}, {}, {}} end
end

-- The game gives a player an item (or, in the item menu, uses theirs up: NONE): it goes to their items, and the slot
-- stays empty
function M.item_written(item, i)
  if not mp.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local items = S.items[i + 1]
  if game.data.itemMenuOpen ~= 0 then
    if item == NONE then
      if #items > 0 then table.remove(items, 1) end
    elseif #items == 0 then
      items[1] = item
    else
      items[1] = item
    end
  elseif item ~= NONE then
    items[#items + 1] = item
  end
  mp.send_player_info(i)
  return NONE
end

-- The game reads a player's (empty) slot: the item it's after (pc: the reading instruction)
function M.item_read(item, i)
  if not mp.is_board_scene() or item ~= NONE then return end
  local items = S.items[i + 1]
  if #items == 0 or not mp.known_code(NAME, CODE) then return end
  local pc = emu.pc()
  local d = game.data

  if pc == (d.plunderChestRoutinePtr + 0x354) & 0xFFFFFFFF then -- Randomize the item being plundered
    local k = random.int(1, #items)
    items[1], items[k] = items[k], items[1]
  end

  if d.itemMenuOpen ~= 0 then return items[1] end

  if mem.u32(pc + 4) == 0x24020001 then -- ADDIU V0, R0, 0x0001 (checking whether the item is a key, hopefully)
    local k = index_of(items, ITEM.SKELETON_KEY)
    if k then
      game.players[i].item = ITEM.SKELETON_KEY
      table.remove(items, k)
      return ITEM.SKELETON_KEY
    end
  end

  if index_of(items, ITEM.BOWSER_BOMB) then
    if i ~= d.currentPlayerIndex or pc == 0x8004E984 then -- (0x8004E984: the check for a Bowser Bomb)
      return ITEM.BOWSER_BOMB
    end
  end

  -- Anywhere else, a player reads as having an item only when they can't carry another, so the game still gives a
  -- human with 1 or 2 items more. (A Plunder Chest is used from the item menu: its victim's read returns the item
  -- shuffled first, above.)
  if game.items_full(i) or pc == 0x8005EEA8 then -- (0x8005EEA8: the icon on the player's panel)
    return items[1]
  end
end

-- Closing the item menu moves the item it showed to the end
function M.item_menu_written(open)
  if not mp.is_board_scene() or game.data.itemMenuOpen == 0 or open ~= 0 or not mp.known_code(NAME, CODE) then
    return
  end
  for i = 0, 3 do
    local items = S.items[i + 1]
    if #items > 1 then
      items[#items + 1] = table.remove(items, 1)
      mp.send_player_info(i)
    end
  end
end

-- After declining to use a key: it goes back to the player's items
function M.key_declined()
  if not mp.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  for i = 0, 3 do
    local p = game.players[i]
    if p.item ~= NONE then
      local items = S.items[i + 1]
      items[#items + 1] = p.item
      p.item = NONE
    end
  end
end

-- The game removes the Bowser Bombs: every one goes, and the first player who had one has it in the game's slot, for
-- the game to remove
function M.clear_bowser_bombs()
  if not mp.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local found = false
  for i = 0, 3 do
    local items = S.items[i + 1]
    local k = index_of(items, ITEM.BOWSER_BOMB)
    while k do
      table.remove(items, k)
      mp.send_player_info(i)
      if not found then
        game.players[i].item = ITEM.BOWSER_BOMB
        found = true
      end
      k = index_of(items, ITEM.BOWSER_BOMB)
    end
  end
end

return M
