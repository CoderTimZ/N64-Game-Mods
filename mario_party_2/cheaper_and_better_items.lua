-- Cheaper and better items: items cost 5 coins less, players with 5 coins can
-- shop, and every item is for sale all game
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"

local M = {}
local SP = game.SPACE

-- The US version's words where it hooks (see mp.known_code), and where an Item Space reads the turn
local CODE = {{0x8009DB18, 0xAC620000}, {0x800663C8, 0x86E30008}}

function M.setup()
  mp.check_code_at_boot(NAME, CODE)
  for item = game.ITEM.MUSHROOM, game.ITEM.MAGIC_LAMP do
    on_read(game.data.itemPrices, item, M.cheaper)
  end
  for i = 0, 3 do on_read(game.players[i], "coins", M.shop_coins) end
  on_exec_done(0x8009DB18, M.shop_text)
  on_read(game.data, "currentTurn", M.last_turns)
end

-- An item's price, 5 coins less (as a byte: a price below 5 would wrap)
function M.cheaper(price)
  if mp.is_board_scene() and price ~= 0 and mp.known_code(NAME, CODE) then return (price - 5) & 0xFF end
end

-- Whether the current player is on an Arrow Space (an Item Shop's)
local function at_shop()
  local space = game.space_of(mp.current_player())
  return space ~= nil and space.type == SP.ARROW
end

-- Allow players with 5 or more coins to shop: a read of coins followed by SLTI $T, $S, 10 gets 5 more
function M.shop_coins(coins)
  if not mp.is_board_scene() or not at_shop() then return end
  if mem.u32(emu.pc() + 4) & 0xFC00FFFF == 0x2800000A and mp.known_code(NAME, CODE) then
    return (coins + 5) & 0xFFFF
  end
end

-- Update the prices in the shop's dialog box (v0: its length, a3: its text)
local START = "\x0B\x1A\x1A\x1A\x1AWhich \x0FItem"
function M.shop_text()
  if not mp.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local length = gpr.v0
  if length < 16 or length >= 0x7FF then return end
  if mem.bytes(gpr.a3, 16) ~= START then return end
  local text = mem.bytes(gpr.a3, length)
  for _, r in ipairs({{"x 10", "x  5"}, {"x 15", "x 10"}, {"x 20", "x 15"}, {"x 25", "x 20"}, {"x 30", "x 25"}}) do
    text = text:gsub(r[1], r[2])
  end
  mem.write_bytes(gpr.a3, text)
end

-- Make items available at all times: at a shop, and when an Item Space (at 0x800663C8) reads the turn, it's the
-- second-to-last
function M.last_turns(turn)
  if not mp.is_board_scene() then return end
  local space = game.space_of(mp.current_player())
  if space == nil then return end
  if (space.type == SP.ARROW or emu.pc() == 0x800663C8) and mp.known_code(NAME, CODE) then
    return (game.data.totalTurns - 1) & 0xFFFF
  end
end

return M
