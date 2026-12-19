-- ai_decide: an all-CPU game on Chilly Waters where the CPUs' decisions are asked on the "decide" server. Each
-- question must hold the game (the deciding player doesn't move on while the decider thinks), and the answer must be
-- what happens, whatever the CPU would have picked.
--   tools\test.ps1 mp3 ai_decide -Notes
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"
local mp = require "mp_lib"

local M = {}

-- (every character set to AI: each player's decisions are asked)
local function all_ai(c)
  for _, k in ipairs({"mario", "luigi", "peach", "yoshi", "wario", "dk", "waluigi", "daisy"}) do c["ai_" .. k .. "_on"] = true end
  return c
end

local HOLD = 120 -- Frames the test keeps the decider "thinking" before it answers

local CHAIN_COUNT, CHAINS = 0x80105212, 0x80105218 -- (u16; LinkData*: {s16 length, s16, s16* spaces} each)

local function chain_space(chain, index)
  if chain < 0 or index < 0 or chain >= mem.u16(CHAIN_COUNT) then return -1 end
  local link = mem.u32(CHAINS) + chain * 8
  if index >= mem.s16(link) then return -1 end
  return mem.s16(mem.u32(link + 4) + index * 2)
end

local function where(i)
  local p = game.players[i]
  return chain_space(p.chain, p.chainIndex)
end

local STEPS_LEFT = 0x800D41C0 -- s32: steps left in the moving player's move (mp3_test.STEPS_LEFT)

local function all_cpu()
  for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
end

-- The next question the package sends (its resends of one already seen are skipped)
-- A question's key: its id with what it asks (the ids start again after a save state is loaded)
local function key(m) return table.concat({m.id, m.kind, m.player, m.turn or ""}, " ") end

local function next_question(seen, frames)
  local q
  t.wait_until(function()
    for _, text in ipairs(test.sent("decide")) do
      local ok, m = pcall(json.decode, text)
      if ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then q = q or m end
    end
    return q ~= nil
  end, "a question", frames)
  seen[key(q)] = true
  return q
end

local function answer(q, choice)
  test.message(json.encode(json.object {type = "answer", id = q.id, choice = choice}), "decide")
end

-- (the package sends facts: the words are the match server's. A question's text here is a menu's own, and a choice's
-- label its entry's or its main fact)
local function text_of(q) return q.game_text or q.text or "" end
local function label_of(c)
  return c.label or c.item or c.button or c.level or (c.space and ("space " .. c.space)) or (c.times and ("x" .. c.times))
         or tostring(c.index)
end

local function labels(q)
  local s = {}
  for _, c in ipairs(q.choices or {}) do s[#s + 1] = c.index .. "=" .. label_of(c) end
  return table.concat(s, " | ")
end

-- Plays the board until the turn, answering every question (the first and last choice by turns) and checking the
-- held player waited, junctions went the way answered, and lowered levels were played
local function play_board(until_turn)
  local seen, kinds, n, picked = {}, {}, 0, {}
  while game.data.currentTurn < until_turn do
    local q = next_question(seen, 60 * 60 * 10)
    n = n + 1
    kinds[q.kind] = (kinds[q.kind] or 0) + 1
    local player = q.player - 1
    local at = where(player)
    t.note(string.format("%s T%d %s P%d %s%s: %s", q.id, q.turn, q.kind, q.player, q.speaker and (q.speaker .. ": ") or "", text_of(q),
                         q.choices and labels(q) or (q.min .. ".." .. q.max)))
    local ahead = q.kind == "minigame_level" or q.kind == "item_game" or q.kind == "roulette_bet"
    -- (every question on Chilly Waters' board says where the Star is)
    if game.scene() == game.SCENE.CHILLY_WATERS_BOARD and not ahead then
      t.check(q.star_space ~= nil and q.star_space >= 0, q.id .. ": the Star's space (" .. tostring(q.star_space) .. ")")
    end
    if not ahead then
      t.wait(HOLD)
      t.check(where(player) == at, q.id .. ": the player waited (at " .. tostring(where(player)) .. ")")
    end
    local choice
    if q.kind == "menu" and picked[text_of(q)] then
      -- (the same menu again, as when a shop's "Back" asks to go in again: the other way, so it ends)
      choice = picked[text_of(q)] == 0 and #q.choices - 1 or 0
    elseif q.choices then
      choice = n % 2 == 0 and 0 or #q.choices - 1
    else
      choice = n % 2 == 0 and q.min or q.max
    end
    if q.kind == "menu" then picked[text_of(q)] = choice end
    local level_before = game.players[player].cpuDifficulty
    answer(q, choice)
    if q.kind == "junction" then
      local want = q.choices[choice + 1].space
      t.wait_until(function() return where(player) ~= at end, "the player moving on", 60 * 30)
      t.check(where(player) == want, string.format("%s: arrow %d is space %d; the player went to %d", q.id, choice,
                                                    want, where(player)))
    end
    t.note(q.id, ": answered ", choice)
    if q.kind == "minigame_level" then
      -- (the question names the minigame, its type and, for team games, the teams)
      local m = q.minigame or {}
      t.note(q.id, ": minigame ", tostring(m.name), " (", tostring(m.type), "), turn ", q.turn,
             ", double ", tostring(m.double))
      t.check(m.name ~= nil and m.type ~= nil, q.id .. ": the minigame named")
      local mods = config_of("marioparty3") or {}
      if m.type == "1 vs 3" or m.type == "2 vs 2" or m.type == "4-player" then
        t.eq(q.turn, game.data.currentTurn - 1, q.id .. ": completed round")
        t.eq(m.double, mods.double_coin_minigames == true and q.turn % 5 == 0, q.id .. ": multiplier")
      else
        t.eq(q.turn, game.data.currentTurn, q.id .. ": in-turn game")
        if m.type == "Battle" then t.eq(m.initiator, game.data.currentPlayerIndex + 1, q.id .. ": lander") end
      end
      if m.type == "1 vs 3" or m.type == "2 vs 2" then
        t.check(m.teams ~= nil and #m.teams == 2, q.id .. ": the teams")
      end
      local want = level_before - choice
      t.wait(2)
      if game.scene() == game.SCENE.MINIGAME_RULES then
        t.eq(game.players[player].cpuDifficulty, want, q.id .. ": the level played")
      end
    end
  end
  local s = {}
  for k, c in pairs(kinds) do s[#s + 1] = k .. " " .. c end
  table.sort(s)
  t.note(n, " questions by T", game.data.currentTurn, ": ", table.concat(s, ", "))
end


-- The board messages the package has sent this test (decoded; test.sent gives each message once)
local boards = {}
local function board_messages()
  for _, text in ipairs(test.sent("decide")) do
    local ok, m = pcall(json.decode, text)
    if ok and type(m) == "table" and m.type == "board" then boards[#boards + 1] = m end
  end
  return boards
end

-- Notes a board message in pieces ("BOARD <tag> <k>/<n> <text>"), for board/live.test's check of it against the ROM
local function note_board(tag, m)
  local text = json.encode(json.object(m))
  local size, n = 4000, (#text + 3999) // 4000
  for k = 1, n do t.note(string.format("BOARD %s %d/%d %s", tag, k, n, text:sub((k - 1) * size + 1, k * size))) end
end

-- Checks a board message against the game's memory: every space, its type (the Star's a STAR, a Lucky Space LUCKY),
-- the chains, and the board's code
local function check_board(m)
  local n = mem.u16(0x80105210)
  t.eq(#m.spaces, n, "the spaces")
  t.eq(#m.chains, mem.u16(0x80105212), "the chains")
  t.eq(m.board, game.data.currentBoard, "the board")
  t.check(m.code ~= nil and #m.code[1].hex == 0x20000 * 2, "the board's code, once")
  local stars, lucky = 0, 0
  for _, s in ipairs(m.spaces) do
    if s.type == "STAR" then stars = stars + 1 end
    if s.type == "LUCKY" then lucky = lucky + 1 end
    t.eq(#s.events >= 0, true, "events")
  end
  t.eq(stars, 1, "one Star space (where the Star is)")
  return lucky
end

local function briefing_test(name, enabled, connected, address, expected)
  return {name = "ai_decide.briefing_" .. name, state = "mp3/chilly/turn1", frames = 1200,
    config = all_ai {ai_decide = true, decide_wait = true, superstars_minigames = enabled,
                     connect_to_bingo = connected, bingo_url = address},
    run = function()
      all_cpu()
      game.players[0].items[0] = game.ITEM.DUELING_GLOVE
      test.sent("decide")
      local function check(reason)
        local q = next_question({}, 600)
        t.eq(q.superstars_minigames, expected, reason)
        t.check(q.bingo == nil and q.bingo_url == nil, "no room address on questions")
        return q.id
      end
      local id = check("initial question")
      if not expected then return end
      test.message(json.encode(json.object {type = "hello"}), "decide")
      t.eq(check("after reconnect"), id, "same pending question")
      local file = "TestStates/ai-briefing.st"
      t.check(test.save_state(file, false), "save pending decision")
      t.wait(15)
      test.sent("decide")
      t.load_state(file)
      t.eq(check("after load"), id, "restored pending question")
    end}
end

-- The other players are human spectators. Both requests must survive past
-- the solo CPU's automatic start, whichever reply reaches the game first.
local function mixed_item(name, scene, first, levels, practice)
  return {name = "ai_decide." .. name, state = "mp3/items_on_final_turn/item_space",
    config = all_ai {ai_decide = true, decide_wait = true, decide_levels = levels, increase_item_game_variety = true},
    frames = practice and 14000 or 9000, seconds = 60, run = function()
      local p = game.players[0]
      p.flags, p.cpuDifficulty = p.flags | 1, 3
      for i = 1, 3 do game.players[i].flags = game.players[i].flags & ~1 end
      local flags, port = p.flags, p.controller
      mem.set_u8(0x800CD06E, 0)
      local skip = levels and 0 or 1
      mem.set_u8(0x800CD06B, skip)
      test.on_exec(0x800FE478, function() gpr.v0 = 2 end)
      test.sent("decide")
      t.wait_until(function() return game.scene() == game.SCENE.MINIGAME_RULES end, "rules", 1800)
      mem.set_u8(0x800CD068, scene)
      local asked, used = {}, {}
      local function drain()
        for _, text in ipairs(test.sent("decide")) do
          local m = json.decode(text)
          if m.type == "question" then
            t.eq(m.player, 1, "only the solo player is asked")
            t.check(not asked[m.kind] or asked[m.kind].id == m.id, "one request per decision")
            asked[m.kind] = m
          elseif m.type == "answered" then
            t.eq(m.by, "ai", "no CPU fallback for " .. m.id)
            used[m.id] = m.choice
          end
        end
      end
      local function hold()
        for frame = 1, 720 do
          if frame % 60 == 0 then t.hold(0, t.PAD.START) end
          if frame % 60 == 3 then t.release(0) end
          t.wait(1)
          drain()
          t.eq(game.scene(), game.SCENE.MINIGAME_RULES, "pending reply keeps the help screen open")
        end
        t.release(0)
      end
      hold()
      t.check(asked.item_game ~= nil, "item target offered")
      t.eq(asked.minigame_level ~= nil, levels, "difficulty offered")
      local target = game.data.itemMinigameItems[2]
      local function reply(kind)
        answer(asked[kind], kind == "item_game" and 2 or 1)
      end
      if practice then
        answer(asked.item_game, 7)
        hold()
        answer(asked.minigame_level, 2)
        t.wait_until(function() drain(); return game.scene()==scene end,"practice started",900)
        t.eq(p.cpuDifficulty,1,"practice difficulty")
        t.eq(p.flags,flags,"practice CPU restored")
        asked={}
        t.wait_until(function() return game.scene()==112 end,"return from practice",3500)
        hold()
        t.check(asked.item_game.practice_result~=nil,"target sees practice")
        t.eq(asked.minigame_level.practice_result,asked.item_game.practice_result,"same result")
        t.eq(p.cpuDifficulty,3,"fresh starting level")
        target=game.data.itemMinigameItems[2]
      end
      reply(first)
      if levels then
        hold()
        reply(first == "item_game" and "minigame_level" or "item_game")
      end
      t.wait_until(function() drain(); return game.scene() == scene end, "starts after all answers", 900)
      t.eq(p.flags, flags, "CPU restored")
      t.eq(p.controller, port, "controller restored")
      t.eq(mem.u8(0x800CD06B), skip, "explanation preference restored")
      t.eq(p.cpuDifficulty, levels and 2 or 3, "plays at selected level")
      for i = 1, 3 do t.eq(game.players[i].flags & 1, 0, "spectators stay human") end
      t.wait_until(function() drain(); return game.is_board_scene(game.scene()) end, "board", 4500)
      if levels then t.eq(used[asked.minigame_level.id], 1, "level applied") end
      t.eq(used[asked.item_game.id], 2, "target applied")
      if scene ~= game.SCENE.BOBBING_BOW_LOONS then
        t.wait_until(function() return p.items[0] >= 0 end, "item delivered", 1200)
        t.eq(p.items[0], target, "received selected item")
      end
      t.eq(p.cpuDifficulty, 3, "original difficulty restored")
    end}
end

-- A human still starts their own game. With waiting disabled an AI's
-- automatic start must also work if the server never answers.
local function unheld_item(human)
  return {name = human and "ai_decide.human_item" or "ai_decide.no_wait_item",
    state = "mp3/items_on_final_turn/item_space",
    config = all_ai {ai_decide = true, decide_wait = human, decide_levels = true},
    frames = 4000, seconds = 40, run = function()
      all_cpu()
      local p = game.players[0]
      p.cpuDifficulty = 3
      if human then p.flags = p.flags & ~1 end
      mem.set_u8(0x800CD06E, 0)
      mem.set_u8(0x800CD06B, 0)
      test.on_exec(0x800FE478, function() gpr.v0 = 2 end)
      test.sent("decide")
      t.wait_until(function()
        if human then t.hold(p.controller, test.frame() % 10 < 3 and t.PAD.A or 0) end
        return game.scene() == game.SCENE.MINIGAME_RULES
      end, "stop the roulette and reach the rules", 1800)
      if human then t.release(p.controller) end
      mem.set_u8(0x800CD068, game.SCENE.DORRIE_DIP)
      if human then
        t.wait(720)
        local seen=0
        for _,raw in ipairs(test.sent("decide")) do
          local m=json.decode(raw)
          if m.type=="foe-window" then
            t.note("FOE ",raw)
            seen=seen+1
            t.eq(m.seats[1],"human","human asker")
            t.eq(#m.choices,5,"five possible prizes")
          end
          t.check(m.type~="question","no AI control")
        end
        t.eq(seen,1,"one request opportunity")
        test.message(json.encode(json.object{type="foe-notice",asker=1,foe=2}),"decide")
        t.wait(200)
        t.screenshot("foe notice")
        t.eq(game.scene(), game.SCENE.MINIGAME_RULES, "still waiting for human START")
        t.press(p.controller, t.PAD.START)
      end
      t.wait_until(function() return game.scene() == game.SCENE.DORRIE_DIP end, "starts without answers", 1200)
      t.eq(p.flags & 1, human and 0 or 1, "player control unchanged")
      local asked = {}
      for _, text in ipairs(test.sent("decide")) do
        local m = json.decode(text)
        if m.type=="foe-close" then asked.closed=true end
        if m.type == "question" then asked[m.kind] = true end
      end
      t.eq(asked.closed==true,human,"window ends on START")
      t.eq(asked.item_game ~= nil, not human, "item target only for CPU")
      t.eq(asked.minigame_level ~= nil, not human, "level only for CPU")
    end}
end

local room = "ws://127.0.0.1:9/test"
M.tests = {
  unheld_item(true),
  unheld_item(false),
  mixed_item("mixed_practice", game.SCENE.DORRIE_DIP, "minigame_level", true, true),
  mixed_item("mixed_dorrie", game.SCENE.DORRIE_DIP, "minigame_level", true),
  mixed_item("mixed_swipe", game.SCENE.SWING_N_SWIPE, "item_game", true),
  mixed_item("mixed_target", game.SCENE.HEY_BATTER_BATTER, "item_game", false),
  mixed_item("mixed_level", game.SCENE.BOBBING_BOW_LOONS, "minigame_level", true),
  briefing_test("superstars", true, true, room, true),
  briefing_test("mp3", false, true, room, false),
  briefing_test("disconnected", true, false, room, false),
  briefing_test("no_room", true, true, "", false),
  -- The board as the game has it, to the decider (the paths tool's board): sent on the board with its code, again
  -- when a space changes (without the code), and every question's Star space is the board's STAR
  -- With event_log loaded, every message says the game: event_log's game id (the match server's), and when it comes or
  -- changes, the board is sent again with it
  {name = "ai_decide.game_id", config = all_ai {ai_decide = true, decide_wait = false, event_log = true},
   state = "mp3/chilly/turn1", frames = 60 * 60, run = function()
    boards = {}
    local log = state_of("event_log.event_log")
    t.check(log ~= nil, "event_log's state")
    log.game_id = "test-game-1"
    local function stamped(id)
      for _, m in ipairs(board_messages()) do if m.game == id then return true end end
      return false
    end
    t.wait_until(function() return stamped("test-game-1") end, "a board message with the game id", 60 * 5)
    log.game_id = "test-game-2" -- (another game's state loaded)
    t.wait_until(function() return stamped("test-game-2") end, "the board again, with the new id", 60 * 5)
  end},

  {name = "ai_decide.board_report", config = all_ai {ai_decide = true, decide_wait = false, lucky_spaces = true},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 3, seconds = 300, run = function()
    boards = {}
    t.wait_until(function() return #board_messages() > 0 end, "a board message", 60 * 10)
    local first = board_messages()[1]
    note_board("chilly", first)
    check_board(first)
    -- (the Lucky Spaces: once the mods have picked them, if not in the first)
    local function lucky_in(m)
      for _, s in ipairs(m.spaces) do if s.type == "LUCKY" then return true end end
      return false
    end
    t.wait_until(function()
      for _, m in ipairs(board_messages()) do if lucky_in(m) then return true end end
      return false
    end, "Lucky Spaces as LUCKY", 60 * 10)
    -- a space changed (a Blue Space made Red): sent again, without the code
    local before = #board_messages()
    local blue
    for _, s in ipairs(first.spaces) do if s.type == "BLUE" and blue == nil then blue = s.index end end
    game.space(blue).type = 2
    t.wait_until(function() return #board_messages() > before end, "the board again", 60 * 5)
    local again = board_messages()[#board_messages()]
    t.eq(again.spaces[blue + 1].type, "RED", "the changed space")
    t.check(again.code == nil, "no code the second time")
    -- a space that reads differently for under a second (as the mods' spaces do while a board loads): nothing sent
    before = #board_messages()
    game.space(blue).type = 1
    t.wait(40)
    game.space(blue).type = 2
    t.wait(60 * 3)
    t.eq(#board_messages(), before, "no board for a change that lasts under a second")
    -- the decider's hello: all of it again, with the code
    before = #board_messages()
    test.message(json.encode(json.object {type = "hello"}), "decide")
    t.wait_until(function() return #board_messages() > before end, "the board after hello", 60 * 2)
    t.check(board_messages()[#board_messages()].code ~= nil, "the code after hello")
    note_board("chilly_hello", board_messages()[#board_messages()])
  end},

  -- With the mods' spaces on, two turns of play (minigames between, so the board loads again): no space is reported
  -- changed and then back within a few seconds (a load's passing read of the game's own types)
  {name = "ai_decide.board_steady", config = all_ai {ai_decide = true, decide_wait = false, lucky_spaces = true,
                                       extra_spaces = true, red_space_ratio = 0.15, game_guy_space_ratio = 0.15},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 30, seconds = 900, run = function()
    all_cpu()
    boards = {}
    local frames, seen = {}, {}
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "board" then
          boards[#boards + 1] = m
          frames[#boards] = emu.frame()
        elseif ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then
          seen[key(m)] = true
          answer(m, m.choices and 0 or m.min)
        end
      end
      return game.data.currentTurn >= 3
    end, "turn 3", 60 * 60 * 25)
    local back = 0
    for k = 3, #boards do
      local a, b, c = boards[k - 2], boards[k - 1], boards[k]
      if a.board == c.board and frames[k] - frames[k - 1] < 60 * 5 then
        for i, s in ipairs(b.spaces) do
          if s.type ~= a.spaces[i].type and c.spaces[i].type == a.spaces[i].type then back = back + 1; break end
        end
      end
    end
    t.note(#boards, " board messages by T", game.data.currentTurn)
    t.eq(back, 0, "changes taken back within 5 s")
  end},

  -- Deep Bloober Sea (the state event_log's tests make): its board, for the server to match against its stock files
  {name = "ai_decide.board_report_dbs", config = all_ai {ai_decide = true, decide_wait = false, lucky_spaces = true},
   state = "mp3/boards/dbs", frames = 60 * 60 * 5, seconds = 400, run = function()
    boards = {}
    t.wait_until(function() return #board_messages() > 0 and game.data.currentBoard == 1 end, "a board message", 60 * 60 * 4)
    t.wait(60 * 5) -- (the mods' spaces)
    board_messages()
    local m = boards[#boards]
    t.eq(m.board, 1, "Deep Bloober Sea")
    t.eq(#m.spaces, 138, "its spaces")
    note_board("dbs", m)
  end},

  -- The same on a PartyPlanner64 board (Seasonal Woodland): its own spaces and code
  {name = "ai_decide.board_report_custom", config = all_ai {ai_decide = true, decide_wait = false},
   rom = "mp3_seasonal_woodland", state = "mp3/sharper_custom_board_maps/sw_turn1", frames = 60 * 60 * 3, seconds = 300, run = function()
    boards = {}
    t.wait_until(function() return #board_messages() > 0 end, "a board message", 60 * 30)
    local m = board_messages()[1]
    check_board(m)
    note_board("woodland", m)
  end},

  -- Every question that comes up in a few turns, answered all ways round (the last choice, then the first, ...), with
  -- event_log on as in a match (it watches the same menus)
  {name = "ai_decide.board", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = true, event_log = true,
                                      double_coin_minigames = true},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 90, seconds = 1500, run = function()
    all_cpu()
    mem.set_u8(0x800CD06E, 0) -- (the CPUs' minigames shown: their levels are asked)
    play_board(6)
  end},

  -- Only Mario set to AI (P4 in this save): only Mario is asked, and the other CPUs play on by themselves (the game
  -- never waits for them)
  {name = "ai_decide.one_character", config = {ai_decide = true, decide_wait = true, decide_levels = true,
                                               ai_mario_on = true, ai_mario_provider = "OpenAI",
                                               ai_mario_cap = "Medium"},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 45, seconds = 1200, run = function()
    all_cpu()
    mem.set_u8(0x800CD06E, 0)
    local seen, n, others, kinds, wrong_ai = {}, 0, {}, {}, nil
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then
          seen[key(m)] = true
          n = n + 1
          kinds[#kinds + 1] = "P" .. m.player .. " " .. m.character .. " " .. m.kind
          if m.character ~= "MARIO" then others[#others + 1] = m.id end
          if not (m.ai and m.ai.provider == "openai" and m.ai.cap == "medium") then wrong_ai = m.id end
          answer(m, 0)
        end
      end
      return game.data.currentTurn >= 3
    end, "turn 3", 60 * 60 * 40)
    t.note(n, " questions by T", game.data.currentTurn, ": ", table.concat(kinds, ", "))
    t.check(#others == 0, "only Mario was asked (others: " .. table.concat(others, " ") .. ")")
    t.check(n > 0, "Mario was asked")
    t.check(wrong_ai == nil, "each question says Mario's provider and largest model (not " .. tostring(wrong_ai) .. ")")
  end},

  -- The same on a PartyPlanner64 board (Seasonal Woodland): the junctions and menus are the generic ones, nothing of
  -- the board's own
  {name = "ai_decide.custom_board", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = true},
   rom = "mp3_seasonal_woodland", state = "mp3/sharper_custom_board_maps/sw_turn1", frames = 60 * 60 * 60, seconds = 1200, run = function()
    all_cpu()
    mem.set_u8(0x800CD06E, 0)
    t.wait_until(function() return game.is_board_scene(game.scene()) end, "the board", 60 * 30)
    t.wait(60)
    t.check(game.custom_board(), "a custom board")
    play_board(4)
  end},

  -- A duel by the Dueling Glove: P1 uses it (the item question), picks the last opponent offered (the game's menu),
  -- wagers the most; only the two duelists' levels are asked, and the duel is played
  {name = "ai_decide.duel", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = true},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 10, seconds = 600, run = function()
    all_cpu()
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 0)
    for i = 0, 3 do
      game.players[i].coins = 20
      game.players[i].cpuDifficulty = 3
    end
    game.players[0].items[0] = game.ITEM.DUELING_GLOVE
    -- (what came before the state loaded: the last test's rules screen, when this runs after another test)
    t.wait(5)
    test.sent("decide")
    local seen, asked, opponent, duel = {}, {}, nil, nil
    t.wait_until(function()
      local s = game.scene()
      if game.minigame_type and s >= 1 and s <= 64 and game.minigame_type(s) == game.MINIGAME_TYPE.DUEL then duel = s end
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then
          seen[key(m)] = true
          asked[#asked + 1] = m
          t.note(string.format("%s %s P%d: %s%s: %s", m.id, m.kind, m.player, m.speaker and (m.speaker .. ": ") or "",
                               text_of(m), m.choices and labels(m) or (m.min .. ".." .. m.max)))
          local choice = 0
          if m.kind == "item_use" then
            for i, c in ipairs(m.choices) do if c.item == "Dueling Glove" then choice = i - 1 end end
          elseif m.kind == "menu" and m.player == 1 and opponent == nil and text_of(m):find("opponent") then
            choice = #m.choices - 2 -- (the last player named)
            local name = label_of(m.choices[choice + 1])
            -- (a player's name in a menu is who they are, "P3 Luigi", from the game's own argument: not the name shown)
            opponent = tonumber(name:match("^P(%d) "))
            t.check(opponent ~= nil, "the opponent's entry names the player: " .. name)
            t.note("the opponent picked: ", name, " = P", tostring(opponent))
          elseif m.kind == "duel_wager" then
            choice = m.max
          elseif m.kind == "menu" then
            choice = #m.choices - 1
          end
          answer(m, choice)
        end
      end
      return duel ~= nil
    end, "the duel", 60 * 60 * 6)
    t.note("duel: ", game.SCENE_NAMES[duel], ", P1 against P", tostring(opponent))
    local levels = {}
    for _, m in ipairs(asked) do if m.kind == "minigame_level" then levels[#levels + 1] = "P" .. m.player end end
    t.note("levels asked: ", table.concat(levels, " "))
    t.eq(table.concat(levels, " "), "P1 P" .. tostring(opponent), "the duelists' levels asked")
    -- (the level question tells the duel: the opponent and the wager, 20 each: the most, answered above)
    for _, m in ipairs(asked) do
      if m.kind == "minigame_level" then
        t.note(m.id, ": ", text_of(m))
        t.eq(m.minigame and m.minigame.wager, 20, m.id .. ": the wager told")
      end
    end
  end},

  -- (probe) Winner's Wheel with its stop countdown set to the test's argument: which slot it stops on
  {name = "ai_decide.probe_wheel", config = {ai_decide = false},
   state = "mp3/items_on_final_turn/item_space", frames = 60 * 60 * 10, seconds = 600, run = function()
    all_cpu()
    for i = 0, 3 do game.players[i].cpuDifficulty = 3 end
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 0)
    test.on_exec(0x800FE478, function() gpr.v0 = 2 end)
    local slots
    test.on_exec(0x801075A0, function()
      if game.scene() ~= game.SCENE.WINNERS_WHEEL then return end
      slots = {}
      for j = 0, 5 do slots[j] = mem.s32(0x8010A468 + 4 * j) end
      local c = tonumber((t.arg() or ""):match("^(%d+)"))
      t.note("cpu slot ", gpr.s1, ", countdown ", mem.s32(0x8010A490), " -> ", tostring(c))
      if c then mem.set_u32(0x8010A490, c) end
    end)
    local function wheel() return mem.u32(mem.u32(0x8010A4C0) + 92) end
    local coast = tonumber((t.arg() or ""):match(",(%d+)")) -- (the stop's draw forced: 0, 3 or 6 = no, 40 or 80 coast)
    test.on_exec(0x80108F30, function()
      if game.scene() == game.SCENE.WINNERS_WHEEL and coast then gpr.v0 = coast end
    end)
    local angles = {}
    test.on_exec(0x80106114, function()
      if game.scene() ~= game.SCENE.WINNERS_WHEEL then return end
      local ring = mem.u32(mem.u32(0x8010A49C) + 92)
      angles[#angles + 1] = string.format("%d:%.0f/%.0f", mem.s32(0x8010A490), mem.f32(wheel() + 4), mem.f32(ring + 16))
    end)
    test.on_exec(0x80108FBC, function()
      if game.scene() ~= game.SCENE.WINNERS_WHEEL then return end
      test.vars().stop = string.format("pressed at %.0f, stops at %.0f", mem.f32(gpr.s0 + 4), mem.f32(gpr.s0 + 152))
      local ring = mem.u32(mem.u32(0x8010A49C) + 92)
      t.note(string.format("ring at the press %.1f", mem.f32(ring + 16)))
    end)
    test.on_exec(0x801080F4, function()
      if game.scene() ~= game.SCENE.WINNERS_WHEEL then return end
      test.vars().computed = string.format("wheel %.1f ring %.1f -> slot %d", mem.f32(gpr.s1 + 4), mem.f32(gpr.s3 + 16),
                                           gpr.a0)
    end)
    test.on_exec(0x80106198, function()
      if game.scene() ~= game.SCENE.WINNERS_WHEEL or test.vars().slot then return end
      test.vars().slot = mem.s32(0x8010A480)
      t.note("WHEEL ", test.vars().stop, ": slot ", mem.s32(0x8010A480), "; last computed ", test.vars().computed)
    end)
    local switched = false
    t.wait_until(function()
      if game.scene() == game.SCENE.MINIGAME_RULES and not switched then
        switched = true
        mem.set_u8(0x800CD068, 59)
      end
      return slots ~= nil and game.is_board_scene(game.scene())
    end, "the wheel and the board", 60 * 60 * 4)
    t.wait_until(function() return game.players[0].items[0] >= 0 end, "P1's item", 60 * 10)
    local item, got = game.players[0].items[0], "none"
    for j = 0, 5 do if slots[j] == item then got = j end end
    t.note(string.format("RESULT countdown %s: item %d = slot %s (slots %d,%d,%d,%d,%d,%d)", tostring(t.arg()), item,
                         got, slots[0], slots[1], slots[2], slots[3], slots[4], slots[5]))
  end},

  -- An item minigame (the item space's event forced to one, CPUs' minigames shown, rules shown): its item and every
  -- CPU's level are asked on the rules screen; the levels answered are played, and the players' own come back after
  {name = "ai_decide.item_game", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = true,
                                           increase_item_game_variety = true},
   state = "mp3/items_on_final_turn/item_space", frames = 60 * 60 * 10, seconds = 600, run = function()
    all_cpu()
    for i = 0, 3 do game.players[i].cpuDifficulty = 3 end
    mem.set_u8(0x800CD06E, 0) -- (show_com_minigames: shown)
    mem.set_u8(0x800CD06B, 0) -- (show_minigame_explanations: shown)
    test.on_exec(0x800FE478, function() gpr.v0 = 2 end) -- (the item space's MBRand(5): an item minigame)
    -- ("aim": Winner's Wheel without its misses, the CPU's timing error 0 and the usual 40-degree coast, so it lands
    -- where it was aimed)
    local aim = (t.arg() or ""):find("aim") ~= nil
    test.on_exec(0x80107550, function()
      if aim and game.scene() == game.SCENE.WINNERS_WHEEL then gpr.v0 = gpr.s0 end -- (rand % 2s - s = 0)
    end)
    test.on_exec(0x80108F30, function()
      if aim and game.scene() == game.SCENE.WINNERS_WHEEL then gpr.v0 = 6 end
    end)
    test.on_exec(0x80107554, function()
      if game.scene() ~= game.SCENE.WINNERS_WHEEL then return end
      local m = {}
      for j = 0, 5 do m[#m + 1] = mem.s32(0x8010A468 + 4 * j) end
      t.note("wheel: s1 ", gpr.s1, ", slots ", table.concat(m, ","))
    end)
    test.on_exec(0x80105F08, function()
      if game.scene() == game.SCENE.HEY_BATTER_BATTER then
        t.note(string.format("Hey Batter target %d", mem.s16(0x80109ED6)))
      end
    end)
    local seen, asked, levels, index, aimed = {}, {}, {}, nil, nil
    -- Dorrie can miss even at Super Hard. Check the selected slot before
    -- the vanilla miss roll, and the resulting command before the dive.
    local dip_result
    test.on_exec(0x80109A54, function()
      if game.scene() ~= game.SCENE.DORRIE_DIP then return end
      t.eq(mem.s32(0x8010A208 + 4 * gpr.s0), aimed, "Dorrie target before miss roll")
      t.note("Dorrie miss roll ", gpr.v0 % 100)
    end)
    test.on_exec(0x80109B00, function()
      if game.scene() ~= game.SCENE.DORRIE_DIP then return end
      dip_result = gpr.s0 == mem.s32(0x8010A200) and -1 or aimed
    end)
    local late, late_q = (t.arg() or ""):find("late") ~= nil, nil
    t.wait_until(function()
      if game.scene() == game.SCENE.MINIGAME_RULES and index == nil then
        index = mem.s8(0x800CD068)
        local want = tonumber((t.arg() or ""):match(",(%d+)"))
        if want then mem.set_u8(0x800CD068, want) end -- (another item minigame: its number)
      end
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then
          seen[key(m)] = true
          asked[m.kind] = (asked[m.kind] or 0) + 1
          t.note(string.format("%s %s P%d: %s: %s", m.id, m.kind, m.player, text_of(m), labels(m)))
          -- Default to the last offered item and play at Hard.
          local choice = 0
          if m.kind == "item_game" then
            local k = tonumber((t.arg() or ""):match("^(%d+)")) or 4
            choice, aimed = k, game.data.itemMinigameItems[k]
          end
          if m.kind == "minigame_level" then choice = 1 end
          if m.kind == "minigame_level" then levels[m.player - 1] = 3 - choice end
          if m.kind == "item_game" and late then
            late_q = {m = m, choice = choice, at = emu.frame()} -- (answered 20 s on: the rules screen waits)
          else
            answer(m, choice)
          end
        end
      end
      if late_q and emu.frame() - late_q.at >= 60 * 20 then
        t.eq(game.scene(), game.SCENE.MINIGAME_RULES, "the rules screen waited for the item (20 s)")
        t.check(game.players[0].flags & 1 == 0, "P1 is a person while the item is asked")
        answer(late_q.m, late_q.choice)
        late_q = nil
      end
      return game.scene() >= game.SCENE.WINNERS_WHEEL and game.scene() <= game.SCENE.SWING_N_SWIPE
    end, "the item minigame", 60 * 60 * 3)
    for _, text in ipairs(test.sent("decide")) do
      local ok, m = pcall(json.decode, text)
      if ok and m.type == "answered" then t.note(text) end
    end
    local scene = game.scene()
    t.note("minigame: ", game.SCENE_NAMES[scene], ", the rules screen's index ", tostring(index))
    t.eq(asked.item_game, 1, "one target question")
    t.check(asked.minigame_level == 1, "only P1's level was asked: " .. tostring(asked.minigame_level))
    t.check(game.players[0].flags & 1 == 1, "P1 is a CPU again for the game")
    t.wait(30)
    for i = 0, 3 do
      t.check(game.players[i].cpuDifficulty == (levels[i] or 3),
              string.format("P%d plays at %d (answered %s)", i + 1, game.players[i].cpuDifficulty, tostring(levels[i])))
    end
    t.wait_until(function() return game.is_board_scene(game.scene()) end, "the board again", 60 * 60 * 3)
    for i = 0, 3 do t.check(game.players[i].cpuDifficulty == 3, "P" .. (i + 1) .. "'s own level is back") end
    -- (the item, given on the board: the one aimed for, Super Hard at Hey, Batter, Batter! never misses)
    t.wait_until(function() return game.players[0].items[0] >= 0 or game.data.currentPlayerIndex ~= 0 end,
                 "P1's item", 60 * 30)
    t.note("P1's item: ", game.players[0].items[0], " (aimed for ", aimed, ")")
    if scene == game.SCENE.DORRIE_DIP then
      t.eq(game.players[0].items[0], dip_result, "Dorrie prize after miss roll")
    elseif scene ~= game.SCENE.BOBBING_BOW_LOONS and (aim or scene ~= game.SCENE.WINNERS_WHEEL) then
      t.eq(game.players[0].items[0], aimed, "P1's item")
    end
  end},

  -- An item that can do nothing now (arg: BARTER_BOX, PLUNDER_CHEST, BOO_BELL, DUELING_GLOVE or CELLULAR_SHOPPER, held
  -- by P1 with no coins and nobody else holding items or coins): it's still offered, and when the AI picks it the
  -- game goes on to P1's roll, the item gone (thrown away) or kept, but never stuck
  {name = "ai_decide.useless_item", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = false},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 4, seconds = 300, run = function()
    all_cpu()
    local name = (t.arg() or ""):match("^(%u[%u_]*)") or "BARTER_BOX"
    for i = 0, 3 do
      game.players[i].coins = 0
      for k = 0, 2 do game.players[i].items[k] = -1 end
    end
    game.players[0].items[0] = game.ITEM[name]
    t.wait(5)
    test.sent("decide")
    local offered, rolled = false, false
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "question" then
          t.note(string.format("%s %s P%d: %s: %s", m.id, m.kind, m.player, text_of(m), m.choices and labels(m) or ""))
          local choice = m.choices and #m.choices - 1 or m.min or 0
          if m.kind == "item_use" and m.player == 1 then offered = true; choice = 1 end
          answer(m, choice)
        end
      end
      if mem.s32(0x800D41C0) > 0 and game.data.currentPlayerIndex == 0 then rolled = true end
      return rolled
    end, "P1's roll", 60 * 60 * 3)
    t.check(offered, name .. " was offered")
    t.note(name, ": P1 rolled; P1's items now ", game.players[0].items[0], ",", game.players[0].items[1])
  end},

  -- A Game Guy game (the item space's minigame switched to the one numbered by the test's argument, one more than game.MINIGAME's: 67 Roulette,
  -- 68 Lucky 7, 69 Magic Boxes, 70 Sweet Surprise): every question that comes is answered (the last choice), and the game ends back on the board.
  -- "late": the bet answered 15 seconds after it's asked (the rules screen waits for it: used). Game Guy's "hear the
  -- rules?" is declined locally, including the differently worded Lucky 7 tutorial.
  {name = "ai_decide.game_guy", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = false, event_log = true},
   state = "mp3/items_on_final_turn/item_space", frames = 60 * 60 * 10, seconds = 600, run = function()
    all_cpu()
    game.players[0].coins = 40
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 0)
    test.on_exec(0x800FE478, function() gpr.v0 = 2 end)
    local want = tonumber((t.arg() or ""):match("^(%d+)")) or game.MINIGAME.GAME_GUYS_ROULETTE
    local seen, switched, played, pending, coins, steps = {}, false, nil, nil, 40, {}
    local late = (t.arg() or ""):match("late") ~= nil
    local bet = (t.arg() or ""):match("bet") ~= nil -- (the bet taken from P1's coins, as on a Game Guy space)
    local never = false
    local tutorial, declined = nil, false
    local bet_id, bet_by = nil, nil -- (late: the bet's question, and who its answer came from)
    test.on_exec(0x801060B0, function()
      if game.scene() == game.SCENE.GAME_GUYS_ROULETTE then t.note("roulette bet ", mem.u16(0x8010AB52)) end
    end)
    -- (Magic Boxes: the round the player stops after, as the game reads it; Lucky 7: each "roll again?" pick, and the step)
    test.on_exec(0x80105E74, function()
      if game.scene() == game.SCENE.GAME_GUYS_MAGIC_BOXES then t.note("magic boxes: stops after round ", gpr.v0) end
    end)
    test.on_exec(0x801075B0, function()
      if game.scene() == game.SCENE.GAME_GUYS_LUCKY_7 then
        t.note("lucky 7: D776 ", mem.u16(0x8010D776), ", D774 ", mem.u16(0x8010D774), ", ", gpr.s2 == 0 and "again" or "stop",
               " (choice: ", gpr.s4, ")")
      end
    end)
    local sweetPick, checkedPick
    test.on_exec(0x80106A7C, function()
      if game.scene() == game.SCENE.GAME_GUYS_SWEET_SURPRISE and not checkedPick then
        checkedPick = mem.u16(0x8010CF6A)
      end
    end)
    t.wait_until(function()
      if game.scene() == game.SCENE.MINIGAME_RULES and not switched then
        switched = true
        mem.set_u8(0x800CD068, want)
      end
      if game.scene() >= game.SCENE.GAME_GUYS_ROULETTE and game.scene() <= game.SCENE.GAME_GUYS_SWEET_SURPRISE then
        if bet and played == nil then
          -- ("bet": as a Game Guy space plays it, all P1's coins taken as the bet: the questions must say so)
          game.players[0].gameCoinsExtra, game.players[0].coins, coins = 40, 0, 0
        end
        played = game.scene()
        if game.players[0].coins ~= coins then
          coins = game.players[0].coins
          t.note("P1's coins: ", coins)
        end
      end
      -- Check the actual confirmed choice as well as the absence of a model question.
      for _, text in ipairs(test.sent("log")) do
        local ok, e = pcall(json.decode, text)
        if ok and type(e) == "table" then
          if e.m == 11009 or e.m == 11265 or e.m == 11521 or e.m == 11777 then
            tutorial = e.m
          elseif tutorial and e.confirmed then
            t.eq(e.choice, 1, "declined Game Guy tutorial " .. tutorial)
            tutorial, declined = nil, true
          end
        end
        if text:find('"lucky7"', 1, true) then steps[#steps + 1] = text; t.note("LOG ", text) end
      end
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" then
          if m.type == "question" and not seen[key(m)] then
            seen[key(m)] = true
            t.note(string.format("%s %s P%d (%s): %s%s: %s", m.id, m.kind, m.player, game.SCENE_NAMES[game.scene()],
                                 m.speaker and (m.speaker .. ": ") or "", text_of(m), labels(m)))
            if m.kind == "menu" and text_of(m):find("Dice Block again", 1, true) then
              t.check(m.step ~= nil and m.game_guy_step ~= nil, m.id .. " says where both stand")
            end
            t.check(m.id ~= "rules" and not text_of(m):find("hear the rules", 1, true)
                    and not text_of(m):find("hear how this game works", 1, true), m.id .. ": no tutorial question")
            if bet and m.kind == "menu" then
              t.eq(m.game_guy_bet, 40, m.id .. " says what was bet")
            end
            if m.kind == "sweet_surprise" then
              t.eq(game.scene(), game.SCENE.GAME_GUYS_SWEET_SURPRISE, "asked during Sweet Surprise")
              t.eq(#m.choices, 2, "just the two Chomps")
              t.eq(m.choices[1].times, 2, "Big Chomp")
              t.eq(m.choices[2].times, mem.u16(0x8010CF70), "Little Chomp's actual payout")
              sweetPick = (t.arg() or ""):match("little") and 1 or 0
              if (t.arg() or ""):match("shot") then
                t.wait(45)
                t.screenshot("Sweet Surprise tutorial")
              end
            end
            if (m.kind == "roulette_bet" or m.kind == "sweet_surprise") and never then
              t.note("the bet left unanswered")
            elseif (m.kind == "roulette_bet" or m.kind == "sweet_surprise") and late then
              bet_id = m.id
              t.wait(60 * 15)
              answer(m, sweetPick or 0)
              t.note("the bet answered after 15 seconds")
            else
              answer(m, m.kind == "sweet_surprise" and sweetPick or (m.kind == "roulette_bet" and 0 or #m.choices - 1))
            end
            if m.kind == "menu" and pending then
              t.wait(60)
              t.note("the bet answered late")
              answer(pending, 0)
              pending = nil
              t.wait(5)
              t.note("after: roulette bet ", mem.u16(0x8010AB52), ", sweet surprise pick ", mem.u16(0x8010CF6A))
            end
          elseif m.type == "answered" then
            t.note(text)
            if m.id == bet_id then bet_by = m.by end
          end
        end
      end
      return played ~= nil and game.is_board_scene(game.scene())
    end, "the Game Guy game and the board again", 60 * 60 * 8)
    t.wait(60 * 8)
    t.note("played ", game.SCENE_NAMES[played], "; P1 has ", game.players[0].coins, " coins (had 40)")
    t.check(declined, "a Game Guy tutorial was skipped")
    if played == game.SCENE.GAME_GUYS_SWEET_SURPRISE then
      t.check(sweetPick ~= nil, "Sweet Surprise bet asked")
      t.eq(checkedPick, sweetPick, "the CPU used the requested Chomp")
    end
    if late and bet_id then t.eq(bet_by, "ai", "the late bet was used (the rules menu waited for it)") end
    if want == game.MINIGAME.GAME_GUYS_LUCKY_7 then t.check(#steps >= 2, "event_log sent the Lucky 7 steps as they changed") end
  end},

  -- Inspect a save state copied into TestStates (arg: its file name, e.g. user-slot2.st): the players, the scene and
  -- screenshots as it runs on with every package's decision left to the CPUs (ai_decide off)
  {name = "ai_decide.inspect_state", config = {ai_decide = false}, frames = 60 * 60 * 3, seconds = 200,
   run = function()
    local name = t.arg()
    if name == nil or name == "" then
      t.note("(a tool: -Arg <a state in TestStates> to inspect one)")
      return
    end
    t.load_state("TestStates/" .. name)
    local function report(label)
      local d = game.data
      local list = {}
      for i = 0, 3 do
        local p = game.players[i]
        list[#list + 1] = string.format("P%d %s chain %d/%d (space %d) next %d/%d coins %d stars %d flags %X", i + 1,
          mp.CHARACTER_KEYS[p.character] or p.character, p.chain, p.chainIndex, where(i), p.nextChain, p.nextChainIndex,
          p.coins, p.stars, p.flags)
      end
      t.note(label, ": scene ", game.SCENE_NAMES[game.scene()] or game.scene(), ", turn ", d.currentTurn, "/",
             d.totalTurns, ", current P", d.currentPlayerIndex + 1, ", steps left ", mem.s32(STEPS_LEFT), "; ",
             table.concat(list, "; "))
    end
    report("loaded")
    t.screenshot("loaded")
    for k = 1, 6 do
      t.wait(120)
      report("+" .. (k * 2) .. " s")
      t.screenshot("+" .. (k * 2) .. " s")
    end
  end},

  -- A player's name in a menu (bingo_player_names: every card may be "Claude") is labeled by their place in the turn
  -- order and character, as "P2 Daisy"; two with that character: both; none: the character; a plain name stays
  {name = "ai_decide.player_label", config = all_ai {ai_decide = true}, state = "mp3/chilly/turn1", frames = 60,
   run = function()
    local decide = require "ai_decide"
    local daisy = 0
    for c, k in pairs(mp.CHARACTER_KEYS) do if k == "DAISY" then daisy = c end end
    local shown = mp.unformat_text(mp.format_text(game.text_color(daisy) .. "Claude<RESET>"))
    t.note("as the game shows it: ", shown)
    local p2 = function(c) return c == daisy and {"P2 Daisy"} or {} end
    t.eq(decide.player_label(shown, p2), "P2 Daisy", "a player")
    t.eq(decide.player_label(shown, function() return {"P2 Daisy", "P4 Daisy"} end), "P2 Daisy or P4 Daisy",
         "two with that character")
    t.eq(decide.player_label(shown, function() return {} end), "Daisy", "no player")
    t.eq(decide.player_label("Claude", p2), "Claude", "a plain name")
  end},

  -- A menu in a dialog (the Item Shop, from mp3/shop/walking; arg "baby": Baby Bowser's shop, else Toad's): it's asked
  -- once the hand is up, on the start entry, with who asks (the shopkeeper); the hand stays there while the question is
  -- open, then glides to the entry answered, and that entry is chosen. Each menu is answered with its last choice that
  -- isn't a "no" or "back" (so the shop goes on to its stock, and P1 buys its last item, the Item Bag).
  -- With event_log on (it hooks the same choice function, and logs each choice as it returns to its caller): one choice
  -- logged per menu, the entry answered.
  {name = "ai_decide.menu_hand", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = false,
                                           event_log = true},
   state = "mp3/shop/walking", frames = 60 * 60 * 3, seconds = 300, run = function()
    all_cpu()
    local baby = (t.arg() or ""):find("baby") ~= nil
    t.once(0x8010B7D0, function() gpr.v0 = baby and 0 or 1 end) -- (the shopkeeper's chance: 1 for Toad)
    local speaker = baby and "Baby Bowser" or "Toad"
    local coins = game.players[0].coins
    local function window(win) return mem.u32(0x800CC69C) + win * 0x27C end
    local calls = {} -- (each choice call: {win, start, value (its return)})
    test.on_exec(0x8005E1D8, function()
      local c = {win = gpr.a0 & 0xFFFF, start = gpr.a1 & 0xFF}
      calls[#calls + 1] = c
      t.once(gpr.ra & 0xFFFFFFFF, function()
        c.value = gpr.v0 & 0xFF
        if c.value >= 0x80 then c.value = c.value - 0x100 end
      end)
    end)
    local seen, menus = {}, 0
    while menus < 3 and game.data.currentPlayerIndex == 0 do
      local q
      t.wait_until(function()
        for _, text in ipairs(test.sent("decide")) do
          local ok, m = pcall(json.decode, text)
          if ok and type(m) == "table" and m.type == "question" and m.kind == "menu" and not seen[key(m)] then q = q or m end
        end
        return q ~= nil or game.data.currentPlayerIndex ~= 0
      end, "a menu", 60 * 60)
      if q == nil then break end
      seen[key(q)] = true
      menus = menus + 1
      local c = calls[#calls]
      local w = window(c.win)
      t.note(string.format("%s (%s): %s: %s", q.id, tostring(q.speaker), text_of(q), labels(q)))
      t.eq(q.speaker, speaker, q.id .. ": who asks")
      t.check(mem.s16(w + 0x6A) ~= -1 and mem.u8(w + 0x20) == 5, q.id .. ": the hand is up as it's asked")
      t.eq(mem.s8(w + 0x31), c.start, q.id .. ": the hand on the start entry")
      t.screenshot(q.id .. " asked")
      t.wait(HOLD)
      t.check(c.value == nil and mem.u8(w + 0x20) == 5, q.id .. ": still choosing while it's open")
      t.eq(mem.s8(w + 0x31), c.start, q.id .. ": the hand stayed on the start entry")
      t.screenshot(q.id .. " held")
      local choice = #q.choices - 1
      for i = #q.choices, 1, -1 do
        local label = q.choices[i].label:lower()
        if not label:find("^no") and not label:find("^back") then choice = i - 1; break end
      end
      answer(q, choice)
      local entry, glided
      t.wait_until(function()
        for _, text in ipairs(test.sent("decide")) do
          local ok, m = pcall(json.decode, text)
          if ok and type(m) == "table" and m.type == "answered" and m.id == q.id then entry = m.value end
        end
        if mem.s16(w + 0x9A) == 3 then glided = true end
        return c.value ~= nil
      end, q.id .. ": the choice made", 60 * 10)
      t.note(string.format("%s: answered %d (%s): entry %s; chosen %d%s", q.id, choice, q.choices[choice + 1].label,
                           tostring(entry), c.value, glided and ", the hand glided there" or ""))
      t.eq(c.value, entry, q.id .. ": the entry answered is chosen")
      if entry ~= c.start then t.check(glided, q.id .. ": the hand moved to it") end
      if q.choices[choice + 1].label:find("Item Bag") then break end -- (bought: the shop's done)
    end
    t.check(menus >= 2, "the shop's menus were asked: " .. menus)
    local logged, chosen = {}, {}
    for _, text in ipairs(test.sent("log")) do
      local ok, m = pcall(json.decode, text)
      if ok and type(m) == "table" and m.choice ~= nil then logged[#logged + 1] = tostring(m.choice) end
    end
    for _, c in ipairs(calls) do if c.value then chosen[#chosen + 1] = tostring(c.value) end end
    t.eq(table.concat(logged, " "), table.concat(chosen, " "), "event_log's choices: one per menu, the entries chosen")
    -- (and what was chosen is what happens: the Item Bag bought, its 30 coins paid)
    local items = 0
    t.wait_until(function() return game.players[0].coins <= coins - 30 end, "P1 paying 30 coins", 60 * 20)
    for k = 0, 2 do if game.players[0].items[k] >= 0 then items = items + 1 end end
    t.note("P1 paid 30 coins; items now ", items, " (the bag's)")
  end},

  -- (probe) Who speaks: each dialog window's portrait (its index) with the message it shows first, and a screenshot of
  -- each portrait the first time, while the CPUs play on (ai_decide off). Arg: "<state>[,<seconds>]", the state a
  -- recipe's name (mp3/...) or a file in TestStates; default mp3/chilly/turn1, 600 s. "key" for the state: P1 (from
  -- mp3/chilly/turn1) has a Skeleton Key and walks through the gate at space 123.
  {name = "ai_decide.probe_speakers", config = {ai_decide = false}, frames = 60 * 60 * 40, seconds = 2400,
   run = function()
    local state, seconds = (t.arg() or ""):match("^([^,]*),?(%d*)$")
    state = (state == nil or state == "") and "mp3/chilly/turn1" or state
    local key = state == "key"
    if key then state = "mp3/chilly/turn1" end
    if state:find("^mp3/") then t.load(state) else t.load_state("TestStates/" .. state) end
    all_cpu()
    if key then
      game.players[0].items[0] = game.ITEM.SKELETON_KEY
      for c = 0, mem.u16(CHAIN_COUNT) - 1 do
        for k = 1, mem.s16(mem.u32(CHAINS) + c * 8) - 1 do
          if chain_space(c, k) == 123 then
            local p = game.players[0]
            p.chain, p.chainIndex, p.nextChain, p.nextChainIndex = c, k - 1, c, k
          end
        end
      end
      local id
      id = test.on_write(STEPS_LEFT, "s32", function(steps)
        if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
        test.remove(id)
        return 3
      end)
    end
    mem.set_u8(0x800CD06E, 1) -- (the CPUs' minigames skipped)
    local pending, shots, seen = {}, {}, {}
    local function index(w) return (w - mem.u32(0x800CC69C)) // 0x27C end
    test.on_exec(0x800612B0, function()
      local p = gpr.s6 & 0xFFFF
      if p < 0x8000 then pending[index(gpr.s2 & 0xFFFFFFFF)] = p end
    end)
    test.on_exec(0x80061934, function() t.note("portrait changed: window ", gpr.a0 & 0xFFFF, " to ", gpr.a1 & 0xFFFF) end)
    test.on_exec(0x800365BC, function()
      if gpr.s2 == 0 then return end
      local text = mp.unformat_text((mem.bytes(gpr.s2, gpr.s1):gsub("%z+$", "")))
      for win, p in pairs(pending) do
        pending[win] = nil
        local line = string.format("portrait %d: %s", p, text:sub(1, 160))
        if not seen[line] then
          seen[line] = true
          t.note(line)
        end
        if not shots[p] then shots[p] = test.frame() + 45 end
      end
    end)
    local stop = test.frame() + 60 * ((tonumber(seconds) or 600))
    t.wait_until(function()
      for p, at in pairs(shots) do
        if at and test.frame() >= at then
          shots[p] = false
          t.screenshot("portrait " .. p)
        end
      end
      return test.frame() >= stop
    end, "the end", 60 * 60 * 40)
  end},

  -- DH3QWY, slot 3, turn 19. Daisy pays for a snowball on an 8 or
  -- declines and lands on the Happening Space on a 4. Arg "<roll>:<mode>".
  -- "jump" dodges immediately, "stay" rides to the end, "mixed" has Mario
  -- jump immediately and Daisy jump on the second stretch. Append ":person"
  -- to give Mario a human controller and check he never gets a CPU question.
  {name = "ai_decide.snowball_dh3qwy", config = all_ai {ai_decide = true, decide_wait = true, decide_levels = true,
                                                event_log = true}, -- (as in a match: both on)
   frames = 60 * 60 * 4, seconds = 300, run = function()
    t.load_state("TestStates/user-slot3.st")
    local arg = t.arg()
    local person = arg and arg:find("person") -- (Mario a person: he isn't asked)
    if person then game.players[3].flags = game.players[3].flags & ~1 end
    local roll, mode = ((arg == nil or arg == "") and "8:mixed" or arg):match("^(%d+):(%a+)")
    roll = tonumber(roll)
    require("ai_decide.board_dice").roll(2, roll)
    -- A ride can put Daisy back on the Snowman route during the same turn.
    -- Check each ball against its own questions, including both stretches.
    local seen, ball, roll_at, shots, next_game = {}, nil, nil, 0, false
    local function verify()
      if not ball then return end
      for p, q in pairs(ball.answers) do
        t.eq(q.contacts, math.min(q.rides + 1, q.stretches), "contacts for P" .. p)
      end
      if person then t.check(not ball.answers[4], "Mario (a person) wasn't asked") end
    end
    test.sent("log")
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local e = json.decode(text)
        if e.snow then
          verify()
          ball = {answers = {}, path = e.snow}
          t.note("snowball path ", e.snow, " from ", e.spaces)
        elseif e.action == "snow_contact" then
          roll_at = roll_at or test.frame()
          ball.started = true
          if not (person and e.p == 4) then
            local q = ball.answers[e.p]
            t.check(q ~= nil, "P" .. e.p .. " was asked before contact")
            t.eq(e.value, q.first + q.contacts, "stretch for P" .. e.p)
            t.eq(e.detail, q.contacts >= q.rides, "jump for P" .. e.p)
            q.contacts = q.contacts + 1
            t.note("P", e.p, e.detail and " jumps" or " rides", " on path ", e.value)
          end
        end
      end
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then
          seen[key(m)] = true
          local choice = 0
          if m.kind == "junction" then choice = #m.choices > 1 and 1 or 0 end
          -- A jump can leave both players on 24 for a duel. A ride
          -- can end on an item game. Both start after the snowball.
          if m.kind == "duel_wager" or m.kind == "minigame_level" or m.kind == "item_game" then
            next_game = true
            return true
          end
          if m.kind == "menu" and m.message == 513 then choice = roll >= 8 and 0 or 1 end
          if m.kind == "snowball" then
            local jump = mode == "jump" or (mode == "mixed" and m.character == "MARIO")
            choice = jump and 0 or (mode == "stay" and #m.choices - 1 or 1)
            t.check(ball and not ball.started, m.id .. ": asked before this ball rolls")
            t.eq(m.path, ball.path, "chosen direction")
            t.check(not ball.answers[m.player], "one question per ball for P" .. m.player)
            ball.answers[m.player] = {rides = choice, contacts = 0, stretches = #m.choices - 1,
                                      first = ball.path + (m.on == "top" and 0 or 1)}
          end
          t.note(string.format("%s %s P%d: %s%s: %s -> %d", m.id, m.kind, m.player, m.speaker and (m.speaker .. ": ") or "",
                               text_of(m), labels(m), choice))
          answer(m, choice)
        end
      end
      if roll_at and shots < 16 and (test.frame() - roll_at) % 20 == 0 then
        shots = shots + 1
        t.screenshot("roll " .. shots)
      end
      return game.data.currentPlayerIndex ~= 2
    end, "Daisy's turn to end", 60 * 60 * 3)
    verify()
    t.check(ball and ball.answers[3], "Daisy was asked too")
    if (mode == "mixed" or mode == "jump") and not person then t.eq(where(3), 24, "Mario jumped and kept his space") end
    if next_game then return end
    t.wait(60)
    t.screenshot("next turn")
    t.wait(120)
    t.screenshot("next turn +2 s")
  end},
}

return M
