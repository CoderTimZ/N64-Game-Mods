-- event_log: a whole all-CPU game on Chilly Waters (shortened to the turns given as the argument, 10 by default),
-- with every line the package sends written to the notes ("LOG {...}"), for the scorer to be built and checked against.
--   tools\test.ps1 mp3 event_log -Notes [-Arg 20]
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"

local M = {}

local function drain(lines)
  for _, text in ipairs(test.sent("log")) do
    lines.n = lines.n + 1
    t.note("LOG ", text)
  end
end

-- Toad's question: P1 (a CPU) walks 11 to the Item Space at 57, whose event is forced to Toad's (MBRand(5) -> 0)
local function toad_question()
  for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
  local STEPS_LEFT = 0x800D41C0
  local id
  id = test.on_write(STEPS_LEFT, "s32", function(steps)
    if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
    test.remove(id)
    return 11
  end)
  local forced = false -- (P1 lands on 57 at frame ~1019; MBRand(5) there picks the item space's event)
  test.on_exec(0x800EEF80, function()
    if not forced and test.frame() > 1010 and game.data.currentPlayerIndex == 0 and math.abs(fpr.f12 - 5.0) < 0.01 then
      forced = true
      t.once(gpr.ra & 0xFFFFFFFF, function() gpr.v0 = 0 end)
    end
  end)
end

-- 1v3 games: the round's minigame made the game, P1 alone, played by the CPUs (idle: these players made humans
-- nobody plays). In the elimination games each player of the 3 knocked out is an "out" line, once; the solo wins when
-- all 3 are out, and the 3 win with one still in. In Coconut Conk and Boulder Ball a "clutch" line, one of the 3, when
-- the 3 win, and none when the solo does
local function game_1v3(mg, idle)
  return function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 0) -- (the CPUs' minigames are played, not simulated)
    -- (as marioparty3's tests do: the panels' colors make the round 1v3, P1 alone, and the roulette's slot it stops
    -- at, in v0 after 0x800DF120, is made the game)
    local BLUE, RED = 1, 2
    for i = 0, 3 do
      game.players[i].color = i == 0 and BLUE or RED
      game.panels[i].color = i == 0 and BLUE or RED
    end
    local landed
    test.on_exec_done(0x800DF120, function()
      game.data.minigameRoulette[gpr.v0] = mg
      landed = mg
    end)
    t.wait_until(function() return landed ~= nil end, "the roulette to land", 3000)
    -- (START on the rules screen now and then, until the minigame's own scene)
    local start = test.frame()
    t.wait_until(function()
      local f = test.frame() - start
      t.hold(0, game.data.currentScene == game.SCENE.MINIGAME_RULES and f % 10 < 3 and t.PAD.START or 0)
      return game.data.currentScene == mg
    end, "the minigame", 2400)
    t.release(0)
    -- (idle: these players made humans, whose controllers nobody presses)
    for _, i in ipairs(idle or {}) do game.players[i].flags = game.players[i].flags & 0xFE end
    local out, seen, won, clutch = {}, {}, {}, {}
    t.wait_until(function()
      -- (the winners: the win's coins, after the game, before they're paid out on the board)
      if game.data.currentScene ~= mg then
        for i = 0, 3 do
          local c = game.players[i].gameCoinsMain
          if c > 0 and c < 60000 then won[i + 1] = true end
        end
      end
      for _, text in ipairs(test.sent("log")) do
        t.note("LOG ", text)
        local line = json.decode(text)
        if line.out then
          t.check(line.mg == mg, "the line's minigame")
          t.check(not seen[line.out], "P" .. line.out .. " out once")
          seen[line.out] = true
          out[#out + 1] = line.out
        end
        if line.clutch then
          t.check(line.mg == mg, "the line's minigame")
          clutch[#clutch + 1] = line.clutch
        end
      end
      return game.is_board_scene(game.scene())
    end, "back on the board", 60 * 60 * 6)
    local winners = {}
    for p = 1, 4 do if won[p] then winners[#winners + 1] = p end end
    won = winners
    t.check(#won > 0, "someone won")
    t.note("out: ", t.show(out), ", clutch: ", t.show(clutch), ", won (gc2): ", t.show(won))
    for _, p in ipairs(out) do t.check(p >= 2 and p <= 4, "only the 3 are knocked out") end
    if #out == 3 then t.check(#won == 1 and won[1] == 1, "the solo wins when all 3 are out") end
    if #won == 3 then t.check(#out < 3, "the 3 win with one of them still in") end
    if mg == 2 or mg == 4 then
      t.eq(#clutch, #won == 3 and 1 or 0, "a clutch line when the 3 win, else none")
      for _, p in ipairs(clutch) do t.check(p >= 2 and p <= 4, "the clutch is one of the 3") end
    else
      t.eq(#clutch, 0, "no clutch line")
    end
  end
end
local elimination = game_1v3

M.tests = {
  {name = "event_log.out_crazy_cogs", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = elimination(5)},
  {name = "event_log.out_hide_and_sneak", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = elimination(6)},
  {name = "event_log.out_hand_line_and_sinker", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = elimination(1)},
  -- (Tidal Toss: P2 and P3 idle, so that they're washed out; the CPUs alone stay in)
  {name = "event_log.out_tidal_toss", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = elimination(10, {1, 2})},
  -- (the clutch games: the 3 win when the solo, P1, is idle)
  {name = "event_log.clutch_coconut_conk", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = game_1v3(2, {0})},
  {name = "event_log.clutch_boulder_ball", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = game_1v3(4)},
  {name = "event_log.clutch_coconut_conk_solo", config = {event_log = true}, state = "mp3/chilly/round_end",
   frames = 60 * 60 * 8, seconds = 600, run = game_1v3(2)},

  {name = "event_log.game", config = {event_log = true}, state = "mp3/chilly/turn1",
   frames = 60 * 60 * 120, seconds = 3000, run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 0) -- (the CPUs' minigames are played, not simulated)
    mem.set_u8(0x800CD06B, 0) -- (no minigame explanations)
    local turns = tonumber(t.arg()) or 10
    mem.set_u8(0x800CD05A, turns)
    local lines = {n = 0}
    t.wait_until(function()
      drain(lines)
      return game.scene() == game.SCENE.FINAL_RESULTS
    end, "the final results", 60 * 60 * 110)
    for _ = 1, 30 do
      t.wait(20)
      drain(lines)
    end
    t.note("lines: ", lines.n)
    t.check(lines.n > 0, "the package sent lines")
  end},

  -- Coins: each call of the game's coin functions is a line with the total it ends at. On the board, once that
  -- player's count is over (no count object), their coins are that total. A round of CPU turns, its minigame included
  {name = "event_log.coins", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 12, seconds = 400,
   run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 0) -- (the CPUs' minigames are played, not simulated)
    mem.set_u8(0x800CD06B, 0) -- (no minigame explanations)
    local turn = game.data.currentTurn
    local want, lines, checked, wrong = {}, 0, 0, 0
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        t.note("LOG ", text)
        local line = json.decode(text)
        if line.coin then
          lines = lines + 1
          want[line.coin.p - 1] = line.coin
        end
      end
      if game.is_board_scene(game.scene()) then
        for i = 0, 3 do
          if want[i] and mem.u32(0x801055E8 + i * 4) == 0 then
            checked = checked + 1
            if game.players[i].coins ~= want[i].to then
              wrong = wrong + 1
              t.note("P", i + 1, ": ", game.players[i].coins, " coins, the line said ", want[i].to, " (", want[i].how,
                     " ", want[i].d, " at ", want[i].at, ")")
            end
            want[i] = nil
          end
        end
      end
      return game.data.currentTurn > turn
    end, "the next turn", 60 * 60 * 11)
    t.note("coin lines: ", lines, ", checked: ", checked)
    t.check(lines > 0, "coin lines were sent")
    t.eq(wrong, 0, "each count ended at its line's total")
  end},

  -- Each die of a roll: P1 hits three dice blocks (the game's read of how many made 3, as a Golden Mushroom does), and
  -- the log shows the three values as they're hit, adding up to the walk
  {name = "event_log.dice", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60, run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    test.on_read(addr_of(game.data, "numberOfRolls"), "u8", function(v) if v >= 1 then return 3 end end)
    local dice, walk
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text).c or {}
        if line.dice and line.dice:match("^%d+,%d+,%d+$") and not line.dice:match(",0") then dice = line.dice end
        if dice and line.walk and line.walk > 0 and walk == nil then walk = line.walk end
      end
      return walk ~= nil
    end, "the walk", 3000)
    t.note("dice ", dice, ", walk ", walk)
    t.check(dice ~= nil, "the log has three dice")
    local a, b, c = dice:match("(%d+),(%d+),(%d+)")
    t.eq(tonumber(a) + tonumber(b) + tonumber(c), walk, "the dice add up to the walk")
  end},

  -- The dice block a roll is made with: P3 poisoned (GwSystem.slow_dice_flags' bit for P3, as a Poison Mushroom leaves
  -- it: the game turns it into the 1-2-3 block at P3's turn start) rolls it, dmode 3, and walks 3 or less; P4, not
  -- poisoned, rolls a normal block, dmode 0 (the state is at P1's dice already)
  {name = "event_log.poison_dice", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 3,
   run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    local SLOW_DICE_FLAGS = 0x800CD0AE
    mem.set_u16(SLOW_DICE_FLAGS, mem.u16(SLOW_DICE_FLAGS) | 4)
    local cur, mode, seen = nil, nil, {}
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text).c or {}
        if line.cur then cur = line.cur end
        if line.dmode then mode = line.dmode end
        if line.walk and line.walk > 0 and cur and not seen[cur] then
          seen[cur] = {mode = mode, walk = line.walk}
          t.note("P", cur, ": dmode ", mode, ", walk ", line.walk)
        end
      end
      return seen[4] ~= nil
    end, "P3's and P4's rolls", 60 * 60 * 3)
    t.eq(seen[3] and seen[3].mode, 3, "P3 rolled the 1-2-3 block")
    t.check(seen[3] and seen[3].walk <= 3, "P3 walked 3 or less")
    t.eq(seen[4] and seen[4].mode, 0, "P4 rolled a normal block")
  end},

  -- Every player's roll has its dice (each player rolls from their own dice record: LKKXCF's P3 and P4 had none): the
  -- first four rolls of a turn, each one die adding up to its walk
  {name = "event_log.dice_each_player", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 6,
   run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    local cur, dice, seen, n = nil, nil, {}, 0
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text).c or {}
        if line.cur then cur = line.cur end
        if line.dice and line.dice ~= "0,0,0" then dice = line.dice end
        if line.walk and line.walk > 0 and cur and not seen[cur] then
          seen[cur] = true
          n = n + 1
          local a = tonumber((dice or ""):match("^(%d+),0,0$"))
          t.note("P", cur, ": dice ", dice, ", walk ", line.walk)
          t.eq(a, line.walk, "P" .. cur .. "'s die is its walk")
          dice = nil
        end
      end
      return n >= 4
    end, "all four rolls", 60 * 60 * 6)
  end},

  -- The snowball (DH3QWY, the user's slot-3 save, turn 19): Daisy rolls 4 and lands on the ? space at 24, whose
  -- snowball takes path 2 (west, then south) in this state. The log has its line: {"snow": 2}
  {name = "event_log.snowball", config = {event_log = true}, frames = 60 * 60 * 2, run = function()
    t.load_state("TestStates/user-slot3.st")
    local STEPS_LEFT = 0x800D41C0
    local id
    id = test.on_write(STEPS_LEFT, "s32", function(steps)
      if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
      test.remove(id)
      return 4
    end)
    local snow
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.snow ~= nil then snow = line.snow end
      end
      return snow ~= nil
    end, "the snowball's line", 60 * 60)
    t.eq(snow, 2, "the snowball's path")
  end},

  -- A menu's answer: P1 (a CPU) walks 11 to the Item Space at 57, whose event is forced to Toad's question (MBRand(5)
  -- -> 0); the log has the question (message 15362) and then its choice line, {"at": "800F834C", "choice": 0..2}
  {name = "event_log.choice", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 2, run = function()
    toad_question()
    local asked, choice
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.m == 15362 then asked = true end
        if asked and line.choice ~= nil then choice = line end
      end
      return choice ~= nil
    end, "Toad's question answered", 60 * 60)
    t.eq(choice.at, "800F834C", "the question's call site")
    -- (every line with a frame starts with it)
    for _, text in ipairs(test.sent("log")) do
      if text:find('"f":', 1, true) then t.check(text:sub(1, 5) == '{"f":', "the frame first: " .. text:sub(1, 60)) end
    end
    t.check(choice.confirmed == true, "menu answer is final even at the live end of a log")
    t.check(choice.choice >= 0 and choice.choice <= 2, "one of Toad's 3 choices")
  end},

  -- The same with ai_decide loaded too (its package in the Game Mods folder), holding Toad's menu 2 s before its
  -- answer: one choice line, the question's, the entry answered. (ai_decide's hold re-entered
  -- the choice function each frame; the logger then sent a false line every 2 frames, the label on the first)
  {name = "event_log.choice_held", config = {event_log = true, ai_decide = true, decide_wait = true, decide_levels = false,
                                             ai_mario_on = true, ai_luigi_on = true, ai_peach_on = true, ai_yoshi_on = true,
                                             ai_wario_on = true, ai_dk_on = true, ai_waluigi_on = true, ai_daisy_on = true},
   state = "mp3/chilly/turn1", frames = 60 * 60 * 3, run = function()
    toad_question()
    local q
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "question" then
          if m.kind == "menu" then q = q or m
          else -- (the walk's junctions: answered at once, the arrow toward the Item Space at 57)
            local pick = 0
            for i, c in ipairs(m.choices or {}) do
              local best = m.choices[pick + 1]
              if c.space and (not best.space or math.abs(c.space - 57) < math.abs(best.space - 57)) then pick = i - 1 end
            end
            t.note("answered ", m.id, " (", m.kind, ") with ", pick)
            test.message(json.encode(json.object {type = "answer", id = m.id, choice = pick}), "decide")
          end
        end
      end
      return q ~= nil
    end, "ai_decide's question (is its package loaded?)", 60 * 60)
    t.wait(120)
    local choice = #q.choices - 1
    test.message(json.encode(json.object {type = "answer", id = q.id, choice = choice}), "decide")
    local entry
    local lines = {}
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local ok, m = pcall(json.decode, text)
        if ok and type(m) == "table" and m.type == "answered" and m.id == q.id then entry = m.value end
      end
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.choice ~= nil then lines[#lines + 1] = text end
      end
      return entry ~= nil and #lines > 0
    end, "the answer, and its choice line", 60 * 20)
    t.wait(60)
    for _, text in ipairs(test.sent("log")) do
      if json.decode(text).choice ~= nil then lines[#lines + 1] = text end
    end
    t.note(q.id, ": ", q.text, "; answered ", choice, ", entry ", entry, "; choice lines: ", table.concat(lines, " "))
    t.eq(#lines, 1, "one choice line")
    local line = json.decode(lines[1])
    t.eq(line.at, "800F834C", "the question's call site")
    t.eq(line.choice, entry, "the entry answered")
  end},

  -- A save state's load: its first line says so, with the line count the state was saved at (the scorer's timeline)
  {name = "event_log.load", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 3,
   run = function()
    local lines, hellos = {}, 0
    local function drain()
      for _, text in ipairs(test.sent("log")) do
        t.note("LOG ", text)
        local m = json.decode(text)
        if m.type == "hello" then hellos = hellos + 1 else lines[#lines + 1] = m end -- (the package's hello: no log line)
      end
    end
    t.wait(120)
    drain()
    local file = "TestStates/event_log-load.st"
    local low = state_of("event_log").n
    t.check(test.save_state(file, false), "saving a state")
    t.check(t.wait_for(function() return test.exists(file) end, 60), "the state saved")
    local high = state_of("event_log").n -- (the state was saved somewhere between)
    t.wait(300) -- (the game goes on: lines the load undoes)
    drain()
    local before = #lines
    hellos = 0 -- (the test's own start was a load too)
    t.check(state_of("event_log").n > high, "lines after the save")
    t.load_state(file)
    t.wait(2)
    drain()
    local first = lines[before + 1]
    t.check(first ~= nil and first.full and first.load ~= nil, "the first line after the load is a full load line")
    t.note("saved between lines ", low, " and ", high, "; the load line says ", first.load.n)
    t.check(first.load.n ~= nil and first.load.n >= low and first.load.n <= high, "the load line's count")
    t.check(state_of("event_log").n > first.load.n, "counting on from the saved count")
    t.check(hellos == 1, "a hello after the load (the server hears the state's game)")
  end},

  -- The hello: the server's asks for it; it names the game, its bingo room's address (marioparty3's Connect to Bingo),
  -- and, once the server has named the game, its id, which a save state keeps
  {name = "event_log.hello", config = {event_log = true, connect_to_bingo = true, bingo_url = "ws://127.0.0.1:9/ROOM42"},
   state = "mp3/chilly/turn1", frames = 60 * 60,
   run = function()
    local function hellos()
      local out = {}
      for _, text in ipairs(test.sent("log")) do
        local m = json.decode(text)
        if m.type == "hello" then out[#out + 1] = m end
      end
      return out
    end
    t.wait(30)
    hellos()
    test.message('{"type": "hello"}', "log")
    t.wait(2)
    local h = hellos()
    t.check(#h == 1, "one hello for the server's")
    t.note(json.encode(h[1]))
    t.check(h[1].package == "event_log" and h[1].game == "mp3", "it names the package and the game")
    t.check(h[1].bingo == "ws://127.0.0.1:9/ROOM42", "it says the bingo address")
    t.check(h[1].id == nil, "no id yet")
    test.message('{"type": "game", "id": "g7"}', "log")
    t.wait(2)
    t.check(state_of("event_log").game_id == "g7", "the id kept in the state")
    test.message('{"type": "hello"}', "log")
    t.wait(2)
    h = hellos()
    t.check(#h == 1 and h[1].id == "g7", "the next hello says the id")
  end},
}

return M
