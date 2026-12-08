-- improve_last_five_turns_bonus: the Last Five Turns event's bonus is never Baby Bowser or Whomp, and its present is
-- 10 to 30 coins
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, SCENE = h.data, h.players, h.SCENE

M.states = {
  -- The Last Five Turns event, as it starts (a game of 6 turns, after turn 1's round, played by 4 computers)
  {name = "mp3/improve_last_five_turns_bonus/event", from = "mp3/chilly/turn1", version = 1, make = function()
    data.totalTurns = 6
    h.all_cpu()
    h.play_until(function() return data.currentScene == SCENE.LAST_FIVE_TURNS end, "the Last Five Turns event")
  end},
}

local STATE = "mp3/improve_last_five_turns_bonus/event"

-- The event to its end: each player's coins won ([i]), and the present's message (0x4308), with a screenshot
local function play_event()
  local loaded = h.capture_messages()
  local coins = {}
  for i = 0, 3 do coins[i] = players[i].coins end
  h.play_until(function() return loaded[0x4308] ~= nil end, "the present's message", 1500)
  t.wait(40)
  t.screenshot("the present")
  h.play_until(function() return data.currentScene ~= SCENE.LAST_FIVE_TURNS end, "the event's end", 1500)
  local won = {}
  for i = 0, 3 do won[i] = players[i].coins - coins[i] end
  t.note("0x4308: ", loaded[0x4308])
  t.note("coins won: ", won[0], " ", won[1], " ", won[2], " ", won[3])
  return won, loaded[0x4308]
end

-- The game's checks for Baby Bowser (0x80107260) and Whomp (0x80106A80) as the event picks its bonus: v0 (1: not
-- them), after the feature's hooks
local function bonus_checks()
  local checks = {}
  for _, a in ipairs({0x80107260, 0x80106A80}) do
    test.on_exec(a, function() checks[#checks + 1] = {a, gpr.v0} end)
  end
  return checks
end

M.tests = {
  -- The predicted winner gets a present of 10, 20 or 30 coins, and the message says how many
  {name = "improve_last_five_turns_bonus.present", config = {improve_last_five_turns_bonus = true}, state = STATE,
   frames = 3000, seconds = 30, run = function()
    local won, text = play_event()
    local bonus = state_of("improve_last_five_turns_bonus").bonus
    t.check(bonus == 10 or bonus == 20 or bonus == 30, "the present is " .. tostring(bonus) .. " coins")
    local winners = 0
    for i = 0, 3 do
      if won[i] ~= 0 then
        winners = winners + 1
        t.eq(won[i], bonus, "P" .. (i + 1) .. "'s coins won")
      end
    end
    t.eq(winners, 1, "players who won coins")
    t.check((text or ""):find("present of <YELLOW><OUTLINE>" .. bonus .. " coins", 1, true),
            "0x4308 doesn't say the present is " .. bonus .. " coins")
  end},

  -- The bonus checks say "not Baby Bowser or Whomp"
  {name = "improve_last_five_turns_bonus.no_baby_bowser_or_whomp", config = {improve_last_five_turns_bonus = true},
   state = STATE, frames = 1500, seconds = 20, run = function()
    local checks = bonus_checks()
    h.play_until(function() return #checks >= 2 end, "the bonus checks", 1200)
    for _, c in ipairs(checks) do t.eq(c[2], 1, string.format("v0 at %08X", c[1])) end
  end},

  -- (off: the game's present, 10 coins, and its checks: v0 2 and 0 in this state)
  {name = "improve_last_five_turns_bonus.off", state = STATE, frames = 3000, seconds = 30, run = function()
    local checks = bonus_checks()
    local won = play_event()
    for _, c in ipairs(checks) do t.note(string.format("v0 at %08X: %d", c[1], c[2])) end
    local total = 0
    for i = 0, 3 do total = total + won[i] end
    t.eq(total, 10, "the coins won")
  end},
}

return M
