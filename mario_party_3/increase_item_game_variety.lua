-- The item mini-games have 5 random common items
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
local rrandom = require "rmg.random"

local M = {}
local MINI_GAME_RULES = game.SCENE.MINI_GAME_RULES
local CODE = game.code(0x80106CE8, 0x80106E90)

function M.setup()
  on_exec(0x80106CE8, M.choose_items)
  on_exec(0x80106E90, M.help_screen)
end

-- The help screen shows the items in order of their names, item i at 3 * i % 5
local function populate_help_screen()
  local d = game.data
  local items = {}
  for i = 0, 4 do items[#items + 1] = d.itemMiniGameItems[i] end
  table.sort(items, function(a, b) return (game.ITEM_KEYS[a] or "") < (game.ITEM_KEYS[b] or "") end)
  for i, item in ipairs(items) do d.itemMiniGameHelpScreenItems[3 * (i - 1) % 5] = item end
end

function M.choose_items()
  if game.scene() ~= MINI_GAME_RULES or not mp.known_code(NAME, CODE) then return end
  local common = {}
  for item = game.ITEM.MUSHROOM, game.ITEM.WACKY_WATCH do
    if game.is_common(item) then common[#common + 1] = item end
  end
  rrandom.shuffle(common)
  for i = 1, 5 do game.data.itemMiniGameItems[i - 1] = common[i] end
  populate_help_screen()
end

function M.help_screen()
  if game.scene() == MINI_GAME_RULES and mp.known_code(NAME, CODE) then populate_help_screen() end
end

return M
