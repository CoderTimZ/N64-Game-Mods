-- What Mario Party 3's tests share: conditions for rmg.test's steps, the board's chains, putting players where a test
-- needs them, forcing rolls, playing on with every player a computer, the messages shown, teams, the bingo site, the
-- round's mini-game, the Item Shop, Chance Time, the end of the game, and game calls. (A module of the tests folder
-- with no tests of its own; the recipes are in mp3_states.)
local t = require "rmg.test"
local json = require "rmg.json"
local mp = require "mp_lib"
local game = require "marioparty3"

local M = {}

local SCENE, data, players = game.SCENE, game.data, game.players
M.SCENE, M.data, M.players, M.game, M.mp = SCENE, data, players, game, mp

M.STEPS_LEFT  = 0x800D41C0 -- s32: steps left in the moving player's move (counts down on each solid space)
M.SPACES      = 0x80105214 -- Pointer to the board's spaces
local CHAIN_COUNT = 0x80105212 -- u16
local CHAINS      = 0x80105218 -- Per chain: s16 length, s16, then a pointer to its s16 space indexes
M.STEP = 0x800FD20C            -- The walk, about to step to the next space (s2 = the player)
M.SLEEP = 0x8004F074           -- HuPrcVSleep: every game process calls it, a safe point for game calls
M.OVERLAY_CALL = 0x80048128    -- omOvlCallEx(overlay, ...): a scene starts (a0)
local MESSAGE_LOAD = 0x800364DC   -- func_800364DC(id): every window's message, and message arguments too
local MESSAGE_COPIED = 0x800365BC -- ... the message's copy, as shown: s2 (s1 bytes)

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

-- What t.trace logs by default: the scene, what the game read from controller 1, whose turn, and the move
M.TRACE = {
  {"scene", function() return M.scene_name(data.currentScene) end},
  {"pad1", function() return t.pad_names(data.buttons[0], t.GAME_PAD) end},
  {"turn", function() return data.currentTurn end},
  {"player", function() return data.currentPlayerIndex + 1 end},
  {"steps", M.STEPS_LEFT, "s32"},
  {"rolls", function() return data.numberOfRolls end},
  {"board", function() return string.format("%s chains=%d spaces=%d", M.board_loaded() and "loaded" or "no",
                                            M.chain_count(), data.spaceCount) end},
}

-- --- Messages ---

-- The messages the game loads, in order: test.vars().messages, {{id =, frame =}, ...}. Traced ("message 0x1234") when
-- t.trace is on.
function M.watch_messages()
  local v = test.vars()
  if v.messages then return v.messages end
  v.messages = {}
  test.on_exec(MESSAGE_LOAD, function()
    local id = gpr.a0 & 0xFFFF
    v.messages[#v.messages + 1] = {id = id, frame = test.frame()}
    if v._trace then t.note(string.format("message 0x%04X", id)) end
  end)
  return v.messages
end

-- The messages loaded from now on, as shown (after the features changed them; see marioparty3's message_copied):
-- {[id] = text} (unformatted). on_text(id, text), if given, is called as each is.
function M.capture_messages(on_text)
  local loaded = {}
  test.on_exec(MESSAGE_LOAD, function() test.vars().loading = gpr.a0 & 0xFFFF end)
  test.on_exec(MESSAGE_COPIED, function()
    if gpr.s2 == 0 then return end
    local id, text = test.vars().loading, mp.unformat_text((mem.bytes(gpr.s2, gpr.s1):gsub("%z+$", "")))
    loaded[id] = text
    if on_text then on_text(id, text) end
  end)
  return loaded
end

-- The conditions steps can wait for: scene=<NAME>, notscene=<NAME>, board (a board is loaded, with its spaces),
-- turn=<player 1-4>, msg (a message was loaded since the last input step), msg=<id> (that message), moving (the player
-- has steps left)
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
    return function() return data.currentScene ~= s end
  end
  if what == "board" then return M.board_loaded end
  if what == "moving" then return function() return mem.s32(M.STEPS_LEFT) > 0 end end
  local player = what:match("^turn=(%d)$")
  if player then return function() return M.board_loaded() and data.currentPlayerIndex == tonumber(player) - 1 end end
  error("no condition " .. what)
end

function M.steps(text) t.steps(text, M.condition) end

-- --- The board ---

function M.valid(a) return a >= 0x80000000 and a < 0x80800000 end
local valid = M.valid
function M.chain_count() return valid(mem.u32(CHAINS)) and mem.u16(CHAIN_COUNT) or 0 end
function M.chain_length(c) return c < M.chain_count() and mem.u16(mem.u32(CHAINS) + c * 8) or 0 end
function M.chain_space(c, i)
  if c < 0 or i < 0 or i >= M.chain_length(c) then return -1 end
  local spaces = mem.u32(mem.u32(CHAINS) + c * 8 + 4)
  return valid(spaces) and mem.s16(spaces + i * 2) or -1
end
function M.space_type(s) return game.space(s).type end
function M.space_of(i) return M.chain_space(players[i].chain, players[i].chainIndex) end

function M.board_loaded()
  return game.is_board_scene() and M.chain_count() > 0 and valid(mem.u32(M.SPACES)) and data.spaceCount > 0
end

-- The extra spaces' types ({[space + 1] = type}), once they're assigned (the spaces' first render, after the state
-- loads)
function M.extra_spaces()
  t.wait_until(function() return #t.state().mp_extra_spaces.spaces == data.spaceCount end, "the extra spaces", 60)
  return t.state().mp_extra_spaces.spaces
end

-- Spaces of a type a player can be moved one step onto (not first in their chain), in chain order
function M.reachable_spaces(type)
  local result, seen = {}, {}
  for c = 0, M.chain_count() - 1 do
    for i = 1, M.chain_length(c) - 1 do
      local s = M.chain_space(c, i)
      if s >= 0 and M.space_type(s) == type and not seen[s] then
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

-- Puts a player at position k of chain c, heading for position next_k (k by default)
function M.put(i, c, k, next_k)
  local p = players[i]
  p.chain, p.chainIndex = c, k
  p.nextChain, p.nextChainIndex = c, next_k or k
end

-- Puts a player on the space before `space` in its chain, so a one-step move lands on it
function M.move_before(i, space)
  local c, k = M.find_reachable(space)
  t.check(c >= 0 and k >= 1, "space " .. space .. " can't be reached in one step")
  M.put(i, c, k - 1, k)
end

-- Makes player i's next move one step onto `space`: the roll is made 1, and as the walk takes its first step the
-- player is put just before the space (the game sets their space as the move starts)
function M.land_on(i, space)
  M.force_roll(1)
  local addr = addr_of(players[i])
  local id
  id = test.on_exec(M.STEP, function()
    if gpr.s2 & 0xFFFFFFFF ~= addr then return end
    test.remove(id)
    M.move_before(i, space)
  end)
end

-- Waits for a move to start, then to end (no steps left)
function M.moved(max)
  t.wait_until(function() return M.steps_left() > 0 end, "the move", max or 1200)
  t.wait_until(function() return M.steps_left() == 0 end, "the move to end", 600)
end

function M.steps_left() return mem.s32(M.STEPS_LEFT) end
function M.set_steps_left(n) mem.set_u32(M.STEPS_LEFT, n & 0xFFFFFFFF) end

-- The next roll is made `roll` (1 by default): the game's write of a roll (not a step's count down) is changed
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

-- --- Players ---

-- Makes a player a computer or a human
-- (a human plays with controller port + 1: 1 by default, which the steps' buttons are)
function M.set_cpu(i, cpu, port)
  local p = players[i]
  p.flags = cpu and (p.flags | 1) or (p.flags & ~1)
  if not cpu then p.controller = port or 0 end
end

-- Every player a computer
function M.all_cpu()
  for i = 0, 3 do M.set_cpu(i, true) end
end

-- Presses A on controller 1 now and then (START on a mini-game's rules) until done(): with every player a computer,
-- the game plays itself
function M.play_until(done, what, max)
  local start = test.frame()
  t.wait_until(function()
    local f = test.frame() - start
    t.hold(0, f % 10 < 3 and (data.currentScene == SCENE.MINI_GAME_RULES and t.PAD.START or t.PAD.A) or 0)
    return done()
  end, what, max)
  t.release(0)
end

-- --- Teams ---

-- A test's config with teams (everyone plays alone by default): Mario and Luigi the Red Team, Peach and Daisy the Blue
-- Team (Chilly Waters' party has those four: two teams of two), and more settings (which can change the teams)
function M.teams(config)
  local c = {team_mario = "Red Team", team_luigi = "Red Team", team_peach = "Blue Team", team_daisy = "Blue Team"}
  for k, v in pairs(config or {}) do c[k] = v end
  return c
end

-- Player i's one teammate
function M.mate_of(i)
  local mates = mp.teammates(i)
  t.check(#mates == 1, "P" .. (i + 1) .. " has " .. #mates .. " teammates")
  return mates[1]
end

-- A list of 4 (by player) with a for player i and its teammate, b for the others
function M.by_team(i, a, b)
  local list = {}
  for j = 0, 3 do list[j + 1] = mp.team(j) == mp.team(i) and a or b end
  return list
end

-- --- The bingo site ---

-- A test's config connected to the bingo site (connect_to_bingo, with an address: test mode keeps what's sent,
-- test.sent, and gives the scripts the site's messages, test.message), and more settings
function M.bingo(config)
  local c = {connect_to_bingo = true, bingo_url = "ws://127.0.0.1:9/"}
  for k, v in pairs(config or {}) do c[k] = v end
  return c
end

-- A message from the bingo site (a table), taken by the scripts
function M.from_site(message)
  test.message(json.encode(message))
  t.wait(3)
end

-- The bingo site's cards: a list of {name, formattedName, bingos, squares, characters}
function M.send_cards(cards) M.from_site({type = "cards", cards = cards}) end

-- The messages the scripts sent to the bingo page since the last call: the last of each type, and the last "player"
-- message of each player (1-4)
function M.sent()
  local last, by_player = {}, {}
  for _, text in ipairs(test.sent()) do
    local m = json.decode(text)
    if type(m) == "table" and type(m.type) == "string" then
      last[m.type] = m
      if m.type == "player" then by_player[m.player] = m end
    end
  end
  return last, by_player
end

-- --- The round's mini-game (from mp3/chilly/round_end) ---

local LAND = 0x800DF120 -- The roulette stops at the slot in v0

-- The mini-game the roulette landed on (and the slot), once it has: test.vars().landed
-- (after the instruction: the features' landing hooks set v0 before it)
function M.watch_landing()
  local v = test.vars()
  test.on_exec_done(LAND, function()
    v.landed = {slot = gpr.v0, game = data.miniGameRoulette[gpr.v0]}
    t.note(string.format("landed: slot %d, %s", gpr.v0, game.MINI_GAME_KEYS[v.landed.game] or "?"))
  end)
end

-- Waits until the roulette landed (watch_landing first); what it landed on
function M.wait_landing(max)
  t.wait_until(function() return test.vars().landed ~= nil end, "the roulette to land", max or 3000)
  return test.vars().landed
end

-- The roulette lands on mini-game g: the slot it stops at is made g (g must be of the round's type)
function M.force_mini_game(g)
  test.on_exec_done(LAND, function() data.miniGameRoulette[gpr.v0] = g end)
end

-- The round's mini-game is skipped (its rules screen and the mini-game): the game goes to the results screen (scene,
-- MINI_GAME_RESULTS by default) with these results, as superstars_mini_games does. coins: each player's mini-game
-- coins (gameCoinsMain), or with BATTLE_GAME_RESULTS, their places 0-3.
function M.skip_to_results(coins, scene)
  scene = scene or SCENE.MINI_GAME_RESULTS
  test.on_exec(M.OVERLAY_CALL, function()
    if gpr.a0 ~= SCENE.MINI_GAME_RULES then return end
    for i = 0, 3 do
      players[i].gameCoinsExtra = 0
      players[i].gameCoinsMain = coins[i + 1]
    end
    gpr.a0 = scene
  end)
end

-- Presses START on controller 1 now and then on the rules screen until the round's mini-game (its scene) starts (no A:
-- on the board, A stops the roulette itself)
function M.start_mini_game(scene, max)
  local start = test.frame()
  t.wait_until(function()
    local f = test.frame() - start
    t.hold(0, data.currentScene == SCENE.MINI_GAME_RULES and f % 10 < 3 and t.PAD.START or 0)
    return data.currentScene == scene
  end, "the mini-game", max or 2400)
  t.release(0)
end

-- The panels' colors (the round's teams): a list of 4 PANEL_COLORs
function M.set_colors(colors)
  for i = 0, 3 do
    players[i].color = colors[i + 1]
    game.panels[i].color = colors[i + 1]
  end
end

-- --- The Item Shop (from mp3/shop/walking or mp3/shop/toad) ---
-- Chilly Waters' Item Shops are spaces 119 and 124 (their event, 0x8010B65C). P1 (a computer, 50 coins) passes 119
-- on turn 1 with a roll of 1: from mp3/shop/walking, the shopkeeper is picked at ~40 frames, message 0x3B00 (Toad's
-- greeting) at ~135; from mp3/shop/toad (that message), the computer says yes to the shop at ~25 (an 80% chance:
-- say_yes makes it yes), the stock's phase and rank are asked at ~90, the computer buys at ~200, and P2's turn starts
-- at ~520.

M.SHOP_SPACE = 119
M.STOCK_RETURN = 0x8010BC94 -- (Chilly Waters') where the rank call for the stock returns: s1 phase, v0 rank
M.BAG_RETURN = 0x8010C1B0   -- ... for the Item Bag's items: s0 phase, v0 rank
local TOAD_RETURN = 0x8010B7D0 -- Where the shopkeeper's chance (RNGPercentChance) returns: 1 for Toad
local YES_RETURN = 0x800DA6E0  -- Where a computer's yes-or-no chance (RNGPercentChance) returns: 1 for yes

-- The shop is Toad's (the shopkeeper's chance, next)
function M.toads_shop() t.once(TOAD_RETURN, function() gpr.v0 = 1 end) end

-- The computer's next yes-or-no (in the shop: whether to shop) is yes
function M.say_yes() t.once(YES_RETURN, function() gpr.v0 = 1 end) end

-- Waits for the stock's phase and rank (the shop asks once a visit); them
function M.stock()
  local v = test.vars()
  v.stock = nil
  M.say_yes()
  local id
  id = test.on_exec(M.STOCK_RETURN, function()
    test.remove(id)
    v.stock = {gpr.s1, gpr.v0}
  end)
  t.wait_until(function() return v.stock ~= nil end, "the shop's stock", 60 * 10)
  return v.stock[1], v.stock[2]
end

-- The stock's phase and rank in visits from mp3/shop/toad, the module's random numbers seeded with seeds from
-- `first`: a list of "phase/rank"
function M.visits(module, count, first)
  local results = {}
  for n = 1, count do
    t.load("mp3/shop/toad")
    if module then test.seed(module, first + n) end
    local phase, rank = M.stock()
    results[n] = phase .. "/" .. rank
  end
  return results
end

-- How many of each in a list: {[x] = count}, and as text
function M.counts(list)
  local c, keys = {}, {}
  for _, k in ipairs(list) do
    if c[k] == nil then keys[#keys + 1] = k end
    c[k] = (c[k] or 0) + 1
  end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = k .. " x" .. c[k] end
  return c, table.concat(parts, ", ")
end

-- --- Chance Time (from mp3/chance_time/start or mp3/chance_time/blocks) ---
-- Chance Time (everyone a computer), from its scene's start: the blocks' order is written at once (frame ~10), message
-- 0x1B03 comes at ~800, the prize block stops at ~1000 (chancePrize), the characters' blocks at ~1200 and ~1400
-- (chanceCharacter2, then 1), the players are looked up by character at ~1770 (chancePlayer1/2), and the board comes
-- back at ~2080.

-- Waits until Chance Time picked its players; them (0..3)
function M.chance_players()
  t.wait_until(function() return data.chancePlayer1 < 4 and data.chancePlayer2 < 4 end, "the players picked", 60 * 60)
  return data.chancePlayer1, data.chancePlayer2
end

-- --- The end of the game (from mp3/end/...) ---
-- From the last turn's mini-game results (mp3/end/last_results), the TRANSITION scene comes at ~380 frames (the stats
-- are final), FINISH_BOARD at ~390: the bonus stars' messages from ~1550 (0x1400...; the awards 0x1403, 0x1408 and
-- 0x140D at ~2240, ~2620 and ~3000), then the ranking (RANKING, ~3170: the bonus stars given), the winner (0x1416 at
-- ~3500), finalPlayerRankOrder at ~3580, and FINAL_RESULTS at ~5370. Nothing waits for a button.

-- FINISH_BOARD's ranking: its loop counts the players ahead of each (by stars and coins, on the stack at sp + 0x30;
-- ties are broken later, with dice). RANKING_LOOP is the loop's last instruction before its branch (the counts so far),
-- RANKING the first after it (where rank_players_by_bingo_score changes them).
local RANKING_LOOP = 0x8010A4C0
M.RANKING = 0x8010A4CC

-- Waits for the end of the game's ranking (the bonus stars given); the game's count of the players ahead of each,
-- {[player] = count}
function M.ranked(max)
  local ahead, done = {}, false
  local loop = test.on_exec(RANKING_LOOP, function()
    if data.currentScene ~= SCENE.FINISH_BOARD then return end
    for i = 0, 3 do ahead[i] = mem.s32(gpr.sp + 0x30 + 4 * i) end
  end)
  local id
  id = test.on_exec(M.RANKING, function()
    if data.currentScene ~= SCENE.FINISH_BOARD then return end
    test.remove(id)
    test.remove(loop)
    done = true
  end)
  t.wait_until(function() return done end, "the end of the game's ranking", max or 3600)
  return ahead
end

-- --- Game calls ---

function M.call_done(result)
  local v = test.vars()
  v.call_result = result
  v.call_done = true
end

-- Calls a game function from a game process (HuPrcVSleep, a safe point), and waits for it to return
function M.game_call(f, args, what)
  local v = test.vars()
  v.call_done = false
  t.once(M.SLEEP, function() start_call(f, args, M.call_done) end)
  t.wait_until(function() return test.vars().call_done end, what or string.format("the call of %08X", f), 600)
  return test.vars().call_result
end

return M
