-- random_bonus: the end of the game's three bonus stars are picked from the named ones, their messages name them, and
-- they go to the players with the most of each. From the fade to the bonus scene, through its three bonus stars
-- (the last given before message 255).
local t = require "rmg.test"
local h = require "mp1_test"

local M = {}

local game, mp = h.game, h.mp
local B = game.BONUS

-- Only the Red, Blue and Mushroom Stars named (as "Unlucky", "Blue" and "Mushroom")
local CONFIG = {random_bonus = true, bonus_minigame = "", bonus_coin = "", bonus_happening = "", bonus_red = "Unlucky",
                bonus_blue = "Blue", bonus_minigame_space = "", bonus_chance = "", bonus_mushroom = "Mushroom",
                bonus_bowser = ""}

-- Red Spaces: P2 the most; Blue Spaces: P2 and P3; Mushroom Spaces: P2, P3 and P4; the game's own (Game, Coin,
-- Happening): P1
local STATS = {[B.RED] = {1, 5, 0, 0}, [B.BLUE] = {3, 9, 9, 3}, [B.MUSHROOM] = {0, 2, 2, 2},
               [B.MINIGAME] = {200, 0, 0, 0}, [B.COIN] = {60, 10, 10, 10}, [B.HAPPENING] = {4, 0, 0, 0}}

-- The bonus star messages (264-278) as loaded, after the features changed them: [id] = text (game bytes)
local function watch_bonus_messages()
  local loaded, id = {}, 0
  test.on_exec(h.MESSAGE_LOADER, function() id = gpr.a0 & 0xFFFF end)
  test.on_exec(0x8005B824, function()
    if id < 264 or id > 278 or not game.is_bonus_scene() then return end
    local text = mem.string(gpr.s0, 512)
    loaded[id] = text:sub(1, (text:find("\xFF", 1, true) or #text + 1) - 1)
  end)
  return loaded
end

local function contains(list, x)
  for _, v in ipairs(list) do if v == x then return true end end
  return false
end

M.tests = {
  -- The three named bonus stars are picked; each one's messages (the award, then the winner or the tie) name it; the
  -- players with the most of each get it (a tie: each of them)
  {name = "random_bonus.picks", config = CONFIG, state = "mp1/dk/finish", seconds = 20, run = function()
    h.set_stats(STATS)
    local messages = watch_bonus_messages()
    t.wait_until(function() return game.is_bonus_scene() end, "the bonus scene", 60)
    local picked = state_of("mp_lib.mp_random_bonus").bonus
    t.note("Picked ", t.show(picked))
    t.eq(#picked, 3, "the bonus stars picked")
    for _, b in ipairs({B.RED, B.BLUE, B.MUSHROOM}) do
      t.check(contains(picked, b), game.BONUS_KEYS[b] .. " wasn't picked")
    end
    t.wait_until(function() return messages[264] ~= nil end, "the first bonus star's message", 1200)
    t.wait(150)
    t.screenshot("the first bonus star")
    h.steps("mash:A:msg=255")
    local stars = h.bonus_stars()
    local names = {[B.RED] = "Unlucky", [B.BLUE] = "Blue", [B.MUSHROOM] = "Mushroom"}
    for id = 264, 278 do
      if messages[id] then
        local b = picked[(id - 264) // 5 + 1]
        local want = (mp.format_text(names[b] .. " Star"):gsub(" ", "\x10"))
        t.note("Message ", id, ": ", mp.unformat_text(messages[id]))
        t.check(messages[id]:find(want, 1, true) ~= nil, "message " .. id .. " doesn't name the " .. names[b] .. " Star")
      end
    end
    t.check(messages[264] and messages[269] and messages[274], "the three awards' messages weren't all loaded")
    t.eq(stars, {0, 3, 2, 1}, "the bonus stars")
  end},

  -- (the control: the game's own, the Game, Coin and Happening Stars, all P1's, by message 260, after the last one)
  {name = "random_bonus.off", state = "mp1/dk/finish", seconds = 20, run = function()
    h.set_stats(STATS)
    h.steps("mash:A:msg=260")
    t.wait(30)
    t.eq(h.bonus_stars(), {3, 0, 0, 0}, "the bonus stars")
  end},
}

return M
