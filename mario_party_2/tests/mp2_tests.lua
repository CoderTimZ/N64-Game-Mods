-- Mario Party 2's tests (test mode: see rmg.test), from the D plugins' test/mp2test.d, plus tests of the features it
-- didn't cover. The runs and their settings (N64TEST_CONFIG) are in the D tests' configs (test/mp2-config*.json); see
-- each test.
local t = require "rmg.test"
local mp = require "mario_party"
local game = require "mario_party_2"
local custom = require "mp_custom_spaces"
local json = require "rmg.json"
local random_bonus_module = require "random_bonus" -- (its messages, for messages_unit: it loads with the feature off,
                                                   -- without its hooks)

local M = {}

local SCENE, SP, PAD, ITEM = game.SCENE, game.SPACE, t.PAD, game.ITEM
local data, players, panels = game.data, game.players, game.panels

-- States the tests start from, in the test emulator's folder (TestStates/), made from boot with the D plugin's options
-- off and none of its state.
-- Western Land, a new game of 20 turns (with bonus stars): turn 1, P1's turn, at the dice block. P1 Mario (human), P2
-- Luigi, P3 Yoshi, P4 Peach (computers, normal), 10 coins each. The default teams make Mario and Luigi (P1, P2) one
-- team and Yoshi and Peach (P3, P4) the other.
local STATE_WESTERN_TURN_1 = "TestStates/mp2-western-turn1.st"
-- Western Land's final results (the board's end, before the detailed results)
local STATE_WESTERN_FINAL_RESULTS = "TestStates/mp2-western-final-results.st"

-- Board data the game's views don't have
local MINI_GAME_FLAGS = 0x800F8C7C -- A bit for each mini-game (its number - 1): unlocked
local STEPS_LEFT = 0x80100028      -- s32: steps left in the moving player's move (counts down on each solid space;
                                   -- they land on the one where it reaches 0)
local TRANSITION = SCENE.TRANSITION

-- What the tests change as they run (a test module's own variables are frozen once the game starts)
local function V() return test.vars() end

local function scene_name(scene) return game.SCENE_NAMES[scene] or tostring(scene) end
local function character_name(c) return mp.CHARACTER_KEYS[c] or tostring(c) end
local function item_name(i) return game.ITEM_KEYS[i] or tostring(i) end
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

local function describe()
  local parts = {}
  for i = 0, 3 do
    local p = players[i]
    parts[#parts + 1] = string.format("P%d %s %dc %ds%s%s", i + 1, character_name(p.character), p.coins, p.stars,
                                      p.item ~= ITEM.NONE and " " .. item_name(p.item) or "",
                                      mp.is_cpu(i) and " CPU" or "")
  end
  return string.format("%s, turn %d/%d, P%d's turn: ", scene_name(data.currentScene), data.currentTurn,
                       data.totalTurns, data.currentPlayerIndex + 1) .. table.concat(parts, ", ")
end

-- --- Frames, with the checks made on every frame ---

-- On the board, teammates always have the same coins and stars
local function check_teams()
  local v = V()
  if not v.watch_teams or not config.team_scores or not game.is_board_scene() then return end
  for p = 0, 3 do
    for _, q in ipairs(mp.teammates(p)) do
      if q > p and (players[p].coins ~= players[q].coins or players[p].stars ~= players[q].stars) then
        local problem = string.format("%s turn %d: P%d %dc %ds but teammate P%d %dc %ds", scene_name(data.currentScene),
                                      data.currentTurn, p + 1, players[p].coins, players[p].stars, q + 1,
                                      players[q].coins, players[q].stars)
        if #v.team_mismatches == 0 or v.team_mismatches[#v.team_mismatches] ~= problem then
          v.team_mismatches[#v.team_mismatches + 1] = problem
          t.note("TEAM MISMATCH ", problem)
        end
      end
    end
  end
end

local function wait(n)
  for _ = 1, n or 1 do
    t.wait(1)
    check_teams()
  end
end

local function wait_until(condition, what, max)
  local start = test.frame()
  max = max or 60 * 60 * 5
  while not condition() do
    if test.frame() - start > max then error("timed out waiting for " .. what, 2) end
    wait(1)
  end
end

local function check_no_team_mismatches()
  local m = V().team_mismatches
  t.check(#m == 0, "Teammates' coins or stars differed on the board " .. #m .. " times, first: " .. (m[1] or ""))
end

-- --- The tests' hooks (each test's: rmg.test removes them after it) ---

-- Makes the roll the game sets 1 while forcing (a roll is a write that isn't a step's count down)
local function install_hooks()
  local v = V()
  clear_sent()
  if v.hack_rom == nil then v.hack_rom = mem.u32(0x8005600C) == 0x23BDFFE8 end -- (see hack_rom)
  v.forcing, v.forced_roll = false, 0
  v.team_mismatches = {}
  v.watch_teams = false
  v.split_teams = false
  v.roulette_picks = {}
  v.shots_on_landing = 0
  test.on_write(STEPS_LEFT, "s32", function(steps)
    if not v.forcing or v.forced_roll ~= 0 then return end
    if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
    v.forced_roll = steps
    return 1
  end)

  -- While split_teams is set, the blue and red panel colors the game sets are replaced so each team has one of each:
  -- the round's mini-game is then 2 vs 2 with teammates apart, which team_mini_games turns into teams against teams
  for i = 0, 3 do
    test.on_write(addr_of(panels[i], "color"), "u8", function(color)
      if not v.split_teams or (color ~= mp.PANEL_COLOR.BLUE and color ~= mp.PANEL_COLOR.RED) then return end
      local first
      for q = 0, 3 do
        if mp.team(q) == mp.team(i) then first = q; break end
      end
      return first == i and mp.PANEL_COLOR.BLUE or mp.PANEL_COLOR.RED -- The team's first player gets blue
    end)
  end

  -- The roulette stops on the slot just stored at 78(s2) (from v0 at 0x8004A1FC, where the scripts' landing hook, an
  -- on_exec_once, runs after the tests' hooks)
  test.on_exec(0x8004A200, function()
    if not game.is_board_scene() then return end
    local slot = mem.u8(gpr.s2 + 78)
    local chosen = data.miniGameRoulette[slot < 5 and slot or 0]
    if slot >= 5 or not game.MINI_GAME_KEYS[chosen] then
      t.note("Roulette stopped on slot ", slot, " (", chosen, "), which isn't a mini-game")
      return
    end
    local pick = {frame = test.frame(), chosen = chosen, type = game.mini_game_type(chosen), shown = {}, colors = {}}
    for k = 0, 4 do
      local g = data.miniGameRoulette[k]
      if game.MINI_GAME_KEYS[g] then pick.shown[#pick.shown + 1] = g end
    end
    for i = 0, 3 do pick.colors[i] = panels[i].color end
    v.roulette_picks[#v.roulette_picks + 1] = pick
  end)
end

-- A test with the hooks above
local function test_(name, timeout, run)
  return {name = name, timeout = timeout, run = function()
    install_hooks()
    run()
  end}
end

-- --- Setup ---

-- The hack test ROM (see hack_rom): save states only load on the ROM they were made on (its MD5), so on it the tests
-- load copies of their states made for it (scratchpad mp2\hack_states.py: the test ROM's MD5, and its changed words in
-- their memory, as states made on it would have them), in the test copy's TestStates\hack-test-rom
local function load_state(file)
  if V().hack_rom then
    local name = file:match("^TestStates/(mp2%-western%-[%w%-]+%.st)$")
    if name then file = "TestStates/hack-test-rom/" .. name end
  end
  t.load_state(file)
end

-- Loads a state and sets the players up for the tests: computers (unless all_cpu is false), the same coins and stars
-- within each team, and the turns
local function set_up(file, current_turn, total_turns, all_cpu)
  local v = V()
  v.watch_teams = false
  load_state(file)
  if all_cpu ~= false then
    for i = 0, 3 do players[i].flags = players[i].flags | 1 end
  end
  for p = 0, 3 do
    for _, q in ipairs(mp.teammates(p)) do
      if q > p then
        players[q].coins = players[p].coins
        players[q].stars = players[p].stars
      end
    end
  end
  if current_turn then data.currentTurn = current_turn end
  if total_turns then data.totalTurns = total_turns end
  v.team_mismatches = {}
  v.watch_teams = true
  t.note("Set up: ", describe())
end

local function set_scores(coins, stars)
  for i = 0, 3 do
    players[i].coins = coins[i + 1]
    players[i].stars = stars[i + 1]
  end
end

local function scores()
  local r = {}
  for i = 0, 3 do r[i + 1] = {players[i].coins, players[i].stars} end
  return r
end

local function scores_text(s) return list(s, function(e) return e[1] .. "c " .. e[2] .. "s" end) end

-- Problems with teammates' scores (team scores keeps them the same)
local function team_problems()
  local problems = {}
  for p = 0, 3 do
    for _, q in ipairs(mp.teammates(p)) do
      if q > p and (players[p].coins ~= players[q].coins or players[p].stars ~= players[q].stars) then
        problems[#problems + 1] = string.format("teammates P%d (%dc %ds) and P%d (%dc %ds) differ", p + 1,
          players[p].coins, players[p].stars, q + 1, players[q].coins, players[q].stars)
      end
    end
  end
  return problems
end

-- --- The board ---

-- The board's chains exist only while a board is loaded: these check the game's pointers before following them
local function valid(a) return a >= 0x80000000 and a < 0x80800000 end
local function chain_count() return valid(data.chains) and data.chainCount or 0 end
local function chain_length(c)
  return c < chain_count() and mem.u16(data.chains + c * 8) or 0
end
local function chain_space(c, i)
  if i >= chain_length(c) then return -1 end
  local spaces = mem.u32(data.chains + c * 8 + 4)
  return valid(spaces) and mem.s16(spaces + i * 2) or -1
end

local function space_type(s) return game.space(s).type end

-- Spaces of a type that a player can be moved one step onto (not first in their chain)
local function reachable_spaces(type, filter)
  local result, seen = {}, {}
  for c = 0, chain_count() - 1 do
    for i = 1, chain_length(c) - 1 do
      local s = chain_space(c, i)
      if s >= 0 and space_type(s) == type and not seen[s] and (not filter or filter(s)) then
        seen[s] = true
        result[#result + 1] = s
      end
    end
  end
  return result
end

-- Where a space is: its chain and its position in the chain (the first one found), or -1, -1
local function find_in_chains(space)
  for c = 0, chain_count() - 1 do
    for k = 0, chain_length(c) - 1 do
      if chain_space(c, k) == space then return c, k end
    end
  end
  return -1, -1
end

-- Where a space is that a player can be moved one step onto: its chain and position (not first in the chain), or
-- -1, -1
local function find_reachable(space)
  for c = 0, chain_count() - 1 do
    for k = 1, chain_length(c) - 1 do
      if chain_space(c, k) == space then return c, k end
    end
  end
  return -1, -1
end

local function space_of(i)
  return chain_space(players[i].chain, players[i].space)
end

-- Puts a player on a space (where it is in the chains), standing there
local function move_onto(i, space)
  local c, k = find_in_chains(space)
  t.check(c >= 0, "Space " .. space .. " isn't in a chain")
  local p = players[i]
  p.chain, p.space, p.nextChain, p.nextSpace = c, k, c, k + 1
  t.note("Moved P", i + 1, " onto space ", space, " (chain ", c, ", position ", k, ")")
end

-- Puts a player on the space before `space` in its chain, so a one-step move lands on it
local function move_before(i, space)
  local c, k = find_reachable(space)
  t.check(c >= 0 and k >= 1, "Space " .. space .. " can't be reached in one step")
  local p = players[i]
  p.chain, p.space, p.nextChain, p.nextSpace = c, k - 1, c, k
  t.note("Moved P", i + 1, " before space ", space, " (chain ", c, ", position ", k, ")")
end

local function steps_left() return mem.s32(STEPS_LEFT) end
local function set_steps_left(n) mem.set_u32(STEPS_LEFT, n) end

-- Makes a player's next move land on `space`: puts them one space before it, and makes their roll 1 (once the game
-- sets it, putting them before the space again, in case it moved them). Steps left is 0 between moves, so if it isn't,
-- the roll is already set, and the player may have started moving.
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
  local ok, e = pcall(wait_until, function() return v.forced_roll ~= 0 end, "P" .. (i + 1) .. "'s roll", 60 * 60 * 3)
  v.forcing = false
  if not ok then error(e, 0) end
  t.note("P", i + 1, " rolled ", v.forced_roll)
  move_before(i, space)
  set_steps_left(1)
end

-- Waits for the start of a player's turn on the board
local function wait_for_turn(i, why)
  wait_until(function() return game.is_board_scene() and data.currentPlayerIndex == i end,
             "P" .. (i + 1) .. "'s turn" .. (why and " (" .. why .. ")" or ""))
end

-- Presses A now and then (on controller 1) while off the board, for the screens around a mini-game
local function press_off_board(start)
  if not game.is_board_scene() and (test.frame() - start) % 90 < 10 then t.hold(0, PAD.A) else t.hold(0, 0) end
end

-- Waits for a player's turn to end, pressing A now and then off the board, and returns the scenes it went through
local function play_turn(i)
  local scenes = {}
  local scene = data.currentScene
  local start = test.frame()
  wait_until(function()
    if data.currentScene ~= scene then
      scene = data.currentScene
      if scene ~= TRANSITION then scenes[#scenes + 1] = scene end
      t.note("Scene ", scene_name(scene), ": ", describe())
    end
    press_off_board(start)
    return game.is_board_scene() and data.currentPlayerIndex ~= i
  end, "P" .. (i + 1) .. "'s turn to end", 60 * 60 * 10)
  t.release(0)
  return scenes
end

-- Waits for a player's turn with the board loaded, pressing A now and then off the board (for the mini-game between
-- turns)
local function wait_for_turn_pressing(i)
  local start = test.frame()
  wait_until(function()
    press_off_board(start)
    return game.is_board_scene() and data.currentPlayerIndex == i and chain_count() > 0
  end, "P" .. (i + 1) .. "'s turn", 60 * 60 * 10)
  t.release(0)
  wait(30) -- The board's chains are filled in just after they're allocated
end

-- A space's first event routine (0: none)
local function event_routine(s)
  local e = game.space(s).eventPtr
  return valid(e) and mem.u32(e + 4) or 0
end

-- --- Code the tests write, and calls ---

-- Free memory for code the tests write: the top of the Expansion Pak's RDRAM, which Mario Party 2 doesn't use
local SCRATCH = 0x80700000
local JR_RA, NOP = 0x03E00008, 0

local function write_code(at, code)
  for k, w in ipairs(code) do mem.set_code(at + (k - 1) * 4, w) end
end

-- Calls code (from the space render function, on the board) and returns v0
local function call_code(address, args)
  local r = {armed = true}
  test.on_exec(0x800542FC, function()
    if not r.armed or not game.is_board_scene() then return end
    r.armed = false
    r.result = call_game(address, args or {})
    r.returned = true
  end)
  wait_until(function() return r.returned end, "the call to return", 120)
  return r.result
end

-- --- Steps (explore) ---

local BUTTONS = {A = PAD.A, B = PAD.B, Z = PAD.Z, START = PAD.START, UP = PAD.UP, DOWN = PAD.DOWN, LEFT = PAD.LEFT,
                 RIGHT = PAD.RIGHT, L = PAD.L, R = PAD.R, CUP = PAD.C_UP, CDOWN = PAD.C_DOWN, CLEFT = PAD.C_LEFT,
                 CRIGHT = PAD.C_RIGHT}

-- Runs steps separated by spaces, logging scene changes. A step is a button (A, B, Z, START, L, R, UP, DOWN, LEFT,
-- RIGHT, CUP, CDOWN, CLEFT, CRIGHT, or several joined with +) pressed on controller 1, "wait<frames>", "shot",
-- "save:<file>" or "load:<file>" (an emulator state), "untilboard" (presses A until a board's first turn starts),
-- "cpu" (makes every player a computer), "human:<player>", "turn:<player>", "coins:<4 numbers>", "stars:<4 numbers>",
-- "lastturn" (makes the current turn the last), "until:<scene>" (presses A until a scene), "lucky:<4 numbers>" (Lucky
-- Space counts), "move:<space>", "stick:<x>,<y>" or "spaces".
local function run_steps(steps, shot_after_press)
  local v = V()
  local scene = data.currentScene
  local function watch(frames)
    for _ = 1, frames do
      if data.currentScene ~= scene then
        t.note("Scene ", scene_name(scene), " -> ", scene_name(data.currentScene))
        scene = data.currentScene
      end
      wait(1)
    end
  end
  for step in string.gmatch(steps, "%S+") do
    if step:sub(1, 4) == "wait" then
      watch(tonumber(step:sub(5)))
    elseif step == "untilboard" then
      local started, on_board = false, 0
      while on_board < 60 do
        if data.currentScene == SCENE.START_BOARD then started = true end
        on_board = (started and game.is_board_scene() and data.currentTurn >= 1) and on_board + 1 or 0
        if on_board == 0 and test.frame() % 90 < 10 then t.hold(0, PAD.A) else t.hold(0, 0) end
        watch(1)
      end
      t.release(0)
      t.note("On the board: ", describe())
    elseif step == "spaces" then
      for i = 0, data.spaceCount - 1 do
        local at = {}
        for c = 0, chain_count() - 1 do
          for k = 0, chain_length(c) - 1 do
            if chain_space(c, k) == i then at[#at + 1] = c .. "/" .. k end
          end
        end
        local routine = event_routine(i)
        t.note("Space ", i, ": ", game.SPACE_NAMES[space_type(i)] or "?", ", custom ", custom.get(i), ", at ",
               table.concat(at, " "), routine ~= 0 and string.format(", event %08X", routine) or "")
      end
    elseif step:sub(1, 6) == "coins:" or step:sub(1, 6) == "stars:" then
      local k = 0
      for n in string.gmatch(step:sub(7), "[^,]+") do
        if step:sub(1, 1) == "c" then players[k].coins = tonumber(n) else players[k].stars = tonumber(n) end
        k = k + 1
      end
      t.note("Set ", step, ": ", describe())
    elseif step:sub(1, 6) == "lucky:" then
      local k = 1
      local s = t.state().lucky_spaces
      for n in string.gmatch(step:sub(7), "[^,]+") do
        if s then s.counts[k] = tonumber(n) end
        k = k + 1
      end
      t.note("Lucky Space counts: ", s and list(s.counts) or "none (lucky_spaces is off)")
    elseif step:sub(1, 5) == "turn:" then
      wait_for_turn(tonumber(step:sub(6)) - 1)
      t.note("Turn: ", describe())
    elseif step:sub(1, 6) == "human:" then
      local i = tonumber(step:sub(7)) - 1
      players[i].flags = players[i].flags & ~1
      t.note("Set ", step, ": ", describe())
    elseif step == "lastturn" then
      data.totalTurns = data.currentTurn
      t.note("Last turn: ", describe())
    elseif step:sub(1, 6) == "until:" then
      local target = SCENE[step:sub(7)]
      t.check(target ~= nil, "No scene " .. step:sub(7))
      local start = test.frame()
      while data.currentScene ~= target do
        local rules = data.currentScene == SCENE.MINI_GAME_RULES or data.currentScene == SCENE.MINI_GAME_RULES_2
        t.hold(0, (not game.is_board_scene() and (test.frame() - start) % 90 < 10) and (rules and PAD.START or PAD.A)
                  or 0)
        watch(1)
        t.check(test.frame() - start < 60 * 60 * 15, "Timed out waiting for " .. step:sub(7))
      end
      t.release(0)
      t.note("Reached ", step:sub(7), ": ", describe())
    elseif step:sub(1, 5) == "move:" then -- (without waiting for the roll, so a human can roll)
      move_before(data.currentPlayerIndex, tonumber(step:sub(6)))
      v.forced_roll = 0
      v.forcing = true
    elseif step:sub(1, 6) == "stick:" then
      local x, y = step:match("^stick:(%-?%d+),(%-?%d+)$")
      t.hold(0, 0, tonumber(x), tonumber(y))
      watch(10)
      t.hold(0, 0)
      watch(30)
      t.release(0)
      t.note("Stick ", x, ",", y, " (scene ", scene_name(data.currentScene), ")")
      if shot_after_press then t.screenshot(step) end
    elseif step:sub(1, 5) == "dump:" then -- dump:<address>,<words> (hex address): memory words, 8 a line
      local a, n = step:match("^dump:(%x+),(%d+)$")
      a, n = tonumber(a, 16), tonumber(n)
      for k = 0, n - 1, 8 do
        local words = {}
        for j = k, math.min(n, k + 8) - 1 do words[#words + 1] = string.format("%08X", mem.u32(a + j * 4)) end
        t.note(string.format("%08X: ", a + k * 4), table.concat(words, " "))
      end
    elseif step == "cpu" then
      for i = 0, 3 do players[i].flags = players[i].flags | 1 end
    elseif step == "shot" then
      t.screenshot("shot")
    elseif step:sub(1, 5) == "save:" then
      t.save_state(step:sub(6))
    elseif step:sub(1, 5) == "load:" then
      load_state(step:sub(6))
      scene = data.currentScene
    else
      local buttons = 0
      for b in string.gmatch(step, "[^+]+") do
        t.check(BUTTONS[b] ~= nil, "Unknown button " .. b)
        buttons = buttons | BUTTONS[b]
      end
      t.hold(0, buttons)
      watch(10)
      t.hold(0, 0)
      watch(30)
      t.release(0)
      t.note("Pressed ", step, " (scene ", scene_name(data.currentScene), ")")
      if shot_after_press then t.screenshot(step) end
    end
  end
end

-- --- Landing ---

-- The game's count of landings on a space type, for a player (0 for types it doesn't count)
local function counter(i, type)
  local p = players[i]
  if type == SP.BLUE then return p.blueSpaces end
  if type == SP.RED then return p.redSpaces end
  if type == SP.HAPPENING then return p.happeningSpaces end
  if type == SP.CHANCE then return p.chanceSpaces end
  if type == SP.BOWSER then return p.bowserSpaces end
  if type == SP.BATTLE then return p.battleSpaces end
  if type == SP.ITEM then return p.itemSpaces end
  if type == SP.BANK then return p.bankSpaces end
  return 0
end

local function describe_landing(r)
  return string.format("landed on %d, count %+d, coins %d%+d, item %s, scenes %s", r.landed_on, r.counter_change,
                       r.coins_before, r.coin_change, item_name(r.item), list(r.scenes, scene_name))
end

-- Makes a player's next move one step from chain c, position k (an invisible space's event on the way runs as they
-- pass it): puts them there, and makes their roll 1 once the game sets it (putting them there again)
local function force_from(i, c, k)
  local v = V()
  local function place()
    local p = players[i]
    p.chain, p.space, p.nextChain, p.nextSpace = c, k, c, k + 1
  end
  place()
  t.note("Moved P", i + 1, " to chain ", c, ", position ", k, " (space ", chain_space(c, k), ")")
  if steps_left() > 0 then
    set_steps_left(1)
    return
  end
  v.forced_roll = 0
  v.forcing = true
  local ok, e = pcall(wait_until, function() return v.forced_roll ~= 0 end, "P" .. (i + 1) .. "'s roll", 60 * 60 * 3)
  v.forcing = false
  if not ok then error(e, 0) end
  place()
  set_steps_left(1)
end

-- Plays the current player's turn (P1-P3: P4's ends with the round's mini-game) after `move` (a function that forces
-- their move), pressing A now and then off the board, and records: where they were when the move ended, the change in
-- the game's count for the type and in their coins over the turn, their item at its end, and the scenes it led to
local function land_with(move, type, during)
  local v = V()
  local i = data.currentPlayerIndex
  local p = players[i]
  local r = {scenes = {}, counter_change = 0, coin_change = 0}
  local counter_before = counter(i, type)
  move(i)
  r.coins_before = p.coins
  wait_until(function()
    if during then during() end
    return steps_left() == 0
  end, "the move to end", 60 * 60)
  r.landed_on = space_of(i)
  for k = 0, v.shots_on_landing - 1 do
    wait(k == 0 and 20 or 90)
    t.screenshot(string.format("P%d landing on space %d (%s), frame %d", i + 1, r.landed_on,
                               game.SPACE_NAMES[space_type(r.landed_on)] or "?", test.frame()))
  end
  local scene = data.currentScene
  local start = test.frame()
  wait_until(function()
    if data.currentScene ~= scene then
      scene = data.currentScene
      if scene ~= TRANSITION then r.scenes[#r.scenes + 1] = scene end
    end
    if game.is_board_scene() then
      r.counter_change = counter(i, type) - counter_before
      r.coin_change = p.coins - r.coins_before
    end
    if during then during() end
    press_off_board(start)
    return game.is_board_scene() and data.currentPlayerIndex ~= i
  end, "P" .. (i + 1) .. "'s turn to end", 60 * 60 * 10)
  t.release(0)
  r.item = p.item
  return r
end

-- Lands the current player (once it's P1-P3's turn on the board) on a space
local function land(space, type)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 and data.currentPlayerIndex < 3 end,
             "P1-P3's turn", 60 * 60 * 10)
  wait(30) -- The board's chains are filled in just after they're allocated
  return land_with(function(i) force_landing(i, space) end, type)
end

local function custom_spaces_state() return t.state().mp_custom_spaces end
local function is_lucky(s) return s >= 0 and custom.get(s) == game.LUCKY end

-- The items the scripts have for a player (carry_three_items'), or the game's slot
local function items_text(i)
  local c = t.state().carry_three_items
  if config.carry_three_items and c then return list(c.items[i + 1], item_name) end
  return item_name(players[i].item)
end

-- --- The tests ---

-- The test setup works: a state loads, the game runs, memory reads make sense, and screenshots are taken
local function smoke()
  set_up(STATE_WESTERN_TURN_1)
  t.check(game.is_board_scene(), "Not on a board after loading the state")
  t.check(chain_count() > 0 and data.spaceCount > 0, "No board spaces")
  t.note(data.spaceCount, " spaces in ", chain_count(), " chains; P1 on space ", space_of(0),
         string.format("; Boo routine %08X, Plunder Chest routine %08X", data.booRoutinePtr,
                       data.plunderChestRoutinePtr))
  wait(60)
  t.screenshot("smoke")
end

-- The package's message text (no frames): random_bonus' bonus star messages, as the game gets them
local function messages_unit()
  local rb = random_bonus_module
  local saved = saved_of("mp_random_bonus")
  local before = saved.bonus
  saved.bonus = {game.BONUS.LUCKY, game.BONUS.BANK, game.BONUS.ITEM}
  local problems = {}
  for id = 0x5F8, 0x606 do
    local text = rb.message(id)
    local back = text and mp.unformat_text(text) or ""
    if text == nil or #text >= 0x7FF then problems[#problems + 1] = string.format("message %X: none", id) end
    if text and (text:sub(1, 1) ~= "\x0B" or text:sub(-2) ~= "\xFF\x00") then
      problems[#problems + 1] = string.format("message %X doesn't start with CLEAR and end with END, NUL: %s", id, back)
    end
    local b = saved.bonus[(id - 0x5F8) // 5 + 1]
    local case = (id - 0x5F8) % 5
    if (case == 0 or case == 1 or case == 4) and rb.names[b] and not back:find(rb.names[b] .. " Star", 1, true) then
      problems[#problems + 1] = string.format("message %X doesn't name the %s Star: %s", id, rb.names[b], back)
    end
    if id == 0x5F8 or id == 0x5F9 or id == 0x5FE then t.note(string.format("Message %X: ", id), back) end
  end
  t.check(rb.message(0x5F7) == nil and rb.message(0x607) == nil, "Other messages are replaced")
  saved.bonus = before
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- revealHiddenBlocksOnRemainingTurns (reveal_hidden_blocks, with lucky_spaces): with the game's Hidden Blocks on,
-- blocks put on Lucky Spaces are moved to Blue Spaces that aren't, no space is drawn gold before the last turn, and on
-- the last turn exactly the Coin and Star blocks' spaces are (with the gold texture). Then the blocks are put on the
-- Blue Spaces nearest P1, for a screenshot.
local function reveal_hidden_blocks()
  t.check(config.reveal_hidden_blocks and config.reveal_hidden_blocks_on_remaining_turns == 1 and config.lucky_spaces
          and config.lucky_space_ratio > 0, "Needs reveal_hidden_blocks (1 turn) and lucky_spaces")
  set_up(STATE_WESTERN_TURN_1, 1, 20)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 and #custom_spaces_state().spaces == data.spaceCount end,
             "the board's spaces", 60 * 60)
  wait(30)
  t.note("Hidden Blocks ", (data.flags9 & 0x40) ~= 0 and "on" or "off", " in the state; Coin block on space ",
         data.coinHiddenBlock, ", Star block on ", data.starHiddenBlock)
  data.flags9 = data.flags9 | 0x40

  -- The spaces drawn gold, and the texture they're drawn with, while watching
  local r = {gold = {}, texture = 0, watching = false}
  test.on_exec_done(0x800546B4, function()
    if r.watching and game.is_board_scene() and gpr.v0 == game.HIDDEN then r.gold[gpr.s2] = true end
  end)
  test.on_exec_done(0x8005448C, function()
    if r.watching and game.is_board_scene() and gpr.s4 == game.HIDDEN then r.texture = gpr.v0 end
  end)
  local function gold_for(frames)
    r.gold, r.texture, r.watching = {}, 0, true
    wait(frames)
    r.watching = false
    local keys = {}
    for s in pairs(r.gold) do keys[#keys + 1] = s end
    table.sort(keys)
    return keys
  end
  local function same(a, b)
    table.sort(a)
    table.sort(b)
    return list(a) == list(b)
  end

  local function blue(s) return s >= 0 and s < data.spaceCount and space_type(s) == SP.BLUE end
  local lucky_spaces = {}
  for s = 0, data.spaceCount - 1 do
    if is_lucky(s) then lucky_spaces[#lucky_spaces + 1] = s end
  end
  t.check(#lucky_spaces >= 2, "Fewer than 2 Lucky Spaces")

  -- Blocks on Lucky Spaces are moved
  data.coinHiddenBlock = lucky_spaces[1]
  data.starHiddenBlock = lucky_spaces[2]
  wait(10)
  local coin, star = data.coinHiddenBlock, data.starHiddenBlock
  t.note("Blocks put on Lucky Spaces ", lucky_spaces[1], " and ", lucky_spaces[2], " are now on ", coin, " and ", star)
  local problems = {}
  for _, b in ipairs({{"Coin", coin}, {"Star", star}}) do
    if not blue(b[2]) or is_lucky(b[2]) then
      problems[#problems + 1] = string.format("the %s block is on space %d, not a plain Blue Space", b[1], b[2])
    end
  end
  if coin == star then problems[#problems + 1] = "both blocks are on the same space" end

  -- Not shown before the last turn
  local before = gold_for(60)
  t.note("Gold before the last turn: ", list(before))
  if #before > 0 then
    problems[#problems + 1] = string.format("spaces %s were gold on turn %d of %d", list(before), data.currentTurn,
                                            data.totalTurns)
  end

  -- Shown on it
  data.totalTurns = data.currentTurn
  local last = gold_for(60)
  t.note("Gold on the last turn: ", list(last), string.format(", texture %08X", r.texture))
  if not same(last, {coin, star}) then
    problems[#problems + 1] = string.format("gold on the last turn: %s, but the blocks are on %d and %d", list(last),
                                            coin, star)
  end
  if not valid(r.texture) then problems[#problems + 1] = "no gold texture" end

  -- For the screenshot: the blocks on the plain Blue Spaces nearest P1
  local function position(s)
    local v = game.space(s)
    return {v.x, v.y, v.z}
  end
  local function distance(a, b)
    return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
  end
  local p1 = position(space_of(0))
  local near = {}
  for s = 0, data.spaceCount - 1 do
    if blue(s) and not is_lucky(s) then near[#near + 1] = s end
  end
  table.sort(near, function(a, b) return distance(position(a), p1) < distance(position(b), p1) end)
  data.coinHiddenBlock = near[1]
  data.starHiddenBlock = near[2]
  local shown = gold_for(30)
  t.note("Blocks moved near P1 to ", near[1], " and ", near[2], "; gold: ", list(shown))
  if not same(shown, {near[1], near[2]}) then problems[#problems + 1] = "gold near P1: " .. list(shown) end
  t.screenshot("reveal hidden blocks")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- Plays P1's landing on a Blue Space with the players in `others` on it (and the rest elsewhere), from turn 1 (or
-- `turn`). Returns the scenes, the scores before and after, and whether a duel scene was played.
local function land_with_others(others, coins, turn)
  set_up(STATE_WESTERN_TURN_1, turn)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30) -- The board's chains are filled in just after they're allocated
  local blues = reachable_spaces(SP.BLUE, function(s) return not is_lucky(s) end)
  local target = blues[1]
  for i = 0, 3 do
    players[i].coins = coins and coins[i + 1] or (mp.team(i) == mp.team(0) and 30 or 20)
    players[i].stars = 0
  end
  -- (everyone else off the space)
  for i = 1, 3 do
    if space_of(i) == target then move_onto(i, blues[#blues]) end
  end
  for _, i in ipairs(others) do move_onto(i, target) end
  local before = scores()
  t.note("P1 lands on space ", target, " with ", list(others, function(i) return "P" .. (i + 1) end), ": ", describe())
  local r = land_with(function(i) force_landing(i, target) end, SP.BLUE)
  local duel = false
  for _, s in ipairs(r.scenes) do
    if game.DUEL_SCENES[s] then duel = true end
  end
  t.note("Scenes ", list(r.scenes, scene_name), "; scores ", scores_text(before), " -> ", scores_text(scores()))
  return r, before, scores(), duel
end

-- teamScores in duels (team_scores, with always_duel, so a duel can happen on any turn): P1 lands on a Blue Space with
-- other players on it. With an opponent there, a duel is played, and afterwards each team's players have the same
-- coins, and the coins that changed hands went between the teams. With only P1's teammate there, there's no duel, and
-- nobody's coins change (beyond the Blue Space's 3).
local function team_duels()
  t.check(config.team_scores and config.always_duel, "Needs team_scores and always_duel")
  local problems = {}
  set_up(STATE_WESTERN_TURN_1) -- (the teams come from the state's characters)
  local teammate = mp.teammates(0)[1]
  local opponent
  for i = 1, 3 do
    if mp.team(i) ~= mp.team(0) then opponent = i; break end
  end
  t.note("P1's teammate is P", teammate + 1, ", and P", opponent + 1, " is an opponent")
  for _, with_opponent in ipairs({true, false}) do
    local others = with_opponent and {teammate, opponent} or {teammate}
    local _, before, after, duel = land_with_others(others)
    for _, p in ipairs(team_problems()) do problems[#problems + 1] = p end
    local team1 = after[1][1] - before[1][1]
    local team2 = after[opponent + 1][1] - before[opponent + 1][1]
    if with_opponent then
      if not duel then problems[#problems + 1] = "no duel with an opponent on the space" end
      -- The Blue Space gives P1 3 coins before the duel; the duel itself moves coins between the teams
      if duel and team1 - 3 ~= -team2 then
        problems[#problems + 1] = string.format("the duel didn't move coins between the teams: P1's team %+d (3 " ..
                                                "from the Blue Space), the other %+d", team1, team2)
      end
    else
      if duel then problems[#problems + 1] = "a duel with only P1's teammate on the space" end
      if team1 ~= 3 or team2 ~= 0 then
        problems[#problems + 1] = string.format("coins changed without a duel: P1's team %+d, the other %+d", team1,
                                                team2)
      end
    end
  end
  -- (no check of teammates' scores on every frame: P1's teammates have no coins from the duel function until the duel
  -- scene or the cancel routine, which is how mp_team_duels keeps them from being picked)
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- always_duel: P1 lands on a Blue Space with an opponent on it on turn 1. The game has no duels on the first turns:
-- with always_duel there's one.
local function always_duel()
  set_up(STATE_WESTERN_TURN_1) -- (the teams come from the state's characters)
  local opponent
  for i = 1, 3 do
    if mp.team(i) ~= mp.team(0) then opponent = i; break end
  end
  local _, _, _, duel = land_with_others({opponent})
  t.note("Duel: ", tostring(duel), " (always_duel ", tostring(config.always_duel), ")")
  if config.always_duel then
    t.check(duel, "No duel with always_duel")
  else
    t.check(not duel, "A duel on turn 1 without always_duel")
  end
end

-- --- random_item_and_duel_mini_games ---

local function flag_byte(g) return MINI_GAME_FLAGS + (g - 1) // 8 end
local function unlocked(g) return mem.u8(flag_byte(g)) & (1 << ((g - 1) % 8)) ~= 0 end
local function lock(g) mem.set_u8(flag_byte(g), mem.u8(flag_byte(g)) & ~(1 << ((g - 1) % 8))) end

-- randomItemAndDuelMiniGames with blocked mini-games (blocked_item_and_duel_mini_games blocks Western, Pirate and
-- Horror Land's duel and item mini-games, with always_duel): players land on Item Spaces 3 times, and duel 3 times.
-- Each plays a different one of the other 3 boards' mini-games, and unlocks the one it played (not Western Land's
-- own).
local function random_item_and_duel_mini_games()
  t.check(config.random_item_and_duel_mini_games and config.always_duel and
          #config.blocked_item_and_duel_mini_games > 0, "Needs the feature, always_duel and blocked mini-games")
  local blocked = {}
  for _, name in ipairs(config.blocked_item_and_duel_mini_games) do blocked[game.MINI_GAME_NAMED[name]] = true end
  local all = {}
  for b = 0, 5 do
    all[#all + 1] = game.DUEL_MINI_GAMES[b]
    all[#all + 1] = game.ITEM_MINI_GAMES[b]
  end
  local is_item = {}
  for b = 0, 5 do is_item[game.ITEM_MINI_GAMES[b]] = true end
  local problems, items, duels = {}, {}, {}

  set_up(STATE_WESTERN_TURN_1)
  wait_for_turn_pressing(0)
  for _, g in ipairs(all) do lock(g) end
  local item_spaces = reachable_spaces(SP.ITEM)
  local blue_spaces = reachable_spaces(SP.BLUE, function(s) return not is_lucky(s) end)
  t.check(#item_spaces > 0 and #blue_spaces > 0, "No Item Space or Blue Space can be reached in one step")

  -- P1, P2 and P3 land on an Item Space, then P4, P1 and P2 duel
  for n, player in ipairs({0, 1, 2, 3, 0, 1}) do
    wait_for_turn_pressing(player)
    for i = 0, 3 do players[i].coins = 30 end
    players[player].item = ITEM.NONE
    local duel = n > 3
    if duel then
      move_onto((player + 1) % 4, blue_spaces[1])
      force_landing(player, blue_spaces[1])
    else
      -- (nobody else on the Item Space: with always_duel, landing with another player there is a duel too, which
      -- would take a board from the duels' queue)
      for i = 0, 3 do
        if i ~= player and space_of(i) == item_spaces[1] then move_onto(i, blue_spaces[#blue_spaces]) end
      end
      force_landing(player, item_spaces[1])
    end
    local scenes = play_turn(player)
    t.note("P", player + 1, "'s turn: ", list(scenes, scene_name))
    local played = {}
    for _, s in ipairs(scenes) do
      if duel and game.DUEL_SCENES[s] then played[#played + 1] = game.DUEL_MINI_GAMES[game.DUEL_SCENES[s]] end
      local g = game.MINI_GAME[game.SCENE_NAMES[s] or ""]
      if not duel and g and is_item[g] then played[#played + 1] = g end
    end
    if #played ~= 1 then
      problems[#problems + 1] = string.format("P%d's turn: not one %s: %s", player + 1,
                                              duel and "duel" or "item mini-game", list(scenes, scene_name))
    else
      local list_ = duel and duels or items
      list_[#list_ + 1] = played[1]
      if not unlocked(played[1]) then
        problems[#problems + 1] = game.MINI_GAME_KEYS[played[1]] .. " was played but isn't unlocked"
      end
    end
  end

  local function names(l) return list(l, function(g) return game.MINI_GAME_KEYS[g] end) end
  t.note("Item mini-games ", names(items), ", duels ", names(duels))
  local played = {}
  for _, l in ipairs({items, duels}) do
    local seen = {}
    for _, g in ipairs(l) do
      if blocked[g] then problems[#problems + 1] = "blocked " .. game.MINI_GAME_KEYS[g] .. " was played" end
      if seen[g] then problems[#problems + 1] = game.MINI_GAME_KEYS[g] .. " repeated" end
      seen[g] = true
      played[g] = true
    end
  end
  for _, g in ipairs(all) do
    if unlocked(g) and not played[g] then
      problems[#problems + 1] = game.MINI_GAME_KEYS[g] .. " is unlocked but wasn't played"
    end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- last_place_double_roll: on turn 2, P2 is in last place (no stars, the fewest coins). The game reads how many dice
-- blocks to show (data.numberOfRolls): P2's reads should be 2 (with the feature; 1 without), P3's 1. A screenshot shows
-- P2's two blocks.
local function last_place_double_roll()
  t.check(not config.team_scores, "Needs team_scores off (the test gives teammates different scores)")
  set_up(STATE_WESTERN_TURN_1, 2, 20)
  set_scores({10, 5, 10, 10}, {1, 0, 1, 1})
  local r = {reads = {[0] = {}, {}, {}, {}}, shot = false}
  test.on_read(addr_of(data, "numberOfRolls"), "u8", function(rolls)
    if not game.is_board_scene() then return end
    local l = r.reads[data.currentPlayerIndex]
    if l and #l < 20 then l[#l + 1] = rolls end
    if data.currentPlayerIndex == 1 and rolls == 2 and not r.at then r.at = test.frame() end
  end)
  local start = test.frame()
  wait_until(function()
    if r.at and not r.shot and test.frame() - r.at >= 45 then
      r.shot = true
      t.screenshot("P2 in last place, turn 2")
    end
    press_off_board(start)
    return game.is_board_scene() and data.currentPlayerIndex == 3
  end, "P4's turn", 60 * 60 * 10)
  t.release(0)
  for i = 0, 2 do t.note("P", i + 1, "'s reads of numberOfRolls: ", list(r.reads[i])) end
  local function all(l, v)
    if #l == 0 then return false end
    for _, x in ipairs(l) do
      if x ~= v then return false end
    end
    return true
  end
  local want = config.last_place_double_roll and 2 or 1
  t.check(all(r.reads[1], want), "P2 (last) didn't read " .. want .. ": " .. list(r.reads[1]))
  t.check(all(r.reads[2], 1), "P3 didn't read 1: " .. list(r.reads[2]))
end

-- Boo with team_scores: P1 passes the board's Boo (the space whose event is data.booRoutinePtr's routine) with 30
-- coins and a star, as does P1's teammate; the opponents have 20 coins and a star. While the Boo routine runs, P1's
-- teammate has nothing to steal; after it, teammates' scores match again, and only opponents lost anything.
local function boo_teams()
  t.check(config.team_scores, "Needs team_scores")
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30)
  local routine = data.booRoutinePtr
  local boo = -1
  for s = 0, data.spaceCount - 1 do
    if event_routine(s) == routine then boo = s end
  end
  t.note(string.format("Boo routine %08X, on space %d; the scripts' Boo hook: %08X", routine, boo,
                       t.state().mp_team_scores.boo_routine))
  t.check(boo >= 0, "No space has the Boo routine")
  local c, k = find_in_chains(boo)
  t.check(c >= 0 and k >= 1, "Boo's space isn't after another in a chain")
  set_scores({30, 30, 20, 20}, {1, 1, 1, 1})
  local teammate = mp.teammates(0)[1]
  local r = {calls = 0}
  test.on_exec(routine, function()
    if not game.is_board_scene() then return end
    r.calls = r.calls + 1
    r.teammate = {players[teammate].coins, players[teammate].stars}
  end)
  local before = scores()
  V().shots_on_landing = 0
  local landing = land_with(function(i) force_from(i, c, k - 1) end, SP.BLUE)
  local after = scores()
  t.note("Passed Boo: ", describe_landing(landing), "; Boo routine ran ", r.calls, " times; P", teammate + 1,
         " had ", r.teammate and list(r.teammate) or "?", " in it; scores ", scores_text(before), " -> ",
         scores_text(after))
  local problems = team_problems()
  if r.calls == 0 then problems[#problems + 1] = "the Boo routine didn't run" end
  if r.teammate and (r.teammate[1] ~= 0 or r.teammate[2] ~= 0) then
    problems[#problems + 1] = "P1's teammate had " .. list(r.teammate) .. " in Boo's routine"
  end
  for i = 0, 3 do
    if mp.team(i) ~= mp.team(0) then
      -- (opponents may lose; P1's team may only pay Boo)
    elseif i ~= 0 and (after[i + 1][1] > before[i + 1][1] + 100) then
      problems[#problems + 1] = "P" .. (i + 1) .. "'s coins jumped"
    end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- --- Lucky Spaces ---

-- lucky_spaces: P1 (a computer, with no item) lands on a Lucky Space. With lucky_space_item_chance 1 they get an item
-- (and no coins); with 0, 7-20 coins (12-20 in the last 5 turns: N64TEST_ARG "last"). Either way the Lucky Space
-- counts for them, and the Blue Space count doesn't change.
local function lucky_spaces()
  t.check(config.lucky_spaces and config.lucky_space_ratio > 0, "Needs lucky_spaces")
  local last = t.arg() == "last"
  set_up(STATE_WESTERN_TURN_1, last and 17 or 1, 20)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 and #custom_spaces_state().spaces == data.spaceCount end,
             "the board's spaces", 60 * 60)
  wait(30)
  local target = reachable_spaces(SP.BLUE, is_lucky)[1]
  t.check(target ~= nil, "No Lucky Space can be reached in one step")
  players[0].item = ITEM.NONE
  local counts = t.state().lucky_spaces.counts
  local count_before = counts[1]
  V().shots_on_landing = 3
  local r = land_with(function(i) force_landing(i, target) end, SP.BLUE)
  t.note("Lucky Space: ", describe_landing(r), "; Lucky Space counts ", list(counts), "; P1's items ", items_text(0))
  local problems = {}
  if r.landed_on ~= target then problems[#problems + 1] = "P1 landed on " .. r.landed_on .. ", not " .. target end
  if counts[1] ~= count_before + 1 then problems[#problems + 1] = "the Lucky Space count is " .. counts[1] end
  if r.counter_change ~= 0 then problems[#problems + 1] = "the Blue Space count changed " .. r.counter_change end
  local chance = config.lucky_space_item_chance
  local got_item = (config.carry_three_items and #t.state().carry_three_items.items[1] > 0) or
                   players[0].item ~= ITEM.NONE
  if chance >= 1 then
    if not got_item then problems[#problems + 1] = "no item" end
    if r.coin_change ~= 0 then problems[#problems + 1] = string.format("coins changed %+d with an item", r.coin_change) end
  elseif chance <= 0 then
    local allowed = last and {12, 15, 20} or {7, 10, 12, 15, 20}
    if got_item then problems[#problems + 1] = "an item" end
    if not contains(allowed, r.coin_change) then
      problems[#problems + 1] = string.format("%+d coins, not one of %s", r.coin_change, list(allowed))
    end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- The detailed results' Lucky Spaces column (lucky_spaces): from the final results, with Lucky Space counts set
-- (5, 2, 9, 0), Start opens the detailed results; Right moves the cursor through the columns. Screenshots after each
-- (Right 5 has the cursor on the Lucky Spaces column, after Blue Spaces). The column's icon group is made with 14
-- sprites.
local function lucky_results_column()
  t.check(config.lucky_spaces and config.lucky_space_ratio > 0, "Needs lucky_spaces")
  load_state(STATE_WESTERN_FINAL_RESULTS)
  local counts = t.state().lucky_spaces.counts
  for k, n in ipairs({5, 2, 9, 0}) do counts[k] = n end
  local r = {group = nil, texts = {}}
  test.on_exec(0x80103EDC, function()
    if data.currentScene == SCENE.FINAL_RESULTS then r.group = gpr.a0 end
  end)
  -- The results come in over a few seconds: screenshots as they do
  for k = 1, 4 do
    wait(150)
    t.screenshot("final results " .. k)
  end
  t.note("Scene ", scene_name(data.currentScene), "; rank order ", list({data.finalPlayerRankOrder[0],
         data.finalPlayerRankOrder[1], data.finalPlayerRankOrder[2], data.finalPlayerRankOrder[3]}))
  local FIRST, CURSOR = 0x8010848C, 0x80108490
  local function press(button, what)
    t.press(0, button, 10)
    wait(60)
    t.note(what, ": scene ", scene_name(data.currentScene), ", first column ", mem.s32(FIRST), ", cursor ",
           mem.s32(CURSOR))
  end
  -- Start opens the detailed results
  for k = 1, 4 do
    if r.group ~= nil or data.currentScene ~= SCENE.FINAL_RESULTS then break end
    press(PAD.START, "Start " .. k)
    t.screenshot("after Start " .. k)
  end
  wait(60)
  t.screenshot("detailed results")
  t.note("Icon group of ", tostring(r.group))
  for n = 1, 6 do
    press(PAD.RIGHT, "Right " .. n)
    t.screenshot("detailed results, Right " .. n)
  end
  if V().hack_rom then -- (the column is off: the results screen's code isn't the US version's)
    local warned = t.state().mario_party.unknown_code["lucky_spaces (its results column)"]
    t.note("Test ROM: the column's warning ", warned and "given" or "not given")
    t.check(r.group == 13 and warned, "On the test ROM, the icon group is " .. tostring(r.group) ..
            " sprites (13 without the column), warned: " .. tostring(warned))
  else
    t.check(r.group == 14, "The icon group isn't 14 sprites: " .. tostring(r.group))
  end
end

-- --- Items ---

local SB_T1, LB_V0, LBU_V0, LB_T1 = 0xA1090000, 0x81020000, 0x91020000, 0x81090000
local LUI_T0 = 0x3C08800F
local function ori_player_item(i) return 0x35080000 | ((0xD2C0 + i * game.PLAYER_SIZE + 0x19) & 0xFFFF) end
local function addiu_t1(v) return 0x24090000 | (v & 0xFFFF) end

-- carry_three_items: the game's stores and loads of a player's item, from code the test writes (so the reads' special
-- cases by address don't apply): stores go to the player's items and the slot stays empty; a human with 1 or 2 items
-- reads as having none (D's quirk), with 3 the first; a computer is full with 1; a load followed by ADDIU V0, R0, 1
-- (the key check) gets the Skeleton Key out; another player's Bowser Bomb reads as one. A screenshot shows P1's panel
-- with the first item.
local function carry_three_items()
  t.check(config.carry_three_items, "Needs carry_three_items")
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30)
  players[0].flags = players[0].flags & ~1 -- P1 human: 3 items
  local items = t.state().carry_three_items.items
  for i = 0, 3 do
    while #items[i + 1] > 0 do table.remove(items[i + 1]) end
    players[i].item = ITEM.NONE
  end
  local CODE = SCRATCH + 0x8000
  local function run(code)
    write_code(CODE, code)
    return call_code(CODE)
  end
  local function store(i, item) run({LUI_T0, ori_player_item(i), addiu_t1(item), SB_T1, JR_RA, NOP}) end
  local function load(i)
    local v = run({LUI_T0, ori_player_item(i), LB_V0, JR_RA, NOP})
    return v >= 0x80000000 and v - 0x100000000 or v
  end
  local problems = {}
  local function expect(what, got, want)
    t.note(what, ": ", item_name(got), "; P1's items ", items_text(0), ", slot ", item_name(players[0].item))
    if got ~= want then problems[#problems + 1] = what .. ": " .. item_name(got) .. ", not " .. item_name(want) end
  end
  store(0, ITEM.MUSHROOM)
  expect("P1's slot after storing a Mushroom", players[0].item, ITEM.NONE)
  expect("A load with 1 item", load(0), ITEM.NONE)
  store(0, ITEM.SKELETON_KEY)
  store(0, ITEM.WARP_BLOCK)
  t.check(#items[1] == 3, "P1 doesn't have 3 items: " .. items_text(0))
  expect("A load with 3 items", load(0), ITEM.MUSHROOM)
  -- The key check: lb t1, 0(t0); addiu v0, zero, 1; addu v0, t1, zero
  local key = run({LUI_T0, ori_player_item(0), LB_T1, 0x24020001, 0x01201021, JR_RA, NOP})
  key = key >= 0x80000000 and key - 0x100000000 or key
  expect("The key check", key, ITEM.SKELETON_KEY)
  expect("The slot after the key check", players[0].item, ITEM.SKELETON_KEY)
  if #items[1] ~= 2 then problems[#problems + 1] = "the key is still in P1's items: " .. items_text(0) end
  players[0].item = ITEM.NONE
  store(0, ITEM.GOLDEN_MUSHROOM)
  -- A computer: full with 1
  store(2, ITEM.BOO_BELL)
  local p3 = load(2)
  t.note("P3 (a computer) with a Boo Bell reads ", item_name(p3), "; items ", items_text(2))
  if p3 ~= ITEM.BOO_BELL then problems[#problems + 1] = "P3 reads " .. item_name(p3) .. ", not BOO_BELL" end
  -- Another player's Bowser Bomb
  store(1, ITEM.BOWSER_BOMB)
  local p2 = load(1)
  t.note("P2 with a Bowser Bomb reads ", item_name(p2))
  if p2 ~= ITEM.BOWSER_BOMB then problems[#problems + 1] = "P2 reads " .. item_name(p2) .. ", not BOWSER_BOMB" end
  -- The panel's icon reads the first item
  local r = {}
  test.on_read(addr_of(players[0], "item"), "s8", function(item)
    if emu.pc() == 0x8005EEA8 then r.icon = item end
  end)
  wait(60)
  t.screenshot("P1's panel with " .. items_text(0))
  t.note("P1's panel icon reads ", r.icon and item_name(r.icon) or "nothing")
  if r.icon ~= items[1][1] then
    problems[#problems + 1] = "the panel icon read " .. (r.icon and item_name(r.icon) or "nothing") .. ", not " ..
                              item_name(items[1][1])
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- cheaper_and_better_items: the game's loads of the item prices are 5 coins less. Then P1 (a computer) passes the item
-- shop with N64TEST_ARG coins (30 by default; 7 to see that 5-9 coins can shop): the shop's dialog has the lower
-- prices. Screenshots of the shop.
local function cheaper_and_better_items()
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30)
  local CODE = SCRATCH + 0x8000
  local problems = {}
  local prices = {}
  for k = 0, 9 do
    local a = 0x800CC000 + k
    write_code(CODE, {0x3C08800C, 0x35080000 | (a & 0xFFFF), LBU_V0, JR_RA, NOP})
    local got = call_code(CODE)
    local raw = mem.u8(a)
    local want = (config.cheaper_and_better_items and raw ~= 0) and (raw - 5) & 0xFF or raw
    prices[#prices + 1] = item_name(k) .. " " .. raw .. "->" .. got
    if got ~= want then problems[#problems + 1] = string.format("%s's price read %d, not %d", item_name(k), got, want) end
  end
  t.note("Prices: ", table.concat(prices, ", "))

  -- The shop: the Arrow Space whose event is the item shop (its routine starts as lucky_spaces' search has it), after
  -- another in its chain
  local shop_c, shop_k
  for c = 0, chain_count() - 1 do
    for k = 1, chain_length(c) - 1 do
      local s = chain_space(c, k)
      local routine = event_routine(s)
      if not shop_c and space_type(s) == SP.ARROW and valid(routine) and mem.u32(routine) == 0x27BDFF90 and
         mem.u32(routine + 4) == 0xAFBF0068 then
        shop_c, shop_k = c, k
      end
    end
  end
  t.check(shop_c ~= nil, "No item shop's Arrow Space after another")
  local coins = tonumber((t.arg():match("^(%d+)"))) or 30
  for i = 0, 3 do
    if mp.team(i) == mp.team(0) then players[i].coins = coins end
  end
  players[0].item = ITEM.NONE
  local r = {texts = {}}
  test.on_exec_done(0x8009DB18, function()
    if not game.is_board_scene() then return end
    local length = gpr.v0
    if length < 16 or length >= 0x7FF then return end
    local text = mem.bytes(gpr.a3, length)
    if text:find("Which", 1, true) then
      r.texts[#r.texts + 1] = text
      r.at = r.at or test.frame()
    end
  end)
  local shots = 0
  local landing = land_with(function(i) force_from(i, shop_c, shop_k - 1) end, SP.BLUE, function()
    if r.at and shots < 3 and test.frame() >= r.at + 60 + shots * 120 then
      shots = shots + 1
      t.screenshot("item shop " .. shots)
    end
  end)
  t.release(0)
  t.note("Shop: ", describe_landing(landing), "; P1's items ", items_text(0))
  for _, text in ipairs(r.texts) do t.note("Shop text: ", mp.unformat_text((text:gsub("%z.*", "")))) end
  if config.cheaper_and_better_items then
    for _, text in ipairs(r.texts) do
      for n in text:gmatch("x%s+(%d+)") do
        if tonumber(n) % 5 ~= 0 or tonumber(n) > 25 then problems[#problems + 1] = "a shop price of " .. n end
      end
    end
  end
  t.note(#r.texts, " shop texts; ", shots, " screenshots")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- --- Bonus stars ---

local function signed(v) return v >= 0x80000000 and v - 0x100000000 or v end

-- random_bonus (with only the Item, Bank and Lucky bonus stars named, and lucky_spaces): the final turn from turn 1's
-- state, with P1 having the most Lucky Spaces, P2 Bank Spaces and P3 Item Spaces. The three bonus stars are those,
-- and the messages name them (screenshots of each).
local function random_bonus()
  t.check(config.random_bonus, "Needs random_bonus")
  t.check(not config.team_scores, "Needs team_scores off")
  set_up(STATE_WESTERN_TURN_1, 20, 20)
  local lucky = t.state().lucky_spaces
  if lucky then
    for k, n in ipairs({3, 1, 0, 0}) do lucky.counts[k] = n end
  end
  for i = 0, 3 do
    players[i].bankSpaces = i == 1 and 2 or 0
    players[i].itemSpaces = i == 2 and 2 or 0
    players[i].stars = 1
  end
  -- The messages as they're loaded (their buffers, read a frame later, after the scripts' text)
  local r = {id = 0, messages = {}, pending = {}}
  test.on_exec(0x80068CD4, function() r.id = gpr.a0 & 0xFFFF end)
  test.on_exec(0x80068D10, function()
    if data.currentScene == SCENE.FINISH_BOARD and r.id >= 0x5F8 and r.id <= 0x606 then
      r.pending[#r.pending + 1] = {r.id, gpr.s0}
    end
  end)
  local start = test.frame()
  wait_until(function()
    press_off_board(start)
    return data.currentScene == SCENE.FINISH_BOARD
  end, "the end of the game", 60 * 60 * 25)
  t.release(0)
  local stats, stars_before = {}, {}
  for i = 0, 3 do
    stars_before[i + 1] = players[i].stars
    stats[i] = {}
    for b = 0, 10 do stats[i][b] = game.bonus_stat(i, b) end
  end
  -- (the bonus stars are counted in the players' stars by the final results: until 300 frames into them)
  local shot = {}
  start = test.frame()
  local results_at
  while not (results_at and test.frame() - results_at >= 300) and test.frame() - start < 60 * 60 * 8 do
    if data.currentScene == SCENE.FINAL_RESULTS and not results_at then results_at = test.frame() end
    for _, p in ipairs(r.pending) do
      local text = mem.bytes(p[2], 300)
      local stop = text:find("\xFF", 1, true)
      r.messages[p[1]] = stop and text:sub(1, stop) or text
      if not shot[p[1]] then
        shot[p[1]] = test.frame() + 60 -- The text is drawn a letter at a time
      end
    end
    r.pending = {}
    for id, at in pairs(shot) do
      if at > 0 and test.frame() >= at then
        shot[id] = 0
        t.screenshot(string.format("bonus star message %X", id))
      end
    end
    -- (A now and then moves the messages on)
    if (test.frame() - start) % 120 < 10 then t.hold(0, PAD.A) else t.hold(0, 0) end
    wait(1)
  end
  t.release(0)
  local chosen = {}
  for k, b in ipairs(t.state().mp_random_bonus.bonus) do chosen[k] = b end
  t.note("Bonus stars ", list(chosen, function(b) return game.BONUS_KEYS[b] end), "; ", describe())
  local problems = {}
  local want = {[game.BONUS.ITEM] = true, [game.BONUS.BANK] = true, [game.BONUS.LUCKY] = true}
  for k = 1, 3 do
    if not want[chosen[k]] then problems[#problems + 1] = "bonus star " .. k .. " is " .. tostring(chosen[k]) end
  end
  local expected = {0, 0, 0, 0}
  for k = 1, 3 do
    local b, best, winners = chosen[k], nil, {}
    if b then
      for i = 0, 3 do
        local v = signed(stats[i][b])
        if best == nil or v > best then best = v end
      end
      for i = 0, 3 do
        if signed(stats[i][b]) == best then winners[#winners + 1] = i end
      end
      t.note(game.BONUS_KEYS[b], ": ", list({stats[0][b], stats[1][b], stats[2][b], stats[3][b]}), " -> ",
             #winners == 4 and "nobody" or list(winners, function(w) return "P" .. (w + 1) end))
      if #winners < 4 then
        for _, w in ipairs(winners) do expected[w + 1] = expected[w + 1] + 1 end
      end
    end
  end
  for i = 0, 3 do
    local got = players[i].stars - stars_before[i + 1]
    t.note("P", i + 1, " got ", got, " bonus stars, expected ", expected[i + 1])
    if got ~= expected[i + 1] then
      problems[#problems + 1] = string.format("P%d got %d bonus stars, not %d", i + 1, got, expected[i + 1])
    end
  end
  local rb_names = {[game.BONUS.ITEM] = config.bonus_item, [game.BONUS.BANK] = config.bonus_bank,
                    [game.BONUS.LUCKY] = config.bonus_lucky}
  local replaced = 0
  for id = 0x5F8, 0x606 do
    local text = r.messages[id]
    if text then
      local back = mp.unformat_text(text)
      t.note(string.format("Message %X: ", id), back)
      local b = chosen[(id - 0x5F8) // 5 + 1]
      local case = (id - 0x5F8) % 5
      if case == 0 or case == 1 or case == 4 then
        if b and rb_names[b] and back:find(rb_names[b] .. " Star", 1, true) then
          replaced = replaced + 1
        else
          problems[#problems + 1] = string.format("message %X doesn't name the %s star", id, game.BONUS_KEYS[b] or "?")
        end
      end
    end
  end
  t.check(replaced >= 3, "Only " .. replaced .. " bonus star messages named their star")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- --- Characters, Chance Time, randomness, turns ---

-- configured_characters: the game's loads of P1's and P2's characters (from code the test writes, with LB and LBU) get
-- the configured ones, and a store of WARIO to P1's leaves the configured one in memory
local function configured_characters()
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30)
  local configured, raw = {}, {}
  for i = 0, 3 do
    configured[i] = config.configured_characters and mp.character_named(config["character_" .. (i + 1)]) or -1
    raw[i] = players[i].character
  end
  local function expected(i) return configured[i] ~= -1 and configured[i] or raw[i] end
  local CODE = SCRATCH + 0x8000
  local function run(code)
    write_code(CODE, code)
    return call_code(CODE)
  end
  local ORI_P1, ORI_P2 = 0x3508D2C4, 0x3508D2F8 -- t0 = P1's (P2's) character
  local problems = {}
  for _, c in ipairs({{"LB", LB_V0}, {"LBU", LBU_V0}}) do
    for _, p in ipairs({{0, ORI_P1}, {1, ORI_P2}}) do
      local v = run({LUI_T0, p[2], c[2], JR_RA, NOP})
      if c[1] == "LB" and v >= 0x80000000 then v = v - 0x100000000 end
      t.note(c[1], " of P", p[1] + 1, "'s character: ", character_name(v), " (in memory ", character_name(raw[p[1]]), ")")
      if v ~= expected(p[1]) then
        problems[#problems + 1] = string.format("%s of P%d's character got %s, not %s", c[1], p[1] + 1,
                                                character_name(v), character_name(expected(p[1])))
      end
    end
  end
  run({LUI_T0, ORI_P1, addiu_t1(mp.CHARACTER.WARIO), SB_T1, JR_RA, NOP})
  local after = players[0].character
  local want = configured[0] ~= -1 and configured[0] or mp.CHARACTER.WARIO
  t.note("P1's character in memory after the game stored WARIO: ", character_name(after))
  if after ~= want then
    problems[#problems + 1] = "P1's character is " .. character_name(after) .. " after the store, not " ..
                              character_name(want)
  end
  wait(30)
  t.screenshot("characters on the board")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- chance_time_fix: with every player the same character (configured_characters, all Mario), Chance Time still picks
-- two different players. P1 lands on a ! Space.
local function chance_time_fix()
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30)
  local target = reachable_spaces(SP.CHANCE)[1]
  t.check(target ~= nil, "No ! Space can be reached in one step")
  local r = {}
  test.on_exec(0x8010D6F0, function()
    if data.currentScene == SCENE.CHANCE_TIME then
      r.first = gpr.a0
      r.characters = {data.chancePlayer1, data.chancePlayer2}
    end
  end)
  test.on_exec(0x8010D924, function()
    if data.currentScene == SCENE.CHANCE_TIME then r.second = gpr.a0 end
  end)
  local landing = land(target, SP.CHANCE)
  t.note("Landed: ", describe_landing(landing), "; characters ", list(r.characters or {}), ", picked P",
         (r.first or -2) + 1, " and P", (r.second or -2) + 1)
  t.check(contains(landing.scenes, SCENE.CHANCE_TIME), "No Chance Time: " .. list(landing.scenes, scene_name))
  t.check(r.first ~= nil and r.second ~= nil, "Chance Time didn't pick its players")
  t.check(r.first < 4 and r.second < 4, "Chance Time picked a player who isn't one")
  if config.chance_time_fix then
    t.check(r.first ~= r.second, "Chance Time picked P" .. (r.first + 1) .. " twice")
  end
end

-- randomize_state: the values the game stores as its random state. The game's own come from the one before it
-- (state * 0x41C64E6D + 0x3039): with the feature on, they're the scripts' random numbers instead, so none should
-- (with it off, all should).
local function randomize_state()
  local r = {values = {}, games = 0}
  set_up(STATE_WESTERN_TURN_1)
  test.on_write(addr_of(data, "randomState"), "u32", function(v)
    if #r.values >= 40 then return end
    local old = mem.u32(addr_of(data, "randomState"))
    r.values[#r.values + 1] = v
    if v == (old * 0x41C64E6D + 0x3039) & 0xFFFFFFFF then r.games = r.games + 1 end
  end)
  wait_until(function() return #r.values >= 40 end, "40 random numbers", 60 * 60)
  t.note(r.games, " of ", #r.values, " values were the game's own: ",
         list({table.unpack(r.values, 1, 8)}, function(x) return string.format("%08X", x) end), "...")
  if config.randomize_state then
    t.check(r.games == 0, r.games .. " values were the game's own sequence")
  else
    t.check(r.games == #r.values, "Only " .. r.games .. " values were the game's own sequence")
  end
end

-- The turn and player messages (test.sent()): P1's turn (a Blue Space, +3 coins), then P2's. The
-- turn message has each turn as it starts; P1's coins and items go out as they change. (The save states of
-- save_state_before_each_player_turn are checked by the runner from the copy's save folder.)
local function turns()
  set_up(STATE_WESTERN_TURN_1)
  wait(5)
  local turn = sent().last.turn
  t.check(turn ~= nil and turn.currentTurn == 1 and turn.totalTurns == data.totalTurns,
          "The turn message isn't turn 1: " .. (turn and tostring(turn.currentTurn) or "none"))
  local target = reachable_spaces(SP.BLUE, function(s) return not is_lucky(s) end)[1]
  local r = land(target, SP.BLUE)
  t.note("Landed: ", describe_landing(r))
  wait_for_turn(1)
  wait(5)
  turn = sent().last.turn
  t.note("Turn message: ", turn.currentTurn, "/", turn.totalTurns, "; ", sent().count, " messages")
  t.check(turn.currentTurn == 1.25, "The turn message isn't P2's turn 1: " .. tostring(turn.currentTurn))
  if config.player_info then
    local p1 = sent().players[1]
    t.note("P1's message: ", p1 and string.format("%s %dc %ds, items %s of %d", p1.chr, p1.coins, p1.stars,
                                                  list(p1.items or {}), p1.itemSlots or -1) or "none")
    t.check(p1 ~= nil and p1.coins == players[0].coins and p1.chr == "MARIO",
            "The bingo page didn't get P1's coins: " .. (p1 and p1.coins or "none") .. ", not " .. players[0].coins)
    t.check(p1.itemSlots == (config.carry_three_items and 3 or 1), "P1's item slots are " .. tostring(p1.itemSlots))
  end
  t.screenshot("P2's turn")
end

-- --- Bingo (test.message: a message as the bingo site sends it) ---

-- A message from the bingo site (a table, sent as JSON, or text as it is); the scripts get it at the next frame's start
local function from_site(message)
  test.message(type(message) == "string" and message or json.encode(message))
  wait(3)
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
    {name = "YOSHI PEACH", formattedName = "\xC3\x89quipe \xC3\x9Cber", bingos = 1, squares = 7,
     characters = {"YOSHI", "PEACH"}},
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
  set_up(STATE_WESTERN_TURN_1)
  wait(5)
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
  for key, formatted in pairs({YOSHI = "\xC3\x89quipe \xC3\x9Cber", PEACH = "\xC3\x89quipe \xC3\x9Cber",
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
  unchanged(correction({chr = "WALUIGI"}), "A character the game doesn't have")
  unchanged(correction({chr = "BOWSER"}), "Not a character")
  unchanged(correction({coins = 1000}), "1000 coins")
  unchanged(correction({coins = -1}), "-1 coins")
  unchanged(correction({stars = 100}), "100 stars")
  unchanged(correction({items = {"NONE"}}), "The item NONE")
  unchanged(correction({items = {"BANANA"}}), "An item the game doesn't have")
  unchanged(correction({items = {"MUSHROOM", "MUSHROOM", "MUSHROOM", "MUSHROOM"}}), "4 items")
  if not config.carry_three_items then
    unchanged(correction({items = {"MUSHROOM", "WARP_BLOCK"}}), "2 items without carry_three_items")
  end
  unchanged(correction({coins = "lots"}), "Coins as text")
  unchanged("{\"type\": \"player-override\", \"player\": 1,", "Text that isn't JSON")
  unchanged({player = 1, coins = 77}, "A message without a type")

  -- A correction
  clear_sent()
  local target = 1
  local old = {}
  for i = 0, 3 do old[i] = {players[i].coins, players[i].stars} end
  local new_items = config.carry_three_items and {"MUSHROOM", "SKELETON_KEY"} or {"MUSHROOM"}
  from_site({type = "player-override", player = target + 1, chr = "WARIO", coins = 55, stars = 3,
             items = new_items})
  t.note("After the correction: ", scores_and_characters(), "; items ", items_text(target))
  local p = players[target]
  local teammates = mp.teammates(target) -- (the new character's: teams are by character)
  expect(p.character == mp.CHARACTER.WARIO, "The corrected player is " .. character_name(p.character))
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
  expect(items_text(target) == (config.carry_three_items and list(new_items) or new_items[1]),
         "The corrected player's items are " .. items_text(target))
  local s = sent()
  for i = 1, 4 do expect(s.players[i] ~= nil, "No player message for P" .. i) end
  local m = s.players[target + 1]
  if m then
    t.note("Its player message: ", json.encode(m))
    expect(m.chr == "WARIO" and m.coins == 55 and m.stars == 3, "The player message isn't the correction's")
    expect(list(m.items or {}) == list(new_items), "The player message's items are " .. list(m.items or {}))
  end
  -- The game goes on with the corrected player
  wait(120)
  t.screenshot("after the correction")
  wait(240)
  expect(game.is_board_scene(), "Not on the board after the correction: " .. scene_name(data.currentScene))
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- rank_players_by_bingo_score: the game places the players (at the end of the game) by their cards' bingos, then
-- squares, then stars, then coins. With cards that put Yoshi (P3) first, Mario (P1)
-- second, Peach (P4) third and Luigi (P2, without a card) last, every placement (the game's function, for one
-- player: the players ahead of them) should be by that score.
local function bingo_ranking()
  t.check(config.rank_players_by_bingo_score, "Run this with rank_players_by_bingo_score on")
  set_up(STATE_WESTERN_TURN_1, 20, 20)
  -- Each character's card: bingos and squares
  local cards = {[mp.CHARACTER.YOSHI] = {2, 1}, [mp.CHARACTER.MARIO] = {1, 5}, [mp.CHARACTER.PEACH] = {1, 2}}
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
  test.on_exec(0x8005A07C, function()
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
  local writes = {} -- (what writes the final results' order)
  for k = 0, 3 do
    test.on_write(0x800F8CE4 + k * 2, "s16", function(value)
      local key = string.format("%08X", emu.pc())
      writes[key] = (writes[key] or 0) + 1
    end)
  end
  local start = test.frame()
  wait_until(function()
    press_off_board(start)
    return data.currentScene == SCENE.FINAL_RESULTS
  end, "the final results", 60 * 60 * 25)
  t.release(0)
  for k = 1, 8 do -- (screenshots as the results go on)
    wait(300)
    t.screenshot("final results " .. k)
  end
  local order, code = {}, {}
  for k = 0, 3 do order[k + 1] = data.finalPlayerRankOrder[k] end
  for pc, n in pairs(writes) do code[#code + 1] = pc .. " x" .. n end
  t.note("The final results' order ", list(order), ", written by ", list(code))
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

-- --- Controllers and the map ---

-- team_control: a human's teammate on a later controller is played with the human's controller. P1 Mario is human on
-- controller 1 (rolling with A, onto a Blue Space); when P2 Luigi's turn comes (his teammate), he should not be a
-- computer, should wait for his roll, and A on controller 1 should hit it.
local function team_control()
  local v = V()
  set_up(STATE_WESTERN_TURN_1, nil, nil, false)
  for i = 1, 3 do players[i].flags = players[i].flags | 1 end
  local mario, luigi = players[0], players[1]
  mario.flags = mario.flags & ~1
  mario.controller = 0
  t.note("Controllers: ", list({players[0].controller + 1, players[1].controller + 1, players[2].controller + 1,
                                players[3].controller + 1}), "; teams ", list({mp.team(0), mp.team(1), mp.team(2),
                                mp.team(3)}), "; ", describe())
  t.check(mp.team(1) == mp.team(0), "Luigi isn't Mario's teammate")
  t.check(luigi.controller > 0, "Luigi is on controller 1 already")
  wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60)
  wait(30)
  local target = reachable_spaces(SP.BLUE, function(s) return not is_lucky(s) end)[1]
  move_before(0, target)
  if steps_left() > 0 then
    set_steps_left(1)
  else
    v.forced_roll = 0
    v.forcing = true
    local start = test.frame()
    local ok, e = pcall(wait_until, function()
      local f = test.frame() - start
      if f % 60 == 0 then t.hold(0, PAD.A) elseif f % 60 == 5 then t.hold(0, 0) end
      return v.forced_roll ~= 0
    end, "Mario's roll", 60 * 30)
    v.forcing = false
    t.release(0)
    if not ok then error(e, 0) end
    move_before(0, target)
    set_steps_left(1)
  end
  wait_until(function()
    local f = test.frame()
    local luigis_turn = game.is_board_scene() and data.currentPlayerIndex == 1
    if game.is_board_scene() then t.release(0)
    elseif f % 90 == 0 then t.hold(0, PAD.A)
    elseif f % 90 == 5 then t.hold(0, 0) end
    return luigis_turn
  end, "Luigi's turn", 60 * 60 * 10)
  t.release(0)
  wait(300)
  t.check(not mp.is_cpu(1), "Luigi is a computer")
  t.check(steps_left() == 0, "Luigi rolled (" .. steps_left() .. ") without anyone pressing A")
  t.screenshot("Luigi waiting for controller 1")
  local start = test.frame()
  wait_until(function()
    local f = test.frame() - start
    if f % 60 == 0 then t.hold(0, PAD.A) elseif f % 60 == 5 then t.hold(0, 0) end
    return steps_left() > 0
  end, "Luigi's roll, pressing A on controller 1", 60 * 15)
  t.release(0)
  t.note("Luigi rolled ", steps_left(), " with controller 1")
end

-- map_scroll_speed: P1 (made human) opens the map at the dice block (trying R, then Z, L, C-Up and B) and holds the
-- stick up: the map's scroll speed (f12 at 0x80067944, after the scripts' hook) is noted, for comparing runs with
-- different multipliers. Screenshots before and after 20 frames of scrolling.
local function map_scroll_speed()
  set_up(STATE_WESTERN_TURN_1, nil, nil, false)
  for i = 1, 3 do players[i].flags = players[i].flags | 1 end
  players[0].flags = players[0].flags & ~1
  players[0].controller = 0
  local r = {speeds = {}}
  test.on_exec(0x80067944, function()
    if #r.speeds < 10 then r.speeds[#r.speeds + 1] = fpr.f12 end
  end)
  wait(60)
  local opened
  for _, b in ipairs({{"R", PAD.R}, {"Z", PAD.Z}, {"L", PAD.L}, {"C-Up", PAD.C_UP}, {"B", PAD.B}}) do
    t.press(0, b[2], 10)
    wait(60)
    t.screenshot("after " .. b[1])
    t.hold(0, 0, 0, 80)
    wait(20)
    t.release(0)
    wait(5)
    if #r.speeds > 0 then
      opened = b[1]
      t.screenshot("after 20 frames of scrolling up (" .. b[1] .. ")")
      break
    end
    t.note(b[1], " didn't open a map that scrolls (scene ", scene_name(data.currentScene), ")")
  end
  t.note("The map opened with ", tostring(opened), "; scroll speeds ", list(r.speeds), " (multiplier ",
         config.map_scroll_speed and config.map_scroll_speed_multiplier or 1, ")")
  t.check(#r.speeds > 0, "The map didn't scroll")
end

-- --- Mini-games ---

-- prevent_repeat_mini_games, blocked_mini_games, team_mini_games: plays (all computers) until there have been
-- N64TEST_ARG roulettes (4 by default), and checks each: the game played is the one it stopped on, which isn't
-- blocked, and in a 2 vs 2 teammates are on the same side. Then that no type repeats a mini-game within a cycle of its
-- allowed ones. With split, every team's panels are split, so every round's mini-game should be teams against teams.
local function mini_game_roulette(split)
  local v = V()
  set_up(STATE_WESTERN_TURN_1)
  v.split_teams = split
  local count = tonumber(t.arg()) or 4
  local first = #v.roulette_picks
  local problems = {}
  local blocked = {}
  if config.prevent_repeat_mini_games then
    for _, name in ipairs(config.blocked_mini_games) do blocked[game.MINI_GAME_NAMED[name]] = true end
  end
  local TYPE = game.MINI_GAME_TYPE
  local start = test.frame()
  for n = 1, count do
    wait_until(function()
      press_off_board(start)
      return #v.roulette_picks >= first + n
    end, "roulette " .. n, 60 * 60 * 10)
    local pick = v.roulette_picks[first + n]
    local scenes = {}
    local scene = data.currentScene
    wait_until(function()
      press_off_board(start)
      return not game.is_board_scene()
    end, "the mini-game to start", 60 * 60)
    wait_until(function()
      if data.currentScene ~= scene then
        scene = data.currentScene
        if not game.is_board_scene(scene) and scene ~= TRANSITION then scenes[#scenes + 1] = scene end
      end
      press_off_board(start)
      return game.is_board_scene()
    end, "the board after the mini-game", 60 * 60 * 10)
    t.release(0)
    local chosen = game.MINI_GAME_KEYS[pick.chosen]
    t.note(string.format("Roulette %d (%s, turn %d): %s from %s, panels %s; scenes %s", n,
                         game.MINI_GAME_TYPE_NAMES[pick.type], data.currentTurn, chosen,
                         list(pick.shown, function(g) return game.MINI_GAME_KEYS[g] or tostring(g) end),
                         list({pick.colors[0], pick.colors[1], pick.colors[2], pick.colors[3]}),
                         list(scenes, scene_name)))
    local what = string.format("roulette %d (%s)", n, chosen)
    if not contains(pick.shown, pick.chosen) then problems[#problems + 1] = what .. " wasn't one it showed" end
    if blocked[pick.chosen] then problems[#problems + 1] = what .. " is blocked" end
    local played = false
    for _, s in ipairs(scenes) do
      if game.SCENE_NAMES[s] == chosen then played = true end
    end
    if not played then problems[#problems + 1] = what .. " wasn't played: " .. list(scenes, scene_name) end
    if split and pick.type ~= TYPE.TWO_V_TWO and pick.type ~= TYPE.BATTLE then
      problems[#problems + 1] = what .. " isn't 2 vs 2, with every team's panels split"
    end
    if pick.type == TYPE.TWO_V_TWO and config.team_mini_games then
      for p = 0, 3 do
        for _, q in ipairs(mp.teammates(p)) do
          if pick.colors[p] ~= pick.colors[q] then
            problems[#problems + 1] = what .. string.format(": teammates P%d and P%d on different sides", p + 1, q + 1)
          end
        end
      end
    end
  end
  for kind = 0, 3 do
    local chosen = {}
    for k = first + 1, #v.roulette_picks do
      if v.roulette_picks[k].type == kind then chosen[#chosen + 1] = v.roulette_picks[k].chosen end
    end
    local allowed = 0
    for _, g in ipairs(game.mini_games_of(kind)) do
      if not blocked[g] then allowed = allowed + 1 end
    end
    t.note(game.MINI_GAME_TYPE_NAMES[kind], " (", allowed, " allowed): ",
           list(chosen, function(g) return game.MINI_GAME_KEYS[g] end))
    if config.prevent_repeat_mini_games and allowed > 0 then
      for s = 1, #chosen, allowed do
        local seen, repeated = {}, false
        for k = s, math.min(#chosen, s + allowed - 1) do
          if seen[chosen[k]] then repeated = true end
          seen[chosen[k]] = true
        end
        if repeated then
          problems[#problems + 1] = game.MINI_GAME_TYPE_NAMES[kind] .. " repeated a mini-game within a cycle"
        end
      end
    end
  end
  v.split_teams = false
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- --- Custom spaces ---

local function round(x) return x >= 0 and math.floor(x + 0.5) or -math.floor(-x + 0.5) end

-- custom_spaces (with lucky_spaces): the board's spaces get the ratios' types (from its Blue Spaces) and its Lucky
-- Spaces (a share of the Blue Spaces), the game's memory has the converted types, and a save state (with the scripts'
-- state) brings the same spaces back
local function custom_spaces()
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function() return game.is_board_scene() and chain_count() > 0 and #custom_spaces_state().spaces == data.spaceCount end,
             "the board's spaces", 60 * 60)
  wait(30)
  local cs = custom_spaces_state()
  local types, solid, by_type, converted, blue_before, lucky = {}, 0, {}, {}, 0, 0
  for s = 0, data.spaceCount - 1 do
    local ty = space_type(s)
    local c = custom.get(s)
    types[s] = ty
    if game.is_solid(ty) then solid = solid + 1 end
    by_type[ty] = (by_type[ty] or 0) + 1
    if c >= 0 and c ~= game.LUCKY then converted[c] = (converted[c] or 0) + 1 end
    if ty == SP.BLUE or (c >= 0 and c ~= game.LUCKY) then blue_before = blue_before + 1 end
    if c == game.LUCKY then lucky = lucky + 1 end
  end
  local problems = {}
  local names = {red = SP.RED, happening = SP.HAPPENING, chance = SP.CHANCE, item = SP.ITEM, bank = SP.BANK,
                 battle = SP.BATTLE, bowser = SP.BOWSER}
  for name, ty in pairs(names) do
    local ratio = config.custom_spaces and config[name .. "_space_ratio"] or 0
    local want = round(solid * math.min(ratio, 1))
    local have, made = by_type[ty] or 0, converted[ty] or 0
    t.note(name, ": ", have, " (", made, " converted), ratio ", ratio, " of ", solid, " solid: ", want)
    if made > 0 and have ~= want then problems[#problems + 1] = string.format("%d %s spaces, not %d", have, name, want) end
    if ratio > 0 and have < want then problems[#problems + 1] = string.format("only %d %s spaces, not %d", have, name, want) end
  end
  local lucky_ratio = config.lucky_spaces and config.lucky_space_ratio or 0
  local want_lucky = round(blue_before * math.min(lucky_ratio, 1))
  t.note("Lucky: ", lucky, " of ", blue_before, " Blue Spaces, ratio ", lucky_ratio, ": ", want_lucky)
  if lucky ~= want_lucky then problems[#problems + 1] = string.format("%d Lucky Spaces, not %d", lucky, want_lucky) end
  for s = 0, data.spaceCount - 1 do
    local c = custom.get(s)
    if c >= 0 and c <= SP.BABY_BOWSER and types[s] ~= c then
      problems[#problems + 1] = string.format("space %d is %s in memory, but custom %d", s,
                                              game.SPACE_NAMES[types[s]] or "?", c)
    end
  end
  t.screenshot("custom spaces")

  -- Saved and loaded: the same spaces
  local saved = {}
  for s = 0, data.spaceCount - 1 do saved[s] = custom.get(s) .. "/" .. space_type(s) end
  t.save_state("TestStates/mp2-lua-custom-spaces.st")
  wait(120) -- (the game moves on: a CPU's turn)
  load_state("TestStates/mp2-lua-custom-spaces.st")
  wait(30)
  local differ = 0
  for s = 0, data.spaceCount - 1 do
    if saved[s] ~= custom.get(s) .. "/" .. space_type(s) then differ = differ + 1 end
  end
  t.note("After loading the saved state: ", differ, " spaces differ")
  if differ > 0 then problems[#problems + 1] = differ .. " spaces differ after loading a save state" end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- ROM hacks (any ROM named MarioParty2): on the US ROM, no feature is off. On the hack test ROM (the US ROM with
-- carry_three_items' and team_mini_games' hooked words, the boards' item shops' and the results screen's changed to
-- equivalent instructions, and its own CRC and MD5), those two warned as the game booted and only those (of the
-- features on that hook the main code), carry_three_items is off (a store goes to the game's slot), and a Lucky Space's
-- item is off (with its warning; a Lucky Space then gives nothing, as D's with no item shop found). Run first (a state
-- made without the scripts loses the boot's warnings) with lucky_spaces and lucky_space_item_chance=1.
local function hack_rom()
  local v = V()
  local hack = v.hack_rom
  local warned = t.state().mario_party.unknown_code
  local names = {}
  for f in pairs(warned) do names[#names + 1] = f end
  table.sort(names)
  t.note(hack and "The hack test ROM" or "The US ROM", "; warned as it booted: [", table.concat(names, ", "), "]")
  local problems = {}
  for _, f in ipairs({"carry_three_items", "team_mini_games", "always_duel", "map_scroll_speed",
                      "cheaper_and_better_items", "prevent_repeat_mini_games", "random_bonus", "lucky_spaces",
                      "custom_spaces", "reveal_hidden_blocks", "team_scores (its duels)"}) do
    if config[f:match("^[%w_]+")] then
      local want = hack and (f == "carry_three_items" or f == "team_mini_games") or false
      if (warned[f] == true) ~= want then
        problems[#problems + 1] = f .. (want and " didn't warn" or " warned")
      end
    end
  end
  t.check(config.carry_three_items and config.lucky_spaces and config.lucky_space_item_chance >= 1,
          "Needs carry_three_items, lucky_spaces and lucky_space_item_chance=1")
  set_up(STATE_WESTERN_TURN_1)
  wait_until(function()
    return game.is_board_scene() and chain_count() > 0 and #custom_spaces_state().spaces == data.spaceCount
  end, "the board's spaces", 60 * 60)
  wait(30)
  -- carry_three_items: a store from code the test writes (P3, a computer)
  local items = t.state().carry_three_items.items
  for i = 0, 3 do
    while #items[i + 1] > 0 do table.remove(items[i + 1]) end
    players[i].item = ITEM.NONE
  end
  local CODE = SCRATCH + 0x8000
  write_code(CODE, {LUI_T0, ori_player_item(2), addiu_t1(ITEM.BOO_BELL), SB_T1, JR_RA, NOP})
  call_code(CODE)
  local carried = #items[3] == 1 and players[2].item == ITEM.NONE
  t.note("A Boo Bell stored for P3: slot ", item_name(players[2].item), ", items ", items_text(2))
  if carried == hack then problems[#problems + 1] = carried and "carry_three_items is on" or "carry_three_items is off" end
  if hack and not t.state().mario_party.unknown_code.carry_three_items then
    problems[#problems + 1] = "no carry_three_items warning after the state loaded"
  end
  while #items[3] > 0 do table.remove(items[3]) end
  players[2].item = ITEM.NONE
  -- A Lucky Space's item (P1)
  local target = reachable_spaces(SP.BLUE, is_lucky)[1]
  t.check(target ~= nil, "No Lucky Space can be reached in one step")
  local r = land_with(function(i) force_landing(i, target) end, SP.BLUE)
  local got_item = #items[1] > 0 or players[0].item ~= ITEM.NONE
  local items_warned = t.state().mario_party.unknown_code["lucky_spaces (its items)"] == true
  t.note("Lucky Space: ", describe_landing(r), "; P1's items ", items_text(0), "; the items' warning ",
         items_warned and "given" or "not given")
  if r.landed_on ~= target then problems[#problems + 1] = "P1 landed on " .. r.landed_on .. ", not " .. target end
  if got_item == hack then problems[#problems + 1] = got_item and "an item" or "no item" end
  if items_warned ~= hack then problems[#problems + 1] = "the items' warning " .. tostring(items_warned) end
  t.check(#problems == 0, table.concat(problems, "; "))
end

M.tests = {
  test_("hack_rom", 60 * 60 * 10, hack_rom),
  test_("smoke", 60 * 60, smoke),
  test_("messages_unit", 60, messages_unit),
  test_("custom_spaces", 60 * 60 * 5, custom_spaces),
  test_("reveal_hidden_blocks", 60 * 60 * 5, reveal_hidden_blocks),
  test_("lucky_spaces", 60 * 60 * 10, lucky_spaces),
  test_("lucky_results_column", 60 * 60 * 5, lucky_results_column),
  test_("team_duels", 60 * 60 * 25, team_duels),
  test_("always_duel", 60 * 60 * 15, always_duel),
  test_("random_item_and_duel_mini_games", 60 * 60 * 60, random_item_and_duel_mini_games),
  test_("last_place_double_roll", 60 * 60 * 15, last_place_double_roll),
  test_("boo_teams", 60 * 60 * 10, boo_teams),
  test_("carry_three_items", 60 * 60 * 5, carry_three_items),
  test_("cheaper_and_better_items", 60 * 60 * 10, cheaper_and_better_items),
  test_("random_bonus", 60 * 60 * 40, random_bonus),
  test_("configured_characters", 60 * 60, configured_characters),
  test_("chance_time_fix", 60 * 60 * 10, chance_time_fix),
  test_("randomize_state", 60 * 60 * 5, randomize_state),
  test_("turns", 60 * 60 * 10, turns),
  test_("bingo_messages", 60 * 60 * 5, bingo_messages),
  test_("bingo_ranking", 60 * 60 * 30, bingo_ranking),
  test_("team_control", 60 * 60 * 10, team_control),
  test_("map_scroll_speed", 60 * 60 * 5, map_scroll_speed),
  test_("mini_game_roulette", 60 * 60 * 60, function() mini_game_roulette(false) end),
  test_("team_mini_games", 60 * 60 * 60, function() mini_game_roulette(true) end),
  -- The steps in N64TEST_ARG (see run_steps), with a screenshot after each button press
  test_("explore", 60 * 60 * 30, function()
    run_steps(t.arg(), true)
    t.note("Explore done: ", describe(), "; controller reads by port: ", test.polls(0), ", ", test.polls(1), ", ",
           test.polls(2), ", ", test.polls(3))
  end),
}

return M
