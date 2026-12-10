-- What Mario Party 2's tests share: conditions for rmg.test's steps (scenes, messages, the board), a trace, the
-- board's chains, putting players where a test needs them, forcing rolls, the item shop, configs, the teams, the
-- bonus stars' stats and the end of the game's order, the bingo site's messages, the minigame roulette. (A module of
-- the tests folder with no tests of its own.)
local t = require "rmg.test"
local mp = require "mp_lib"
local game = require "marioparty2"
local json = require "rmg.json"

local M = {}

local SCENE, data, players = game.SCENE, game.data, game.players
M.SCENE, M.SPACE, M.ITEM, M.data, M.players, M.panels, M.game, M.mp =
  SCENE, game.SPACE, game.ITEM, data, players, game.panels, game, mp

M.STEPS_LEFT = 0x80100028    -- s32: steps left in the moving player's move (counts down on each solid space)
M.MINIGAME_FLAGS = 0x800F8C7C -- A bit for each minigame (its number - 1): unlocked
M.MESSAGE_LOAD = 0x80068CD4  -- func_80068CD4(id): loads every message the game shows
M.SPACE_RENDER = 0x800542FC  -- The board's space rendering, each frame on the board: a safe point for game calls

function M.scene_name(scene) return game.SCENE_NAMES[scene] or tostring(scene) end
function M.character_name(c) return mp.CHARACTER_KEYS[c] or tostring(c) end
function M.item_name(i) return game.ITEM_KEYS[i] or tostring(i) end

-- Where the game is, for the log
function M.describe()
  local parts = {}
  for i = 0, 3 do
    local p = players[i]
    parts[#parts + 1] = string.format("P%d %s %dc %ds%s%s (port %d)", i + 1, M.character_name(p.character), p.coins,
                                      p.stars, p.item ~= game.ITEM.NONE and " " .. M.item_name(p.item) or "",
                                      mp.is_cpu(i) and " CPU" or "", p.controller + 1)
  end
  return string.format("%s, turn %d/%d, P%d's turn: ", M.scene_name(data.currentScene), data.currentTurn,
                       data.totalTurns, data.currentPlayerIndex + 1) .. table.concat(parts, ", ")
end

-- --- The board ---

local function valid(a) return a >= 0x80000000 and a < 0x80800000 end
function M.chain_count() return valid(data.chains) and data.chainCount or 0 end
function M.chain_length(c) return c < M.chain_count() and mem.u16(data.chains + c * 8) or 0 end
function M.chain_space(c, i)
  if c < 0 or i < 0 or i >= M.chain_length(c) then return -1 end
  local spaces = mem.u32(data.chains + c * 8 + 4)
  return valid(spaces) and mem.s16(spaces + i * 2) or -1
end
function M.space_type(s) return game.space(s).type end
function M.space_of(i) return M.chain_space(players[i].chain, players[i].space) end

function M.board_loaded()
  return game.is_board_scene() and M.chain_count() > 0 and valid(data.spaces) and data.spaceCount > 0 and
         M.chain_length(0) > 0
end

-- Spaces of a type a player can be moved one step onto (not first in their chain), in chain order
function M.reachable_spaces(type, filter)
  local result, seen = {}, {}
  for c = 0, M.chain_count() - 1 do
    for i = 1, M.chain_length(c) - 1 do
      local s = M.chain_space(c, i)
      if s >= 0 and M.space_type(s) == type and not seen[s] and (not filter or filter(s)) then
        seen[s] = true
        result[#result + 1] = s
      end
    end
  end
  return result
end

-- Where a space can be reached in one step: its chain and position (not first), or -1, -1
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
  p.chain, p.space, p.nextChain, p.nextSpace = c, k - 1, c, k
end

-- Puts player i on `space` (where it can be reached in one step)
function M.place(i, space)
  local c, k = M.find_reachable(space)
  t.check(c >= 0, "space " .. space .. " can't be reached in one step")
  local p = players[i]
  p.chain, p.space, p.nextChain, p.nextSpace = c, k, c, k
end

-- The extra spaces' types by space (mp_extra_spaces'), once they're assigned: at the spaces' first render after the
-- state loads
function M.extra_spaces()
  t.wait_until(function() return #state_of("mp_lib.mp_extra_spaces").spaces == data.spaceCount end, "the extra spaces", 60)
  return state_of("mp_lib.mp_extra_spaces").spaces
end

-- Turns the game's hidden blocks on (as the setup's option does)
function M.hidden_blocks_on() data.flags9 = data.flags9 | 0x40 end

-- The item shop's Arrow Space (its event's routine starts as the item shop's does), not first in its chain: its chain
-- and position, or nil
function M.item_shop()
  for c = 0, M.chain_count() - 1 do
    for k = 1, M.chain_length(c) - 1 do
      local s = M.chain_space(c, k)
      local e = s >= 0 and M.space_type(s) == game.SPACE.ARROW and game.space(s).eventPtr or 0
      local routine = valid(e) and mem.u32(e + 4) or 0
      if valid(routine) and mem.u32(routine) == 0x27BDFF90 and mem.u32(routine + 4) == 0xAFBF0068 then return c, k end
    end
  end
end

-- Puts player i just before the item shop, with a roll of 1: their move passes it. (The board's events are set a few
-- frames after its spaces.)
function M.pass_item_shop(i)
  t.wait_until(function() return M.item_shop() ~= nil end, "the item shop's event", 120)
  local c, k = M.item_shop()
  local p = players[i]
  p.chain, p.space, p.nextChain, p.nextSpace = c, k - 1, c, k
  M.force_roll(1)
end

-- The item shop's "Which item" texts as the game makes them (0x8009DB18: v0 the length, a3 the text, after the
-- features' hooks), unformatted: test.vars().shop_texts
function M.watch_shop_texts()
  local v = test.vars()
  v.shop_texts = {}
  test.on_exec_done(0x8009DB18, function()
    local length = gpr.v0
    if not game.is_board_scene() or length < 16 or length >= 0x7FF then return end
    local text = mem.bytes(gpr.a3, length):gsub("%z.*", "")
    if text:find("Which", 1, true) then v.shop_texts[#v.shop_texts + 1] = mp.unformat_text(text) end
  end)
  return v.shop_texts
end

-- P1, made human with `coins`, passes the item shop mashing A until done(texts) (texts: watch_shop_texts'), for at
-- most max frames; the texts
function M.shop(coins, done, what, max)
  M.set_cpu(0, false, 0)
  players[0].coins = coins
  M.pass_item_shop(0)
  local texts = M.watch_shop_texts()
  local start = test.frame()
  t.wait_until(function()
    t.hold(0, (test.frame() - start) % 20 < 3 and t.PAD.A or 0)
    return done(texts)
  end, what, max)
  t.release(0)
  for _, text in ipairs(texts) do t.note("shop: ", text) end
  return texts
end

function M.steps_left() return mem.s32(M.STEPS_LEFT) end
function M.set_steps_left(n) mem.set_u32(M.STEPS_LEFT, n) end

-- Makes the next roll the game sets `roll` (1 by default): test.vars().rolled is what it rolled, once it has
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

-- Makes the current player land on `space`: puts them before it, with a roll of 1. A human must still hit the block
-- (see hit_block); a computer does by itself.
function M.land_on(i, space)
  M.move_before(i, space)
  M.force_roll(1)
end

-- P1 (a computer) rolls 1 onto a Blue Space, and gets its 3 coins (from 10)
function M.land_on_blue()
  M.land_on(0, M.reachable_spaces(game.SPACE.BLUE)[1])
  t.wait_until(function() return players[0].coins == 13 end, "P1's 3 coins", 1500)
end

-- Makes a player a computer or a human (playing with controller port + 1, if given)
function M.set_cpu(i, cpu, port)
  local p = players[i]
  p.flags = cpu and (p.flags | 1) or (p.flags & ~1)
  if port then p.controller = port end
end

-- Waits for a move to start, then to end (no steps left)
function M.moved(max)
  t.wait_until(function() return M.steps_left() > 0 end, "the move", max or 1200)
  t.wait_until(function() return M.steps_left() <= 0 end, "the move to end", 1200)
end

-- Every player a computer
function M.all_cpu()
  for i = 0, 3 do M.set_cpu(i, true) end
end

-- Every player a computer, and every roll 1 (from now on)
function M.all_cpu_rolls_1()
  M.all_cpu()
  test.on_write(M.STEPS_LEFT, "s32", function(steps)
    if steps <= 1 or steps == mem.s32(M.STEPS_LEFT) - 1 then return end
    return 1
  end)
end

-- Presses A on controller 1 now and then (START on a minigame's rules) until done(): with every player a computer,
-- the game plays itself
function M.play_until(done, what, max)
  local start = test.frame()
  t.wait_until(function()
    local f = test.frame() - start
    local rules = data.currentScene == SCENE.MINIGAME_RULES or data.currentScene == SCENE.MINIGAME_RULES_2
    t.hold(0, f % 10 < 3 and (rules and t.PAD.START or t.PAD.A) or 0)
    return done()
  end, what, max or 60 * 60 * 5)
  t.release(0)
end

-- --- Configs ---

-- The configs' settings together (later ones win)
function M.merge(...)
  local c = {}
  for _, config in ipairs({...}) do
    for k, v in pairs(config) do c[k] = v end
  end
  return c
end

-- A config with the teams the team tests use (with none set, everyone plays alone): Mario and Luigi the Red Team, the
-- rest the Blue Team, and more settings
function M.teams(config)
  return M.merge({team_mario = "Red Team", team_luigi = "Red Team", team_peach = "Blue Team", team_yoshi = "Blue Team",
                  team_wario = "Blue Team", team_dk = "Blue Team"}, config or {})
end

-- A config connected to the bingo site (connect_to_bingo, with an address: test mode keeps what's sent, test.sent, and
-- gives the scripts the site's messages, test.message), and more settings
function M.bingo(config)
  return M.merge({connect_to_bingo = true, bingo_url = "wss://localhost:9/mp2-tests"}, config or {})
end

-- --- Players ---

-- The players' characters' names, by player ({"MARIO", ...})
function M.characters()
  local list = {}
  for i = 0, 3 do list[i + 1] = M.character_name(players[i].character) end
  return list
end

-- The player with a character, or nil
function M.player_of(character)
  for i = 0, 3 do
    if players[i].character == character then return i end
  end
end

-- Player i's one teammate
function M.mate_of(i)
  local mates = mp.teammates(i)
  t.check(#mates == 1, "P" .. (i + 1) .. " has " .. #mates .. " teammates")
  return mates[1]
end

-- A list of 4 (by player) with a for player i and its teammates, b for the others
function M.by_team(i, a, b)
  local list = {}
  for j = 0, 3 do list[j + 1] = mp.team(j) == mp.team(i) and a or b end
  return list
end

function M.stars()
  local list = {}
  for i = 0, 3 do list[i + 1] = players[i].stars end
  return list
end

function M.set_scores(coins, stars)
  for i = 0, 3 do
    if coins then players[i].coins = coins[i + 1] end
    if stars then players[i].stars = stars[i + 1] end
  end
end

-- The stats the bonus stars go by (game.bonus_stat's)
M.BONUS_STATS = {"minigameCoins", "maxCoins", "happeningSpaces", "redSpaces", "blueSpaces", "chanceSpaces",
                 "bowserSpaces", "battleSpaces", "itemSpaces", "bankSpaces"}

-- Every player's stats 0 (every bonus star a 4-way tie: nobody's), then `stats` ({[player 0-3] = {field = value}})
function M.set_stats(stats)
  for i = 0, 3 do
    for _, stat in ipairs(M.BONUS_STATS) do players[i][stat] = 0 end
    for field, value in pairs(stats and stats[i] or {}) do players[i][field] = value end
  end
end

-- The end of the game's order of the players (FINISH_BOARD ranks them, after the bonus stars, for the winner and the
-- final results: finalPlayerRankOrder, at 0x800F8CE4), by character, once it's written
function M.end_order()
  local written, ids = 0, {}
  for k = 0, 3 do
    ids[k + 1] = test.on_write(0x800F8CE4 + 2 * k, "s16", function() written = written + 1 end)
  end
  t.wait_until(function() return written >= 4 end, "the end of the game's order", 3500)
  for _, id in ipairs(ids) do test.remove(id) end
  local order = {}
  for k = 0, 3 do order[k + 1] = M.character_name(players[data.finalPlayerRankOrder[k]].character) end
  t.note("the end order: ", t.show(order))
  return order
end

-- --- The bingo site ---

-- What the scripts sent since the last call, decoded: the player messages by player (1-4, the last of each), the last
-- message of each other type, and how many there were
function M.sent()
  local s = {players = {}, last = {}, count = 0}
  for _, text in ipairs(test.sent()) do
    local m = json.decode(text)
    s.count = s.count + 1
    if type(m) == "table" and m.type == "player" then
      s.players[m.player] = m
    elseif type(m) == "table" then
      s.last[m.type] = m
    end
  end
  return s
end

-- A message from the bingo site (a table, sent as JSON, or text as it is); the scripts get it at the next frame
function M.from_site(message)
  test.message(type(message) == "string" and message or json.encode(message))
  t.wait(3)
end

-- --- Minigames ---

M.ROULETTE_LAND = 0x8004A1FC -- The roulette stops at the slot in v0 (sb v0, after the features' hooks set it)

-- The minigame the roulette landed on (and the slot), once it has: test.vars().landed
function M.watch_landing()
  local v = test.vars()
  test.on_exec_done(M.ROULETTE_LAND, function()
    if v.landed then return end
    v.landed = {slot = gpr.v0, game = data.minigameRoulette[gpr.v0]}
    t.note(string.format("landed: slot %d, %s", gpr.v0, game.MINIGAME_KEYS[v.landed.game] or "?"))
  end)
end

-- Waits until the roulette landed (watch_landing first)
function M.wait_landing(max)
  t.wait_until(function() return test.vars().landed ~= nil end, "the roulette to land", max or 3000)
  return test.vars().landed
end

-- The panels' colors (the round's teams): a list of 4 PANEL_COLORs
function M.set_colors(colors)
  for i = 0, 3 do
    players[i].color = colors[i + 1]
    game.panels[i].color = colors[i + 1]
  end
end

-- The settings' names of minigames (a table's values) but `except`: a blocked_minigames setting
function M.minigame_names_but(games, except)
  local names = {}
  for _, g in pairs(games) do
    if g ~= except then names[#names + 1] = game.MINIGAME_NAMES[g] end
  end
  return names
end

-- --- Messages ---

-- The messages the game loads (func_80068CD4(id): every window's message), in order: test.vars().messages,
-- {{id =, frame =}, ...}. Traced ("message 0x0123") when t.trace is on.
function M.watch_messages()
  local v = test.vars()
  if v.messages then return v.messages end
  v.messages = {}
  test.on_exec(M.MESSAGE_LOAD, function()
    local id = gpr.a0 & 0xFFFF
    v.messages[#v.messages + 1] = {id = id, frame = test.frame()}
    if v._trace then t.note(string.format("message 0x%04X", id)) end
  end)
  return v.messages
end

-- Whether message id (any, with nil) was loaded since frame `since`
function M.message_since(id, since)
  local messages = M.watch_messages()
  for i = #messages, 1, -1 do
    local m = messages[i]
    if m.frame < since then break end
    if id == nil or m.id == id then return true end
  end
  return false
end

-- What t.trace logs by default
M.TRACE = {
  {"scene", function() return M.scene_name(data.currentScene) end},
  {"turn", function() return data.currentTurn end},
  {"player", function() return data.currentPlayerIndex + 1 end},
  {"steps", M.STEPS_LEFT, "s32"},
  {"rolls", function() return data.numberOfRolls end},
  {"board", function() return M.board_loaded() and string.format("%d spaces", data.spaceCount) or "no" end},
}

-- The conditions steps can wait for: scene=<NAME>, notscene=<NAME>, board (a board is loaded, with its spaces),
-- turn=<player 1-4> (the board loaded on their turn), msg (a message was loaded since the last input step or until),
-- msg=<id> (that message), moving (the player has steps left), still (no steps left)
function M.condition(what)
  if what == "msg" or what:sub(1, 4) == "msg=" then
    M.watch_messages()
    local id, since = tonumber(what:sub(5)), test.vars().input_frame or 0
    return function() return M.message_since(id, since) end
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
  if what == "still" then return function() return M.steps_left() <= 0 end end
  local player = what:match("^turn=(%d)$")
  if player then return function() return M.board_loaded() and data.currentPlayerIndex == tonumber(player) - 1 end end
  error("no condition " .. what)
end

-- Pushes the stick (x, y) on controller 1 every 20 frames until a condition holds (a menu that isn't taking input
-- yet ignores the pushes)
function M.push_until(x, y, what, max)
  local condition = M.condition(what)
  local start = test.frame()
  while not condition() do
    t.check(test.frame() - start < (max or 1200), "timed out pushing the stick for " .. what)
    t.hold(0, 0, x, y)
    t.wait(6)
    t.hold(0, 0)
    for _ = 1, 14 do
      if condition() then break end
      t.wait(1)
    end
  end
  t.release(0)
end

-- Steps (rmg.test's), and push:<x>,<y>:<what> (push_until)
function M.steps(text)
  for word in text:gmatch("%S+") do
    local x, y, what = word:match("^push:(%-?%d+),(%-?%d+):(.+)$")
    if x then
      test.vars().input_frame = test.frame()
      M.push_until(tonumber(x), tonumber(y), what)
    else
      t.steps(word, M.condition)
    end
  end
end

return M
