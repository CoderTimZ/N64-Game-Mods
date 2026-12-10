-- random_bonus: the end of the game's 3 bonus stars are picked at random from those named (and someone has a stat for),
-- and announced by their names
local t = require "rmg.test"
local h = require "mp2_test"

local M = {}

local players, game = h.players, h.game
local B = game.BONUS

-- (the text up to its NUL)
local function unformat(bytes) return h.mp.unformat_text((bytes:gsub("%z.*", ""))) end

-- The messages loaded from now on, as loaded (after the features changed them): [id] = text (unformatted). The
-- message loader (0x80068CD4) reads the text into its buffer, s0 at 0x80068D10; it's read as the loader returns.
local function capture_messages()
  local loaded = {}
  test.on_exec(h.MESSAGE_LOAD, function()
    local id, ra = gpr.a0 & 0xFFFF, gpr.ra & 0xFFFFFFFF
    t.once(0x80068D10, function()
      local buffer = gpr.s0
      t.once(ra, function()
        if mem.valid(buffer) then loaded[id] = unformat(mem.bytes(buffer, 0x200)) end
      end)
    end)
  end)
  return loaded
end

-- Only P3 has stats, for Red, Blue and Item Spaces (and P1 has 1 Blue Space): the picks are those, and P3 wins them
local function stats()
  h.set_stats({[0] = {blueSpaces = 1}, [2] = {redSpaces = 3, blueSpaces = 5, itemSpaces = 2}})
end

-- The award messages: 0x5F8 + 5 * i introduces the i-th bonus star
local AWARDS = {0x5F8, 0x5FD, 0x602}

M.tests = {
  -- The picks are the 3 bonus stars someone has a stat for, and the awards name them (by their settings' names)
  {name = "random_bonus.picks", config = {random_bonus = true}, state = "mp2/board_end", seconds = 20,
   run = function()
    local loaded = capture_messages()
    stats()
    h.play_until(function() return loaded[AWARDS[3]] ~= nil end, "the third award", 5000)
    t.wait(40)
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
      t.check(text:find((names[bonus[k] or -1] or "?") .. " Star", 1, true),
              string.format("0x%04X doesn't name the %s Star", id, tostring(names[bonus[k] or -1])))
    end
  end},

  -- The awards go by the picked stats: P3 wins all 3 (the game's own, Minigame, Coin and ? Spaces, would be 4-way
  -- ties). P3 (0 stars, 10 coins) is first at the end only with all 3, and nobody else with any (2 stars, 50 coins).
  {name = "random_bonus.winner", config = {random_bonus = true}, state = "mp2/board_end", frames = 3500,
   seconds = 30, run = function()
    stats()
    for i = 0, 3 do players[i].stars, players[i].coins = i == 2 and 0 or 2, i == 2 and 10 or 50 end
    t.eq(h.end_order()[1], h.character_name(players[2].character), "the winner")
  end},

  -- With fewer than 3 named, the game's own bonus stars stay (and their messages)
  {name = "random_bonus.few_names", state = "mp2/board_end",
   config = {random_bonus = true, bonus_minigame = "", bonus_coin = "", bonus_happening = "", bonus_red = "",
             bonus_chance = "", bonus_bowser = "", bonus_battle = "", bonus_bank = "", bonus_lucky = ""},
   run = function()
    local loaded = capture_messages()
    stats()
    h.play_until(function() return loaded[AWARDS[1]] ~= nil end, "the first award", 5000)
    t.wait(40)
    t.screenshot("the first bonus star")
    t.check(#state_of("mp_lib.mp_random_bonus").bonus < 3, "bonus stars were picked")
    local text = loaded[AWARDS[1]]
    t.note("0x05F8: ", text)
    t.check(text:find("Mini-Game", 1, true) and not text:find("Blue Star", 1, true),
            "0x05F8 isn't the game's Minigame Star")
  end},
}

return M
