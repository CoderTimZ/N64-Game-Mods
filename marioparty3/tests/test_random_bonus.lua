-- random_bonus: the end of the game's 3 bonus stars are picked at random from those named (and someone has a stat for),
-- and announced by their names
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local players, game = h.players, h.game
local B = game.BONUS

local STATS = {"minigameCoins", "maxCoins", "happeningSpaces", "redSpaces", "blueSpaces", "chanceSpaces",
               "bowserSpaces", "battleSpaces", "itemSpaces", "bankSpaces", "gameGuySpaces"}

-- (from mp3/end/transition: the stats are final, the bonus stars are picked as FINISH_BOARD starts) Only P3 has stats,
-- for Red, Blue and Item Spaces (and P1 has 1 Blue Space)
local function set_stats()
  for i = 0, 3 do
    for _, stat in ipairs(STATS) do players[i][stat] = 0 end
  end
  players[2].redSpaces, players[2].blueSpaces, players[2].itemSpaces = 3, 5, 2
  players[0].blueSpaces = 1
end

-- The award messages: 0x1403 + 5 * i introduces the i-th bonus star
local AWARDS = {0x1403, 0x1408, 0x140D}

-- Waits until the k-th award's message is loaded, and shown a moment
local function wait_award(loaded, k, max)
  t.wait_until(function() return loaded[AWARDS[k]] ~= nil end, string.format("award %d (0x%04X)", k, AWARDS[k]), max)
  t.wait(40)
end

M.tests = {
  -- The picks are the 3 bonus stars someone has a stat for, and the awards name them (by their settings' names)
  {name = "random_bonus.picks", config = {random_bonus = true}, state = "mp3/end/transition", seconds = 20,
   run = function()
    local loaded = h.capture_messages()
    set_stats()
    wait_award(loaded, 3, 3200)
    t.screenshot("the third bonus star")
    local bonus = state_of("mp_lib.mp_random_bonus").bonus
    t.eq(#bonus, 3, "bonus stars picked")
    local picked = {}
    for _, b in ipairs(bonus) do picked[b] = true end
    t.check(picked[B.RED] and picked[B.BLUE] and picked[B.ITEM], "the picks aren't Red, Blue and Item Spaces")
    local names = {[B.RED] = "Unlucky", [B.BLUE] = "Blue", [B.ITEM] = "Item"} -- (the settings' defaults)
    for k, id in ipairs(AWARDS) do
      local text = loaded[id] or ""
      t.note(string.format("0x%04X: %s", id, text))
      t.check(text:find(names[bonus[k] or -1] or "?", 1, true),
              string.format("0x%04X doesn't name the %s Star", id, tostring(names[bonus[k] or -1])))
    end
  end},

  -- The awards go by the picked stats: P3 wins all 3 (the game's own, Minigame, Coin and ? Spaces, would be 4-way
  -- ties), which they have by the ranking
  {name = "random_bonus.winner", config = {random_bonus = true}, state = "mp3/end/transition", seconds = 20,
   run = function()
    set_stats()
    local stars = {}
    for i = 0, 3 do stars[i] = players[i].stars end
    h.ranked()
    for i = 0, 3 do
      t.eq(players[i].stars - stars[i], i == 2 and 3 or 0, "P" .. (i + 1) .. "'s bonus stars")
    end
  end},

  -- With fewer than 3 named, the game's own bonus stars stay (and their messages)
  {name = "random_bonus.few_names", state = "mp3/end/transition", seconds = 20,
   config = {random_bonus = true, bonus_minigame = "", bonus_coin = "", bonus_happening = "", bonus_red = "",
             bonus_chance = "", bonus_bowser = "", bonus_battle = "", bonus_bank = "", bonus_game_guy = "",
             bonus_lucky = ""}, run = function()
    local loaded = h.capture_messages()
    set_stats()
    wait_award(loaded, 1, 2400)
    t.screenshot("the first bonus star")
    t.check(#state_of("mp_lib.mp_random_bonus").bonus < 3, "bonus stars were picked")
    local text = loaded[AWARDS[1]]
    t.note("0x1403: ", text)
    t.check(text:find("Mini-Game", 1, true) and not text:find("Blue Star", 1, true),
            "0x1403 isn't the game's Minigame Star")
  end},
}

return M
