-- superstars_mini_games (with a bingo address: tests never connect): the round's roulette shows Mario Party Superstars
-- mini-games and lands on one, the bingo page gets it (a "superstars" message), and the board waits on a message until
-- the results come from the bingo site; then the rules screen and the mini-game are skipped for the results screen
local t = require "rmg.test"
local h = require "mp3_test"
local json = require "rmg.json"
local superstars = require "superstars_mini_games"

local M = {}

local data, game, players = h.data, h.game, h.players

local ON = h.bingo{superstars_mini_games = true}
local WAITING = 2 -- (the feature's phase while the board waits for the results)
local SET_MESSAGE = 0x8005B43C -- func_8005B43C(window, message): the roulette's entries get their names

local function s() return t.state().superstars_mini_games end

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
  t.note("Superstars mini-game: ", superstars.GAMES[s().game][2], "; the roulette showed ",
         table.concat(v.shown, ", "))
  return v.shown, h.sent().superstars
end

M.tests = {
  -- The roulette shows Superstars 4-player mini-games and lands on one of them, the bingo page gets it, and the board
  -- waits for its results
  {name = "superstars_mini_games.picks", config = ON, state = "mp3/chilly/round_end", seconds = 20,
   run = function()
    local shown, m = until_waiting()
    local name = superstars.GAMES[s().game][2]
    t.check(s().game >= 1 and s().game <= 53, name .. " isn't a 4-player Superstars mini-game")
    t.eq(#shown, 5, "the roulette's Superstars names")
    local found = false
    for _, n in ipairs(shown) do
      t.check(NAMES[n] and NAMES[n] <= 53, "the roulette showed " .. n)
      found = found or n == name
    end
    t.check(found, "the roulette didn't show " .. name)
    t.note("its message: ", json.encode(m))
    t.check(m and m.game == name and m.category == game.MINI_GAME_TYPE_NAMES[game.MINI_GAME_TYPE.FOUR_PLAYER] and
            #m.players == 4 and m.submitted == false, "the superstars message isn't the pick")
    t.wait(300)
    t.screenshot("the Superstars message")
    t.check(s().phase == WAITING and game.is_board_scene(), "the board didn't wait for the results")
  end},

  -- Results for another mini-game, or that don't fit, are ignored; the right ones skip to the results screen with
  -- their coins, and the bingo page gets that they came
  {name = "superstars_mini_games.results", config = ON, state = "mp3/chilly/round_end", seconds = 20,
   run = function()
    until_waiting()
    local name = superstars.GAMES[s().game][2]
    local function ignored(message, what)
      h.from_site(message)
      t.check(not s().has_results and s().phase == WAITING, what .. " were taken")
    end
    ignored({type = "superstars-results", game = "Not This Mini-Game", coins = {10, 0, 25, 5}}, "another's results")
    ignored({type = "superstars-results", game = name, coins = {1, 2, 3}}, "3 players' coins")
    ignored({type = "superstars-results", game = name, winner = 1}, "a duel's results")
    h.sent()
    h.from_site({type = "superstars-results", game = name, coins = {10, 0, 25, 5}})
    t.check(s().has_results, "the results weren't taken")
    local m = h.sent().superstars
    t.check(m and m.submitted == true, "the bingo page didn't get that the results came")
    local rules = false
    t.wait_until(function()
      rules = rules or data.currentScene == h.SCENE.MINI_GAME_RULES
      return data.currentScene == h.SCENE.MINI_GAME_RESULTS
    end, "the results screen", 1200)
    t.check(not rules, "the rules screen wasn't skipped")
    for i = 0, 3 do t.eq(players[i].gameCoinsMain, ({10, 0, 25, 5})[i + 1], "P" .. (i + 1) .. "'s coins") end
    t.wait(120)
    t.screenshot("the results")
  end},

  -- Without the bingo address, the roulette is MP3's
  {name = "superstars_mini_games.no_address", config = {superstars_mini_games = true},
   state = "mp3/chilly/round_end", run = function()
    h.watch_landing()
    h.wait_landing()
    t.wait(200)
    t.eq(s().phase, 0, "the feature's phase")
    t.check(h.sent().superstars == nil, "a superstars message")
    t.check(game.mini_game_type(test.vars().landed.game) == game.MINI_GAME_TYPE.FOUR_PLAYER, "not a 4-player game")
  end},

  -- With the address but Connect to Bingo off, the roulette is MP3's
  {name = "superstars_mini_games.not_connected", config = {superstars_mini_games = true, bingo_url = "ws://test"},
   state = "mp3/chilly/round_end", run = function()
    h.watch_landing()
    h.wait_landing()
    t.wait(200)
    t.eq(s().phase, 0, "the feature's phase")
    t.check(h.sent().superstars == nil, "a superstars message")
    t.check(game.mini_game_type(test.vars().landed.game) == game.MINI_GAME_TYPE.FOUR_PLAYER, "not a 4-player game")
  end},
}

return M
