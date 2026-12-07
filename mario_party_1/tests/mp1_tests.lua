-- Mario Party 1's tests (test mode: see rmg.test), from the D plugins' test/mp1test.d, plus tests of the features it
-- didn't cover. The runs and their settings (N64TEST_CONFIG) are in the D tests' configs (test/mp1-config*.json); see
-- each test. Fixtures the D tests made with the D plugin's state are made again here (make_custom_spaces_state,
-- make_bonus_state) under names of their own, so run a maker before the tests that load its state.
local t = require "rmg.test"
local mp = require "mario_party"
local game = require "mario_party_1"
local custom = require "mp_custom_spaces"
local json = require "rmg.json"

local M = {}

local SCENE, SP, B, PAD = game.SCENE, game.SPACE, game.BONUS, t.PAD
local data, players, panels = game.data, game.players, game.panels

-- States the tests start from, in the test emulator's folder (TestStates/)
-- DK's Jungle Adventure, a new game (made from boot with the plugin's options off and none of its state): turn 1 of
-- 20, P1's turn, at the dice block (A Block, B Map, R Overview). P1 Yoshi, P2 Mario (human), P3 Luigi, P4 Peach
-- (computers), 10 coins each. The default teams make Yoshi and Peach (P1, P4) one team and Mario and Luigi (P2, P3)
-- the other.
local STATE_DK_TURN_1 = "TestStates/mp1-dk-turn1.st"
-- The D plugin's STATE_DK_TURN_1 with mp1-config.json's custom spaces assigned (in the D plugin's state, which these
-- scripts don't read): make_custom_spaces_state reads its board, and makes STATE_DK_TURN_1_CUSTOM
local STATE_DK_TURN_1_CUSTOM_D = "TestStates/mp1-dk-turn1-custom.st"
-- STATE_DK_TURN_1 with the custom spaces of the D plugin's state in these scripts' state (space 14 is a converted
-- ! Space), made by make_custom_spaces_state
local STATE_DK_TURN_1_CUSTOM = "TestStates/mp1-lua-dk-turn1-custom.st"
-- DK, the final mini-game's results (turn 20/20): stars 2, 1, 1, 2 (made by make_bonus_state)
local STATE_DK_BEFORE_BONUS = "TestStates/mp1-lua-dk-before-bonus.st"

-- Board data the game's views don't have
local CHAINS = 0x800D8110      -- ChainData*: { u16 length; s16* spaces } (8 bytes each)
local CHAIN_COUNT = 0x800D8104 -- u16
local STEPS_LEFT = 0x800F3FF0  -- s32: steps left in the moving player's move (counts down on each solid space; they
                               -- land on the one where it reaches 0). 0x800D62D3 + player * 0x44 is only the number
                               -- shown over the player.

-- What the tests change as they run (a test module's own variables are frozen once the game starts)
local function V() return test.vars() end

local function scene_name(scene) return game.SCENE_NAMES[scene] or tostring(scene) end
local function character_name(c) return mp.CHARACTER_KEYS[c] or tostring(c) end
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

-- Makes the roll the game sets 1 while forcing (a roll is a write that isn't a step's count down); forced events;
-- split team panels; and a record of every mini-game roulette
local function install_hooks()
  local v = V()
  clear_sent()
  v.forcing, v.forced_roll = false, 0
  v.split_teams = false
  v.forced_chance_players = {-1, -1}
  v.forced_bowser_event = -1
  v.roulette_picks = {}
  v.team_mismatches = {}
  v.watch_teams = false
  v.shots_on_landing = 0

  test.on_write(STEPS_LEFT, "s32", function(steps)
    if not v.forcing or v.forced_roll ~= 0 then return end
    if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
    v.forced_roll = steps
    return 1
  end)

  -- Chance Time's two players, made these when its blocks set them (-1: not)
  test.on_write(addr_of(data, "chancePlayer1"), "u8", function(value)
    if v.forced_chance_players[1] >= 0 then return v.forced_chance_players[1] end
  end)
  test.on_write(addr_of(data, "chancePlayer2"), "u8", function(value)
    if v.forced_chance_players[2] >= 0 then return v.forced_chance_players[2] end
  end)
  -- The Bowser Space roulette's result (-1 while it spins), read by func_80049328 and func_80049334
  for _, a in ipairs({0x800D670C, 0x800D6710}) do
    test.on_write(a, "s32", function(value)
      if v.forced_bowser_event >= 0 and value >= 0 then return v.forced_bowser_event end
    end)
  end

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

  -- The roulette (func_80042BAC) has just chosen the slot it stops on (v1)
  test.on_exec(0x80042DB4, function()
    if not game.is_board_scene() then return end
    local slot = gpr.v1
    local chosen = data.miniGameRoulette[slot < 5 and slot or 0]
    if slot >= 5 or not game.MINI_GAME_KEYS[chosen] then
      t.note("Roulette stopped on slot ", slot, " (", chosen, "), which isn't a mini-game")
      return
    end
    local pick = {frame = test.frame(), chosen = chosen, type = game.MINI_GAME_TYPES[chosen], shown = {}, colors = {}}
    for k = 0, math.min(5, data.miniGameRouletteSizes[pick.type]) - 1 do pick.shown[#pick.shown + 1] = data.miniGameRoulette[k] end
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

-- Loads a state and sets the players up for the tests: computers (unless all_cpu is false), the same coins and stars
-- within each team, and the turns
local function set_up(file, current_turn, total_turns, all_cpu)
  local v = V()
  v.watch_teams = false
  t.load_state(file)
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

local function same_scores(a, b)
  for i = 1, 4 do
    if a[i][1] ~= b[i][1] or a[i][2] ~= b[i][2] then return false end
  end
  return true
end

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
local function chain_count() return valid(mem.u32(CHAINS)) and mem.u16(CHAIN_COUNT) or 0 end
local function chain_length(c)
  local chains = mem.u32(CHAINS)
  return (valid(chains) and c < chain_count()) and mem.u16(chains + c * 8) or 0
end
local function chain_space(c, i)
  if i >= chain_length(c) then return -1 end
  local spaces = mem.u32(mem.u32(CHAINS) + c * 8 + 4)
  return valid(spaces) and mem.s16(spaces + i * 2) or -1
end

local function space_type(s) return game.space(s).type end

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

-- Where a space is that a player can be moved one step onto: its chain and position (not first in the chain), or
-- -1, -1. (The D test took the first one found, which can be first in its chain when the space is in several.)
local function find_reachable(space)
  for c = 0, chain_count() - 1 do
    for k = 1, chain_length(c) - 1 do
      if chain_space(c, k) == space then return c, k end
    end
  end
  return -1, -1
end

-- Puts a player on the space before `space` in its chain, so a one-step move lands on it
local function move_before(i, space)
  local c, k = find_reachable(space)
  t.check(c >= 0 and k >= 1, "Space " .. space .. " can't be reached in one step")
  local p = players[i]
  p.currentChainIndex = c
  p.currentSpaceIndex = k - 1
  p.nextChainIndex = c
  p.nextSpaceIndex = k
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

local function space_of(i)
  return chain_space(players[i].currentChainIndex, players[i].currentSpaceIndex)
end

-- Waits for the start of a player's turn on the board
local function wait_for_turn(i, why)
  wait_until(function() return game.is_board_scene() and data.currentPlayerIndex == i end,
             "P" .. (i + 1) .. "'s turn" .. (why and " (" .. why .. ")" or ""))
end

-- The game's count of a player's landings on a type of space
local function counter(i, type)
  local p = players[i]
  if type == SP.BLUE then return p.blueSpaces end
  if type == SP.RED then return p.redSpaces end
  if type == SP.MINI_GAME then return p.miniGameSpaces end
  if type == SP.HAPPENING then return p.happeningSpaces end
  if type == SP.CHANCE then return p.chanceSpaces end
  if type == SP.MUSHROOM then return p.mushroomSpaces end
  if type == SP.BOWSER then return p.bowserSpaces end
  return 0
end

-- A space's event list (EventListEntry*: { s16 activationType; s16 executionType; void* func }), or 0
local function event_list(space)
  if not valid(data.spaces) or space >= data.spaceCount then return 0 end
  return mem.u32(data.spaces + space * 0x20 + 0x1C)
end

local function describe_events(space)
  local events, e = {}, event_list(space)
  while valid(e) and mem.s16(e) ~= 0 do
    events[#events + 1] = string.format("activation %d, execution %d, func %08X", mem.s16(e), mem.s16(e + 2),
                                        mem.u32(e + 4))
    e = e + 8
  end
  return table.concat(events, "; ")
end

local function is_mini_game_event(scene)
  return scene == SCENE.MINI_GAME_RULES or scene == SCENE.MINI_GAME_RESULTS or
         (scene >= SCENE.SLOT_MACHINE and scene <= SCENE.BUMPER_BALL_MAZE)
end

-- The kinds of events in a list of scenes: the first scene of each event (any mini-game counts as one kind)
local function event_kinds(scenes)
  local kinds = {}
  for _, sc in ipairs(scenes) do
    local k = is_mini_game_event(sc) and "mini-game" or scene_name(sc)
    if #kinds == 0 or kinds[#kinds] ~= k then kinds[#kinds + 1] = k end
  end
  return kinds[1]
end

local function describe_landing(r)
  return string.format("landed on %d, count %+d, coins %d%+d, panel %d, scenes %s%s", r.landed_on, r.counter_change,
                       r.coins_before, r.coin_change, r.panel_color, list(r.scenes, scene_name),
                       r.moved_again and ", then moved again" or "")
end

-- Lands a player (P1-P3: P4's turn ends with the round's mini-game) on a space and records what follows, until the
-- next player's turn: where they were when the move ended, the change in the game's count for the space's type and
-- in their coins over the turn, their panel color at its end, and the scenes it led to (without the transitions, and
-- not after a Mushroom Space's red mushroom moved them again)
local function land(space, type)
  local v = V()
  wait_until(function() return game.is_board_scene() and chain_count() > 0 and data.currentPlayerIndex < 3 end,
             "P1-P3's turn", 60 * 60 * 10)
  wait(30) -- The board's chains are filled in just after they're allocated
  local i = data.currentPlayerIndex
  local p = players[i]
  local r = {space = space, scenes = {}, moved_again = false, counter_change = 0, coin_change = 0, panel_color = 0}
  local counter_before = counter(i, type)
  force_landing(i, space)
  local coins_before = p.coins
  r.coins_before = coins_before
  wait_until(function() return steps_left() == 0 end, "the move to end", 60 * 60)
  r.landed_on = space_of(i)
  for k = 0, v.shots_on_landing - 1 do
    wait(k == 0 and 20 or 90)
    t.screenshot(string.format("P%d landing on space %d (%s), %d frames after the move", i + 1, space,
                               game.SPACE_NAMES[space_type(space)] or "?", test.frame()))
  end
  local scene = data.currentScene
  local start = test.frame()
  while (data.currentPlayerIndex == i or not game.is_board_scene()) and test.frame() - start < 60 * 60 * 3 do
    if game.is_board_scene() and data.currentPlayerIndex == i and steps_left() > 0 then r.moved_again = true end
    if data.currentScene ~= scene then
      scene = data.currentScene
      if not game.is_board_scene(scene) and scene ~= 53 and not r.moved_again then
        r.scenes[#r.scenes + 1] = scene -- 53: transitions
      end
    end
    if game.is_board_scene() then
      r.counter_change = counter(i, type) - counter_before
      r.coin_change = p.coins - coins_before
      r.panel_color = p.color
    end
    wait(1)
  end
  return r
end

local function contains(t_, x)
  for _, v in ipairs(t_) do
    if v == x then return true end
  end
  return false
end

-- --- Code the tests write, and calls ---

-- Free memory for code the tests write: the top of the Expansion Pak's RDRAM, which Mario Party doesn't use
local SCRATCH = 0x80700000
local JR_RA, NOP = 0x03E00008, 0
local function addiu_v0(v) return 0x24020000 | (v & 0xFFFF) end -- addiu v0, zero, v

local function write_code(at, code)
  for k, w in ipairs(code) do mem.set_code(at + (k - 1) * 4, w) end
end

-- Calls code (from RenderSpaces, on the board) and returns v0
local function call_code(address, args)
  local r = {armed = true}
  test.on_exec(0x8004BA04, function()
    if not r.armed then return end
    r.armed = false
    r.result = call_game(address, args or {})
    r.returned = true
  end)
  wait_until(function() return r.returned end, "the call to return", 60)
  return r.result
end

local function registers()
  local r = {}
  for k = 0, 31 do r[k] = gpr[k] end
  return r
end

-- --- Steps (explore) ---

local BUTTONS = {A = PAD.A, B = PAD.B, Z = PAD.Z, START = PAD.START, UP = PAD.UP, DOWN = PAD.DOWN, LEFT = PAD.LEFT,
                 RIGHT = PAD.RIGHT, L = PAD.L, R = PAD.R, CUP = PAD.C_UP, CDOWN = PAD.C_DOWN, CLEFT = PAD.C_LEFT,
                 CRIGHT = PAD.C_RIGHT}

-- Runs steps separated by spaces, logging scene changes. A step is a button (A, B, Z, START, L, R, UP, DOWN, LEFT,
-- RIGHT, CUP, CDOWN, CLEFT, CRIGHT, or several joined with +) pressed on controller 1, "wait<frames>", "shot",
-- "save:<file>" or "load:<file>" (an emulator state), "untilboard" (presses A until a board's first turn starts), "cpu"
-- (makes every player a computer), "human:<player>", "turn:<player>", "coins:<4 numbers>", "stars:<4 numbers>",
-- "move:<space>", "land:<space>", "stick:<x>,<y>", "spaces" or "shots:<n>".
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
      -- The board's own scene shows for a moment before START_BOARD (the board's introduction), so this waits for
      -- START_BOARD, then the board's scene on turn 1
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
        t.note("Space ", i, ": ", game.SPACE_NAMES[space_type(i)] or "?", ", custom ", custom.get(i), ", at ",
               table.concat(at, " "), event_list(i) ~= 0 and ", events " .. describe_events(i) or "")
      end
    elseif step:sub(1, 6) == "shots:" then
      v.shots_on_landing = tonumber(step:sub(7))
    elseif step:sub(1, 6) == "coins:" or step:sub(1, 6) == "stars:" then
      local k = 0
      for n in string.gmatch(step:sub(7), "[^,]+") do
        if step:sub(1, 1) == "c" then players[k].coins = tonumber(n) else players[k].stars = tonumber(n) end
        k = k + 1
      end
      t.note("Set ", step, ": ", describe())
    elseif step:sub(1, 5) == "turn:" then
      wait_for_turn(tonumber(step:sub(6)) - 1)
      t.note("Turn: ", describe())
    elseif step:sub(1, 6) == "human:" then
      local i = tonumber(step:sub(7)) - 1
      players[i].flags = players[i].flags & ~1
      t.note("Set ", step, " (it was on controller ", players[i].controller + 1, "): ", describe())
      players[i].controller = 0
    elseif step:sub(1, 5) == "move:" then -- (without waiting for the roll, so a human can roll)
      move_before(data.currentPlayerIndex, tonumber(step:sub(6)))
      v.forced_roll = 0
      v.forcing = true
    elseif step:sub(1, 5) == "land:" then
      local target = tonumber(step:sub(6))
      t.note("Landed: ", describe_landing(land(target, space_type(target))))
    elseif step:sub(1, 6) == "stick:" then
      local x, y = step:match("^stick:(%-?%d+),(%-?%d+)$")
      t.hold(0, 0, tonumber(x), tonumber(y))
      watch(10)
      t.hold(0, 0)
      watch(30)
      t.release(0)
      t.note("Stick ", x, ",", y, " (scene ", scene_name(data.currentScene), ")")
      if shot_after_press then t.screenshot(step) end
    elseif step == "cpu" then
      for i = 0, 3 do players[i].flags = players[i].flags | 1 end
    elseif step == "shot" then
      t.screenshot("shot")
    elseif step:sub(1, 5) == "save:" then
      t.save_state(step:sub(6))
    elseif step:sub(1, 5) == "load:" then
      t.load_state(step:sub(6))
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

-- --- The tests ---

-- (D's roundTo!long)
local function round(x) return x >= 0 and math.floor(x + 0.5) or -math.floor(-x + 0.5) end

-- The custom space ratios in the settings, by type
local function space_ratios()
  local r = {}
  for _, e in ipairs({{SP.RED, "red"}, {SP.MINI_GAME, "mini_game"}, {SP.HAPPENING, "happening"},
                      {SP.CHANCE, "chance"}, {SP.MUSHROOM, "mushroom"}, {SP.BOWSER, "bowser"}}) do
    local ratio = config[e[2] .. "_space_ratio"] or 0
    if config.custom_spaces and ratio > 0 then r[#r + 1] = {e[1], ratio} end
  end
  return r
end

local function custom_spaces_state() return t.state().mp_custom_spaces end

-- The test setup works: a state loads, the game runs, memory reads make sense, and screenshots are taken
local function smoke()
  set_up(STATE_DK_TURN_1)
  t.check(game.is_board_scene(), "Not on a board after loading the state")
  t.check(chain_count() > 0 and data.spaceCount > 0, "No board spaces")
  t.note(data.spaceCount, " spaces in ", chain_count(), " chains; P1 on space ", space_of(0))
  wait(60)
  t.screenshot("smoke")
end

-- The shared package's text and number helpers (no frames)
local function mario_party_unit()
  local function hex(s) return (s:gsub(".", function(c) return string.format("%02X ", c:byte()) end)) end
  local text = mp.format_text("First, the <CYAN>Game Star<WHITE>.\n<1>×→“x”…é?!<END><NUL>")
  t.check(text == "First\x82 the \x06Game Star\x08\x85\n\x11\x3E\x3F\xC0x\xC1\xFE\xD6\xC3\xC2\xFF\x00",
          "format_text: " .. hex(text))
  t.check(mp.format_text("Ω") == "\xC3", "format_text of a character with no glyph isn't ?")
  local back = mp.unformat_text(text)
  t.check(back == "First, the <CYAN>Game Star<WHITE>.\n<1>×→“x”…é?!<END><NUL>", "unformat_text: " .. back)
  t.check(mp.unformat_text("\x09\x80\xAA") == "\t゛?", "unformat_text of other bytes")
  local name = mp.game_name("Åsa <b>*{x}~ Zoë Łu")
  t.check(name == "Asa (b)×(x)- Zoë ?u", "game_name: " .. name)
  local function same(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
      if a[i] ~= b[i] then return false end
    end
    return true
  end
  local cases = {
    {10, {0.7, 0.3, 0.0, 0.0}, {7, 3, 0, 0}}, {7, {0.7, 0.3, 0, 0}, {5, 2, 0, 0}}, {5, {0.5, 0.5}, {2, 2}},
    {10, {0.25, 0.25, 0.25, 0.25}, {2, 2, 2, 2}}, {9, {0.5, 0.3, 0.2}, {4, 3, 2}}, {0, {1.0}, {0}},
  }
  for _, c in ipairs(cases) do
    local r = mp.apportion(c[1], c[2])
    t.check(same(r, c[3]), "apportion(" .. c[1] .. ", " .. list(c[2]) .. ") = " .. list(r) .. ", not " .. list(c[3]))
  end
  t.check(not pcall(mp.apportion, 10, {0.7, 0.7}), "apportion of more than 1 didn't fail")
  t.check(mp.whole(0.1 + 0.2 + 0.7) == 1 and mp.whole(0.5) == 0.5, "whole")
  t.note("format_text, unformat_text, game_name, apportion and whole work")
end

-- A game call from an exec hook gets its arguments (GetPlayerStruct(2) returns P3's), and the registers are back as
-- they were once it returns to the hooked address. (D's jalFromExec also checked that the callback ran later: here the
-- hook waits for the call, call_game.)
local function jal_from_exec()
  set_up(STATE_DK_TURN_1)
  local r = {armed = true}
  test.on_exec(0x8004BA04, function() -- RenderSpaces, each frame on the board
    if not r.armed then return end
    r.armed = false
    r.before = registers()
    r.result = call_game(0x80052A8C, {2}) -- GetPlayerStruct(index)
    r.after = registers()
    r.returned = true
  end)
  wait_until(function() return r.returned end, "the call to return", 60)
  t.check(r.result == 0x800F3310, string.format("GetPlayerStruct(2) returned %08X, not P3's 800F3310", r.result))
  for k = 0, 31 do
    t.check(r.before[k] == r.after[k], string.format("Register %d was %X before the call and %X after", k, r.before[k],
                                                     r.after[k]))
  end
  t.note("GetPlayerStruct(2) returned ", string.format("%X", r.result), " and the registers were restored")
end

-- A jump keeps the CPU's cycle count (CP0 Count) right: reads Count (with code the test writes) around a call back to
-- GetPlayerStruct and calls forward to the scratch code
local function jump_timing()
  set_up(STATE_DK_TURN_1)
  local READ_COUNT = SCRATCH + 0x5000
  write_code(READ_COUNT, {0x40024800, JR_RA, NOP}) -- mfc0 v0, Count
  local r = {armed = true}
  test.on_exec(0x800635B4, function() -- HuPrcVSleep: above GetPlayerStruct, below the scratch code
    if not r.armed then return end
    r.armed = false
    r.c0 = call_game(READ_COUNT, {})
    r.c1 = call_game(READ_COUNT, {}) -- A jump forward (from HuPrcVSleep)
    r.result = call_game(0x80052A8C, {2}) -- And one back
    r.c2 = call_game(READ_COUNT, {})
    r.done = true
  end)
  wait_until(function() return r.done end, "the calls to return", 60)
  local up1, up2 = (r.c1 - r.c0) & 0xFFFFFFFF, (r.c2 - r.c1) & 0xFFFFFFFF
  t.note("Count went up by ", up1, " over a call forward, and ", up2, " over a call back")
  t.check(r.result == 0x800F3310, string.format("GetPlayerStruct(2) returned %08X, not P3's 800F3310", r.result))
  t.check(up1 < 10000, "Count went up by " .. up1 .. " over a call that runs a few instructions")
  t.check(up2 < 10000, "Count went up by " .. up2 .. " over a call back to GetPlayerStruct")
end

-- Execute and ExecuteDone come in pairs: Execute isn't sent twice in a row for an instruction (also past the end of a
-- 4 KB page's decoded code, with a long run of code without a jump, which the test writes). Watches all of three busy
-- stretches of the game's code, with their delay slots.
local function exec_events_paired()
  set_up(STATE_DK_TURN_1)
  local r = {active = true, last = 0, executes = 0, doubles = 0, doubled = {}}
  -- 0x104 NOPs from 16 bytes before a page to past where its block's decoded code ends, then return
  local RUN, RUN_END = SCRATCH + 0xFF0, SCRATCH + 0x1400
  local code = {}
  for k = 1, (RUN_END - RUN) // 4 do code[k] = NOP end
  code[#code + 1] = JR_RA
  code[#code + 1] = NOP
  write_code(RUN, code)
  local ids = {}
  for _, range in ipairs({{0x8004B000, 0x8004D000}, {0x80052000, 0x80053000}, {0x80063000, 0x80064000},
                          {RUN, RUN_END + 8}}) do
    for a = range[1], range[2] - 4, 4 do
      ids[#ids + 1] = test.on_exec(a, function()
        if not r.active then return end
        r.executes = r.executes + 1
        if a == r.last then
          r.doubles = r.doubles + 1
          if #r.doubled < 10 and not contains(r.doubled, a) then r.doubled[#r.doubled + 1] = a end
        end
        r.last = a
      end)
      ids[#ids + 1] = test.on_exec_done(a, function()
        if r.active then r.last = 0 end
      end)
    end
  end
  wait(60)
  call_code(RUN)
  wait(60)
  r.active = false
  for _, id in ipairs(ids) do test.remove(id) end
  t.note(r.executes, " Executes, ", r.doubles, " twice in a row",
         #r.doubled == 0 and "" or " (at " .. list(r.doubled, function(a) return string.format("%X", a) end) .. ")")
  t.check(r.executes > 1000, "Too few instructions ran to tell")
  t.check(r.doubles == 0, "Execute was sent twice in a row " .. r.doubles .. " times")
end

-- emu.jump from Execute in a delay slot goes where the script says, not where the branch goes, for a branch within the
-- page (BEQ) and one to another page (J)
local function delay_slot_jump()
  set_up(STATE_DK_TURN_1)
  local BRANCH, JUMP, FAR = SCRATCH + 0x2000, SCRATCH + 0x3000, SCRATCH + 0x4000
  write_code(BRANCH, {
    0x10000004, NOP,             -- beq zero, zero, +0x14 (always), with its delay slot
    addiu_v0(2), JR_RA, NOP,     -- after the delay slot: 2
    addiu_v0(1), JR_RA, NOP,     -- the branch's target: 1
    addiu_v0(3), JR_RA, NOP,     -- where the script jumps: 3
  })
  write_code(JUMP, {
    0x08000000 | ((FAR >> 2) & 0x3FFFFFF), NOP, -- j FAR, with its delay slot
    addiu_v0(3), JR_RA, NOP,     -- where the script jumps: 3
  })
  write_code(FAR, {addiu_v0(1), JR_RA, NOP})
  t.check(call_code(BRANCH) == 1 and call_code(JUMP) == 1, "The code the test wrote doesn't work")
  local a = test.on_exec(BRANCH + 4, function() emu.jump(BRANCH + 32) end)
  local b = test.on_exec(JUMP + 4, function() emu.jump(JUMP + 8) end)
  local branch, far = call_code(BRANCH), call_code(JUMP)
  test.remove(a)
  test.remove(b)
  t.note("After jumping from the delay slots: ", branch, " (BEQ), ", far, " (J)")
  t.check(branch == 3, "Jumping from BEQ's delay slot ended up returning " .. branch .. ", not 3")
  t.check(far == 3, "Jumping from J's delay slot ended up returning " .. far .. ", not 3")
end

-- Reads and writes by the unaligned (LWL, LWR, SWL, SWR) and FPU (LWC1, SWC1) loads and stores reach the u32 handlers:
-- a word's handlers, with its aligned address, see the whole value (for a store, as the store leaves it) and can
-- change it. Runs code the test writes on words it watches. (D's test also had the doubleword ones, LDL, LDR, SDL,
-- SDR, LDC1, SDC1: Game Mods have no 64-bit memory hooks.)
local function new_hook_types()
  set_up(STATE_DK_TURN_1)
  local D, CODE = SCRATCH + 0x6000, SCRATCH + 0x7000
  local T0_D_HI, T0_D_LO = 0x3C088070, 0x35086000 -- lui t0, 0x8070; ori t0, t0, 0x6000
  local T1_HI, T1_LO = 0x3C099988, 0x35297766     -- lui t1, 0x9988; ori t1, t1, 0x7766
  local r = {active = false, hits0 = 0, hits4 = 0, seen0 = 0, seen4 = 0}
  local function handler(which)
    return function(v)
      if not r.active then return end
      r["hits" .. which] = r["hits" .. which] + 1
      r["seen" .. which] = v
      if r["replace" .. which] then return r["replace" .. which] end
    end
  end
  test.on_read(D, "u32", handler(0))
  test.on_read(D + 4, "u32", handler(4))
  test.on_write(D, "u32", handler(0))
  test.on_write(D + 4, "u32", handler(4))

  local problems = {}
  local function run(body, w0, w4)
    mem.set_u32(D, w0 or 0x11223344)
    mem.set_u32(D + 4, w4 or 0x55667788)
    local code = {T0_D_HI, T0_D_LO, T1_HI, T1_LO}
    for _, w in ipairs(body) do code[#code + 1] = w end
    code[#code + 1] = JR_RA
    code[#code + 1] = NOP
    write_code(CODE, code)
    r.hits0, r.hits4, r.seen0, r.seen4 = 0, 0, 0, 0
    r.active = true
    local v0 = call_code(CODE)
    r.active = false
    return v0
  end
  local function expect(what, ok, detail)
    if not ok then problems[#problems + 1] = what .. ": " .. detail else t.note("ok ", what) end
  end

  -- LWL/LWR of the word at D+1: each instruction's word, the first one changed
  r.replace0, r.replace4 = 0xAABBCCDD, nil
  local v = run({0x89020001, 0x99020004}) -- lwl v0, 1(t0); lwr v0, 4(t0)
  expect("LWL/LWR", v == 0xBBCCDD55 and r.hits0 == 1 and r.hits4 == 1 and r.seen0 == 0x11223344,
         string.format("v0 %08X, handlers %d and %d, saw %08X", v, r.hits0, r.hits4, r.seen0))

  -- LWC1
  v = run({0xC5000000, 0x44020000}) -- lwc1 f0, 0(t0); mfc1 v0, f0
  expect("LWC1", v == 0xAABBCCDD and r.hits0 == 1, string.format("v0 %08X, handler %d", v, r.hits0))

  -- SWL/SWR of 99887766 at D+1: each word as the store leaves it, and a change to the second one
  r.replace0, r.replace4 = nil, 0xDEADBEEF
  run({0xA9090001, 0xB9090004}) -- swl t1, 1(t0); swr t1, 4(t0)
  expect("SWL/SWR", r.hits0 == 1 and r.hits4 == 1 and r.seen0 == 0x11998877 and r.seen4 == 0x66667788 and
                    mem.u32(D) == 0x11998877 and mem.u32(D + 4) == 0xDEADBEEF,
         string.format("handlers %d and %d, saw %08X and %08X, memory %08X %08X", r.hits0, r.hits4, r.seen0, r.seen4,
                       mem.u32(D), mem.u32(D + 4)))

  -- SWC1, changed
  r.replace0, r.replace4 = 0x12345678, nil
  run({0x44890000, 0xE5000000}) -- mtc1 t1, f0; swc1 f0, 0(t0)
  expect("SWC1", r.hits0 == 1 and r.seen0 == 0x99887766 and mem.u32(D) == 0x12345678,
         string.format("handler %d, saw %08X, memory %08X", r.hits0, r.seen0, mem.u32(D)))

  t.check(#problems == 0, table.concat(problems, "; "))
end

-- Code changed with mem.set_code runs at once: GetPlayerStruct, which has run every frame, is changed as its first
-- instruction is about to run to return 7, then changed back, and the original runs again
local function patched_code()
  set_up(STATE_DK_TURN_1)
  local F = 0x80052A8C -- GetPlayerStruct(index)
  local original = {mem.u32(F), mem.u32(F + 4)}
  local function run(change)
    local r = {armed = true}
    test.on_exec(0x8004BA04, function() -- RenderSpaces
      if not r.armed then return end
      r.armed = false
      if change then
        t.once(F, function()
          mem.set_code(F, 0x03E00008)     -- jr ra
          mem.set_code(F + 4, 0x24020007) -- addiu v0, zero, 7
        end)
      end
      r.result = call_game(F, {2})
      mem.set_code(F, original[1])
      mem.set_code(F + 4, original[2])
      r.returned = true
    end)
    wait_until(function() return r.returned end, "the call to return", 60)
    return r.result
  end
  local changed = run(true)
  t.check(changed == 7, string.format("The changed GetPlayerStruct(2) returned %08X, not 7", changed))
  local restored = run(false)
  t.check(restored == 0x800F3310, string.format("The restored GetPlayerStruct(2) returned %08X, not P3's 800F3310",
                                                restored))
  t.note("The changed code returned ", changed, ", and the restored code ", string.format("%X", restored))
end

-- Makes STATE_DK_TURN_1_CUSTOM: STATE_DK_TURN_1_CUSTOM_D's board (made by the D plugin, whose state these scripts
-- can't read) with its custom spaces in these scripts' state, from its board's spaces compared with STATE_DK_TURN_1's
-- (Blue Spaces that are another type now are converted ones). Run it with custom_spaces on.
local function make_custom_spaces_state()
  t.check(config.custom_spaces, "custom_spaces is off")
  -- (the board's own spaces: a space the scripts' custom spaces leave to the game has its own type, the others were
  -- Blue Spaces)
  set_up(STATE_DK_TURN_1)
  wait(5)
  local count = data.spaceCount
  local original = {}
  for i = 0, count - 1 do
    original[i] = custom.get(i) == mp.CUSTOM_SPACE.DEFAULT and space_type(i) or SP.BLUE
  end
  set_up(STATE_DK_TURN_1_CUSTOM_D)
  t.check(data.spaceCount == count, "The two states have different boards")
  local s = custom_spaces_state()
  s.board = data.currentBoard
  s.spaces = {}
  for i = 0, count - 1 do
    local type = space_type(i)
    s.spaces[i + 1] = original[i] ~= SP.BLUE and mp.CUSTOM_SPACE.DEFAULT or type == SP.BLUE and mp.CUSTOM_SPACE.LOCKED
                      or type
  end
  wait(30)
  t.check(custom.get(14) == SP.CHANCE, "Space 14 isn't a converted ! Space")
  t.save_state(STATE_DK_TURN_1_CUSTOM)
  local converted = 0
  for _, c in ipairs(custom_spaces_state().spaces) do
    if c >= 0 and c ~= SP.BLUE then converted = converted + 1 end
  end
  t.note("Saved, with ", converted, " converted spaces")
end

-- custom_spaces turns the right number of blue spaces into each type, keeps them through save states, and leaves the
-- Star spaces alone
local function custom_spaces()
  set_up(STATE_DK_TURN_1)
  wait(30) -- A few frames of RenderSpaces
  local spaces = custom_spaces_state().spaces
  t.check(#spaces == data.spaceCount, string.format("spaces has %d entries for %d spaces", #spaces, data.spaceCount))
  local solid = 0
  for i = 0, data.spaceCount - 1 do
    if game.is_solid(space_type(i)) then solid = solid + 1 end
  end
  local ratios = space_ratios()
  t.check(#ratios > 0, "No custom space ratios set")
  for _, r in ipairs(ratios) do
    local on_board = 0
    for i = 0, data.spaceCount - 1 do
      if space_type(i) == r[1] then on_board = on_board + 1 end
    end
    local wanted = round(solid * math.min(r[2], 1.0))
    t.note(game.SPACE_NAMES[r[1]], ": ", on_board, " on the board, ratio ", r[2], " of ", solid, " solid spaces = ",
           wanted)
    t.check(on_board >= wanted, string.format("Only %d %s spaces, wanted at least %d", on_board,
                                              game.SPACE_NAMES[r[1]], wanted))
  end
  local before, saved = {}, {}
  for i = 0, data.spaceCount - 1 do
    local c = spaces[i + 1]
    if c >= SP.INVISIBLE and c <= SP.BOWSER and space_type(i) ~= SP.STAR then
      t.check(space_type(i) == c, string.format("Space %d is %s on the board but %s in the scripts' state", i,
                                                game.SPACE_NAMES[space_type(i)], game.SPACE_NAMES[c]))
    end
    before[i] = space_type(i)
    saved[i + 1] = c
  end
  t.screenshot("custom spaces")

  -- Through a save state
  t.save_state("TestStates/mp1-lua-tmp-custom-spaces.st")
  wait(120)
  t.load_state("TestStates/mp1-lua-tmp-custom-spaces.st")
  wait(30)
  local now = custom_spaces_state().spaces
  for i = 0, data.spaceCount - 1 do
    t.check(space_type(i) == before[i], "Spaces changed after loading a save state")
    t.check(now[i + 1] == saved[i + 1], "The custom spaces changed after loading a save state")
  end
end

-- Custom spaces from another board aren't used: STATE_DK_TURN_1_CUSTOM's are DK's, then spaces that are all ! Spaces,
-- for another board, are replaced. The board's ! Spaces (all converted ones; DK has none of its own) stay as they were.
local function stale_custom_spaces()
  set_up(STATE_DK_TURN_1_CUSTOM)
  wait(5)
  local board = data.currentBoard
  local function chance_spaces()
    local n = 0
    for i = 0, data.spaceCount - 1 do
      if space_type(i) == SP.CHANCE then n = n + 1 end
    end
    return n
  end
  local chance_before = chance_spaces()
  local s = custom_spaces_state()
  t.note("Board ", board, ", custom spaces for board ", s.board, ", space 14 ", s.spaces[15], ", ", chance_before,
         " ! Spaces")
  t.check(s.board == board, "The state's spaces aren't this board's")
  t.check(s.spaces[15] == SP.CHANCE, "Space 14 isn't a converted ! Space any more")
  -- DK has no ! Spaces of its own, so they're all the scripts' state's
  local marked = 0
  for _, c in ipairs(s.spaces) do
    if c == SP.CHANCE then marked = marked + 1 end
  end
  t.check(chance_before == marked, string.format("The board has %d ! Spaces, but the scripts' state marks %d",
                                                 chance_before, marked))

  for k = 1, #s.spaces do s.spaces[k] = SP.CHANCE end
  s.board = board == 0 and 1 or 0
  wait(5)
  s = custom_spaces_state()
  local stale = 0
  for _, c in ipairs(s.spaces) do
    if c == SP.CHANCE then stale = stale + 1 end
  end
  t.note("After another board's spaces: custom spaces for board ", s.board, ", ", stale, " marked ! Spaces, ",
         chance_spaces(), " ! Spaces")
  t.check(s.board == board, "The spaces aren't for this board")
  t.check(stale < #s.spaces / 2, "Another board's spaces were kept")
  t.check(chance_spaces() == chance_before, string.format("The board has %d ! Spaces, not %d", chance_spaces(),
                                                          chance_before))
end

-- Landing on a converted space counts as that type (the game's own counter for it goes up), and leads to the same kind
-- of event as the board's own spaces of the type
local function land_on_custom_spaces()
  set_up(STATE_DK_TURN_1)
  wait(30)
  local function custom_of(s) return custom.get(s) end
  local converted = 0
  for i = 0, data.spaceCount - 1 do
    local c = custom_of(i)
    if c >= SP.INVISIBLE and c ~= SP.BLUE then converted = converted + 1 end
  end
  t.check(converted > 0, "No converted spaces")

  local problems = {}
  for _, r in ipairs(space_ratios()) do
    local type = r[1]
    local type_name = game.SPACE_NAMES[type]
    -- A converted space, and one that was that type already (for comparison)
    local reachable = reachable_spaces(type)
    local conv, natural = {}, {}
    for _, s in ipairs(reachable) do
      if custom_of(s) == type and event_list(s) == 0 then conv[#conv + 1] = s end
      if custom_of(s) == mp.CUSTOM_SPACE.DEFAULT and event_list(s) == 0 then natural[#natural + 1] = s end
    end
    local results = {}
    for k, targets in ipairs({natural, conv}) do
      if #targets == 0 then
        t.note("No reachable ", k == 2 and "converted " or "natural ", type_name, " space without board events")
      end
      -- Moving a player doesn't always put them where intended (some spaces are reached through other chains): try
      -- a few spaces
      for n = 1, math.min(4, #targets) do
        results[k] = land(targets[n], type)
        t.note(k == 2 and "Converted " or "Natural ", type_name, " space ", targets[n], ": ",
               describe_landing(results[k]))
        if results[k].landed_on == targets[n] then break end
      end
    end
    local natural_r, conversion = results[1], results[2]
    if conversion then
      for _, res in ipairs({natural_r or false, conversion}) do
        if res and res.landed_on ~= res.space then
          problems[#problems + 1] = string.format("%s: the test sent a player to space %d but they landed on %d",
                                                  type_name, res.space, res.landed_on)
        end
      end
      if conversion.counter_change ~= 1 then
        problems[#problems + 1] = string.format("%s: landing on converted space %d changed the %s count by %d",
                                                type_name, conversion.space, type_name, conversion.counter_change)
      end
      if natural_r and natural_r.landed_on == natural_r.space and
         event_kinds(natural_r.scenes) ~= event_kinds(conversion.scenes) then
        problems[#problems + 1] = string.format("%s: a natural space led to %s, the converted one to %s", type_name,
          list(natural_r.scenes, scene_name), list(conversion.scenes, scene_name))
      end
      if conversion.landed_on == conversion.space and natural_r and natural_r.landed_on == natural_r.space and
         (natural_r.coin_change < 0) ~= (conversion.coin_change < 0) and type == SP.RED then
        problems[#problems + 1] = string.format("RED: a natural space changed coins by %d, the converted one by %d",
                                                natural_r.coin_change, conversion.coin_change)
      end
    end
  end
  for _, p in ipairs(problems) do t.note("PROBLEM ", p) end
  check_no_team_mismatches()
  t.check(#problems == 0, #problems .. " converted space types don't act like real ones")
end

-- Who should win each bonus star: the most (signed for the Game Star), shared on ties, nobody on a 4-way tie
local function signed(v) return v >= 0x80000000 and v - 0x100000000 or v end

local function bonus_winners(chosen, stat_of, won)
  for _, b in ipairs(chosen) do
    local values, best = {}, nil
    for i = 0, 3 do
      values[i + 1] = signed(stat_of(i, b))
      if best == nil or values[i + 1] > best then best = values[i + 1] end
    end
    local winners = {}
    for i = 0, 3 do
      if values[i + 1] == best then winners[#winners + 1] = i end
    end
    t.note(game.BONUS_KEYS[b], ": ", list(values), " -> ",
           #winners == 4 and "nobody" or list(winners, function(w) return "P" .. (w + 1) end))
    if #winners < 4 then
      for _, w in ipairs(winners) do won[w + 1] = won[w + 1] + 1 end
    end
  end
end

-- The bonus stars random_bonus picked (see mp_random_bonus)
local function picked_bonus()
  local b = t.state().mp_random_bonus
  return b and b.bonus or {}
end

-- random_bonus: the three bonus stars go to the players with the most of each picked stat, with the scripts'
-- messages (each naming its star), at the end of the game
local function bonus_stars()
  set_up(STATE_DK_TURN_1, 20, 20) -- The final turn

  -- Hooks recording the bonus star messages as they're loaded (after the scripts' own)
  local r = {message_id = 0, messages = {}}
  test.on_exec(0x8005B7E8, function() r.message_id = gpr.a0 & 0xFFFF end)
  test.on_exec(0x8005B824, function()
    if not game.is_bonus_scene() then return end
    local text = mem.string(gpr.s0, 512)
    local stop = text:find("\xFF", 1, true)
    r.messages[r.message_id] = stop and text:sub(1, stop - 1) or text
  end)

  -- Stats and stars when the bonus scene starts (when the scripts pick the bonus stars)
  wait_until(game.is_bonus_scene, "the bonus stars", 60 * 60 * 10)
  local stats, stars_before = {}, {}
  for i = 0, 3 do
    stars_before[i + 1] = players[i].stars
    stats[i] = {}
    for b = 0, 8 do stats[i][b] = game.bonus_stat(i, b) end
  end
  local chosen = {}
  for k, b in ipairs(picked_bonus()) do chosen[k] = b end
  t.note("Bonus scene ", scene_name(data.currentScene), ", bonus stars ", list(chosen, function(b) return game.BONUS_KEYS[b] end),
         "; ", describe())
  t.check(#chosen >= 3, "The scripts didn't pick 3 bonus stars")

  local shot = {}
  while game.is_bonus_scene() do
    local first
    for id = 264, 278 do
      if r.messages[id] and not shot[id] then first = id; break end
    end
    if first then
      shot[first] = true
      wait(150) -- The text is drawn a letter at a time
      t.screenshot("bonus star message " .. first)
    end
    wait(1)
  end
  t.note("After the bonus scene: ", describe())

  -- Each bonus star message names its star
  local names, replaced, problems = {}, 0, {}
  for b = 0, 8 do
    local name = config["bonus_" .. game.BONUS_KEYS[b]:lower()]
    names[b] = mp.format_text((name or "") .. " Star"):gsub(" ", "\x10")
  end
  for id = 264, 278 do
    local text = r.messages[id]
    if text then
      t.note("Message ", id, ": ", mp.unformat_text(text))
      local b = chosen[(id - 264) // 5 + 1]
      if text:find(names[b], 1, true) then
        replaced = replaced + 1
      else
        problems[#problems + 1] = "message " .. id .. " doesn't name the " .. game.BONUS_KEYS[b] .. " star"
      end
    end
  end

  local expected = {0, 0, 0, 0}
  local top3 = {chosen[1], chosen[2], chosen[3]}
  bonus_winners(top3, function(i, b) return stats[i][b] end, expected)
  for i = 0, 3 do
    t.note("P", i + 1, " got ", players[i].stars - stars_before[i + 1], " bonus stars, expected ", expected[i + 1],
           " (before team syncing)")
  end
  t.check(replaced >= 3, "Only " .. replaced .. " bonus star messages were replaced")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- Makes STATE_DK_BEFORE_BONUS: plays the final turn from STATE_DK_TURN_1 and saves when the final mini-game's results
-- start (with custom_spaces off, so the state has no custom spaces)
local function make_bonus_state()
  t.check(not config.custom_spaces, "custom_spaces is on")
  set_up(STATE_DK_TURN_1, 20, 20)
  for i = 0, 3 do players[i].stars = ({2, 1, 1, 2})[i + 1] end -- Someone has a Star: FINISH_BOARD
  wait_for_turn(3, "P4's turn, before the round's mini-game") -- Not a 1P game from a Mini-Game Space
  wait_until(function() return data.currentScene == SCENE.MINI_GAME_RESULTS end, "the final mini-game's results",
             60 * 60 * 10)
  t.save_state(STATE_DK_BEFORE_BONUS)
  t.note("Saved: ", describe())
end

-- random_bonus edge cases: on the final turn, with stars to start with, sets every player's stats as the bonus scene
-- starts (so the bonus stars are decided on them), then follows the stars to the final results. Each team should gain
-- the bonus stars its players won (a tie between teammates counting for both), and teammates should match. Run it with
-- the bonuses the stats are set up for (the D tests' mp1-config-bonus-a.json, -b.json). The bingo page's player
-- panels should get the stars with the bonus stars.
local function bonus_star_cases()
  set_up(STATE_DK_BEFORE_BONUS)
  local r = {sent = {-1, -1, -1, -1}}
  -- (the stars player_info sends in the final results, after it)
  test.on_exec(0x800FB158, function()
    if data.currentScene ~= SCENE.FINAL_RESULTS then return end
    local messages = sent().players
    for i = 1, 4 do
      local m = messages[i]
      r.sent[i] = m and m.stars or -1
    end
  end)

  wait_until(game.is_bonus_scene, "the bonus stars", 60 * 60 * 3)
  local stars_before = {}
  for i = 0, 3 do
    stars_before[i + 1] = players[i].stars
    local p = players[i]
    p.miniGameCoins = ({-5, -5, -12, -30})[i + 1] -- A tie on a negative Game Star total, across teams
    p.blueSpaces = ({3, 9, 9, 3})[i + 1]          -- A tie between teammates (P2 and P3)
    p.happeningSpaces = 2                         -- A 4-way tie: nobody
    p.maxCoins = ({40, 25, 25, 40})[i + 1]        -- A tie between teammates (P1 and P4)
    p.mushroomSpaces = ({0, 2, 2, 2})[i + 1]      -- A 3-way tie
    p.redSpaces = ({1, 5, 0, 0})[i + 1]           -- One winner (P2)
  end
  -- Without random_bonus, the game's own: the Game, Coin and Happening Stars
  local chosen = {B.MINI_GAME, B.COIN, B.HAPPENING}
  if config.random_bonus then
    local b = picked_bonus()
    chosen = {b[1], b[2], b[3]}
  end
  t.note("Bonus scene ", scene_name(data.currentScene), ", bonus stars ",
         list(chosen, function(b) return game.BONUS_KEYS[b] end), "; ", describe())
  t.check(#chosen == 3, "The scripts didn't pick 3 bonus stars")
  local won = {0, 0, 0, 0}
  bonus_winners(chosen, game.bonus_stat, won)

  -- The game adds the bonus stars to the players' stars during the final results (and takes them back off when it
  -- goes back to the title screen)
  local scene = data.currentScene
  wait_until(function()
    if data.currentScene ~= scene then
      scene = data.currentScene
      t.note("Scene ", scene_name(scene), ": bonus stars ", list({data.bonusStars[0], data.bonusStars[1],
                                                                  data.bonusStars[2], data.bonusStars[3]}))
    end
    return data.currentScene == SCENE.FINAL_RESULTS
  end, "the final results", 60 * 60 * 3)
  local at_results = {}
  for i = 0, 3 do at_results[i + 1] = players[i].stars end
  t.check(list(at_results) == list(stars_before), "Stars changed before the final results: " .. list(stars_before) ..
          " -> " .. list(at_results))
  wait_until(function()
    for i = 0, 3 do
      if players[i].stars ~= at_results[i + 1] then return true end
    end
    return data.currentScene ~= SCENE.FINAL_RESULTS
  end, "the bonus stars to be added", 60 * 60)
  wait(30) -- In case they're added one player at a time
  t.screenshot("final results")
  local with_bonus = {}
  for i = 0, 3 do with_bonus[i + 1] = players[i].stars end
  wait_until(function() return data.currentScene ~= SCENE.FINAL_RESULTS end, "the end of the final results",
             60 * 60 * 2)
  t.note("After the final results: stars ", list({players[0].stars, players[1].stars, players[2].stars,
                                                  players[3].stars}))

  local problems = {}
  t.note("Stars sent to the bingo page in the final results: ", list(r.sent))
  if config.player_info and list(r.sent) ~= list(with_bonus) then
    problems[#problems + 1] = "the bingo page got stars " .. list(r.sent) .. ", not " .. list(with_bonus)
  end
  for i = 0, 3 do
    local expected = stars_before[i + 1]
    if config.team_scores then
      for _, q in ipairs(mp.team_members(i)) do expected = expected + won[q + 1] end
    else
      expected = expected + won[i + 1]
    end
    local got = with_bonus[i + 1]
    t.note(string.format("P%d: %d -> %d stars, expected %d (own wins %d)", i + 1, stars_before[i + 1], got, expected,
                         won[i + 1]))
    if got ~= expected then problems[#problems + 1] = string.format("P%d has %d stars, expected %d", i + 1, got, expected) end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- team_scores in Chance Time: P1 lands on a converted ! Space, and Chance Time's players are made P1 and a teammate
-- (N64TEST_ARG "teammates", the default: nothing should change) or an opponent ("opponents": teammates' scores should
-- still match)
local function chance_time_teams()
  set_up(STATE_DK_TURN_1_CUSTOM)
  set_scores({30, 5, 5, 30}, {2, 1, 1, 2})
  local opponents = t.arg() == "opponents"
  V().forced_chance_players = opponents and {0, 1} or {0, 3}
  local before = scores()
  local r = land(14, SP.CHANCE)
  V().forced_chance_players = {-1, -1}
  t.note("Landed: ", describe_landing(r), "; outcome ", data.chanceOutcome, "; scores ", scores_text(before), " -> ",
         scores_text(scores()))
  t.check(contains(r.scenes, SCENE.CHANCE_TIME), "No Chance Time: " .. list(r.scenes, scene_name))
  local problems = team_problems()
  if not opponents and not same_scores(scores(), before) then
    problems[#problems + 1] = "scores changed in a Chance Time between teammates: " .. scores_text(before) .. " -> " ..
                              scores_text(scores())
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- The Bowser Space event that sets everyone's coins to the average, with team_scores: P1 lands on Bowser Space 16 with
-- the event forced. The average of 40, 10, 10, 40 is 25.
local function bowser_average()
  set_up(STATE_DK_TURN_1_CUSTOM)
  set_scores({40, 10, 10, 40}, {0, 0, 0, 0})
  V().forced_bowser_event = 2
  local r = land(16, SP.BOWSER)
  V().forced_bowser_event = -1
  t.note("Landed: ", describe_landing(r), "; scores ", scores_text(scores()))
  t.check(contains(r.scenes, SCENE.BOWSER), "No Bowser event: " .. list(r.scenes, scene_name))
  local problems = team_problems()
  for i = 0, 3 do
    if players[i].coins ~= 25 then problems[#problems + 1] = string.format("P%d has %d coins, not 25", i + 1, players[i].coins) end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- Boo with team_scores, for a CPU: P1 passes DK's Boo (space 10; Boo runs on the board, not in a scene of its own).
-- First only P1's teammate has coins and stars, so Boo can't steal anything (nobody loses any); then opponents have
-- them too, so Boo steals from them, and teammates' scores should still match.
local function boo_teams()
  local problems = {}
  for _, opponents_have_some in ipairs({false, true}) do
    set_up(STATE_DK_TURN_1_CUSTOM)
    local o = opponents_have_some and 20 or 0
    local os = opponents_have_some and 1 or 0
    set_scores({30, o, o, 30}, {1, os, os, 1})
    local before = scores()
    local r = land(10, SP.INVISIBLE)
    t.note(opponents_have_some and "Opponents have coins: " or "Only P1's teammate has coins: ", describe_landing(r),
           "; scores ", scores_text(before), " -> ", scores_text(scores()))
    for _, p in ipairs(team_problems()) do problems[#problems + 1] = p end
    local after = scores()
    local lost = {}
    for i = 1, 4 do
      if after[i][1] < before[i][1] or after[i][2] < before[i][2] then lost[#lost + 1] = i - 1 end
    end
    if not opponents_have_some and #lost > 0 then
      problems[#problems + 1] = "Boo stole from P1's teammate: " .. scores_text(before) .. " -> " .. scores_text(after)
    end
    if opponents_have_some then
      for _, i in ipairs(lost) do
        if i ~= 1 and i ~= 2 then
          problems[#problems + 1] = "Boo stole from the wrong team: " .. scores_text(before) .. " -> " ..
                                    scores_text(after)
        end
      end
      if #lost == 0 then problems[#problems + 1] = "Boo didn't steal from the opponents" end
    end
  end
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- team_control: a human's teammate on a later controller is played with the human's controller. P1 Yoshi is made
-- human on controller 1 at the start of his turn (rolling with A, onto a Blue Space); when P4 Peach's turn comes
-- (she's his teammate), she should not be a CPU, should wait for her roll, and A on controller 1 should hit it.
local function team_control()
  local v = V()
  set_up(STATE_DK_TURN_1_CUSTOM)
  local yoshi, peach = players[0], players[3]
  yoshi.flags = yoshi.flags & ~1
  yoshi.controller = 0
  t.note("Controllers: ", list({players[0].controller + 1, players[1].controller + 1, players[2].controller + 1,
                                players[3].controller + 1}), "; ", describe())
  t.check(peach.controller > 0, "Peach is on controller 1 already")

  -- One step onto a Blue Space (no junction to choose at): his roll may already be set (the CPU hits the block
  -- quickly), or not yet, when A hits it
  local target = reachable_spaces(SP.BLUE)[1]
  move_before(0, target)
  if steps_left() > 0 then
    set_steps_left(1)
  else
    v.forced_roll = 0
    v.forcing = true
    wait(60)
    t.press(0, PAD.A, 10)
    local ok, e = pcall(wait_until, function() return v.forced_roll ~= 0 end, "Yoshi's roll", 300)
    v.forcing = false
    if not ok then error(e, 0) end
  end
  -- With a human in the game, some messages in other scenes (like Chance Time's) wait for A: press it now and then
  -- there, but not on the board (where it could pick something in a CPU's turn) until Peach's turn
  wait_until(function()
    local f = test.frame()
    if t.arg() == "shots" and f % 300 == 0 then
      t.screenshot(string.format("P%d's turn, %s", data.currentPlayerIndex + 1, scene_name(data.currentScene)))
    end
    local peachs_turn = game.is_board_scene() and data.currentPlayerIndex == 3
    if game.is_board_scene() then t.release(0)
    elseif f % 90 == 0 then t.hold(0, PAD.A)
    elseif f % 90 == 5 then t.hold(0, 0) end
    return peachs_turn
  end, "Peach's turn", 60 * 60 * 10)
  t.release(0)

  wait(300)
  t.check(not mp.is_cpu(3), "Peach is a CPU")
  t.check(steps_left() == 0, "Peach rolled (" .. steps_left() .. ") without anyone pressing A")
  t.screenshot("Peach waiting for controller 1")
  local start = test.frame()
  wait_until(function()
    local f = test.frame() - start
    if f % 60 == 0 then t.hold(0, PAD.A) elseif f % 60 == 5 then t.hold(0, 0) end
    return steps_left() > 0
  end, "Peach's roll, pressing A on controller 1", 60 * 15)
  t.release(0)
  t.note("Peach rolled ", steps_left(), " with controller 1")
end

-- map_scroll_speed: P1 (made human) opens the map with B at the dice block; the game's scroll speed (0x800D672C, 4
-- normally) should be 4 times the multiplier. Screenshots before and after holding the stick up for 20 frames show how
-- far it scrolls.
local function map_scroll_speed()
  set_up(STATE_DK_TURN_1_CUSTOM)
  local yoshi = players[0]
  yoshi.flags = yoshi.flags & ~1
  yoshi.controller = 0
  -- B opens the map at the dice block or at a junction (whichever comes first): press it until the map sets its
  -- scroll speed
  local function speed() return mem.f32(0x800D672C) end
  local before = speed()
  local start = test.frame()
  wait_until(function()
    local f = test.frame() - start
    if f % 30 == 0 then t.hold(0, PAD.B) elseif f % 30 == 5 then t.hold(0, 0) end
    return speed() ~= before
  end, "the map to open", 60 * 30)
  t.release(0)
  wait(60)
  t.screenshot("map opened")
  t.hold(0, 0, 0, 80)
  wait(20)
  t.release(0)
  wait(5)
  t.screenshot("after 20 frames of scrolling up")
  local multiplier = config.map_scroll_speed and config.map_scroll_speed_multiplier or 1
  local expected = 4 * multiplier
  t.note("Map scroll speed ", speed(), " (", before, " before the map), expected ", expected)
  t.check(math.abs(speed() - expected) < 0.001, "The map scroll speed is " .. speed() .. ", not " .. expected)
end

-- prevent_repeat_mini_games, blocked_mini_games, team_mini_games: plays (all CPU) until there have been N64TEST_ARG
-- roulettes (8 by default), and checks each: the game played is the one it stopped on, which isn't blocked, and in a 2
-- vs 2 teammates are on the same side. Then that no type repeats a mini-game within a cycle of its allowed ones. With
-- split, every team's panels are split, so every round's mini-game should be teams against teams.
local function mini_game_roulette(split)
  local v = V()
  set_up(STATE_DK_TURN_1)
  v.split_teams = split
  local count = tonumber(t.arg()) or 8
  local first = #v.roulette_picks
  local problems = {}
  local blocked = {}
  if config.prevent_repeat_mini_games then
    for _, name in ipairs(config.blocked_mini_games) do blocked[game.MINI_GAME_NAMED[name]] = true end
  end
  local TYPE = game.MINI_GAME_TYPE

  for n = 1, count do
    wait_until(function() return #v.roulette_picks >= first + n end, "roulette " .. n, 60 * 60 * 10)
    local pick = v.roulette_picks[first + n]

    local scenes = {}
    local scene = data.currentScene
    wait_until(function() return not game.is_board_scene() end, "the mini-game to start", 60 * 60)
    wait_until(function()
      if data.currentScene ~= scene then
        scene = data.currentScene
        if not game.is_board_scene(scene) and scene ~= 53 then scenes[#scenes + 1] = scene end
      end
      return game.is_board_scene()
    end, "the board after the mini-game", 60 * 60 * 10)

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
    if split and pick.type ~= TYPE.TWO_V_TWO and pick.type ~= TYPE.ONE_PLAYER then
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
      for start = 1, #chosen, allowed do
        local seen, repeated = {}, false
        for k = start, math.min(#chosen, start + allowed - 1) do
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

-- Finds the board's event spaces, then lands a player on each one (or passes it, if it's invisible) and records the
-- scenes that follow, to find the spaces the other tests use (Boo, Bowser's visits, etc.). A diagnostic.
local function map_event_spaces()
  set_up(STATE_DK_TURN_1)
  local spaces = {}
  for i = 0, data.spaceCount - 1 do
    if event_list(i) ~= 0 then spaces[#spaces + 1] = i end
  end
  for _, s in ipairs(spaces) do
    local at = {}
    for c = 0, chain_count() - 1 do
      for k = 0, chain_length(c) - 1 do
        if chain_space(c, k) == s then at[#at + 1] = c .. "/" .. k end
      end
    end
    t.note("Event space ", s, " (", game.SPACE_NAMES[space_type(s)], ") at ", table.concat(at, " "), ": ",
           describe_events(s))
  end
  if t.arg() ~= "" then -- Only these spaces
    spaces = {}
    for n in string.gmatch(t.arg(), "[^,]+") do spaces[#spaces + 1] = tonumber(n) end
  end
  for _, s in ipairs(spaces) do
    wait_until(function() return game.is_board_scene() and chain_count() > 0 end, "the board", 60 * 60 * 5)
    local _, k = find_reachable(s)
    local name = game.SPACE_NAMES[space_type(s)]
    if k < 1 then
      t.note("Space ", s, " is first in its chain; skipping")
    else
      local i = data.currentPlayerIndex
      wait_for_turn(i)
      force_landing(i, s)
      local scenes = {data.currentScene}
      local start = test.frame()
      while test.frame() - start < 60 * 40 and (data.currentPlayerIndex == i or not game.is_board_scene()) do
        if data.currentScene ~= scenes[#scenes] then scenes[#scenes + 1] = data.currentScene end
        wait(1)
      end
      t.note("Space ", s, " (", name, "): scenes ", list(scenes, scene_name), "; P", i + 1,
             " now on space ", space_of(i), "; ", describe())
      wait_until(function() return game.is_board_scene() and data.currentPlayerIndex ~= i end, "the next turn",
                 60 * 60 * 5)
    end
  end
end

-- Lands on every reachable converted space of a type (N64TEST_ARG, e.g. CHANCE) without board events, to see whether
-- each one acts like that type. A diagnostic.
local function land_on_each_converted()
  local type = SP[t.arg()] or SP.CHANCE
  set_up(STATE_DK_TURN_1)
  wait(30)
  local targets = {}
  for _, s in ipairs(reachable_spaces(type)) do
    if custom.get(s) == type and event_list(s) == 0 then targets[#targets + 1] = s end
  end
  t.note(#targets, " reachable converted ", game.SPACE_NAMES[type], " spaces: ", list(targets))
  for _, s in ipairs(targets) do
    t.note("Converted ", game.SPACE_NAMES[type], " space ", s, ": ", describe_landing(land(s, type)))
  end
  check_no_team_mismatches()
end

-- --- Tests of features the D tests didn't cover ---

-- block_weights: every roll's block is one with a weight above 0 (with one such block, always that one). Records the
-- block of each roll for 4 rolls (as the scripts set it, at 0x80040828), with a screenshot of the first.
local function block_weights()
  set_up(STATE_DK_TURN_1)
  local weights = {}
  for _, b in ipairs({{"plus", 0}, {"minus", 1}, {"speed", 2}, {"slow", 3}, {"warp", 4}, {"normal", 0xFF}}) do
    weights[b[2]] = config.block_weights and (config["block_weight_" .. b[1]] or 0) or nil
  end
  local rolls = {}
  test.on_exec(0x80040828, function() rolls[#rolls + 1] = gpr.v0 end)
  -- (after the hook: the scripts' own run first)
  wait_until(function() return #rolls >= 1 end, "a roll", 60 * 60 * 3)
  for k = 1, 4 do
    wait(60)
    t.screenshot("the first roll's block, " .. (k * 60) .. " frames after")
  end
  wait_until(function() return #rolls >= 4 end, "4 rolls", 60 * 60 * 10)
  t.note("Blocks: ", list(rolls, function(b) return string.format("%X", b) end))
  if not config.block_weights then return end
  local positive = {}
  for b, w in pairs(weights) do
    if w > 0 then positive[#positive + 1] = b end
  end
  for _, b in ipairs(rolls) do
    t.check(weights[b] ~= nil and weights[b] > 0, string.format("A roll used block %X, whose weight is 0", b))
    if #positive == 1 then t.check(b == positive[1], "A roll didn't use the only block with a weight") end
  end
end

-- configured_characters: the game reads each configured player's character as the configured one, with a signed or
-- unsigned byte load (and the others' as they are), and its writes of it keep it: code the test writes loads P1's and
-- P2's characters (LB, LBU), then stores WARIO in P1's (SB). STATE_DK_TURN_1's memory has its own characters (P1
-- Yoshi, P2 Mario: the state was made without the feature). The board's models and portraits were made before the
-- state was saved, so the screenshot shows those.
local function configured_characters()
  set_up(STATE_DK_TURN_1)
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
  local LUI_T0, ORI_P1, ORI_P2 = 0x3C08800F, 0x350832B4, 0x350832E4 -- t0 = P1's (P2's) character
  local problems = {}
  for _, c in ipairs({{"LB", 0x81020000}, {"LBU", 0x91020000}}) do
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
  run({LUI_T0, ORI_P1, 0x24090004, 0xA1090000, JR_RA, NOP}) -- t1 = WARIO; sb t1, 0(t0)
  local after = players[0].character
  local want = configured[0] ~= -1 and configured[0] or mp.CHARACTER.WARIO
  t.note("P1's character in memory after the game stored WARIO: ", character_name(after))
  if after ~= want then
    problems[#problems + 1] = "P1's character is " .. character_name(after) .. " after the store, not " ..
                              character_name(want)
  end
  t.screenshot("characters on the board")
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- chance_time_fix: with every player the same character (configured_characters, all Mario), Chance Time still picks
-- two different players. P1 lands on the converted ! Space 14 (custom_spaces' state).
local function chance_time_fix()
  set_up(STATE_DK_TURN_1_CUSTOM)
  local r = {}
  -- (after the scripts' hooks: the players picked)
  test.on_exec(0x800FC830, function()
    if data.currentScene == SCENE.CHANCE_TIME then
      r.first = gpr.a0
      r.characters = {data.chancePlayer1, data.chancePlayer2}
    end
  end)
  test.on_exec(0x800FE1A0, function()
    if data.currentScene == SCENE.CHANCE_TIME then r.second = gpr.a0 end
  end)
  local landing = land(14, SP.CHANCE)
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
-- (with it off, all should). (Loading a state without the scripts' state starts their random numbers over from the
-- same seed, so loading the same state twice gives the same ones: the D test's comparison of two loads doesn't work
-- here.)
local function randomize_state()
  local r = {values = {}, games = 0}
  set_up(STATE_DK_TURN_1)
  test.on_write(addr_of(data, "randomState"), "u32", function(v)
    if #r.values >= 40 then return end
    local old = mem.u32(addr_of(data, "randomState")) -- (memory still has the old value)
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

-- save_state_before_each_player_turn and the bingo turn and player messages: P1's turn (a Blue Space, +3 coins), then
-- P2's. The turn message has each turn as it starts; P1's coins go out as they change. (The save states, slot 1 and 2,
-- are checked by the runner from the copy's save folder: the scripts can't see files.)
local function turns()
  set_up(STATE_DK_TURN_1)
  wait(5)
  local turn = sent().last.turn
  t.check(turn ~= nil and turn.currentTurn == 1 and turn.totalTurns == data.totalTurns,
          "The turn message isn't turn 1: " .. (turn and tostring(turn.currentTurn) or "none"))
  local target = reachable_spaces(SP.BLUE)[1]
  local r = land(target, SP.BLUE)
  t.note("Landed: ", describe_landing(r))
  wait_for_turn(1)
  wait(5)
  turn = sent().last.turn
  t.note("Turn message: ", turn.currentTurn, "/", turn.totalTurns, "; ", sent().count, " messages")
  t.check(turn.currentTurn == 1.25, "The turn message isn't P2's turn 1: " .. tostring(turn.currentTurn))
  if config.player_info then
    local p1 = sent().players[1]
    t.check(p1 ~= nil and p1.coins == players[0].coins and p1.chr == "YOSHI",
            "The bingo page didn't get P1's coins: " .. (p1 and p1.coins or "none") .. ", not " .. players[0].coins)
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
  set_up(STATE_DK_TURN_1)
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
  unchanged(correction({items = {"MUSHROOM"}}), "An item (Mario Party 1 has none)")
  unchanged(correction({coins = "lots"}), "Coins as text")
  unchanged("{\"type\": \"player-override\", \"player\": 1,", "Text that isn't JSON")
  unchanged({player = 1, coins = 77}, "A message without a type")

  -- A correction
  clear_sent()
  local target = 1
  local old = {}
  for i = 0, 3 do old[i] = {players[i].coins, players[i].stars} end
  local new_items = {}
  from_site({type = "player-override", player = target + 1, chr = "WARIO", coins = 55, stars = 3,
             items = new_items})
  t.note("After the correction: ", scores_and_characters(), "; items ", "none")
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
  local s = sent()
  for i = 1, 4 do expect(s.players[i] ~= nil, "No player message for P" .. i) end
  local m = s.players[target + 1]
  if m then
    t.note("Its player message: ", json.encode(m))
    expect(m.chr == "WARIO" and m.coins == 55 and m.stars == 3, "The player message isn't the correction's")
  end
  -- The game goes on with the corrected player
  wait(120)
  t.screenshot("after the correction")
  wait(240)
  expect(game.is_board_scene(), "Not on the board after the correction: " .. scene_name(data.currentScene))
  t.check(#problems == 0, table.concat(problems, "; "))
end

-- rank_players_by_bingo_score: the game places the players (at the end of the game) by their cards' bingos, then
-- squares, then stars, then coins. With cards that put Mario (P2) first, Luigi (P3)
-- second, Yoshi (P1) third and Peach (P4, without a card) last, every placement (the game's function, for one
-- player: the players ahead of them) should be by that score.
local function bingo_ranking()
  t.check(config.rank_players_by_bingo_score, "Run this with rank_players_by_bingo_score on")
  set_up(STATE_DK_BEFORE_BONUS)
  -- Each character's card: bingos and squares
  local cards = {[mp.CHARACTER.MARIO] = {2, 4}, [mp.CHARACTER.LUIGI] = {1, 9}, [mp.CHARACTER.YOSHI] = {1, 3}}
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
  test.on_exec(0x8004FF60, function()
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
  wait_until(function() return data.currentScene == SCENE.FINAL_RESULTS end, "the final results", 60 * 60 * 5)
  for k = 1, 6 do -- (screenshots as the results go on)
    wait(300)
    if data.currentScene ~= SCENE.FINAL_RESULTS then break end
    t.screenshot("final results " .. k)
  end
  wait_until(function() return data.currentScene ~= SCENE.FINAL_RESULTS end, "the end of the final results",
             60 * 60 * 3)
  for k = 1, 4 do -- (and after them)
    wait(300)
    t.screenshot(scene_name(data.currentScene) .. " " .. k)
  end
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

-- --- ROM hacks (custom boards): the features that hook code check it's the US version's ---

-- These run on a test ROM made from the US one: the same header name (MarioParty), another header CRC and MD5, and
-- two instructions written another way (the same instructions, so the game runs as before): at 0x8004082C in the main
-- code (where block_weights hooks: bnez s0 -> bne zero, s0) and at 0x800F8910 in the Boo scene's overlay (where
-- team_scores hooks: bnez v0 -> bne zero, v0), with the header's CRC recomputed so it boots. Its states are
-- STATE_DK_TURN_1's and STATE_DK_TURN_1_CUSTOM's with the hack's MD5 (the emulator loads a state only on the ROM it
-- was made with), so their memory has the US main code. See MP_PORT_STATUS_mario_party_1.md for how they're made.
-- Run hack_rom_boot first (before a state loads).
local US_MD5 = "8BC2712139FBF0C56C8EA835802C52DC"
local STATE_HACK_DK_TURN_1 = "TestStates/mp1-lua-hack-dk-turn1.st"
local STATE_HACK_DK_TURN_1_CUSTOM = "TestStates/mp1-lua-hack-dk-turn1-custom.st"

local function unknown_code() return t.state().mario_party.unknown_code end
local function warned_list()
  local list = {}
  for feature in pairs(unknown_code()) do list[#list + 1] = feature end
  table.sort(list)
  return list
end

-- As the hack boots: block_weights' code isn't the US version's, the others' main code is (custom_spaces,
-- prevent_repeat_mini_games, random_bonus, map_scroll_speed, team_mini_games warn as the game boots when it isn't)
local function hack_rom_boot()
  t.check(rom.md5:upper() ~= US_MD5, "This is the US ROM, not the test ROM hack")
  wait(60)
  t.note("ROM ", rom.name, " ", rom.md5, "; the word at 8004082C: ", string.format("%08X", mem.u32(0x8004082C)),
         "; warned: ", list(warned_list()))
  t.check(mem.u32(0x8004082C) == 0x1410000E, "The main code isn't the test ROM's")
  t.check(unknown_code().block_weights == true, "No warning for block_weights")
  for _, f in ipairs({"prevent_repeat_mini_games", "custom_spaces", "random_bonus", "map_scroll_speed",
                      "team_mini_games", "team_scores", "chance_time_fix", "player_info"}) do
    t.check(not unknown_code()[f], f .. " was warned about")
  end
end

-- On the board (the state's memory has the US main code: the hack's word is written over it): block_weights leaves the game's block (every block's weight but the Plus Block's is 0, so the scripts' would
-- always be the Plus Block, 0), with a warning, and custom_spaces still converts spaces
local function hack_rom_block_weights()
  set_up(STATE_HACK_DK_TURN_1)
  local r = {done = false, armed = true}
  test.on_exec(0x8004BA04, function()
    if not r.armed then return end
    r.armed = false
    mem.set_code(0x8004082C, 0x1410000E)
    r.done = true
  end)
  wait_until(function() return r.done end, "the code change", 60)
  local rolls = {}
  test.on_exec(0x80040828, function() rolls[#rolls + 1] = gpr.v0 end) -- (after the scripts' hook)
  wait_until(function() return #rolls >= 3 end, "3 rolls", 60 * 60 * 10)
  local converted = 0
  for _, c in ipairs(custom_spaces_state().spaces) do
    if c >= 0 and c ~= SP.BLUE then converted = converted + 1 end
  end
  t.note("Blocks: ", list(rolls, function(b) return string.format("%X", b) end), "; warned: ", list(warned_list()),
         "; ", converted, " converted spaces")
  t.check(unknown_code().block_weights == true, "No warning for block_weights")
  for _, b in ipairs(rolls) do t.check(b ~= 0, "A roll used the Plus Block: block_weights changed it") end
  t.check(converted > 0, "custom_spaces converted no spaces")
  t.check(not unknown_code().custom_spaces, "custom_spaces was warned about")
end

-- The Boo scene's overlay comes from the ROM (a state doesn't have it): team_scores' Boo hooks warn and do nothing
-- there, while its hooks on the game's data keep teammates' scores the same. P1 passes Boo (space 10) with the
-- opponents holding coins, as in boo_teams.
local function hack_rom_boo()
  set_up(STATE_HACK_DK_TURN_1_CUSTOM)
  set_scores({30, 20, 20, 30}, {1, 1, 1, 1})
  local before = scores()
  local r = land(10, SP.INVISIBLE)
  t.note("Landed: ", describe_landing(r), "; scores ", scores_text(before), " -> ", scores_text(scores()), "; warned: ",
         list(warned_list()))
  t.check(mem.u32(0x800F8910) == 0x14020005 or unknown_code().team_scores == true,
          "The Boo overlay wasn't the test ROM's")
  t.check(unknown_code().team_scores == true, "No warning for team_scores")
  local problems = team_problems()
  t.check(#problems == 0, table.concat(problems, "; "))
  check_no_team_mismatches()
end

M.tests = {
  -- (on the test ROM hack; hack_rom_boot first, before a state loads)
  test_("hack_rom_boot", 60 * 60, hack_rom_boot),
  test_("hack_rom_block_weights", 60 * 60 * 10, hack_rom_block_weights),
  test_("hack_rom_boo", 60 * 60 * 10, hack_rom_boo),
  test_("smoke", 60 * 60, smoke),
  test_("mario_party_unit", 60, mario_party_unit),
  test_("jal_from_exec", 60 * 60, jal_from_exec),
  test_("jump_timing", 60 * 60, jump_timing),
  test_("exec_events_paired", 60 * 60, exec_events_paired),
  test_("patched_code", 60 * 60, patched_code),
  test_("delay_slot_jump", 60 * 60, delay_slot_jump),
  test_("new_hook_types", 60 * 60, new_hook_types),
  test_("make_custom_spaces_state", 60 * 60, make_custom_spaces_state),
  test_("custom_spaces", 60 * 60 * 5, custom_spaces),
  test_("stale_custom_spaces", 60 * 60, stale_custom_spaces),
  test_("land_on_custom_spaces", 60 * 60 * 20, land_on_custom_spaces),
  test_("bonus_stars", 60 * 60 * 20, bonus_stars),
  test_("make_bonus_state", 60 * 60 * 20, make_bonus_state),
  test_("bonus_star_cases", 60 * 60 * 20, bonus_star_cases),
  test_("chance_time_teams", 60 * 60 * 10, chance_time_teams),
  test_("bowser_average", 60 * 60 * 10, bowser_average),
  test_("boo_teams", 60 * 60 * 10, boo_teams),
  test_("team_control", 60 * 60 * 10, team_control),
  test_("map_scroll_speed", 60 * 60 * 5, map_scroll_speed),
  test_("mini_game_roulette", 60 * 60 * 60, function() mini_game_roulette(false) end),
  test_("team_mini_games", 60 * 60 * 60, function() mini_game_roulette(true) end),
  test_("block_weights", 60 * 60 * 15, block_weights),
  test_("configured_characters", 60 * 60, configured_characters),
  test_("chance_time_fix", 60 * 60 * 10, chance_time_fix),
  test_("randomize_state", 60 * 60 * 5, randomize_state),
  test_("turns", 60 * 60 * 10, turns),
  test_("bingo_messages", 60 * 60 * 5, bingo_messages),
  test_("bingo_ranking", 60 * 60 * 15, bingo_ranking),
  test_("map_event_spaces", 60 * 60 * 30, map_event_spaces),
  test_("land_on_each_converted", 60 * 60 * 60, land_on_each_converted),
  -- The steps in N64TEST_ARG (see run_steps), from boot, with a screenshot after each button press
  test_("explore", 60 * 60 * 30, function()
    run_steps(t.arg(), true)
    t.note("Explore done: ", describe(), "; controller reads by port: ", test.polls(0), ", ", test.polls(1), ", ",
           test.polls(2), ", ", test.polls(3))
  end),
}

return M
