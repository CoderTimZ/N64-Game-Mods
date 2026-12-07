-- Random bonus stars (mario_party's mp_random_bonus), with Mario Party 3's stats and bonus star messages
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"
local shared = require "mp_random_bonus"

local M = {}
local SCENE, B = game.SCENE, game.BONUS
local LOADS_CODE = game.code(0x80108470, 0x801084B4, 0x80108898, 0x801088DC, 0x80108CC0, 0x80108D04)
local CODE = game.code(0x800EEA78)

-- The bonus stars that can be picked, and their names: the settings' (an empty name: never picked)
M.names = {}
for b = 0, 11 do
  local name = config["bonus_" .. game.BONUS_KEYS[b]:lower()]
  if name ~= nil and name ~= "" then M.names[b] = name end
end

function M.setup()
  -- Where the game loads a player's stat (by its index in s2) for each of its 3 bonus stars, into v1 and then v0
  local loads = {}
  for slot, pair in ipairs({{0x80108470, 0x801084B4}, {0x80108898, 0x801088DC}, {0x80108CC0, 0x80108D04}}) do
    loads[#loads + 1] = {pair[1], SCENE.FINISH_BOARD, slot - 1, true}
    loads[#loads + 1] = {pair[2], SCENE.FINISH_BOARD, slot - 1, false}
  end
  shared.install({bonuses = M.bonuses, stat = M.stat}, loads, false, "s2", game.BONUS_KEYS, NAME, LOADS_CODE)
  on_exec(0x800EEA78, M.no_game_bonus_stars)
  game.on_message_text(NAME, M.change_message)
end

-- (for mp_random_bonus; none on other versions)
function M.bonuses()
  local list = {}
  if not game.is_us() then return list end
  for b = 0, 11 do
    if M.names[b] then list[#list + 1] = b end
  end
  return list
end

function M.stat(i, type)
  return game.bonus_stat(i, type)
end

-- GetPlayerPlacementAtEndOfGame: without the game's own bonus stars
function M.no_game_bonus_stars()
  if mem.u32(0x800EE9E0) == 0x0C03BB2C and game.is_us() and mp.known_code(NAME, CODE) then gpr.v0 = 0 end
end

-- Text color of each bonus star's name
local COLORS = {[B.MINI_GAME] = "BLUE", [B.COIN] = "YELLOW", [B.HAPPENING] = "GREEN", [B.RED] = "RED",
                [B.BLUE] = "BLUE", [B.CHANCE] = "GREEN", [B.BOWSER] = "RED", [B.BATTLE] = "GREEN",
                [B.ITEM] = "GREEN", [B.BANK] = "GREEN", [B.GAME_GUY] = "GREEN", [B.LUCKY] = "BLUE"}

-- What a player did to win each bonus star (completes "This award goes to the person who ...")
local DESCRIPTIONS = {
  [B.MINI_GAME] = "has won the most coins in Mini-Games",
  [B.COIN] = "had the most coins at any one time during the game",
  [B.HAPPENING] = "landed on the most <GREEN><OUTLINE>? Spaces<NO_OUTLINE><RESET>",
  [B.RED] = "landed on the most <RED><OUTLINE>Red Spaces<NO_OUTLINE><RESET>",
  [B.BLUE] = "landed on the most <BLUE><OUTLINE>Blue Spaces<NO_OUTLINE><RESET>",
  [B.CHANCE] = "landed on the most <GREEN><OUTLINE>! Spaces<NO_OUTLINE><RESET>",
  [B.BOWSER] = "landed on the most <RED><OUTLINE>Bowser Spaces<NO_OUTLINE><RESET>",
  [B.BATTLE] = "landed on the most <GREEN><OUTLINE>Battle Spaces<NO_OUTLINE><RESET>",
  [B.ITEM] = "landed on the most <GREEN><OUTLINE>Item Spaces<NO_OUTLINE><RESET>",
  [B.BANK] = "landed on the most <GREEN><OUTLINE>Bank Spaces<NO_OUTLINE><RESET>",
  [B.GAME_GUY] = "landed on the most <GREEN><OUTLINE>Game Guy Spaces<NO_OUTLINE><RESET>",
  [B.LUCKY] = "landed on the most <BLUE><OUTLINE>Lucky Spaces<NO_OUTLINE><RESET>",
}

-- Bonus stars: 0x1402 introduces them, then each has 5 messages (0x1403, 0x1408, 0x140D): the award, then the winner,
-- or a 2-, 3- or 4-way tie
function M.change_message(id, text)
  local bonus = saved_of("mp_random_bonus").bonus
  if game.scene() ~= SCENE.FINISH_BOARD or #bonus < 3 or id < 0x1402 or id > 0x1411 then return text end
  if not mp.known_code(NAME, LOADS_CODE) then return text end -- (the stats shown are the game's)
  if id == 0x1402 then
    return game.window_text("Now, here are the <YELLOW><OUTLINE>Bonus Star<NO_OUTLINE><RESET> results.\n" ..
                            "Each winner will get one star.")
  end
  local i = (id - 0x1403) // 5
  local b = bonus[i + 1]
  local star = "<" .. COLORS[b] .. "><OUTLINE>" .. M.names[b] .. " Star"
  local case = (id - 0x1403) % 5
  if case == 0 then
    return game.window_text(({"Let's begin with the ", "Next, the ", "Finally, the "})[i + 1] .. star ..
                            "<NO_OUTLINE><RESET>.\n" ..
                            game.wrap_message("This award goes to the person who " .. DESCRIPTIONS[b] .. ".",
                                              game.message_text_width("This award goes to the person")))
  elseif case == 1 then
    return game.window_text("The " .. star .. "<NO_OUTLINE><RESET> award\ngoes to...<1>!")
  elseif case == 2 then
    return game.window_text("It's a tie! " .. star .. "<NO_OUTLINE><RESET>\nawards go to both\n<1> and <2>!")
  elseif case == 3 then
    return game.window_text("It's a three-way tie!\n" .. star .. "<NO_OUTLINE><RESET> awards\ngo to <1>,\n" ..
                            "<2> and <3>!")
  end
  return game.window_text("It's a four-way tie!!!\nAll four players are\n" .. star ..
                          "s<NO_OUTLINE><RESET>,\nso no stars will be awarded.")
end

return M
