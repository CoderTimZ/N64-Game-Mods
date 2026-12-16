-- superstars_minigames (with a bingo address: tests never connect): the round's roulette shows Mario Party Superstars
-- minigames and lands on one, the bingo page gets it (a "superstars" message), and the board waits on a message until
-- the results come from the bingo site; then the rules screen and the minigame are skipped for the results screen
local t = require "rmg.test"
local h = require "mp3_test"
local json = require "rmg.json"
local superstars = require "superstars_minigames"

local M = {}

local data, game, players = h.data, h.game, h.players

local ON = h.bingo{superstars_minigames = true}
local WAITING = 2 -- (the feature's phase while the board waits for the results)
local SET_MESSAGE = 0x8005B43C -- func_8005B43C(window, message): the roulette's entries get their names

local function s() return state_of("superstars_minigames") end

local NAMES = {}
for n, g in ipairs(superstars.GAMES) do NAMES[g[2]] = n end

-- The names the roulette's entries showed from the feature's buffer, until the board waits for the results: those
-- names, and the "superstars" message sent then
local function until_waiting()
  local v = test.vars()
  v.shown = {}
  test.on_exec(SET_MESSAGE, function()
    local buffer = s().name_buffer
    if buffer ~= 0 and gpr.a1 >= buffer and gpr.a1 < buffer + 64 * 5 then
      local name = h.mp.unformat_text(mem.string(gpr.a1, 64)):gsub("<[%u_]+>", "")
      if not v.shown[name] then
        v.shown[name] = true
        v.shown[#v.shown + 1] = name
        if #v.shown == 1 then v.first = test.frame() end
      end
    end
  end)
  -- (the names are set as the roulette is made; it's open 140 frames later)
  t.wait_until(function() return v.first and test.frame() >= v.first + 140 end, "the roulette's names", 600)
  t.screenshot("the roulette")
  t.wait_until(function() return s().phase == WAITING end, "the Superstars message", 1200)
  t.note("Superstars minigame: ", superstars.GAMES[s().game][2], "; the roulette showed ",
         table.concat(v.shown, ", "))
  return v.shown, h.sent().superstars
end

-- Let the CPUs arrange a duel on turn 1, then set who plays as the duel roulette starts.
local function duel(first_cpu, second_cpu)
  h.all_cpu()
  local space = h.reachable_spaces(game.SPACE.BLUE)[1]
  h.put(1, h.find_reachable(space))
  h.move_before(0, space)
  h.force_roll(1)
  h.watch_landing()
  test.on_exec_done(0x800E11C0, function()
    h.set_cpu(0, first_cpu)
    h.set_cpu(1, second_cpu)
  end)
  t.wait_until(function() return #s().duelists == 2 end, "the duel roulette", 2400)
  t.eq(s().duelists, {0, 1}, "the duelists")
  h.sent()
  for i = 1, 120 do
    if test.vars().landed then break end
    h.steps("A")
  end
  local landed = h.wait_landing(60)
  t.eq(game.minigame_type(landed.game), game.MINIGAME_TYPE.DUEL, "the roulette type")
end

local function cpu_duel(name, first_cpu, second_cpu)
  return {name = "superstars_minigames." .. name, config = h.bingo{superstars_minigames = true, always_duel = true},
          state = "mp3/chilly/turn1", seconds = 30, run = function()
    duel(first_cpu, second_cpu)
    t.wait_until(function() return data.currentScene == h.SCENE.MINIGAME_RULES or game.is_minigame_scene(data.currentScene) end,
                 "the MP3 duel", 900)
    t.eq(s().phase, 0, "the Superstars phase")
    t.check(s().queues[tostring(game.MINIGAME_TYPE.DUEL)] == nil, "the Superstars duel queue advanced")
    t.check(h.sent().superstars == nil, "a Superstars message")
  end}
end

M.tests = {
  cpu_duel("cpu_first", true, false),
  cpu_duel("cpu_second", false, true),
  cpu_duel("both_cpu", true, true),
  {name = "superstars_minigames.human_duel", config = h.bingo{superstars_minigames = true, always_duel = true},
   state = "mp3/chilly/turn1", seconds = 30, run = function()
    duel(false, false)
    t.wait_until(function() return s().phase == WAITING end, "the Superstars message", 900)
    t.check(s().game >= 90 and s().game <= 94, "not a Superstars duel")
    t.eq(h.sent().superstars.category, "DUEL", "the bingo message")
  end},
  -- The roulette shows Superstars 4-player minigames and lands on one of them, the bingo page gets it, and the board
  -- waits for its results
  {name = "superstars_minigames.picks", config = ON, state = "mp3/chilly/round_end", seconds = 20,
   run = function()
    local shown, m = until_waiting()
    local name = superstars.GAMES[s().game][2]
    t.check(s().game >= 1 and s().game <= 53, name .. " isn't a 4-player Superstars minigame")
    t.eq(#shown, 5, "the roulette's Superstars names")
    local found = false
    for _, n in ipairs(shown) do
      t.check(NAMES[n] and NAMES[n] <= 53, "the roulette showed " .. n)
      found = found or n == name
    end
    t.check(found, "the roulette didn't show " .. name)
    t.note("its message: ", json.encode(m))
    t.check(m and m.game == name and m.category == game.MINIGAME_TYPE_NAMES[game.MINIGAME_TYPE.FOUR_PLAYER] and
            #m.players == 4 and m.submitted == false, "the superstars message isn't the pick")
    t.wait(300)
    t.screenshot("the Superstars message")
    t.check(s().phase == WAITING and game.is_board_scene(), "the board didn't wait for the results")
  end},

  -- Results for another minigame, or that don't fit, are ignored; the right ones skip to the results screen with
  -- their coins, and the bingo page gets that they came
  {name = "superstars_minigames.results", config = ON, state = "mp3/chilly/round_end", seconds = 20,
   run = function()
    until_waiting()
    local name = superstars.GAMES[s().game][2]
    local function ignored(message, what)
      h.from_site(message)
      t.check(not s().has_results and s().phase == WAITING, what .. " were taken")
    end
    ignored({type = "superstars-results", game = "Not This Minigame", coins = {10, 0, 25, 5}}, "another's results")
    ignored({type = "superstars-results", game = name, coins = {1, 2, 3}}, "3 players' coins")
    ignored({type = "superstars-results", game = name, winner = 1}, "a duel's results")
    h.sent()
    h.from_site({type = "superstars-results", game = name, coins = {10, 0, 25, 5}})
    t.check(s().has_results, "the results weren't taken")
    local m = h.sent().superstars
    t.check(m and m.submitted == true, "the bingo page didn't get that the results came")
    local rules = false
    t.wait_until(function()
      rules = rules or data.currentScene == h.SCENE.MINIGAME_RULES
      return data.currentScene == h.SCENE.MINIGAME_RESULTS
    end, "the results screen", 1200)
    t.check(not rules, "the rules screen wasn't skipped")
    for i = 0, 3 do t.eq(players[i].gameCoinsMain, ({10, 0, 25, 5})[i + 1], "P" .. (i + 1) .. "'s coins") end
    t.wait(120)
    t.screenshot("the results")
  end},

  -- Without the bingo address, the roulette is MP3's
  {name = "superstars_minigames.no_address", config = {superstars_minigames = true},
   state = "mp3/chilly/round_end", run = function()
    h.watch_landing()
    h.wait_landing()
    t.wait(200)
    t.eq(s().phase, 0, "the feature's phase")
    t.check(h.sent().superstars == nil, "a superstars message")
    t.check(game.minigame_type(test.vars().landed.game) == game.MINIGAME_TYPE.FOUR_PLAYER, "not a 4-player game")
  end},

  -- With the address but Connect to Bingo off, the roulette is MP3's
  {name = "superstars_minigames.not_connected", config = {superstars_minigames = true, bingo_url = "ws://test"},
   state = "mp3/chilly/round_end", run = function()
    h.watch_landing()
    h.wait_landing()
    t.wait(200)
    t.eq(s().phase, 0, "the feature's phase")
    t.check(h.sent().superstars == nil, "a superstars message")
    t.check(game.minigame_type(test.vars().landed.game) == game.MINIGAME_TYPE.FOUR_PLAYER, "not a 4-player game")
  end},
}

return M
