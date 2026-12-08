-- items_on_final_turn: on the final turn, Item Spaces still give items and Item Shops still sell. (The game's: the
-- shop says message 0x3B03 instead of Toad's greeting 0x3B00, and an Item Space says 0x3C01 and gives nothing.)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, game = h.data, h.players, h.game

M.states = {
  -- P1 (a computer; everyone is) has rolled a 1 on turn 1, and walks to an Item Space
  {name = "mp3/items_on_final_turn/item_space", from = "mp3/chilly/turn1", version = 1, make = function()
    h.all_cpu()
    local spaces = h.reachable_spaces(game.SPACE.ITEM)
    t.check(#spaces > 0, "no Item Space can be reached in one step")
    h.move_before(0, spaces[1])
    h.force_roll(1)
    t.wait_until(function() return h.steps_left() == 1 end, "the roll", 60 * 30)
  end},
}

-- Whether message id is loaded before P1's turn ends
local function says(id)
  local messages = h.watch_messages()
  local seen = false
  t.wait_until(function()
    for _, m in ipairs(messages) do if m.id == id then seen = true end end
    return data.currentPlayerIndex ~= 0
  end, "P2's turn", 60 * 30)
  return seen
end

local function first_item() return players[0].items[0] end

-- Whether P1 gets an item before their turn ends
local function got_item()
  h.watch_messages()
  t.wait_until(function() return first_item() ~= game.ITEM.NONE or data.currentPlayerIndex ~= 0 end,
               "an item or P2's turn", 60 * 60)
  return first_item() ~= game.ITEM.NONE
end

M.tests = {
  -- The final turn: P1 passes the Item Shop (Toad's), which opens, and the computer shops
  {name = "items_on_final_turn.shop", config = {items_on_final_turn = true},
   state = "mp3/shop/walking", run = function()
    data.currentTurn = data.totalTurns
    h.toads_shop()
    h.say_yes()
    t.check(got_item(), "P1 didn't buy an item")
    t.check(h.condition("msg=0x3B00")(), "the shop didn't greet P1")
  end},

  {name = "items_on_final_turn.shop_off", state = "mp3/shop/walking", run = function()
    data.currentTurn = data.totalTurns
    h.toads_shop()
    t.check(says(0x3B03), "the shop didn't say it's closed")
    t.eq(first_item(), game.ITEM.NONE, "P1's item")
  end},

  -- The final turn: P1 lands on an Item Space, which gives an item or starts an Item Mini-Game (the game's random pick)
  {name = "items_on_final_turn.item_space", config = {items_on_final_turn = true},
   state = "mp3/items_on_final_turn/item_space", seconds = 20, run = function()
    data.currentTurn = data.totalTurns
    local messages = h.watch_messages()
    t.wait_until(function()
      return first_item() ~= game.ITEM.NONE or h.mp.is_mini_game_scene() or data.currentPlayerIndex ~= 0
    end, "an item, a mini-game or P2's turn", 60 * 30)
    t.check(first_item() ~= game.ITEM.NONE or h.mp.is_mini_game_scene(), "no item and no Item Mini-Game")
    for _, m in ipairs(messages) do t.check(m.id ~= 0x3C01, "the Item Space said it's the final turn") end
    t.note(first_item() ~= game.ITEM.NONE and "Item: " .. game.ITEM_KEYS[first_item()]
           or "Mini-game: " .. h.scene_name(data.currentScene))
    t.wait(60)
    t.screenshot("the item or Item Mini-Game")
  end},

  {name = "items_on_final_turn.item_space_off", state = "mp3/items_on_final_turn/item_space", run = function()
    data.currentTurn = data.totalTurns
    t.check(says(0x3C01), "the Item Space didn't say it's the final turn")
    t.eq(first_item(), game.ITEM.NONE, "P1's item")
  end},
}

return M
