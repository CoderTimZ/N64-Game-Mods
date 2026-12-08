-- increase_item_game_variety: an item mini-game's rules screen picks 5 different random common items for it, and its
-- help screen shows them in order of their names
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game = h.data, h.game

local CHOOSE_ITEMS = 0x80106CE8 -- (in the rules screen: the item mini-game's items are chosen)
local HELP_SCREEN = 0x80106E90

-- The round's roulette landed on an item mini-game (Hey, Batter, Batter!): its items, and the help screen's, once the
-- rules screen has chosen them
local function items_chosen()
  h.force_mini_game(game.MINI_GAME.HEY_BATTER_BATTER)
  local v = test.vars()
  test.on_exec_done(CHOOSE_ITEMS, function() v.chosen = v.chosen or test.frame() end)
  test.on_exec_done(HELP_SCREEN, function() v.help = v.help or test.frame() end)
  t.wait_until(function() return v.chosen and v.help and test.frame() >= v.help + 30 end, "the items", 2400)
  local items, help = {}, {}
  for i = 0, 4 do
    items[#items + 1] = data.itemMiniGameItems[i]
    help[#help + 1] = data.itemMiniGameHelpScreenItems[i]
  end
  local function names(list)
    local n = {}
    for _, item in ipairs(list) do n[#n + 1] = game.ITEM_KEYS[item] or tostring(item) end
    return table.concat(n, ", ")
  end
  t.note("items ", names(items), "; help screen ", names(help))
  return items, help
end

M.tests = {
  -- 5 different common items; the help screen has them by name, the i-th at 3 * i % 5
  {name = "increase_item_game_variety.common_items", config = {increase_item_game_variety = true},
   state = "mp3/chilly/round_end", run = function()
    local items, help = items_chosen()
    t.wait(150)
    t.screenshot("the rules screen")
    local seen = {}
    for _, item in ipairs(items) do
      t.check(game.is_common(item), "not a common item: " .. tostring(item))
      t.check(not seen[item], "twice: " .. tostring(game.ITEM_KEYS[item]))
      seen[item] = true
    end
    local sorted = {table.unpack(items)}
    table.sort(sorted, function(a, b) return game.ITEM_KEYS[a] < game.ITEM_KEYS[b] end)
    for i = 1, 5 do t.eq(help[3 * (i - 1) % 5 + 1], sorted[i], "the help screen's item " .. (3 * (i - 1) % 5)) end
  end},

  -- Without the feature, the game's own items, and its help screen has them in their order
  {name = "increase_item_game_variety.off", config = {}, state = "mp3/chilly/round_end", run = function()
    local items, help = items_chosen()
    for i = 1, 5 do t.eq(help[i], items[i], "the help screen's item " .. (i - 1)) end
  end},
}

return M
