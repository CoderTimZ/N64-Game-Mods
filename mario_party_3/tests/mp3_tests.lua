-- Mario Party 3's tests (test mode: see rmg.test), from the D plugins' test/mp3test.d (the widescreen and maps tests
-- are in mp3w_tests), plus tests of the features it didn't cover. ROM "Mario Party 3 (U) [!].z64"; each test says the
-- settings (N64TEST_CONFIG) it's for. States the tests make are saved under names of their own (mp3-lua-*).
local t = require "rmg.test"
local mp = require "mario_party"
local game = require "mario_party_3"
local json = require "rmg.json"
-- (feature modules, for their functions: they load with their features off, without their hooks)
local bingo_names_module = require "bingo_player_names"
local superstars_module = require "superstars_mini_games"

local M = {}

local SCENE, SP, PAD = game.SCENE, game.SPACE, t.PAD
local data, players, panels = game.data, game.players, game.panels

-- Chilly Waters, a new game of 20 turns (with bonuses, all mini-games), made from boot with the D plugin's options off:
-- turn 1, as P2's turn starts (P1's move is done). P1 Daisy, P2 Luigi, P4 Peach (computers, normal), P3 Mario
-- (human), 10 coins each but P1's 8.
local STATE_CHILLY_TURN_1 = "TestStates/mp3-chilly-turn1.st"

-- Board data the game's views don't have
local STEPS_LEFT  = 0x800D41C0 -- s32: steps left in the moving player's move (counts down on each solid space)
local CHAIN_COUNT = 0x80105212 -- u16
local CHAINS      = 0x80105218 -- Per chain: s16 length, s16, then a pointer to its s16 space indexes
local BATTLE_AMOUNTS = 0x80101E44 -- u16[5]: the battle roulette's coin amounts (0 cancels the battle)
local SLEEP = 0x8004F074       -- HuPrcVSleep: every game process calls it, a safe point for game calls
local REPEAT_CHECKS = {0x800DFED4, 0x800DFF40, 0x800DFF64, 0x800DFF78} -- The roulette's checks against repeats

local function V() return test.vars() end
local function scene_name(scene) return game.SCENE_NAMES[scene] or tostring(scene) end
local function character_name(c) return mp.CHARACTER_KEYS[c] or tostring(c) end
local function hex(v) return string.format("%08X", v) end
local function list(t_, f)
  local out = {}
  for i, v in ipairs(t_) do out[i] = f and f(v) or tostring(v) end
  return "[" .. table.concat(out, ", ") .. "]"
end

-- --- What the scripts send the bingo site (test.sent()) ---

-- What the scripts sent the bingo site in this test, decoded: count, players (each player's last player message, by
-- player 1-4) and last (the last message of each other type, by type)
local function sent()
  local s = V().sent
  for _, text in ipairs(test.sent()) do
    local m = json.decode(text)
    s.count = s.count + 1
    if type(m) == "table" and m.type == "player" then
      s.players[m.player] = m
    elseif type(m) == "table" and type(m.type) == "string" then
      s.last[m.type] = m
    else
      s.last.invalid = text
    end
  end
  return s
end

-- Forgets what the scripts sent so far
local function clear_sent()
  test.sent()
  V().sent = {count = 0, players = {}, last = {}}
end
local function contains(t_, x)
  for _, v in ipairs(t_) do
    if v == x then return true end
  end
  return false
end
local function arg_value(key) return string.match(t.arg() or "", key .. "=([^%s]+)") end
local function near(count, total, expected, slack) return math.abs(count / total - expected) <= slack end

local function describe()
  local parts = {}
  for i = 0, 3 do
    local p = players[i]
    parts[#parts + 1] = string.format("P%d %s %dc %ds%s", i + 1, character_name(p.character), p.coins, p.stars,
                                      mp.is_cpu(i) and " CPU" or "")
  end
  return string.format("%s, turn %d/%d, P%d's turn: ", scene_name(data.currentScene), data.currentTurn,
                       data.totalTurns, data.currentPlayerIndex + 1) .. table.concat(parts, ", ")
end

-- --- The board ---

-- The board's chains exist only while a board is loaded: these check the game's pointers before following them
local function valid(a) return a >= 0x80000000 and a < 0x80800000 end
local function chain_count() return valid(mem.u32(CHAINS)) and mem.u16(CHAIN_COUNT) or 0 end
local function chain_length(c)
  return c < chain_count() and mem.u16(mem.u32(CHAINS) + c * 8) or 0
end
local function chain_space(c, i)
  if c < 0 or i < 0 or i >= chain_length(c) then return -1 end
  local spaces = mem.u32(mem.u32(CHAINS) + c * 8 + 4)
  return valid(spaces) and mem.s16(spaces + i * 2) or -1
end
local function space_type(s) return game.space(s).type end
local function space_name(s)
  if s < 0 then return "?" end
  for k, v in pairs(SP) do
    if v == space_type(s) then return k end
  end
  return tostring(space_type(s))
end

-- Spaces of a type that a player can be moved one step onto (not first in their chain)
local function reachable_spaces(type)
  local result, seen = {}, {}
  for c = 0, chain_count() - 1 do
    for i = 1, chain_length(c) - 1 do
      local s = chain_space(c, i)
      if s >= 0 and space_type(s) == type and not seen[s] then
        seen[s] = true
        result[#result + 1] = s
      end
    end
  end
  return result
end

local function find_reachable(space)
  for c = 0, chain_count() - 1 do
    for k = 1, chain_length(c) - 1 do
      if chain_space(c, k) == space then return c, k end
    end
  end
  return -1, -1
end

local function space_of(i) return chain_space(players[i].chain, players[i].chainIndex) end

-- Puts a player on the space before `space` in its chain, so a one-step move lands on it
local function move_before(i, space)
  local c, k = find_reachable(space)
  t.check(c >= 0 and k >= 1, "Space " .. space .. " can't be reached in one step")
  local p = players[i]
  p.chain = c
  p.chainIndex = k - 1
  p.nextChain = c
  p.nextChainIndex = k
  t.note("Moved P", i + 1, " before space ", space, " (chain ", c, ", position ", k, ")")
end

local function steps_left() return mem.s32(STEPS_LEFT) end
local function set_steps_left(n) mem.set_u32(STEPS_LEFT, n & 0xFFFFFFFF) end

-- Makes a player's next move land on `space`: puts them one space before it, and makes their roll 1 (once the game
-- sets it, putting them before the space again, in case it moved them)
local function force_landing(i, space)
  local v = V()
  move_before(i, space)
  if steps_left() > 0 then
    t.note("P", i + 1, " already rolled ", steps_left())
    set_steps_left(1)
    return
  end
  v.forced_roll = 0
  v.forcing = true
  local ok, e = pcall(t.wait_until, function() return v.forced_roll ~= 0 end, "P" .. (i + 1) .. "'s roll", 60 * 60 * 3)
  v.forcing = false
  if not ok then error(e, 0) end
  t.note("P", i + 1, " rolled ", v.forced_roll)
  move_before(i, space)
  set_steps_left(1)
end

-- Waits for the board to be loaded (after a mini-game, it's reloaded), with its spaces and chains
local function wait_for_board()
  t.wait_until(function()
    return game.is_board_scene() and chain_count() > 0 and valid(mem.u32(0x80105214)) and data.spaceCount > 0
  end, "the board", 60 * 60)
  t.wait(30) -- The board's chains are filled in just after they're allocated
end

local function wait_for_turn(i, why)
  t.wait_until(function() return game.is_board_scene() and data.currentPlayerIndex == i end,
               "P" .. (i + 1) .. "'s turn" .. (why and " (" .. why .. ")" or ""))
end

-- The button that goes on off the board: A, but Start on a mini-game's rules (A only pages through them)
local function go_on_button() return data.currentScene == SCENE.MINI_GAME_RULES and PAD.START or PAD.A end

-- Presses A (Start on the rules) now and then off the board, on controller 1
local function press_off_board(start)
  if not game.is_board_scene() and (test.frame() - start) % 90 < 10 then t.hold(0, go_on_button()) else t.hold(0, 0) end
end

-- Waits for a player's turn to end, pressing A now and then off the board, and returns the scenes it went through
local function play_turn(i, max)
  local scenes = {}
  local scene = data.currentScene
  local start = test.frame()
  local space, steps = space_of(i), steps_left()
  t.wait_until(function()
    if data.currentScene ~= scene then
      scene = data.currentScene
      if scene ~= SCENE.TRANSITION then scenes[#scenes + 1] = scene end
      t.note("Scene ", scene_name(scene), ": ", describe())
    end
    if game.is_board_scene() and (space_of(i) ~= space or steps_left() ~= steps) then
      space, steps = space_of(i), steps_left()
      t.note("P", i + 1, " on space ", space, " (", space_name(space), "), ", steps, " steps left")
    end
    press_off_board(start)
    return game.is_board_scene() and data.currentPlayerIndex ~= i
  end, "P" .. (i + 1) .. "'s turn to end", max or 60 * 60 * 10)
  t.release(0)
  return scenes
end

-- Plays (pressing A off the board) until done() holds; returns the scenes it went through
local function play_until(done, what, max, each_frame)
  local scenes = {}
  local scene = data.currentScene
  local start = test.frame()
  t.wait_until(function()
    if data.currentScene ~= scene then
      scene = data.currentScene
      if scene ~= SCENE.TRANSITION then scenes[#scenes + 1] = scene end
      t.note("Scene ", scene_name(scene), ": ", describe())
    end
    if each_frame then each_frame(start) end
    press_off_board(start)
    return done(scenes)
  end, what, max)
  t.release(0)
  return scenes
end

-- Keeps the panels (and players' colors) 2 blue and 2 red (P1 and P2 blue), or all blue, so the round's mini-game is
-- 2 vs 2 (4-player)
local function hold_colors(all_blue)
  if not game.is_board_scene() then return end
  for i = 0, 3 do
    local color = (all_blue or i < 2) and mp.PANEL_COLOR.BLUE or mp.PANEL_COLOR.RED
    players[i].color = color
    panels[i].color = color
  end
end

-- Makes every slot of the battle roulette this many coins (0 cancels the battle); returns the amounts before
local function set_battle_amounts(amount)
  local before = {}
  for k = 0, 4 do
    before[k + 1] = mem.u16(BATTLE_AMOUNTS + k * 2)
    mem.set_u16(BATTLE_AMOUNTS + k * 2, amount)
  end
  return before
end
local function restore_battle_amounts(before)
  for k = 0, 4 do mem.set_u16(BATTLE_AMOUNTS + k * 2, before[k + 1]) end
end

-- --- The tests' hooks (each test's: rmg.test removes them after it) ---

local function install_hooks()
  local v = V()
  clear_sent()
  v.forcing, v.forced_roll = false, 0
  v.forced_mini_game = -1

  -- While forcing, the roll the game sets is made 1 (a roll is a write that isn't a step's count down)
  test.on_write(STEPS_LEFT, "s32", function(steps)
    if not v.forcing or v.forced_roll ~= 0 then return end
    if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
    v.forced_roll = steps
    return 1
  end)

  -- The mini-game roulette's entries of the forced mini-game's type are made it (as the D tests' configs did, blocking
  -- every other mini-game of the type). Only while the roulette's checks against repeats are NOPs (see
  -- force_mini_game): the game picks again for an entry that repeats another, so it would pick forever.
  for k = 0, 4 do
    test.on_write(addr_of(data.miniGameRoulette) + k, "u8", function(value)
      local f = v.forced_mini_game
      if f < 0 or not game.is_board_scene() or game.mini_game_type(value) ~= game.mini_game_type(f) then return end
      for _, a in ipairs(REPEAT_CHECKS) do
        if mem.u32(a) ~= 0 then return end
      end
      return f
    end)
  end
end

-- The round's mini-game is made this one (if its type comes up). It needs prevent_repeat_mini_games, which makes the
-- roulette's checks against repeats NOPs (and lands the roulette on an entry it filled).
local function force_mini_game(g)
  t.check(config.prevent_repeat_mini_games, "Run this with prevent_repeat_mini_games on (to force the mini-game)")
  V().forced_mini_game = g
end

local function test_(name, timeout, run)
  return {name = name, timeout = timeout, run = function()
    install_hooks()
    run()
  end}
end

-- --- Setup ---

-- Loads a state and makes every player a computer (unless all_cpu is false)
local function set_up(file, all_cpu)
  t.load_state(file or STATE_CHILLY_TURN_1)
  if all_cpu ~= false then
    for i = 0, 3 do players[i].flags = players[i].flags | 1 end
  end
  t.note("Set up: ", describe())
end

-- --- Game calls from the tests (each a chain of handlers) ---

function M.call_done(result)
  local v = test.vars()
  v.call_result = result
  v.call_done = true
end

-- Calls a game function from HuPrcVSleep (a safe point in a game process), and waits for it to return
local function game_call(f, args, what)
  local v = V()
  v.call_done = false
  t.once(SLEEP, function() start_call(f, args, M.call_done) end)
  t.wait_until(function() return V().call_done end, what or ("the call of " .. hex(f)), 600)
  return V().call_result
end

-- =====================================================================================================================
-- The tests
-- =====================================================================================================================

-- The test setup works: a state loads, the game runs, memory reads make sense, and screenshots are taken
local function smoke()
  set_up()
  t.check(game.is_us(), "The ROM's code isn't the US version's")
  t.check(game.is_board_scene(), "Not on a board after loading the state")
  t.check(chain_count() > 0 and data.spaceCount > 0, "No board spaces")
  t.note(data.spaceCount, " spaces in ", chain_count(), " chains; P1 on space ", space_of(0))
  t.wait(60)
  t.screenshot("smoke")
end

-- Game text isn't UTF-8 (0xC3 is the game's apostrophe, for one): every message changer takes it without an error, and
-- the text helpers measure it
local function game_text_not_utf8()
  set_up()
  local text = "It\xC3s a test: \x11 and \x12\xFF\x00"
  local problems = {}
  local names = {}
  for _, changer in ipairs(game.message_changers) do
    names[#names + 1] = changer.name
    for _, id in ipairs({0x1402, 0x1904, 0x1B0B, 0x2A0D, 0x4308, 0x0001}) do
      local ok, result = pcall(changer.f, id, text)
      if not ok then
        problems[#problems + 1] = changer.name .. "'s message text (" .. string.format("0x%04X", id) .. ") failed: " ..
                                  tostring(result)
      elseif type(result) ~= "string" then
        problems[#problems + 1] = changer.name .. "'s message text is a " .. type(result)
      end
    end
  end
  -- (bingo_player_names' helpers, which once decoded game text: the D test's checks)
  local names = bingo_names_module
  local dark = "ItÃs a test:  and "
  if not names.has_args(dark) then problems[#problems + 1] = "has_args missed the arguments" end
  if names.has_args("ItÃs plain.") then problems[#problems + 1] = "has_args found arguments in plain text" end
  if names.dark_args_in(dark) ~= 1 then
    problems[#problems + 1] = "dark_args_in found " .. names.dark_args_in(dark) .. ", not <1> dark and <2> not"
  end
  t.note("Message changers: ", list(names))
  local ok, e = pcall(function()
    game.message_text_width(text)
    game.wrap_message("It\xC3s " .. string.rep("long ", 20), 200)
  end)
  if not ok then problems[#problems + 1] = "the text helpers failed: " .. tostring(e) end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- turn_counter: the counter's window shows the turn on the board, and follows it when the turn changes
local function turn_counter()
  set_up()
  t.check(config.turn_counter, "Run this with turn_counter on")
  wait_for_board()
  local function counter() return t.state().turn_counter end
  t.wait_until(function() return counter().counter >= 0 and not counter().busy end, "the counter", 600)
  local c = counter()
  t.note("Counter: window ", c.counter, " (group ", c.group, ") shows ", c.shown, " at ", c.shown_x, ", ", c.shown_y)
  t.check(c.shown == "<YELLOW>1 / 20<RESET>", "The counter shows " .. c.shown)
  t.check(game.window_group(c.counter) == c.group, "The counter's window isn't the one it made")
  t.wait(30)
  t.screenshot("turn counter, turn 1")
  -- The next turn: the counter is made again with it
  data.currentTurn = 7
  t.wait_until(function() return counter().shown == "<YELLOW>7 / 20<RESET>" and counter().counter >= 0 end,
               "the counter to show turn 7", 600)
  t.wait(30)
  t.screenshot("turn counter, turn 7")
  data.currentTurn = 1
  -- Through a mini-game and back
  play_until(function(scenes) return #scenes > 2 and game.is_board_scene() and chain_count() > 0 end,
             "a mini-game and back", 60 * 60 * 15)
  t.wait_until(function() return counter().counter >= 0 end, "the counter after the mini-game", 60 * 30)
  t.note("After the mini-game: ", counter().shown, "; ", describe())
  t.check(game.window_group(counter().counter) == counter().group, "The counter's window isn't the one it made")
  t.wait(30)
  t.screenshot("turn counter, after a mini-game")
end

-- randomize_state: the values the game stores as its random state aren't the game's own sequence (with it off, all are)
local function randomize_state()
  local r = {values = {}, games = 0}
  set_up()
  test.on_write(addr_of(data, "randomState"), "u32", function(v)
    if #r.values >= 40 then return end
    local old = mem.u32(addr_of(data, "randomState"))
    r.values[#r.values + 1] = v
    if v == (old * 0x41C64E6D + 0x3039) & 0xFFFFFFFF then r.games = r.games + 1 end
  end)
  t.wait_until(function() return #r.values >= 40 end, "40 random numbers", 60 * 60)
  t.note(r.games, " of ", #r.values, " values were the game's own")
  if config.randomize_state then
    t.check(r.games == 0, r.games .. " values were the game's own sequence")
  else
    t.check(r.games == #r.values, "Only " .. r.games .. " values were the game's own sequence")
  end
end

-- single_use_battle_spaces (with it on; and with lucky_spaces too): P2 lands on a Battle Space and a battle is played
-- (for 10 coins), after which the space is a Blue Space, in the game and in the custom spaces. Then P3 lands on it,
-- and gets a Blue Space's 3 coins instead of a battle. Then P4 lands on another Battle Space, and the battle is
-- cancelled (0 coins), which leaves it a Battle Space.
local function single_use_battle_spaces()
  t.check(config.single_use_battle_spaces, "Run this with single_use_battle_spaces on")
  local problems = {}
  set_up()
  wait_for_board()
  for i = 0, 3 do players[i].coins = 20 end
  local battle_spaces = reachable_spaces(SP.BATTLE)
  t.check(#battle_spaces >= 2, "Fewer than 2 Battle Spaces can be reached in one step")
  local target, other = battle_spaces[1], battle_spaces[2]
  local function customs() return t.state().mp_custom_spaces.spaces end
  local function lucky_count()
    local n = 0
    for _, s in ipairs(customs()) do if s == game.LUCKY then n = n + 1 end end
    return n
  end
  local lucky = lucky_count()
  t.note("Battle Spaces ", target, " and ", other, "; custom spaces: ", #customs(), " (", lucky, " lucky)")

  local function check_used_space(when)
    wait_for_board()
    for _ = 1, 120 do
      if space_type(target) == SP.BLUE then break end
      t.wait()
    end
    if space_type(target) ~= SP.BLUE then
      problems[#problems + 1] = string.format("space %d is a %s %s", target, space_name(target), when)
    end
    if customs()[target + 1] ~= SP.BLUE then
      problems[#problems + 1] = string.format("the custom spaces have space %d as %s %s", target,
                                              tostring(customs()[target + 1]), when)
    end
    local now = lucky_count()
    if now ~= lucky then problems[#problems + 1] = string.format("%d Lucky Spaces %s, not %d", now, when, lucky) end
  end

  -- A battle
  local amounts = set_battle_amounts(10)
  force_landing(1, target)
  local scenes = play_turn(1)
  restore_battle_amounts(amounts)
  t.note("P2's turn: ", list(scenes, scene_name))
  if not contains(scenes, SCENE.BATTLE_GAME_RESULTS) then
    problems[#problems + 1] = "no battle on the Battle Space: " .. list(scenes, scene_name)
  end
  check_used_space("after the battle")

  -- The used Battle Space
  wait_for_turn(2)
  t.wait(30)
  local coins = players[2].coins
  force_landing(2, target)
  t.wait(40)
  t.screenshot("P3 on the used Battle Space")
  scenes = play_turn(2)
  t.note("P3's turn: ", list(scenes, scene_name), "; coins ", coins, " -> ", players[2].coins)
  if contains(scenes, SCENE.BATTLE_GAME_RESULTS) then
    problems[#problems + 1] = "a battle on the used Battle Space: " .. list(scenes, scene_name)
  end
  if players[2].coins ~= coins + 3 then
    problems[#problems + 1] = string.format("P3 got %+d coins on the used Battle Space, not a Blue Space's 3",
                                            players[2].coins - coins)
  end
  check_used_space("after P3's turn")

  -- A cancelled battle
  wait_for_turn(3)
  t.wait(30)
  amounts = set_battle_amounts(0)
  force_landing(3, other)
  scenes = play_turn(3)
  restore_battle_amounts(amounts)
  t.note("P4's turn: ", list(scenes, scene_name))
  if contains(scenes, SCENE.BATTLE_GAME_RESULTS) then
    problems[#problems + 1] = "a battle for 0 coins: " .. list(scenes, scene_name)
  end
  check_used_space("after the next turn's mini-game")
  if space_type(other) ~= SP.BATTLE then
    problems[#problems + 1] = string.format("space %d is a %s after a cancelled battle", other, space_name(other))
  end
  if customs()[other + 1] == SP.BLUE then
    problems[#problems + 1] = string.format("the custom spaces have space %d as BLUE after a cancelled battle", other)
  end
  t.screenshot("single_use_battle_spaces")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- battle_coin_distribution (with it on, and other fractions than the game's): a battle for 20 coins each; the battle's
-- results give each place its fraction of the pot (apportioned, players in the same place sharing theirs), and the
-- leftover goes to the pity coins
local function battle_coin_distribution()
  t.check(config.battle_coin_distribution, "Run this with battle_coin_distribution on")
  local dist = require("battle_coin_distribution").dist
  set_up()
  wait_for_board()
  for i = 0, 3 do players[i].coins = 30 end
  local r = {}
  test.on_exec_done(0x80105BCC, function()
    if data.currentScene ~= SCENE.BATTLE_GAME_RESULTS or r.coins then return end
    r.total = data.battleCoinTotal
    r.ranks, r.coins = {}, {}
    for i = 0, 3 do
      r.ranks[i + 1] = players[i].gameCoinsMain
      r.coins[i + 1] = players[i].gameCoinsExtra
    end
    r.pity = data.battlePityCoins
  end)
  local amounts = set_battle_amounts(20)
  force_landing(1, reachable_spaces(SP.BATTLE)[1])
  local scenes = play_turn(1)
  restore_battle_amounts(amounts)
  t.note("P2's turn: ", list(scenes, scene_name))
  t.check(r.coins ~= nil, "No battle results: " .. list(scenes, scene_name))
  -- What the distribution gives
  local counts, place_share = {[0] = 0, 0, 0, 0}, {[0] = 0, 0, 0, 0}
  for i = 1, 4 do counts[r.ranks[i]] = counts[r.ranks[i]] + 1 end
  local last = 0
  for k = 0, 3 do
    if counts[k] > 0 then last = k end
    place_share[last] = place_share[last] + dist[k + 1]
  end
  local shares = {}
  for i = 1, 4 do shares[i] = place_share[r.ranks[i]] / counts[r.ranks[i]] end
  local expected = mp.apportion(r.total, shares)
  local sum = 0
  for i = 1, 4 do sum = sum + expected[i] end
  t.note("Pot ", r.total, ", places ", list(r.ranks), ", coins ", list(r.coins), " (expected ", list(expected),
         "), pity ", r.pity)
  t.screenshot("battle results")
  for i = 1, 4 do
    t.check(r.coins[i] == expected[i], "P" .. i .. " got " .. r.coins[i] .. " coins, not " .. expected[i])
  end
  t.check(r.pity == r.total - sum, "The pity coins are " .. r.pity .. ", not " .. (r.total - sum))
end

-- auto_start_next_board (with lucky_spaces and prevent_repeat_mini_games): the game ends after this turn, and the next
-- board starts with the start-of-game resets done: no Lucky Spaces landed on, the mini-game order started over, and
-- the board's own custom spaces. Screenshots of the final results (the Lucky Space column with lucky_spaces).
local function auto_start_next_board()
  t.check(config.auto_start_next_board, "Run this with auto_start_next_board on")
  local problems = {}
  set_up()
  wait_for_board()
  data.totalTurns = data.currentTurn
  for i = 1, 4 do t.state().mario_party_3.lucky_counts[i] = i end
  local board = data.currentBoard
  t.note("Last turn on board ", board, ": ", describe())
  local shots = 0
  local results_at
  local scenes = play_until(function() return game.is_board_scene() and data.currentBoard ~= board end,
                            "the next board", 60 * 60 * 25, function()
    if data.currentScene == SCENE.FINAL_RESULTS then
      results_at = results_at or test.frame()
      local since = test.frame() - results_at
      if since % 600 == 300 and shots < 6 then
        shots = shots + 1
        t.screenshot("final results " .. shots)
      end
    end
  end)
  wait_for_board()
  t.wait(120)
  t.note("Next board: ", describe(), "; scenes ", list(scenes, scene_name))
  t.screenshot("auto_start_next_board")
  if not contains(scenes, SCENE.FINAL_RESULTS) then
    problems[#problems + 1] = "no final results: " .. list(scenes, scene_name)
  end
  if data.currentBoard ~= (board + 1) % 6 then
    problems[#problems + 1] = string.format("board %d after board %d", data.currentBoard, board)
  end
  if data.currentTurn ~= 1 then problems[#problems + 1] = "the next game starts on turn " .. data.currentTurn end
  for i = 1, 4 do
    local n = t.state().mario_party_3.lucky_counts[i]
    if n ~= 0 then problems[#problems + 1] = string.format("P%d's Lucky Space count is still %d", i, n) end
  end
  if config.prevent_repeat_mini_games then
    for type in pairs(t.state().mp_mini_game_roulette.queues) do
      problems[#problems + 1] = "the mini-game order of type " .. type .. " wasn't started over"
    end
  end
  local cs = t.state().mp_custom_spaces
  if require("mp3_custom_spaces").custom and cs.board ~= data.currentBoard then
    problems[#problems + 1] = string.format("the custom spaces are board %d's, not board %d's", cs.board,
                                            data.currentBoard)
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- save_state_in_call: a save state made while the game is in a call that waits for the game (a message shown at the
-- start of a turn, then waiting for A) has the call and what comes after it. Loaded, the game carries on as in the run
-- the state was made in: the message waits for A and closes, what was to run after it runs, and the turn plays the
-- same.
function M.test_message_closed() test.vars().message_closed = true end

local function save_state_in_call()
  local STATE = "TestStates/mp3-lua-in-call.st"
  local SHOW_MESSAGE = 0x800EC92C
  local problems = {}
  local v = V()
  set_up()
  wait_for_board()
  v.message_closed = false
  local shown_at
  test.on_exec(SHOW_MESSAGE, function() shown_at = test.frame() end)
  t.once_done(0x800FEF1C, function() -- A turn starting (see double_coin_mini_games)
    game.show_global_message("A save state made during this message\nputs the game back in it.", -1, true,
                             "mp3_tests", "test_message_closed")
  end)
  t.wait_until(function() return shown_at ~= nil end, "the message")
  t.wait(5)
  local player = data.currentPlayerIndex
  t.note("Showing the message: ", describe())
  t.save_state(STATE)
  t.check(not v.message_closed, "The message closed before the state was saved")
  t.wait_until(function() return v.message_closed end, "the message to close")
  t.note("The message closed: ", describe())
  t.wait(10)
  t.screenshot("save_state_in_call, after the message")
  local turn_end = play_turn(player)
  local board = describe()
  t.note("The turn ended (", list(turn_end, scene_name), "): ", board)

  v.message_closed = false
  t.load_state(STATE)
  t.wait_until(function() return v.message_closed end, "the message to close after loading", 60 * 60)
  t.note("The message closed again: ", describe())
  t.wait(10)
  t.screenshot("save_state_in_call, after the message after loading")
  local loaded_turn_end = play_turn(player)
  t.note("The turn ended again (", list(loaded_turn_end, scene_name), "): ", describe())
  if list(loaded_turn_end, scene_name) ~= list(turn_end, scene_name) then
    problems[#problems + 1] = "the turn went " .. list(turn_end, scene_name) .. ", and " ..
                              list(loaded_turn_end, scene_name) .. " after loading"
  end
  if describe() ~= board then problems[#problems + 1] = "after loading, the turn ended with " .. describe() end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- unlock_everything (D's flagReaders, with checks): the code that reads the save's flag bytes (GwCommon.flag[5] and
-- [6]) is logged while the game plays to its end (the final results save the game). With the feature on, the game's
-- reads outside the save code see the flags set, and the bytes themselves (and so the save) are never changed.
local function unlock_everything()
  local readers = {}
  local seen = {}
  local writes = {}
  for _, a in ipairs({0x800CC158, 0x800CC159}) do
    test.on_read(a, "u8", function(value)
      local key = string.format("%08X from %08X", a, emu.pc())
      if not readers[key] then
        readers[key] = 0
        seen[#seen + 1] = key
      end
      readers[key] = readers[key] + 1
    end)
    test.on_write(a, "u8", function(value)
      writes[#writes + 1] = string.format("%08X = %02X from %08X", a, value, emu.pc())
    end)
  end
  set_up()
  wait_for_board()
  local before = {mem.u8(0x800CC158), mem.u8(0x800CC159)}
  data.totalTurns = data.currentTurn
  local results_at
  play_until(function() return results_at ~= nil and test.frame() - results_at > 60 * 30 end, "the final results",
             60 * 60 * 15, function()
    if data.currentScene == SCENE.FINAL_RESULTS then results_at = results_at or test.frame() end
  end)
  table.sort(seen)
  for _, key in ipairs(seen) do t.note("READ ", key, " x", readers[key]) end
  for _, w in ipairs(writes) do t.note("WRITE ", w) end
  local after = {mem.u8(0x800CC158), mem.u8(0x800CC159)}
  t.note(string.format("Flags %02X %02X before, %02X %02X after", before[1], before[2], after[1], after[2]))
  t.check(#seen > 0, "Nothing read the flags")
  if config.unlock_everything then
    t.check(after[1] & 0x20 == before[1] & 0x20 and after[2] & 0x02 == before[2] & 0x02,
            "The flags unlock_everything only shows changed in memory")
  end
end

-- final_results_do_not_proceed: the final results wait for A and Z held together (A alone doesn't leave them). The
-- check is the human players' (0x80109348): with only computers, the results go on by themselves after a second, as in
-- the D plugin, so P1 is made human as the results start.
local function final_results_do_not_proceed()
  t.check(config.final_results_do_not_proceed, "Run this with final_results_do_not_proceed on")
  set_up()
  wait_for_board()
  data.totalTurns = data.currentTurn
  play_until(function() return data.currentScene == SCENE.FINAL_RESULTS end, "the final results", 60 * 60 * 15)
  players[0].flags = players[0].flags & ~1
  local checks = 0
  test.on_exec(0x80109348, function()
    checks = checks + 1
    if checks <= 5 then t.note("The results' A check at frame ", test.frame(), ": v0 = ", gpr.v0) end
  end)
  -- A, now and then, for 2 minutes
  local start = test.frame()
  while test.frame() - start < 60 * 120 do
    t.hold(0, (test.frame() - start) % 60 < 10 and PAD.A or 0)
    t.wait()
    if data.currentScene ~= SCENE.FINAL_RESULTS then break end
  end
  t.release(0)
  t.note("The A check ran ", checks, " times")
  t.screenshot("final results after pressing A")
  t.check(data.currentScene == SCENE.FINAL_RESULTS, "A left the final results: " .. scene_name(data.currentScene))
  -- A and Z
  start = test.frame()
  t.wait_until(function()
    t.hold(0, (test.frame() - start) % 60 < 20 and (PAD.A | PAD.Z) or 0)
    return data.currentScene ~= SCENE.FINAL_RESULTS
  end, "A and Z to leave the final results", 60 * 60 * 2)
  t.release(0)
  t.note("Left the final results for ", scene_name(data.currentScene))
end

-- balance_super_hard_cpu in Log Jam (with prevent_repeat_mini_games; every 2 vs 2 roulette made Log Jam): every player
-- is a Super Hard computer, and the panels are kept 2 blue and 2 red so the round ends with Log Jam. Logs the code that
-- reads each player's difficulty, by scene; in Log Jam every read should stay Super Hard (the feature fixes its
-- teammate check instead).
local function balance_super_hard_cpu()
  t.check(config.balance_super_hard_cpu, "Run this with balance_super_hard_cpu on")
  local reads, keys, problems = {}, {}, {}
  for i = 0, 3 do
    test.on_read(addr_of(players[i], "cpuDifficulty"), "u8", function(value)
      local key = string.format("%s from %08X: %d", scene_name(data.currentScene), emu.pc(), value)
      if not reads[key] then
        reads[key] = 0
        keys[#keys + 1] = key
        t.note("READ P", i + 1, " ", key)
      end
      reads[key] = reads[key] + 1
      if data.currentScene == SCENE.LOG_JAM and value ~= game.CPU_DIFFICULTY.SUPER_HARD then
        problems[#problems + 1] = string.format("Log Jam read P%d's difficulty as %d (from %08X)", i + 1, value,
                                                emu.pc())
      end
    end)
  end
  set_up()
  wait_for_board()
  force_mini_game(game.MINI_GAME.LOG_JAM)
  for i = 0, 3 do players[i].cpuDifficulty = game.CPU_DIFFICULTY.SUPER_HARD end
  local played = false
  local scenes = play_until(function(sc) return contains(sc, SCENE.LOG_JAM) and game.is_board_scene() end,
                            "Log Jam to be played", 60 * 60 * 15, function()
    if data.currentScene == SCENE.LOG_JAM then played = true end
    if not played then hold_colors(false) end
  end)
  t.note("Scenes ", list(scenes, scene_name))
  t.check(contains(scenes, SCENE.LOG_JAM), "Log Jam wasn't played")
  local any = false
  for _, k in ipairs(keys) do if k:find("^LOG_JAM") then any = true end end
  t.check(any, "Log Jam never read a difficulty")
  t.check(#problems == 0, problems[1])
end

-- Holds controllers for humans: A (Start on rules) now and then on every human's controller, and in Log Jam the button
-- their log needs, in Slot Synch A every 240 frames
local function press_for_humans(start)
  local f = test.frame()
  local button = go_on_button()
  local port1_cpu = true
  for i = 0, 3 do
    if players[i].controller == 0 then port1_cpu = mp.is_cpu(i) end
  end
  local press = (not game.is_board_scene() or not port1_cpu) and (f - start) % 90 < 10
  local held = {[0] = press and button or 0}
  for i = 0, 3 do
    if not mp.is_cpu(i) and players[i].controller ~= 0 then
      held[players[i].controller] = (f - start) % 90 < 10 and button or 0
    end
  end
  if data.currentScene == SCENE.LOG_JAM then
    for i = 0, 3 do
      if not mp.is_cpu(i) then
        for k = 0, 3 do
          local st = 0x801DA370 + k * 0x38
          if mem.s16(st + 0x1A) == players[i].controller then
            local need = mem.s16(st + 0x24)
            local b = need == 0 and PAD.A or need == 1 and PAD.B or PAD.Z
            held[players[i].controller] = f % 12 < 4 and b or 0
          end
        end
      end
    end
  elseif data.currentScene == SCENE.SLOT_SYNCH then
    for i = 0, 3 do
      if not mp.is_cpu(i) then held[players[i].controller] = f % 240 < 4 and PAD.A or 0 end
    end
  end
  for port = 0, 3 do t.hold(port, held[port] or 0) end
end

local function release_all() for port = 0, 3 do t.release(port) end end

-- The players in N64TEST_ARG's "humans=1,3" made human
local function make_humans()
  for n in string.gmatch(arg_value("humans") or "", "%d") do
    local i = tonumber(n) - 1
    players[i].flags = players[i].flags & ~1
  end
  local parts = {}
  for i = 0, 3 do
    parts[#parts + 1] = string.format("P%d port %d %s", i + 1, players[i].controller,
                                      mp.is_cpu(i) and "computer" or "human")
  end
  t.note("Players: ", table.concat(parts, ", "))
end

-- Counts the computers' right and wrong presses in Log Jam (with prevent_repeat_mini_games), every player a Super Hard
-- computer (or human: arg "humans=1"). Log Jam's two press decisions store the right button at 0x801089B8 and
-- 0x80108C18, and a wrong one at 0x80108A04 and 0x80108C64 (for the player whose data is in s1 and s0 there).
local function log_jam_mistakes()
  local presses = {}
  local function record(player, press)
    if data.currentScene == SCENE.LOG_JAM then presses[player] = (presses[player] or "") .. press end
  end
  test.on_exec(0x801089B8, function() record(gpr.s1, "R") end)
  test.on_exec(0x80108C18, function() record(gpr.s0, "R") end)
  test.on_exec(0x80108A04, function() record(gpr.s1, "W") end)
  test.on_exec(0x80108C64, function() record(gpr.s0, "W") end)
  set_up()
  wait_for_board()
  force_mini_game(game.MINI_GAME.LOG_JAM)
  for i = 0, 3 do players[i].cpuDifficulty = game.CPU_DIFFICULTY.SUPER_HARD end
  make_humans()
  local played = false
  local start = test.frame()
  t.wait_until(function()
    if data.currentScene == SCENE.LOG_JAM then played = true end
    if not played then hold_colors(false) end
    press_for_humans(start)
    return played and game.is_board_scene()
  end, "Log Jam to be played", 60 * 60 * 15)
  release_all()
  local right, wrong, longest = 0, 0, 0
  for player, seq in pairs(presses) do
    local _, w = seq:gsub("W", "")
    local streak = 0
    for run in seq:gmatch("W+") do streak = math.max(streak, #run) end
    t.note(string.format("Player data %08X: %d presses, %d wrong (%.0f%%), at most %d wrong in a row: %s", player,
                         #seq, w, 100 * w / #seq, streak, seq))
    right, wrong, longest = right + #seq - w, wrong + w, math.max(longest, streak)
  end
  t.note(string.format("All: %d presses, %d wrong (%.1f%%), at most %d wrong in a row", right + wrong, wrong,
                       100 * wrong / math.max(1, right + wrong), longest))
  t.check(played, "Log Jam wasn't played")
  t.check(right + wrong > 0, "No presses counted")
end

-- Slot Synch with balance_super_hard_cpu and prevent_repeat_mini_games (every 2 vs 2 roulette made Slot Synch), the
-- players in "humans=1" human and the rest Easy computers, P1 and P2 one team, until Slot Synch has been played 3 times
-- (or "plays=n"). A human's computer partner, when it doesn't roll a miss, stops on +3, or on the human's symbol if the
-- human stopped first (unless that's -1), and never matches a -1 the human stopped on first.
local function slot_synch_human_partner()
  t.check(config.balance_super_hard_cpu, "Run this with balance_super_hard_cpu on")
  local NAMES = {[0] = "+3", "+1", "+2", "-1"}
  local INF = math.huge
  local function reel_of(member) return mem.s16(member) end
  local spinning, stopped_at, pressed_at = {}, {}, {}
  for r = 0, 3 do spinning[r], stopped_at[r], pressed_at[r] = false, INF, INF end
  test.on_exec(0x801074DC, function()
    if data.currentScene ~= SCENE.SLOT_SYNCH then return end
    local r = reel_of(gpr.s1)
    if r >= 0 and r < 4 and pressed_at[r] == INF then pressed_at[r] = test.frame() end
  end)
  local human_rounds, misses, wrong, plays = 0, 0, 0, 0
  local problems = {}
  test.on_exec(0x80106AEC, function()
    if data.currentScene ~= SCENE.SLOT_SYNCH then return end
    local members = {[0] = mem.u32(gpr.s0 + 0x08), mem.u32(gpr.s0 + 0x0C)}
    local symbols = {[0] = game.s16(gpr.s1), game.s16(gpr.s2)}
    local result = mem.s16(gpr.s0 + 0x1A)
    local function describe_member(k)
      local m = members[k]
      local cpu = mem.s16(m + 0x22) ~= 0
      return string.format("reel %d %s %s%s", reel_of(m), cpu and "computer" or "human", NAMES[symbols[k] & 3],
                           cpu and string.format(" (aims %s, miss %d)", NAMES[mem.s16(m + 0x2C) & 3], mem.s16(m + 0x28))
                               or "")
    end
    t.note("ROUND ", describe_member(0), " | ", describe_member(1), " -> ",
           result == 4 and "no match" or NAMES[result & 3])
    for k = 0, 1 do
      local cpu, human = members[k], members[1 - k]
      if mem.s16(cpu + 0x22) ~= 0 and mem.s16(human + 0x22) == 0 then
        human_rounds = human_rounds + 1
        local miss = mem.s16(cpu + 0x28) ~= 0
        if miss then misses = misses + 1 end
        local hr, cr = reel_of(human), reel_of(cpu)
        local human_first = (stopped_at[hr] or INF) < (pressed_at[cr] or INF)
        local target = (human_first and symbols[1 - k] ~= 3) and symbols[1 - k] or 0
        local problem
        if not miss and symbols[k] ~= target then
          problem = "aimed and stopped on " .. NAMES[symbols[k] & 3] .. ", not " .. NAMES[target]
        elseif human_first and symbols[1 - k] == 3 and symbols[k] == 3 then
          problem = "matched the human's -1"
        end
        if problem then
          wrong = wrong + 1
          problems[#problems + 1] = problem
          t.note("PROBLEM ", problem)
        end
      end
    end
  end)

  set_up()
  wait_for_board()
  force_mini_game(game.MINI_GAME.SLOT_SYNCH)
  for i = 0, 3 do players[i].cpuDifficulty = game.CPU_DIFFICULTY.EASY end
  make_humans()
  local wanted = tonumber(arg_value("plays") or "3")
  local start = test.frame()
  local scene = data.currentScene
  t.wait_until(function()
    if data.currentScene ~= scene then
      if scene == SCENE.SLOT_SYNCH then plays = plays + 1 end
      scene = data.currentScene
    end
    hold_colors(false)
    if data.currentScene == SCENE.SLOT_SYNCH and valid(mem.u32(0x8010DF7C)) then
      for r = 0, 3 do
        local now = mem.s16(mem.u32(0x8010DF7C) + r * 0x3C + 0x0C) ~= 0
        if spinning[r] and not now then stopped_at[r] = test.frame() end
        if now then stopped_at[r] = INF end
        if now and not spinning[r] then pressed_at[r] = INF end
        spinning[r] = now
      end
    end
    press_for_humans(start)
    if (test.frame() - start) % (60 * 60) == 0 then t.screenshot("slot synch " .. scene_name(data.currentScene)) end
    return plays >= wanted and game.is_board_scene()
  end, "Slot Synch to be played " .. wanted .. " times", 60 * 60 * 35)
  release_all()
  t.note(string.format("Human's partner: %d rounds, %d misses rolled, %d problems", human_rounds, misses, wrong))
  t.check(plays >= 1, "Slot Synch wasn't played")
  t.check(human_rounds > 0, "No rounds with a human's computer partner")
  t.check(#problems == 0, problems[1])
end

-- Measures the emulator's speed (frames per second, with the speed limiter off and on) on the board and in Frigid
-- Bridges, a four-way split-screen mini-game (with prevent_repeat_mini_games; every 4-player roulette made it, the
-- panels held blue)
local function frigid_bridges_fps()
  local CHUNK = 120
  local sleeps = 0
  test.on_exec(SLEEP, function() sleeps = sleeps + 1 end)
  local function measure(chunks, where)
    local rates, games = {}, {}
    for _ = 1, chunks do
      local clock, before = test.clock(), sleeps
      t.wait(CHUNK)
      rates[#rates + 1] = string.format("%.1f", CHUNK / (test.clock() - clock))
      games[#games + 1] = string.format("%.2f", (sleeps - before) / CHUNK)
    end
    t.note("FPS ", where, ": ", table.concat(rates, " "), "; HuPrcVSleep calls per VI ", table.concat(games, " "))
  end
  set_up()
  wait_for_board()
  force_mini_game(game.MINI_GAME.FRIGID_BRIDGES)
  t.wait(30)
  measure(3, "board, limiter off")
  test.speed_limiter(true)
  t.wait(30)
  measure(3, "board, limiter on")
  test.speed_limiter(false)
  play_until(function() return data.currentScene == SCENE.FRIGID_BRIDGES end, "Frigid Bridges to start", 60 * 60 * 15,
             function() hold_colors(true) end)
  t.wait(CHUNK)
  measure(4, "Frigid Bridges, limiter off")
  test.speed_limiter(true)
  t.wait(30)
  measure(8, "Frigid Bridges, limiter on")
  test.speed_limiter(false)
  t.check(data.currentScene == SCENE.FRIGID_BRIDGES, "Left Frigid Bridges while measuring")
end

-- reverse_junctions (run once with the feature off, and on with each mode): the player whose turn it is plays 5 turns
-- around a space where paths join (J) and they can land, with rolls of 1, as a human on controller 1:
-- 1. backward from the first space after J they can land on (S): they land on J at the end of a reverse move;
-- 2. backward from J: the junction's event runs at the start of the move with the feature on (asked), not off. Their
--    first step is to a space just behind J, B;
-- 3. forward from B (put there, heading for J): they land on J, walking forward;
-- 4. backward from J, after a swap with another player and back (MBPlayerMasuSwap, twice): asked with "Always" only.
--    Otherwise they step back to B, the way they came;
-- 5. backward from J, after being put on it without walking there, coming from B: asked with the feature on.
-- Arg "state=<file>" plays from another state (a turn's start), "player=<1-4>" from that player's turn.
local REVERSE_STEP, REVERSE_SWAP = 0x800FD20C, 0x800ECD00

local function checks_reverse_mushroom(f)
  if not valid(f) then return false end
  local flags = false
  for i = 0, 47 do
    local w = mem.u32(f + i * 4)
    if w >> 26 == 0x24 and w & 0xFFFF == 0x17 then flags = true end
    if flags and w >> 26 == 0x0C and w & 0xFFFF == 0x80 then return true end
    if w == 0x03E00008 then return false end
  end
  return false
end

local function asks_by_itself(f)
  if not valid(f) then return false end
  local seen = 0
  for i = 0, 47 do
    local w = mem.u32(f + i * 4)
    if seen == 0 and w >> 26 == 0x24 and w & 0xFFFF == 0x17 then seen = 1
    elseif seen == 1 and w >> 26 == 0x0C and w & 0xFFFF == 1 then seen = 2
    elseif seen == 2 and w >> 26 == 0x20 and w & 0xFFFF == 0x16 then return true end
    if w == 0x03E00008 then return false end
  end
  return false
end

local function space_events(space, activation, kind)
  local found = {}
  if space < 0 or not valid(data.spaces) then return found end
  local e = mem.u32(data.spaces + space * game.SPACE_SIZE + 0x20)
  while valid(e) and mem.s16(e) ~= 0 and #found < 4 do
    local f = mem.u32(e + 4)
    if mem.s16(e) == activation and mem.s16(e + 2) == 1 and kind(f) then found[#found + 1] = f end
    e = e + 8
  end
  return found
end

local function reverse_junctions()
  local mode = config.reverse_junctions and config.reverse_junctions_mode or "off"
  local state_file = arg_value("state") or STATE_CHILLY_TURN_1
  local tested = tonumber(arg_value("player") or "0") - 1
  set_up(state_file)
  wait_for_board()
  -- No duels on shared spaces: a duel's menu would wait for the player on controller 1
  test.on_exec(0x800FA854, function() if game.is_board_scene() then gpr.v0 = 0 end end)
  if tested >= 0 then wait_for_turn(tested, "the tested player's") end
  local i = data.currentPlayerIndex
  local p = players[i]
  local step_to = {-1, -1}
  test.on_exec(REVERSE_STEP, function()
    if not game.is_board_scene() or data.currentPlayerIndex ~= i then return end
    step_to = {p.nextChain, p.nextChainIndex}
    t.note(string.format("Step: at %d,%d from %d,%d next %d,%d flags %02X steps %d", p.chain, p.chainIndex,
                         p.prevChain, p.prevChainIndex, p.nextChain, p.nextChainIndex, p.directionFlags, steps_left()))
  end)
  t.note("Mode ", mode, "; P", i + 1, " plays")

  local function solid(s) return s >= 0 and s < data.spaceCount and game.is_solid(space_type(s)) end
  local function junction_events(s)
    local found = space_events(s, 1, checks_reverse_mushroom)
    for _, f in ipairs(space_events(s, 8, asks_by_itself)) do found[#found + 1] = f end
    return found
  end
  local junction, after, chain, index, after_index, events = -1, -1, 0, 0, 0, {}
  local candidates = {}
  for c = 0, chain_count() - 1 do
    for k = 0, chain_length(c) - 1 do
      local s = chain_space(c, k)
      local found = junction_events(s)
      if #found > 0 then
        candidates[#candidates + 1] = string.format("%d (%s, chain %d/%d)", s, space_name(s), c, k)
        local type = space_type(s)
        if junction < 0 and (type == SP.BLUE or type == SP.RED) then
          for n = k + 1, chain_length(c) - 1 do
            if solid(chain_space(c, n)) then
              junction, chain, index, after, after_index, events = s, c, k, chain_space(c, n), n, found
              break
            end
          end
        end
      end
    end
  end
  t.note("Spaces with junction events: ", table.concat(candidates, ", "))
  t.check(junction >= 0, "No space where paths join that a player can land on, with a space after it")
  local by_itself = false
  for _, f in ipairs(events) do if asks_by_itself(f) then by_itself = true end end
  t.note("J = space ", junction, " (chain ", chain, ", ", index, "), S = space ", after, " (", after_index,
         "); events ", list(events, hex), by_itself and " (the board asks by itself)" or "")

  -- The tested player is human on controller 1 (the player who had it takes theirs), the others computers
  for o = 0, 3 do
    if o ~= i and players[o].controller == 0 then players[o].controller = p.controller end
  end
  p.controller = 0
  for o = 0, 3 do players[o].flags = players[o].flags | 1 end

  local asked = false
  for _, f in ipairs(events) do
    test.on_exec(f, function()
      if not game.is_board_scene() or data.currentPlayerIndex ~= i or by_itself then return end
      if p.chain == chain and p.chainIndex == index and steps_left() > 0 and p.directionFlags & 0x80 ~= 0 then
        if not asked then t.note(string.format("The junction's event runs at the start of the move (flags %02X)",
                                               p.directionFlags)) end
        asked = true
      end
    end)
  end
  if by_itself then
    test.on_exec(0x800D76A0, function() -- The junction's arrows go up
      if not game.is_board_scene() or data.currentPlayerIndex ~= i then return end
      if p.chain == chain and p.chainIndex == index and steps_left() > 0 then
        if not asked then t.note("The junction's arrows go up on J") end
        asked = true
      end
    end)
  end

  -- Plays the player's turn as a human with a roll of 1, pressing A now and then; returns the space they end on
  local function play_one(turn, reverse, place)
    local wait_start = test.frame()
    t.wait_until(function()
      t.hold(0, (test.frame() - wait_start) % 90 < 6 and PAD.A or 0)
      return game.is_board_scene() and data.currentPlayerIndex == i
    end, "P" .. (i + 1) .. "'s turn (turn " .. turn .. ")")
    t.release(0)
    wait_for_board()
    if place then place() end
    p.flags = p.flags & ~1
    asked = false
    -- The next roll: 1 (and backward, as with a Reverse Mushroom, set as the roll is)
    local pending = true
    local hook = test.on_write(STEPS_LEFT, "s32", function(steps)
      if not pending or data.currentPlayerIndex ~= i then return end
      if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
      pending = false
      if reverse then p.directionFlags = p.directionFlags | 0x80 end
      return 1
    end)
    t.note(string.format("Turn %d: P%d on space %d flags %02X, moving %s", turn, i + 1, space_of(i), p.directionFlags,
                         reverse and "backward" or "forward"))
    local start, shot, asked_at = test.frame(), false, nil
    t.wait_until(function()
      if asked and not asked_at then asked_at = test.frame() end
      if asked_at and not shot and test.frame() - asked_at > 45 then
        t.screenshot("turn " .. turn .. " asked")
        shot = true
      end
      local f = test.frame() - start
      t.hold(0, f > 30 and f % 90 < 10 and PAD.A or 0)
      return game.is_board_scene() and data.currentPlayerIndex ~= i
    end, "P" .. (i + 1) .. "'s turn " .. turn .. " to end", 60 * 60 * 5)
    t.release(0)
    test.remove(hook)
    p.flags = p.flags | 1
    local s = space_of(i)
    t.note(string.format("Turn %d: P%d ended on space %d (chain %d, %d)%s, flags %02X", turn, i + 1, s, p.chain,
                         p.chainIndex, asked and ", asked" or "", p.directionFlags))
    t.check(s >= 0, "P" .. (i + 1) .. " is off the board's paths after turn " .. turn)
    return s
  end

  -- Puts the player on a chain position, as if they'd come from the one before it (or `from`), heading for the one
  -- after it (or another); and their model there (MBPlayerPosMasuSet)
  local function put(c, at, next_chain, next_at, from)
    if not next_chain then
      next_chain = c
      next_at = at + 1 < chain_length(c) and at + 1 or at
    end
    p.chain, p.chainIndex = c, at
    from = from or {c, at > 0 and at - 1 or at}
    p.prevChain, p.prevChainIndex = from[1], from[2]
    p.nextChain, p.nextChainIndex = next_chain, next_at
    p.directionFlags = 0
    data.currentSpaceIndex = chain_space(c, at)
    game_call(0x800ECB14, {i, chain_space(c, at)}, "P" .. (i + 1) .. "'s model to move")
    t.note("Put P", i + 1, " on space ", chain_space(c, at), " (chain ", c, ", ", at, "), heading for ", next_chain,
           ", ", next_at)
  end

  local problems = {}
  local s1 = play_one(1, true, function() put(chain, after_index) end)
  t.check(s1 == junction, string.format("Turn 1 should end on J (space %d), not space %d", junction, s1))

  local s2 = play_one(2, true)
  local expected2 = mode ~= "off" or by_itself
  if asked ~= expected2 then
    problems[#problems + 1] = "Turn 2 (a reverse move from where a reverse move ended): " ..
                              (expected2 and "not asked" or "asked")
  end
  if s2 == junction then problems[#problems + 1] = "Turn 2 didn't leave J" end
  local behind = step_to
  t.check(behind[1] >= 0, "Turn 2 didn't step")

  local s3 = play_one(3, false, function() put(behind[1], behind[2], chain, index) end)
  t.check(s3 == junction, string.format("Turn 3 should end on J (space %d) walking forward, not on %d", junction, s3))

  local other = i == 0 and 1 or 0
  local function swap_with_other()
    game_call(REVERSE_SWAP, {i, other}, "the swap")
    t.wait(10)
  end
  local s4 = play_one(4, true, function()
    swap_with_other()
    t.note("Swapped P", i + 1, " with P", other + 1, ": P", i + 1, " on space ", space_of(i))
    swap_with_other()
    t.note("Swapped back: P", i + 1, " on space ", space_of(i), " from ", p.prevChain, ",", p.prevChainIndex)
    t.check(space_of(i) == junction, "The swaps didn't put P" .. (i + 1) .. " back on J")
  end)
  local expected4 = mode == "Always"
  if asked ~= expected4 then
    problems[#problems + 1] = "Turn 4 (a reverse move after walking forward onto J): " ..
                              (expected4 and "not asked" or "asked")
  end
  if s4 == junction then problems[#problems + 1] = "Turn 4 didn't leave J" end
  if not expected4 and (step_to[1] ~= behind[1] or step_to[2] ~= behind[2]) then
    problems[#problems + 1] = string.format("Turn 4 should step back to %d,%d, the way they came, not %d,%d",
                                            behind[1], behind[2], step_to[1], step_to[2])
  end

  local s5 = play_one(5, true, function() put(chain, index, nil, nil, behind) end)
  local expected5
  if by_itself then expected5 = mode == "Always" else expected5 = mode ~= "off" end
  if asked ~= expected5 then
    problems[#problems + 1] = "Turn 5 (a reverse move after being put on J without walking there): " ..
                              (expected5 and "not asked" or "asked")
  end
  if s5 == junction then problems[#problems + 1] = "Turn 5 didn't leave J" end
  for _, m in ipairs(problems) do t.note("PROBLEM: ", m) end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- random_item_shop_rank_and_phase: an item shop's stock and Item Bag are for a random rank (each equally likely) and
-- the phase of a random turn (Chilly Waters, 20 turns: turns 1-5 early, 6-15 mid, 16-20 late), the same for both in a
-- visit. Many visits ("visits=n", 120) from one state at a shop's door, with the feature's random numbers seeded anew
-- each time. The computer always buys, and what it buys is made an Item Bag.
local SHOP_STATE = "TestStates/mp3-lua-shop-door.st"

local function random_item_shop_rank_and_phase()
  t.check(config.random_item_shop_rank_and_phase, "Run this with random_item_shop_rank_and_phase on")
  local visits = tonumber(arg_value("visits") or "120")
  set_up()
  wait_for_board()
  -- The shop's door: it reads the turn to see if it's the last, 8 instructions before calling MBDlgWinExec
  local entered = false
  test.on_read(addr_of(data, "currentTurn"), "u8", function(turn)
    if game.is_board_scene() and mem.u32(emu.pc() + 32) == 0x0C03B164 then entered = true end
  end)
  local turn_player = -1
  local start = test.frame()
  while not entered do
    t.check(test.frame() - start < 60 * 60 * 40, "No item shop in 40 minutes")
    if game.is_board_scene() and data.currentPlayerIndex ~= turn_player then
      turn_player = data.currentPlayerIndex
      for k = 0, 3 do players[k].coins = 100 end
    end
    press_off_board(start)
    t.wait()
  end
  t.release(0)
  players[data.currentPlayerIndex].coins = 100
  t.note("Item shop: ", describe())
  t.save_state(SHOP_STATE)
  local shopper = data.currentPlayerIndex

  local visit = -1
  local stock, bag = {}, {}
  test.on_exec(0x800EEA50, function()
    if not game.is_board_scene() or visit < 0 then return end
    local ra = gpr.ra
    if mem.u32(ra + 12) == 0x00041840 and mem.u32(ra + 24) == 0x00651821 then
      table.insert(stock[visit], {gpr.s1, gpr.v0})
    elseif mem.u32(ra) == 0x00108080 and mem.u32(ra + 12) == 0x02028021 then
      table.insert(bag[visit], {gpr.s0, gpr.v0})
    end
  end)
  local function visiting() return data.currentScene == SCENE.CHILLY_WATERS_BOARD and visit >= 0 end
  test.on_exec(0x8010BC38, function() if visiting() then gpr.v0 = 0 end end)
  test.on_exec(0x8010C154, function() if visiting() then gpr.v1 = 19 end end)

  local problems = {}
  local phases, ranks, bags, total = {[0] = 0, 0, 0}, {[0] = 0, 0, 0, 0}, 0, 0
  local function pair(e) return e[1] .. "/" .. e[2] end
  for n = 1, visits do
    t.load_state(SHOP_STATE)
    test.seed("random_item_shop_rank_and_phase", 1000 + n)
    stock[n], bag[n] = {}, {}
    visit = n
    t.wait_until(function() return #stock[n] > 0 or data.currentPlayerIndex ~= shopper or not game.is_board_scene() end,
                 "the shop's stock", 60 * 60 * 2)
    if #stock[n] == 0 then
      t.note("Visit ", n, ": no stock shown")
    else
      t.wait_until(function() return #bag[n] > 0 or data.currentPlayerIndex ~= shopper or not game.is_board_scene() end,
                   "the end of the visit", 60 * 60 * 3)
      local drawn = stock[n][1]
      if drawn[1] > 2 or drawn[2] > 3 then
        problems[#problems + 1] = "visit " .. n .. ": " .. pair(drawn)
      else
        phases[drawn[1]] = phases[drawn[1]] + 1
        ranks[drawn[2]] = ranks[drawn[2]] + 1
        total = total + 1
      end
      for _, e in ipairs(stock[n]) do
        if pair(e) ~= pair(drawn) then problems[#problems + 1] = "visit " .. n .. ": the stock changed" end
      end
      if #bag[n] > 0 then
        bags = bags + 1
        for _, e in ipairs(bag[n]) do
          if pair(e) ~= pair(drawn) then problems[#problems + 1] = "visit " .. n .. ": Item Bag " .. pair(e) ..
                                                                   ", stock " .. pair(drawn) end
        end
      end
      t.note("Visit ", n, ": stock ", list(stock[n], pair), " Item Bag ", list(bag[n], pair))
    end
  end
  visit = -1
  t.note("Phases ", phases[0], "/", phases[1], "/", phases[2], ", ranks ", ranks[0], "/", ranks[1], "/", ranks[2], "/",
         ranks[3], ", Item Bags ", bags, ", visits with stock ", total)
  t.check(total >= visits // 2, "Only " .. total .. " visits showed the stock")
  local slack = visits >= 100 and 0.13 or 0.3
  for k, expected in pairs({[0] = 0.25, 0.5, 0.25}) do
    if not near(phases[k], total, expected, slack) then
      problems[#problems + 1] = string.format("phase %d: %d of %d (expected %.0f%%)", k, phases[k], total,
                                              expected * 100)
    end
  end
  for k = 0, 3 do
    if not near(ranks[k], total, 0.25, slack) then
      problems[#problems + 1] = string.format("rank %d: %d of %d (expected 25%%)", k, ranks[k], total)
    end
  end
  if bags < total // 2 then problems[#problems + 1] = "only " .. bags .. " Item Bags in " .. total .. " visits" end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- uniform_random_targets: the random player picks (0x800EF0D8) are uniform, and so are Boo's "random" steals, from the
-- opponents with something to steal. Chilly Waters' Boo menus are 0x80107BB4 (coins or a star) and 0x80107BD4 (whom:
-- 4 is "random"); P2 uses a Boo Bell, with the menus' results set.
local BOO_TARGET_CODE = {0x50400005, 0x2610FFFF, 0x82E2000F, 0x14620004, 0x00101080, 0x2610FFFF, 0x0601FFF1,
                         0x00101080, 0x03A21021, 0x9452007A, 0x24110001}

function M.picks_made() test.vars().picks_done = true end

local function uniform_random_targets()
  t.check(config.uniform_random_targets, "Run this with uniform_random_targets on")
  local problems = {}
  set_up()
  wait_for_board()
  for k, s in ipairs({1, 0, 3, 2}) do
    players[k - 1].stars = s
    players[k - 1].coins = 10
  end
  local current = data.currentPlayerIndex
  local others, anyone = {[0] = 0, 0, 0, 0}, {[0] = 0, 0, 0, 0}
  local picked = false
  t.once(SLEEP, function()
    for _ = 1, 1200 do local r = call_game(0x800EF0D8, {1}) & 3; others[r] = others[r] + 1 end
    for _ = 1, 1200 do local r = call_game(0x800EF0D8, {0}) & 3; anyone[r] = anyone[r] + 1 end
    picked = true
  end)
  t.wait_until(function() return picked end, "the picks")
  t.note("Picks (P", current + 1, "'s turn): not them ", others[0], "/", others[1], "/", others[2], "/", others[3],
         ", anyone ", anyone[0], "/", anyone[1], "/", anyone[2], "/", anyone[3])
  if others[current] > 0 then
    problems[#problems + 1] = string.format("picked P%d (the current player) %d times", current + 1, others[current])
  end
  for k = 0, 3 do
    if k ~= current and not near(others[k], 1200, 1 / 3, 0.06) then
      problems[#problems + 1] = string.format("not current: P%d %d of 1200", k + 1, others[k])
    end
    if not near(anyone[k], 1200, 0.25, 0.05) then
      problems[#problems + 1] = string.format("anyone: P%d %d of 1200", k + 1, anyone[k])
    end
  end

  -- Boo: P2 uses a Boo Bell
  local STATE = "TestStates/mp3-lua-boo-bell.st"
  players[current].items[0] = game.ITEM.BOO_BELL
  players[current].coins = 60
  local routine = data.booRoutinePtr
  local started = false
  t.once(routine, function() started = true end)
  t.wait_until(function() return started or data.currentPlayerIndex ~= current end, "Boo", 60 * 60 * 2)
  t.check(started, "P" .. (current + 1) .. " didn't use the Boo Bell")
  t.save_state(STATE)

  local found = mem.find(table.unpack(BOO_TARGET_CODE))
  t.check(#found == 1, "Boo's target code found " .. #found .. " times")
  local target_at = found[1] + 8 * 4
  local steal_stars, stolen_from = -1, -1
  test.on_exec(0x80107BB4, function()
    if game.is_board_scene() and steal_stars >= 0 then
      local s = steal_stars
      t.once(gpr.ra, function() gpr.v0 = s end)
    end
  end)
  test.on_exec(0x80107BD4, function()
    if game.is_board_scene() and steal_stars >= 0 then t.once(gpr.ra, function() gpr.v0 = 4 end) end
  end)
  test.on_exec(target_at + 8, function()
    if game.is_board_scene() and steal_stars >= 0 then stolen_from = gpr.s2 end
  end)

  local function tally(stars, coins, star_counts, times)
    local result = {[0] = 0, 0, 0, 0}
    for n = 1, times do
      t.load_state(STATE)
      test.seed("uniform_random_targets", 2000 + n)
      for k = 0, 3 do
        if k ~= current then
          players[k].coins = coins[k + 1]
          players[k].stars = star_counts[k + 1]
        end
      end
      steal_stars = stars and 1 or 0
      stolen_from = -1
      t.wait_until(function() return stolen_from >= 0 or data.currentPlayerIndex ~= current end, "Boo's target",
                   60 * 60 * 2)
      if stolen_from < 0 then
        t.note("Boo ", n, ": no random target")
      else
        result[stolen_from & 3] = result[stolen_from & 3] + 1
      end
    end
    steal_stars = -1
    return result
  end

  -- Coins: P1 (3rd) has none, so P3 (1st) and P4 (2nd) are equally likely; the game picks P4 every time
  local coins = tally(false, {0, 0, 10, 10}, {1, 0, 3, 2}, tonumber(arg_value("coin_steals") or "60"))
  local coin_total = coins[0] + coins[1] + coins[2] + coins[3]
  t.note("Boo coin steals: ", coins[0], "/", coins[1], "/", coins[2], "/", coins[3])
  if coin_total < 50 then problems[#problems + 1] = "only " .. coin_total .. " coin steals" end
  if coins[0] > 0 or coins[current] > 0 then problems[#problems + 1] = "coin steals from P1 or the current player" end
  if not near(coins[2], coin_total, 0.5, 0.2) then
    problems[#problems + 1] = string.format("coin steals from P3: %d of %d", coins[2], coin_total)
  end
  -- Stars: everyone else has one, so each is equally likely; the game picks 50/30/20 by rank
  local stars = tally(true, {10, 0, 10, 10}, {1, 0, 3, 2}, tonumber(arg_value("star_steals") or "90"))
  local star_total = stars[0] + stars[1] + stars[2] + stars[3]
  t.note("Boo star steals: ", stars[0], "/", stars[1], "/", stars[2], "/", stars[3])
  if star_total < 75 then problems[#problems + 1] = "only " .. star_total .. " star steals" end
  if stars[current] > 0 then problems[#problems + 1] = "star steals from the current player" end
  for _, k in ipairs({0, 2, 3}) do
    if not near(stars[k], star_total, 1 / 3, 0.15) then
      problems[#problems + 1] = string.format("star steals from P%d: %d of %d", k + 1, stars[k], star_total)
    end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- --- Tests of what the D tests didn't cover ---

-- lucky_spaces (with custom_spaces and reveal_hidden_blocks too, say): the board's spaces get their custom types (the
-- right number of Lucky Spaces), drawn as such; P2 lands on a Lucky Space and gets an item or coins, and the count goes
-- up. Screenshots of the board and the landing.
local function lucky_spaces()
  t.check(config.lucky_spaces, "Run this with lucky_spaces on")
  local cs = require "mp3_custom_spaces"
  set_up()
  wait_for_board()
  t.wait(60)
  local spaces = t.state().mp_custom_spaces.spaces
  local counts, lucky, blue = {}, {}, 0
  for k, s in ipairs(spaces) do
    counts[s] = (counts[s] or 0) + 1
    if s == game.LUCKY then lucky[#lucky + 1] = k - 1 end
  end
  local parts = {}
  for s, n in pairs(counts) do parts[#parts + 1] = s .. ": " .. n end
  table.sort(parts)
  t.note("Custom spaces (board ", t.state().mp_custom_spaces.board, "): ", #spaces, "; ", table.concat(parts, ", "))
  t.check(#spaces == data.spaceCount, "The custom spaces aren't the board's: " .. #spaces .. " of " .. data.spaceCount)
  t.check(#lucky > 0, "No Lucky Spaces")
  -- (Lucky Spaces stay Blue Spaces in the board's spaces: they're drawn from the type lists, and landing on one is
  -- told apart by the custom spaces)
  local blue_lucky, drawn = 0, 0
  for _, k in ipairs(lucky) do
    if space_type(k) == SP.BLUE then blue_lucky = blue_lucky + 1 end
  end
  local lists = t.state().mp3_custom_spaces.space_lists
  drawn = lists[game.LUCKY + 1] and #lists[game.LUCKY + 1] or 0
  t.note("Lucky Spaces ", list(lucky), " (", blue_lucky, " of them Blue Spaces in the board's spaces, ", drawn,
         " drawn as Lucky Spaces); textures ", hex(t.state().mp3_custom_spaces.lucky_texture), " ",
         hex(t.state().mp3_custom_spaces.gold_texture))
  t.check(blue_lucky == #lucky, "Only " .. blue_lucky .. " of " .. #lucky .. " Lucky Spaces are Blue Spaces")
  t.check(drawn == #lucky, drawn .. " spaces are drawn as Lucky Spaces, not " .. #lucky)
  t.check(t.state().mp3_custom_spaces.lucky_texture ~= 0, "No Lucky Space texture")
  t.screenshot("board with custom spaces")

  -- P2 lands on a reachable Lucky Space
  local target
  for _, s in ipairs(reachable_spaces(SP.BLUE)) do
    if spaces[s + 1] == game.LUCKY then target = target or s end
  end
  t.check(target ~= nil, "No Lucky Space can be reached in one step")
  local before = {coins = players[1].coins, items = {players[1].items[0], players[1].items[1], players[1].items[2]},
                  count = game.lucky_space_count(1)}
  players[1].coins = 10
  before.coins = 10
  force_landing(1, target)
  t.wait_until(function() return steps_left() == 0 end, "the move to end", 60 * 60)
  t.screenshot("P2 landing on a Lucky Space")
  t.wait(25)
  t.screenshot("P2 on a Lucky Space")
  local scenes = play_turn(1)
  local after_items = {players[1].items[0], players[1].items[1], players[1].items[2]}
  t.note("P2's turn: ", list(scenes, scene_name), "; coins ", before.coins, " -> ", players[1].coins, ", items ",
         list(before.items), " -> ", list(after_items), ", Lucky Space count ", before.count, " -> ",
         game.lucky_space_count(1))
  t.check(space_of(1) == target, "P2 isn't on the Lucky Space")
  t.check(game.lucky_space_count(1) == before.count + 1, "The Lucky Space count didn't go up")
  local got_item = list(after_items) ~= list(before.items)
  t.check(got_item or players[1].coins > before.coins, "P2 got neither an item nor coins")

  -- After the round's mini-game the board is loaded again, and its spaces' sprites made with the Lucky Spaces': P2
  -- lands on another one
  local turn = data.currentTurn
  play_until(function() return data.currentTurn > turn and game.is_board_scene() and data.currentPlayerIndex == 1 end,
             "P2's next turn", 60 * 60 * 20)
  wait_for_board()
  target = nil
  for _, s in ipairs(reachable_spaces(SP.BLUE)) do
    if spaces[s + 1] == game.LUCKY and s ~= space_of(1) then target = target or s end
  end
  t.check(target ~= nil, "No other Lucky Space can be reached in one step")
  force_landing(1, target)
  t.wait_until(function() return steps_left() == 0 end, "the move to end", 60 * 60)
  t.screenshot("P2 landing on a Lucky Space after the board loaded again")
  t.wait(25)
  t.screenshot("P2 on a Lucky Space after the board loaded again")
end

-- double_coin_mini_games: on turns 5, 10..., a message says the round's mini-game gives double coins; the mini-game
-- after it (turn 6's, as the turn's start shows the coming round: (turn - 1) % 5 == 0) pays double
local function double_coin_mini_games()
  t.check(config.double_coin_mini_games, "Run this with double_coin_mini_games on")
  set_up()
  wait_for_board()
  data.currentTurn = 5
  local text
  test.on_exec(0x800EC92C, function()
    if valid(gpr.a1) and not text then text = mp.unformat_text(mem.string(gpr.a1, 200)) end
  end)
  t.wait_until(function() return text ~= nil end, "the bonus message", 60 * 60 * 5)
  t.wait(40)
  t.screenshot("bonus mini-game message")
  t.note("Message: ", text)
  t.check(text:find("Bonus Mini%-Game") ~= nil, "The message isn't the bonus message: " .. text)
  -- The mini-game after turn 5's round is played on turn 6 (the turn goes up first): (6 - 1) % 5 == 0
  local raw, coins = {}, {}
  play_until(function() return data.currentScene == SCENE.MINI_GAME_RESULTS end, "the mini-game's results",
             60 * 60 * 15)
  t.wait(60)
  for i = 0, 3 do
    raw[i + 1] = mem.u16(addr_of(players[i], "gameCoinsMain")) + mem.u16(addr_of(players[i], "gameCoinsExtra"))
    coins[i + 1] = players[i].coins
  end
  t.screenshot("mini-game results")
  play_until(function() return game.is_board_scene() end, "the board", 60 * 60 * 5)
  t.wait(60)
  local problems = {}
  for i = 1, 4 do
    local got = players[i - 1].coins - coins[i]
    t.note("P", i, ": the mini-game's coins ", raw[i], ", got ", got, " (", coins[i], " -> ", players[i - 1].coins, ")")
    if raw[i] > 0 and got ~= 2 * raw[i] and players[i - 1].coins < 999 then
      problems[#problems + 1] = string.format("P%d got %d, not %d", i, got, 2 * raw[i])
    end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- team_scores (with team_mini_games, team_control): teammates have the same coins and stars on the board through a
-- round, its mini-game and the next player's turn
local function team_scores()
  t.check(config.team_scores, "Run this with team_scores on")
  set_up()
  wait_for_board()
  -- (the state starts in P2's turn, before the scores are made the same at a turn's start)
  for p = 0, 3 do
    for _, q in ipairs(mp.teammates(p)) do
      if q > p then
        players[q].coins = players[p].coins
        players[q].stars = players[p].stars
      end
    end
  end
  -- A mismatch on the board that lasts a second (while the game counts coins up or down, a teammate's follow a frame
  -- later). During a duel or a battle, the teammates of the players in it have 0 coins (mp_team_duels and
  -- mp_team_battles), and get the team's back after it: those aren't counted.
  local mismatches, since = {}, nil
  local function check()
    local m
    if game.is_board_scene() then
      for p = 0, 3 do
        for _, q in ipairs(mp.teammates(p)) do
          local zeroed = players[p].coins == 0 or players[q].coins == 0
          local differ = (players[p].coins ~= players[q].coins and not zeroed) or players[p].stars ~= players[q].stars
          if q > p and differ then
            m = string.format("%s turn %d: P%d %dc %ds, teammate P%d %dc %ds", scene_name(data.currentScene),
                              data.currentTurn, p + 1, players[p].coins, players[p].stars, q + 1, players[q].coins,
                              players[q].stars)
          end
        end
      end
    end
    if not m then
      since = nil
    elseif not since then
      since = test.frame()
      t.note("Mismatch: ", m)
    elseif test.frame() - since == 60 then
      mismatches[#mismatches + 1] = m
      t.note("TEAM MISMATCH ", m)
    end
  end
  local teams = {}
  for i = 0, 3 do teams[#teams + 1] = "P" .. (i + 1) .. " team " .. mp.team(i) end
  t.note("Teams: ", table.concat(teams, ", "))
  t.wait(5)
  check()
  local turn = data.currentTurn
  play_until(function() return data.currentTurn > turn and game.is_board_scene() and data.currentPlayerIndex >= 1 end,
             "the next round's second turn", 60 * 60 * 20, check)
  t.screenshot("team scores")
  t.check(#mismatches == 0, #mismatches .. " team mismatches, first: " .. (mismatches[1] or ""))
end

-- random_chance_order, chance_prize_replace, chance_swap_instead_of_transfer, chance_time_fix: P2 lands on a Chance
-- Space; Chance Time picks two different players, the order its blocks stop in is a permutation, and the prize it
-- gives is one the replacements allow
local function chance_time()
  set_up()
  wait_for_board()
  for i = 0, 3 do
    players[i].coins = 20 + i
    players[i].stars = i
  end
  local r = {orders = {}, prizes = {}}
  -- (arg prize=<n>: the prize is made n)
  local forced = tonumber(arg_value("prize") or "")
  test.on_write(addr_of(data, "chancePrize"), "s8", function(v)
    if forced and v >= 0 then v = forced end
    r.prizes[#r.prizes + 1] = v
    if forced and v >= 0 then return v end
  end)
  local spaces = reachable_spaces(SP.CHANCE)
  t.check(#spaces > 0, "No Chance Space can be reached in one step")
  force_landing(1, spaces[1])
  local shot = false
  local scenes = play_until(function() return game.is_board_scene() and data.currentPlayerIndex ~= 1 end,
                            "P2's turn to end", 60 * 60 * 10, function()
    if data.currentScene == SCENE.CHANCE_TIME then
      r.order = {data.chanceOrder[0], data.chanceOrder[1], data.chanceOrder[2]}
      r.players = {data.chancePlayer1, data.chancePlayer2}
      r.prize = data.chancePrize
      r.before = r.before or {players[0].coins, players[1].coins, players[2].coins, players[3].coins}
      r.stars_before = r.stars_before or {players[0].stars, players[1].stars, players[2].stars, players[3].stars}
      if not shot and r.prize >= 0 then
        shot = test.frame()
        t.screenshot("Chance Time's prize")
      end
      if shot and test.frame() - shot == 240 then t.screenshot("Chance Time's outcome") end
    end
  end)
  t.check(contains(scenes, SCENE.CHANCE_TIME), "No Chance Time: " .. list(scenes, scene_name))
  local prize = r.prizes[#r.prizes] or -1
  t.note("Chance Time: players ", list(r.players or {}), ", order ", list(r.order or {}), ", prizes set ",
         list(r.prizes), " (", game.CHANCE_PRIZE_NAMES[prize] or prize, "); ", describe())
  t.check(r.players and r.players[1] ~= r.players[2], "Chance Time picked the same player twice")
  local seen = {}
  for _, o in ipairs(r.order or {}) do seen[o] = true end
  t.check(seen[0] and seen[1] and seen[2], "The blocks' order isn't a permutation: " .. list(r.order or {}))
  if config.chance_prize_replace then
    local allowed = {}
    for k = 0, 8 do
      local to = config["chance_prize_" .. string.lower(game.CHANCE_PRIZE_KEYS[k])]
      if to then allowed[to] = true end
    end
    t.check(allowed[game.CHANCE_PRIZE_NAMES[prize]] == true,
            "The prize " .. tostring(game.CHANCE_PRIZE_NAMES[prize]) .. " isn't one of the replacements")
  end
  -- chance_swap_instead_of_transfer: all coins or all stars swap the two players' (either way round)
  local P = game.CHANCE_PRIZE
  if config.chance_swap_instead_of_transfer and r.players and (prize == P.COINS_ALL or prize == P.STARS_ALL) then
    local a, b = r.players[1], r.players[2]
    local field = prize == P.COINS_ALL and "coins" or "stars"
    local before = prize == P.COINS_ALL and r.before or r.stars_before
    t.note("P", a + 1, " ", before[a + 1], " -> ", players[a][field], ", P", b + 1, " ", before[b + 1], " -> ",
           players[b][field], " ", field)
    t.check(players[a][field] == before[b + 1] and players[b][field] == before[a + 1],
            "The " .. field .. " weren't swapped")
  end
end

-- A custom board (a PartyPlanner64 board: arg "state=<file>", a state of its first turn, as mp3w_tests' sbs_board makes
-- for Shiver Blossom Shore), with the features on: a round and its mini-game are played, with screenshots, and nothing
-- fails. The features whose code checks failed (mp.known_code: they're off there) are logged, and they're checked
-- against arg "off=<id>,<id>" (the ones expected to be off: none by default).
local function custom_board()
  set_up(arg_value("state") or "TestStates/mp3w-sbs-turn1-ws-false.st")
  wait_for_board()
  t.note("Custom board: ", tostring(game.custom_board()), "; ", data.spaceCount, " spaces; ", describe())
  t.wait(60)
  t.screenshot("custom board")
  local turn = data.currentTurn
  local shots = 0
  play_until(function() return data.currentTurn > turn and game.is_board_scene() and data.currentPlayerIndex >= 1 end,
             "a round and its mini-game", 60 * 60 * 25, function(start)
    if (test.frame() - start) % (60 * 40) == 0 and shots < 8 then
      shots = shots + 1
      t.screenshot("custom board, " .. scene_name(data.currentScene))
    end
  end)
  t.wait(60)
  t.screenshot("custom board, the next round")
  local off = {}
  for feature in pairs(t.state().mario_party.unknown_code) do off[#off + 1] = feature end
  table.sort(off)
  local expected = {}
  for id in string.gmatch(arg_value("off") or "", "[^,]+") do expected[#expected + 1] = id end
  table.sort(expected)
  t.note("Features off for unknown code: ", list(off), "; ", describe())
  t.check(table.concat(off, ",") == table.concat(expected, ","),
          "Off for unknown code: " .. list(off) .. ", expected " .. list(expected))
end

-- A player's items, by name
local function items_text(i)
  local names = {}
  for k = 0, 2 do
    local item = players[i].items[k]
    if item ~= game.ITEM.NONE then names[#names + 1] = game.ITEM_KEYS[item] or tostring(item) end
  end
  return list(names)
end

-- --- Bingo (test.message: a message as the bingo site sends it) ---

-- A message from the bingo site (a table, sent as JSON, or text as it is); the scripts get it at the next frame's start
local function from_site(message)
  test.message(type(message) == "string" and message or json.encode(message))
  t.wait(3)
end

-- The players' characters, coins and stars
local function scores_and_characters()
  local parts = {}
  for i = 0, 3 do
    parts[#parts + 1] = string.format("P%d %s %dc %ds", i + 1, character_name(players[i].character), players[i].coins,
                                      players[i].stars)
  end
  return table.concat(parts, ", ")
end

-- The cards the tests' bingo site sends: two characters share one (its formatted name isn't ASCII), one has one of its
-- own (its name in lowercase), and one shares one with DK (their names run together, in mixed case)
local function bingo_cards()
  return {
    {name = "DAISY PEACH", formattedName = "\xC3\x89quipe \xC3\x9Cber", bingos = 1, squares = 7,
     characters = {"DAISY", "PEACH"}},
    {name = "mario", formattedName = "Red Team", bingos = 2, squares = 4, characters = {"MARIO"}},
    {name = "LuigiDK", formattedName = "Green", bingos = 1, squares = 9, characters = {"LUIGI", "DK"}},
  }
end

-- The bingo site's messages: its cards (kept in the session: each character goes by its card's name), and a bingo
-- admin's corrections (player-override). A correction that isn't valid changes nothing and sends nothing; a valid one
-- sets a player's character, coins, stars and items (their teammates' coins and stars too with team_scores) and sends
-- every player to the bingo page. The teammates are the new character's (teams go by character), as in D. (Run with
-- configured_characters off: a character set there would win.)
local function bingo_messages()
  set_up()
  t.wait(5)
  local problems = {}
  local function expect(ok, what)
    if not ok then problems[#problems + 1] = what end
  end

  -- The cards
  from_site({type = "cards", cards = bingo_cards()})
  local session = session_of("mario_party")
  local names = {}
  for key, name in pairs(session.card_names) do names[#names + 1] = key .. " = " .. name end
  t.note("Cards: ", list(session.cards, function(c)
    return string.format("%s (%d bingos, %d squares: %s)", c.name, c.bingos, c.squares,
                         list(c.characters, character_name))
  end), "; names: ", table.concat(names, ", "))
  expect(#session.cards == 3, #session.cards .. " cards, not 3")
  for key, formatted in pairs({DAISY = "\xC3\x89quipe \xC3\x9Cber", PEACH = "\xC3\x89quipe \xC3\x9Cber",
                               MARIO = "Red Team", LUIGI = "Green", DK = "Green"}) do
    local want = mp.game_name(formatted)
    local got = session.card_names[key]
    expect(got == want, key .. "'s card name is " .. tostring(got) .. ", not " .. want)
  end
  expect(session.card_names.WARIO == nil, "Wario has a card name")
  local card = mp.bingo_card(mp.CHARACTER.LUIGI)
  expect(card ~= nil and card.bingos == 1 and card.squares == 9, "LUIGI's card isn't the third")
  expect(mp.bingo_card(mp.CHARACTER.WARIO) == nil, "Wario has a card")

  -- Corrections that aren't valid (P1 would get 77 coins and 4 stars)
  local function unchanged(message, why)
    clear_sent()
    local before = scores_and_characters()
    from_site(message)
    local after = scores_and_characters()
    t.note(why, ": ", after == before and "nothing changed" or after)
    expect(after == before, why .. " changed " .. before .. " -> " .. after)
    local count = sent().count
    expect(count == 0, why .. " sent " .. count .. " messages")
  end
  local function correction(changes)
    local m = {type = "player-override", player = 1, chr = character_name(players[0].character), coins = 77,
               stars = 4, items = {}}
    for k, v in pairs(changes) do m[k] = v end
    return m
  end
  unchanged(correction({player = 5}), "Player 5")
  unchanged(correction({player = 0}), "Player 0")
  unchanged(correction({chr = "UNDEFINED"}), "A character the game doesn't have")
  unchanged(correction({chr = "BOWSER"}), "Not a character")
  unchanged(correction({coins = 1000}), "1000 coins")
  unchanged(correction({coins = -1}), "-1 coins")
  unchanged(correction({stars = 100}), "100 stars")
  unchanged(correction({items = {"NONE"}}), "The item NONE")
  unchanged(correction({items = {"BANANA"}}), "An item the game doesn't have")
  unchanged(correction({items = {"MUSHROOM", "MUSHROOM", "MUSHROOM", "MUSHROOM"}}), "4 items")
  unchanged(correction({coins = "lots"}), "Coins as text")
  unchanged("{\"type\": \"player-override\", \"player\": 1,", "Text that isn't JSON")
  unchanged({player = 1, coins = 77}, "A message without a type")

  -- A correction
  clear_sent()
  local target = 1
  local old = {}
  for i = 0, 3 do old[i] = {players[i].coins, players[i].stars} end
  local new_items = {"MUSHROOM", "SKELETON_KEY", "BOO_BELL"}
  from_site({type = "player-override", player = target + 1, chr = "WALUIGI", coins = 55, stars = 3,
             items = new_items})
  t.note("After the correction: ", scores_and_characters(), "; items ", items_text(target))
  local p = players[target]
  local teammates = mp.teammates(target) -- (the new character's: teams are by character)
  expect(p.character == mp.CHARACTER.WALUIGI, "The corrected player is " .. character_name(p.character))
  expect(p.coins == 55 and p.stars == 3, string.format("The corrected player has %dc %ds", p.coins, p.stars))
  expect(p.maxCoins >= 55, "The corrected player's most coins are " .. p.maxCoins)
  for i = 0, 3 do
    if i ~= target then
      local is_teammate = false
      for _, q in ipairs(teammates) do
        if q == i then is_teammate = true end
      end
      local want = (is_teammate and config.team_scores) and {55, 3} or old[i]
      expect(players[i].coins == want[1] and players[i].stars == want[2],
             string.format("P%d has %dc %ds, not %dc %ds", i + 1, players[i].coins, players[i].stars, want[1], want[2]))
    end
  end
  expect(items_text(target) == list(new_items), "The corrected player's items are " .. items_text(target))
  local s = sent()
  for i = 1, 4 do expect(s.players[i] ~= nil, "No player message for P" .. i) end
  local m = s.players[target + 1]
  if m then
    t.note("Its player message: ", json.encode(m))
    expect(m.chr == "WALUIGI" and m.coins == 55 and m.stars == 3, "The player message isn't the correction's")
    expect(list(m.items or {}) == list(new_items), "The player message's items are " .. list(m.items or {}))
  end
  -- The game goes on with the corrected player
  t.wait(120)
  t.screenshot("after the correction")
  t.wait(240)
  expect(game.is_board_scene(), "Not on the board after the correction: " .. scene_name(data.currentScene))
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- rank_players_by_bingo_score: the game places the players (at the end of the game) by their cards' bingos, then
-- squares, then stars, then coins. With cards that put Peach (P4) first, Mario (P3)
-- second, Daisy (P1) third and Luigi (P2, without a card) last, every placement (the game's function, for one
-- player: the players ahead of them) should be by that score.
local function bingo_ranking()
  t.check(config.rank_players_by_bingo_score, "Run this with rank_players_by_bingo_score on")
  set_up()
  wait_for_board()
  data.totalTurns = data.currentTurn
  -- Each character's card: bingos and squares
  local cards = {[mp.CHARACTER.PEACH] = {2, 1}, [mp.CHARACTER.MARIO] = {1, 5}, [mp.CHARACTER.DAISY] = {1, 2}}
  local message = {}
  for c, card in pairs(cards) do
    local key = mp.CHARACTER_KEYS[c]
    message[#message + 1] = {name = key, formattedName = mp.CHARACTER_NAMES[c], bingos = card[1], squares = card[2],
                             characters = {key}}
  end
  from_site({type = "cards", cards = message})
  local function score(i)
    local card = cards[players[i].character]
    return {card and card[1] or 0, card and card[2] or 0, players[i].stars, players[i].coins}
  end
  local function greater(a, b)
    for k = 1, 4 do
      if a[k] ~= b[k] then return a[k] > b[k] end
    end
    return false
  end
  local r = {placed = {}, count = {}, final = 0}
  test.on_exec(0x800EEA50, function()
    if mem.u32(0x800EE9E0) ~= 0x0C03BB2C then return end -- (another overlay)
    local i = saved_of("mp_bingo_ranking").ranked
    if i > 3 then return end
    local ahead = 0
    for q = 0, 3 do
      if q ~= i and greater(score(q), score(i)) then ahead = ahead + 1 end
    end
    -- (some games place the players on every frame, for the board's panels: each placement is kept once)
    local scene = scene_name(data.currentScene)
    local key = string.format("P%d (%s) %d ahead (want %d) in %s", i + 1, table.concat(score(i), "/"), gpr.v0, ahead,
                              scene)
    if not r.count[key] then
      r.placed[#r.placed + 1] = {key = key, player = i, got = gpr.v0, want = ahead, frame = test.frame()}
      r.count[key] = 0
    end
    r.count[key] = r.count[key] + 1
    if data.currentScene == SCENE.FINAL_RESULTS then r.final = r.final + 1 end
  end)
  play_until(function() return data.currentScene == SCENE.FINISH_BOARD end, "the end of the game", 60 * 60 * 15)
  for shot = 1, 20 do -- (screenshots as the board's end goes on)
    local at = test.frame() + 450
    play_until(function() return test.frame() >= at or data.currentScene == SCENE.FINAL_RESULTS end,
               "the final results", 60 * 60)
    if data.currentScene == SCENE.FINAL_RESULTS then break end
    t.screenshot(scene_name(data.currentScene) .. " " .. shot)
  end
  t.wait(60)
  t.screenshot("final results")
  t.note(#r.placed, " placements (bingos/squares/stars/coins): ", list(r.placed, function(e)
    return e.key .. " from frame " .. e.frame .. (r.count[e.key] > 1 and " x" .. r.count[e.key] or "")
  end), "; ", r.final, " in the final results")
  t.check(#r.placed > 0, "The game placed nobody")
  local wrong = {}
  for _, e in ipairs(r.placed) do
    if e.got ~= e.want then wrong[#wrong + 1] = string.format("P%d: %d ahead, not %d", e.player + 1, e.got, e.want) end
  end
  t.check(#wrong == 0, table.concat(wrong, "; "))
end

-- player_info and the turn message: the state starts as P2's turn 1 starts (turn 1.25); P2 lands on a Blue Space (+3
-- coins), which goes to the bingo page, and then it's P3's turn (1.5)
local function bingo_turns()
  set_up()
  wait_for_board()
  local turn = sent().last.turn
  t.check(turn ~= nil and turn.currentTurn == 1.25 and turn.totalTurns == data.totalTurns,
          "The turn message isn't P2's turn 1: " .. (turn and json.encode(turn) or "none"))
  force_landing(1, reachable_spaces(SP.BLUE)[1])
  play_turn(1)
  t.wait(5)
  turn = sent().last.turn
  t.note("Turn message: ", json.encode(turn), "; ", sent().count, " messages")
  t.check(turn.currentTurn == 1.5, "The turn message isn't P3's turn 1: " .. tostring(turn.currentTurn))
  if config.player_info then
    local p2 = sent().players[2]
    t.note("P2's message: ", p2 and json.encode(p2) or "none")
    t.check(p2 ~= nil and p2.coins == players[1].coins and p2.chr == "LUIGI" and p2.itemSlots == 3,
            "The bingo page didn't get P2's coins: " .. (p2 and p2.coins or "none") .. ", not " .. players[1].coins)
  end
  t.screenshot("P3's turn")
end

-- The cards for bingo_player_names and superstars_mini_games: Daisy's has a name, Luigi's is "CPU" (he goes by his
-- character's name), Mario and Peach share one; Waluigi has none
local function named_cards()
  return {
    {name = "DAISY", formattedName = "Flower", bingos = 0, squares = 1, characters = {"DAISY"}},
    {name = "LUIGI", formattedName = "Cpu", bingos = 0, squares = 2, characters = {"LUIGI"}},
    {name = "MARIO PEACH", formattedName = "Team R\xC3\xA9d", bingos = 1, squares = 6, characters = {"MARIO", "PEACH"}},
  }
end

-- bingo_player_names: players go by their cards' names, in their characters' colors. The characters' name messages
-- (as the game has them: alone, maybe in a color) become the names; then a game message with a player's name: the Last
-- Five Turns standings (the round after turn 15 of 20), where the name is in its character's color (screenshots)
local function bingo_names()
  t.check(config.bingo_player_names, "Run this with bingo_player_names on")
  set_up()
  wait_for_board()
  from_site({type = "cards", cards = named_cards()})
  local problems = {}
  local function expect(ok, what)
    if not ok then problems[#problems + 1] = what end
  end
  local C = mp.CHARACTER
  local cases = {
    {"\x0BDaisy\x00", "\x0B" .. mp.format_text(game.text_color(C.DAISY) .. "Flower") .. "\x00"},
    {"\x0B\x05Daisy\x19\x00\x00", "\x0B" .. mp.format_text(game.text_color(C.DAISY) .. "Flower") .. "\x00\x00"},
    {"\x0BLUIGI\x00", "\x0B" .. mp.format_text(game.text_color(C.LUIGI) .. "Luigi") .. "\x00"},
    {"\x0BPeach\x00", "\x0B" .. mp.format_text(game.text_color(C.PEACH) .. mp.game_name("Team R\xC3\xA9d")) .. "\x00"},
    {"\x0BWaluigi\x00", "\x0BWaluigi\x00"},
    {"\x0BDaisy is here\x00", "\x0BDaisy is here\x00"},
  }
  for _, case in ipairs(cases) do
    local got = bingo_names_module.change_message(0x1B10, case[1])
    t.note(mp.unformat_text(case[1]), " -> ", mp.unformat_text(got))
    expect(got == case[2], mp.unformat_text(case[1]) .. " became " .. mp.unformat_text(got) .. ", not " ..
           mp.unformat_text(case[2]))
  end
  local standings = bingo_names_module.change_message(0x4301, "\x0B\x11 is first!\xFF")
  expect(standings == game.window_text("<1> is first!"), "The standings are " .. mp.unformat_text(standings))

  -- The Last Five Turns standings
  local r = {ids = {}, windows = {}}
  test.on_exec(0x8005B43C, function()
    local id = gpr.a1
    if id == 0x4301 or id == 0x4304 then
      r.ids[#r.ids + 1] = id
      r.windows[#r.windows + 1] = game.s16(gpr.a0)
    end
  end)
  data.currentTurn = 15
  play_until(function() return #r.ids > 0 end, "the Last Five Turns standings", 60 * 60 * 20)
  t.wait(180)
  t.screenshot("first place")
  -- The name (argument <1>) has a color of its own (window + 178, as color code - 1): its character's
  local w = r.windows[1]
  local code = mem.u8(game.window_address(w) + 178) + 1
  local color = mem.u16(game.window_address(w) + code * 2)
  local whose = {}
  for i = 0, 3 do
    local c = players[i].character
    if game.TEXT_COLORS[c] == color then whose[#whose + 1] = character_name(c) end
  end
  t.note("Window ", w, " (message ", string.format("0x%04X", r.ids[1]), "): the name's color code ", code, " is ",
         string.format("%04X", color), ", the color of ", list(whose))
  expect(code >= 2 and code <= 7 and #whose > 0, "The name isn't in a player's character's color")
  t.wait(240)
  t.screenshot("first place, later")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- superstars_mini_games (with bingo_player_names, and a bingo address: test mode never connects): the round's
-- mini-game is picked from Superstars' (the panels are kept 2 blue and 2 red, for a 2 vs 2), the roulette shows their
-- names, and the bingo page gets the pick (a superstars message). The board waits on the message until the results
-- come: results for another mini-game, or that don't fit it, are ignored; then the right ones are the mini-game's
-- results (the rules screen and the mini-game are skipped), and the bingo page gets that they came.
local function superstars()
  t.check(config.superstars_mini_games and (config.bingo_url or "") ~= "",
          "Run this with superstars_mini_games on and a bingo address")
  local T, PHASE_WAITING = game.MINI_GAME_TYPE, 2
  local function s() return t.state().superstars_mini_games end
  set_up()
  wait_for_board()
  from_site({type = "cards", cards = named_cards()})
  local superstars_names = {}
  for _, g in ipairs(superstars_module.GAMES) do superstars_names[g[2]] = true end

  -- The roulette's names, as its windows get them
  local r = {shown = {}, first = nil}
  test.on_exec(0x8005B43C, function()
    local buffer = saved_of("superstars_mini_games").name_buffer
    if buffer ~= 0 and gpr.a1 >= buffer and gpr.a1 < buffer + 64 * 5 then
      local name = mp.unformat_text(mem.string(gpr.a1, 64)):gsub("<[%u_]+>", "")
      if not r.shown[name] then
        r.shown[name] = true
        r.first = r.first or test.frame()
      end
    end
  end)
  play_until(function() return r.first ~= nil and test.frame() - r.first >= 40 end, "the roulette's names",
             60 * 60 * 15, function() hold_colors() end)
  t.screenshot("roulette")
  play_until(function() return s().phase == PHASE_WAITING end, "the Superstars message", 60 * 60 * 5,
             function() hold_colors() end)
  local name = superstars_module.GAMES[s().game][2]
  local kind = game.MINI_GAME_TYPE_NAMES[s().type]
  local shown = {}
  for n in pairs(r.shown) do shown[#shown + 1] = n end
  t.note("Superstars mini-game ", name, " (", kind, "); the roulette showed ", list(shown))
  local problems = {}
  local function expect(ok, what)
    if not ok then problems[#problems + 1] = what end
  end
  expect(r.shown[name], "The roulette didn't show " .. name)
  for _, n in ipairs(shown) do expect(superstars_names[n], "The roulette showed " .. n) end
  local m = sent().last.superstars
  t.note("Its message: ", m and json.encode(m) or "none")
  expect(m ~= nil and m.game == name and m.category == kind and #m.players == 4 and m.submitted == false,
         "The superstars message isn't the pick")

  -- The board waits
  t.wait(60 * 5)
  t.screenshot("Superstars message")
  expect(s().phase == PHASE_WAITING and game.is_board_scene(), "The board didn't wait for the results")

  -- The results
  local results = {type = "superstars-results", game = name}
  local want = {}
  if s().type == T.BATTLE then
    results.ranks = {2, 1, 4, 3}
    want = {1, 0, 3, 2}
  elseif s().type == T.DUEL then
    results.winner = s().duelists[1] + 1
    for i = 0, 3 do want[i + 1] = i == s().duelists[1] and 10 or 0 end
  else
    results.coins = {10, 0, 25, 5}
    want = {10, 0, 25, 5}
  end
  local function wrong(changes, why)
    local m2 = {}
    for k, v in pairs(results) do m2[k] = v end
    for k, v in pairs(changes) do m2[k] = v end
    from_site(m2)
    expect(not session_of("superstars_mini_games").has_results and s().phase == PHASE_WAITING, why .. " were taken")
  end
  wrong({game = "Not This Mini-Game"}, "Results for another mini-game")
  wrong({coins = {1, 2, 3}, ranks = {1, 2, 3}, winner = 7}, "Results that don't fit")
  wrong({coins = "lots"}, "Results that aren't valid")
  clear_sent()
  from_site(results)
  expect(session_of("superstars_mini_games").has_results, "The results weren't taken")
  m = sent().last.superstars
  expect(m ~= nil and m.submitted == true, "The bingo page didn't get that the results came")

  local scenes = play_until(function(seen)
    return data.currentScene == SCENE.MINI_GAME_RESULTS or data.currentScene == SCENE.BATTLE_GAME_RESULTS or
           (s().phase == 0 and game.is_board_scene() and data.currentPlayerIndex == 0)
  end, "the results", 60 * 60 * 5)
  t.note("Scenes: ", list(scenes, scene_name))
  expect(not contains(scenes, SCENE.MINI_GAME_RULES), "The rules screen wasn't skipped")
  if s().type ~= T.DUEL then
    local got = {}
    for i = 0, 3 do got[i + 1] = mem.u16(addr_of(players[i], "gameCoinsMain")) end
    t.note("The results screen's coins (or places): ", list(got))
    expect(list(got) == list(want), "The results are " .. list(got) .. ", not " .. list(want))
    t.wait(120)
    t.screenshot("results")
  end
  play_until(function() return game.is_board_scene() and data.currentPlayerIndex == 0 end, "the next turn",
             60 * 60 * 5)
  t.note("Back on the board: ", describe())
  expect(s().phase == 0, "The Superstars mini-game is still on")
  t.check(#problems == 0, table.concat(problems, "; "))
end

M.tests = {
  test_("smoke", 60 * 60, smoke),
  test_("game_text_not_utf8", 60 * 60, game_text_not_utf8),
  test_("turn_counter", 60 * 60 * 20, turn_counter),
  test_("randomize_state", 60 * 60 * 5, randomize_state),
  test_("single_use_battle_spaces", 60 * 60 * 20, single_use_battle_spaces),
  test_("battle_coin_distribution", 60 * 60 * 15, battle_coin_distribution),
  test_("auto_start_next_board", 60 * 60 * 30, auto_start_next_board),
  test_("save_state_in_call", 60 * 60 * 20, save_state_in_call),
  test_("unlock_everything", 60 * 60 * 20, unlock_everything),
  test_("final_results_do_not_proceed", 60 * 60 * 25, final_results_do_not_proceed),
  test_("balance_super_hard_cpu", 60 * 60 * 20, balance_super_hard_cpu),
  test_("log_jam_mistakes", 60 * 60 * 20, log_jam_mistakes),
  test_("slot_synch_human_partner", 60 * 60 * 40, slot_synch_human_partner),
  test_("frigid_bridges_fps", 60 * 60 * 20, frigid_bridges_fps),
  test_("reverse_junctions", 60 * 60 * 40, reverse_junctions),
  test_("random_item_shop_rank_and_phase", 60 * 60 * 60, random_item_shop_rank_and_phase),
  test_("uniform_random_targets", 60 * 60 * 60, uniform_random_targets),
  test_("lucky_spaces", 60 * 60 * 30, lucky_spaces),
  test_("double_coin_mini_games", 60 * 60 * 25, double_coin_mini_games),
  test_("team_scores", 60 * 60 * 25, team_scores),
  test_("chance_time", 60 * 60 * 15, chance_time),
  test_("custom_board", 60 * 60 * 30, custom_board),
  test_("bingo_turns", 60 * 60 * 10, bingo_turns),
  test_("bingo_names", 60 * 60 * 25, bingo_names),
  test_("superstars", 60 * 60 * 25, superstars),
  test_("bingo_ranking", 60 * 60 * 20, bingo_ranking),
  test_("bingo_messages", 60 * 60 * 5, bingo_messages),
}

return M
