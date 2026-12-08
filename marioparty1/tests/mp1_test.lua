-- What Mario Party 1's tests share: conditions for rmg.test's steps, a trace, the board's chains, putting players where
-- a test needs them, forcing rolls, the round's mini-game, the end of the game, the bingo site, and game calls. (A
-- module of the tests folder with no tests of its own.)
local t = require "rmg.test"
local mp = require "mp_lib"
local game = require "marioparty1"
local json = require "rmg.json"

local M = {}

local SCENE, SP, data, players = game.SCENE, game.SPACE, game.data, game.players
M.SCENE, M.SP, M.data, M.players, M.panels, M.game, M.mp = SCENE, SP, data, players, game.panels, game, mp

M.STEPS_LEFT  = 0x800F3FF0 -- s32: steps left in the moving player's move (counts down on each solid space)
local CHAINS      = 0x800D8110 -- ChainData*: {u16 length; s16* spaces} (8 bytes each)
local CHAIN_COUNT = 0x800D8104 -- u16
M.MESSAGE_LOADER = 0x8005B7E8  -- func_8005B7E8(id): loads every message by ID
M.RENDER_SPACES = 0x8004BA04   -- RenderSpaces: every frame on the board, a safe point for game calls

-- A test's config with teams (everyone plays alone by default): Mario and Luigi the Red Team, Peach and Yoshi the
-- Blue Team (DK's party has those four, in the turn order's random order: two teams of two)
function M.teams(config)
  local c = {team_mario = "Red Team", team_luigi = "Red Team", team_peach = "Blue Team", team_yoshi = "Blue Team"}
  for k, v in pairs(config or {}) do c[k] = v end
  return c
end

-- Player i's one teammate (with M.teams), and the other team's two players
function M.mate_of(i)
  local mates = mp.teammates(i)
  t.check(#mates == 1, "P" .. (i + 1) .. " has " .. #mates .. " teammates")
  return mates[1]
end

function M.opponents(i)
  local list = {}
  for j = 0, 3 do
    if mp.team(j) ~= mp.team(i) then list[#list + 1] = j end
  end
  return list
end

-- A list of 4 (by player) with a for player i and its teammate, b for the others
function M.by_team(i, a, b)
  local list = {}
  for j = 0, 3 do list[j + 1] = mp.team(j) == mp.team(i) and a or b end
  return list
end

-- The players' characters' keys, by player
function M.characters()
  local list = {}
  for i = 0, 3 do list[i + 1] = M.character_name(players[i].character) end
  return list
end

function M.scene_name(scene) return game.SCENE_NAMES[scene] or tostring(scene) end
function M.character_name(c) return mp.CHARACTER_KEYS[c] or tostring(c) end

-- Where the game is, for the log
function M.describe()
  local parts = {}
  for i = 0, 3 do
    local p = players[i]
    parts[#parts + 1] = string.format("P%d %s %dc %ds%s", i + 1, M.character_name(p.character), p.coins, p.stars,
                                      mp.is_cpu(i) and " CPU" or "")
  end
  return string.format("%s, turn %d/%d, P%d's turn: ", M.scene_name(data.currentScene), data.currentTurn,
                       data.totalTurns, data.currentPlayerIndex + 1) .. table.concat(parts, ", ")
end

-- --- The board ---

local function valid(a) return a >= 0x80000000 and a < 0x80800000 end
M.valid = valid
function M.chain_count() return valid(mem.u32(CHAINS)) and mem.u16(CHAIN_COUNT) or 0 end
function M.chain_length(c)
  local chains = mem.u32(CHAINS)
  return (valid(chains) and c < M.chain_count()) and mem.u16(chains + c * 8) or 0
end
function M.chain_space(c, i)
  if c < 0 or i < 0 or i >= M.chain_length(c) then return -1 end
  local spaces = mem.u32(mem.u32(CHAINS) + c * 8 + 4)
  return valid(spaces) and mem.s16(spaces + i * 2) or -1
end
function M.space_type(s) return game.space(s).type end
function M.space_of(i) return M.chain_space(players[i].currentChainIndex, players[i].currentSpaceIndex) end

function M.board_loaded()
  return game.is_board_scene() and M.chain_count() > 0 and valid(data.spaces) and data.spaceCount > 0
end

-- A space's event list (EventListEntry*), or 0: spaces with board events (Boo, Bowser's visits...)
function M.event_list(space)
  if not valid(data.spaces) or space >= data.spaceCount then return 0 end
  return mem.u32(data.spaces + space * 0x20 + 0x1C)
end

-- Spaces of a type a player can be moved one step onto (not first in their chain), in chain order; without board
-- events unless with_events
function M.reachable_spaces(type, with_events)
  local result, seen = {}, {}
  for c = 0, M.chain_count() - 1 do
    for i = 1, M.chain_length(c) - 1 do
      local s = M.chain_space(c, i)
      if s >= 0 and M.space_type(s) == type and not seen[s] and (with_events or M.event_list(s) == 0) then
        seen[s] = true
        result[#result + 1] = s
      end
    end
  end
  return result
end

function M.find_reachable(space)
  for c = 0, M.chain_count() - 1 do
    for k = 1, M.chain_length(c) - 1 do
      if M.chain_space(c, k) == space then return c, k end
    end
  end
  return -1, -1
end

-- Puts a player on the space before `space` in its chain, so a one-step move lands on it
function M.move_before(i, space)
  local c, k = M.find_reachable(space)
  t.check(c >= 0 and k >= 1, "space " .. space .. " can't be reached in one step")
  local p = players[i]
  p.currentChainIndex, p.currentSpaceIndex = c, k - 1
  p.nextChainIndex, p.nextSpaceIndex = c, k
end

function M.steps_left() return mem.s32(M.STEPS_LEFT) end

-- The next roll is `roll` (1 by default): test.vars().rolled has what the game rolled, once it has
function M.force_roll(roll)
  roll = roll or 1
  local v = test.vars()
  v.rolled = nil
  local id
  id = test.on_write(M.STEPS_LEFT, "s32", function(steps)
    if steps <= 0 or steps == mem.s32(M.STEPS_LEFT) - 1 then return end
    test.remove(id)
    v.rolled = steps
    return roll
  end)
end

-- The next move lands on `space`: the current player (a computer, unless made human) is put before it and rolls 1
function M.land_next_on(i, space)
  M.move_before(i, space)
  M.force_roll(1)
end

-- Landing on `space` starts Chance Time, as a board's own ! Space does (DK's has none): RunSpaceEvents (s0 = the
-- space, s3 = the activation, 3 on landing) asks for it, the current player on one side and everyone else on the other
function M.chance_time_on(space)
  local function short(v) v = v & 0xFFFF return v >= 0x8000 and v - 0x10000 or v end
  test.on_exec(0x8004CA28, function()
    if short(gpr.s3) ~= 3 or short(gpr.s0) ~= space then return end
    for i = 0, 3 do players[i].group = (i == data.currentPlayerIndex) and 0 or 1 end
    data.boardRequestOverlay = SCENE.CHANCE_TIME
    data.boardRequestEntrance = 0
    data.boardRequest = 8
    data.boardRequestFade = 5
    data.boardRequestSound = 1
  end)
end

-- Makes a player a computer or a human (a human plays with controller port + 1: 1 by default, which the steps'
-- buttons are). Who's a computer counts from the start of a turn.
function M.set_cpu(i, cpu, port)
  local p = players[i]
  p.flags = cpu and (p.flags | 1) or (p.flags & ~1)
  if not cpu then p.controller = port or 0 end
end

function M.set_scores(coins, stars)
  for i = 0, 3 do
    if coins then players[i].coins = coins[i + 1] end
    if stars then players[i].stars = stars[i + 1] end
  end
end

function M.scores()
  local r = {}
  for i = 0, 3 do r[i + 1] = players[i].coins .. "c " .. players[i].stars .. "s" end
  return table.concat(r, ", ")
end

-- Every player a computer, and every roll 1 from now on
function M.all_cpu_rolls_1()
  for i = 0, 3 do M.set_cpu(i, true) end
  test.on_write(M.STEPS_LEFT, "s32", function(steps)
    if steps <= 1 or steps == mem.s32(M.STEPS_LEFT) - 1 then return end
    return 1
  end)
end

-- --- The round's mini-game ---

local LAND = 0x80042DB4 -- The roulette (func_80042BAC) has the slot it stops at in v1 (after the features' hook)

-- The mini-game the roulette landed on (and the slot), once it has: test.vars().landed
function M.watch_landing()
  local v = test.vars()
  test.on_exec(LAND, function()
    if game.is_board_scene() then v.landed = {slot = gpr.v1, game = data.miniGameRoulette[gpr.v1]} end
  end)
end

-- Waits until the roulette landed (watch_landing first)
function M.wait_landing(max)
  t.wait_until(function() return test.vars().landed ~= nil end, "the roulette to land", max or 3000)
  return test.vars().landed
end

-- Sets the panels' colors (the round's teams): a list of 4 PANEL_COLORs
function M.set_colors(colors)
  for i = 0, 3 do
    players[i].color = colors[i + 1]
    M.panels[i].color = colors[i + 1]
  end
end

-- --- The end of the game ---

M.FINAL_ORDER = 0x800ED154 -- s16 x 4: the players from 1st, as the bonus scene ranks them (for the winner and the
                           -- final results)

-- The players from 1st (M.FINAL_ORDER), by character
function M.final_order()
  local order = {}
  for k = 0, 3 do order[k + 1] = M.character_name(players[mem.s16(M.FINAL_ORDER + 2 * k)].character) end
  return order
end

-- Sets every player's bonus stats (before the bonus scene loads them): stats = {[BONUS type] = {P1, P2, P3, P4}}; the
-- others 0
function M.set_stats(stats)
  local B = game.BONUS
  for i = 0, 3 do
    local p = players[i]
    local function v(b) return stats[b] and stats[b][i + 1] or 0 end
    p.miniGameCoins, p.maxCoins, p.happeningSpaces = v(B.MINI_GAME), v(B.COIN), v(B.HAPPENING)
    p.redSpaces, p.blueSpaces, p.miniGameSpaces = v(B.RED), v(B.BLUE), v(B.MINI_GAME_SPACE)
    p.chanceSpaces, p.mushroomSpaces, p.bowserSpaces = v(B.CHANCE), v(B.MUSHROOM), v(B.BOWSER)
  end
end

-- Each player's bonus stars (the bonus scene gives them; team_scores makes them the teams' as the board's winner
-- starts)
function M.bonus_stars()
  local stars = {}
  for i = 0, 3 do stars[i + 1] = data.bonusStars[i] end
  return stars
end

-- --- Bingo ---

-- A config connected to bingo (the test host fakes the site: test.message)
function M.bingo(config)
  config.connect_to_bingo, config.bingo_url = true, "ws://127.0.0.1:9/"
  return config
end

-- A message from the bingo site (a table, sent as JSON, or text as it is); the scripts get it at the next frame
function M.from_site(message)
  test.message(type(message) == "string" and message or json.encode(message))
  t.wait(3)
end

-- What the scripts sent since the last call, decoded: the player messages by player (1-4, the last of each), the last
-- message of each other type, and how many there were
function M.sent()
  local s = {players = {}, last = {}, count = 0}
  for _, text in ipairs(test.sent()) do
    local m = json.decode(text)
    s.count = s.count + 1
    if type(m) == "table" and m.type == "player" then s.players[m.player] = m
    elseif type(m) == "table" then s.last[m.type] = m end
  end
  return s
end

-- --- Messages ---

-- The messages the game loads (func_8005B7E8(id)), in order: test.vars().messages, {{id =, frame =}, ...}. Traced
-- ("message 0x1234") when t.trace is on.
function M.watch_messages()
  local v = test.vars()
  if v.messages then return v.messages end
  v.messages = {}
  test.on_exec(M.MESSAGE_LOADER, function()
    local id = gpr.a0 & 0xFFFF
    v.messages[#v.messages + 1] = {id = id, frame = test.frame()}
    if v._trace then t.note(string.format("message 0x%04X (%d)", id, id)) end
  end)
  return v.messages
end

-- What t.trace logs by default
M.TRACE = {
  {"scene", function() return M.scene_name(data.currentScene) end},
  {"turn", function() return data.currentTurn end},
  {"player", function() return data.currentPlayerIndex + 1 end},
  {"steps", M.STEPS_LEFT, "s32"},
  {"board", function() return M.board_loaded() and "loaded" or "no" end},
}

-- The conditions steps can wait for: scene=<NAME>, notscene=<NAME>, board (a board is loaded, with its spaces),
-- turn=<player 1-4> (the board, on that player's turn), msg (a message was loaded since the last input step),
-- msg=<id> (that message: 0x.. or decimal), moving (the player has steps left)
function M.condition(what)
  if what == "msg" or what:sub(1, 4) == "msg=" then
    local messages = M.watch_messages()
    local id, since = tonumber(what:sub(5)), test.vars().input_frame or 0
    return function()
      for i = #messages, 1, -1 do
        local m = messages[i]
        if m.frame < since then break end
        if id == nil or m.id == id then return true end
      end
      return false
    end
  end
  local scene = what:match("^scene=(.+)$")
  if scene then
    local s = SCENE[scene] or tonumber(scene)
    if s == nil then error("no scene " .. scene) end
    return function() return data.currentScene == s end
  end
  local notscene = what:match("^notscene=(.+)$")
  if notscene then
    local s = SCENE[notscene] or tonumber(notscene)
    if s == nil then error("no scene " .. notscene) end
    return function() return data.currentScene ~= s end
  end
  if what == "board" then return M.board_loaded end
  if what == "moving" then return function() return M.steps_left() > 0 end end
  local player = what:match("^turn=(%d)$")
  if player then return function() return M.board_loaded() and data.currentPlayerIndex == tonumber(player) - 1 end end
  error("no condition " .. what)
end

function M.steps(text) t.steps(text, M.condition) end

-- --- Game calls ---

-- Calls a game function from RenderSpaces (on the board) and returns v0
function M.call(address, args)
  local r = {}
  t.once(M.RENDER_SPACES, function() r.result = call_game(address, args or {}) r.done = true end)
  t.wait_until(function() return r.done end, "the call to return", 60)
  return r.result
end

-- Free memory for code the tests write: the top of the Expansion Pak's RDRAM, which Mario Party doesn't use
M.SCRATCH = 0x80700000

-- Writes code (a list of instruction words) at SCRATCH and calls it from RenderSpaces: v0, signed
function M.call_code(code)
  for k, w in ipairs(code) do mem.set_code(M.SCRATCH + (k - 1) * 4, w) end
  local v = M.call(M.SCRATCH) & 0xFFFFFFFF
  return v >= 0x80000000 and v - 0x100000000 or v
end

return M
