-- event_log on every board: a party on each of Mario Party 3's six boards (the board selected before "Are these settings
-- OK?"), and a whole all-CPU game on one, with every line the package sends written to the notes ("LOG {...}"): the
-- scorer's logs for boards nobody has played yet.
--   tools\test.ps1 mp3 event_log_boards.game -Notes -Arg "1,10"
--   (the argument: the board, 0 Chilly Waters .. 5 Waluigi's Island, then the game's turns)
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"
local h = require "marioparty3.mp3_test"

local M = {}
local data, SCENE = game.data, game.SCENE
local NAMES = {"chilly", "dbs", "spiny", "woody", "creepy", "waluigi"}

M.states = {}
for board, name in ipairs(NAMES) do
  board = board - 1
  -- The party's first turn, just before it starts, on that board (as mp3/chilly/turn1: Mario and 3 normal computers,
  -- 20 turns)
  M.states[#M.states + 1] = {name = "mp3/boards/" .. name, from = "mp3/characters", version = 2, make = function()
    -- The setup menu initializes the overlay as well as the board number.
    -- Changing the number later can leave an uninitialized bomb or mirage.
    local flags = mem.u8(0x800CC159)
    if board == 5 then mem.set_u8(0x800CC159, flags | 2) end
    h.steps("mash:A:msg=0x151E w60")
    if board == 5 then h.steps("stick:-80,0:6 w40")
    else for _ = 1, board do h.steps("stick:80,0:6 w40") end end
    h.steps("mash:A:msg=0x152D")
    if board == 5 then mem.set_u8(0x800CC159, flags) end
    h.steps("mash:A:msg=0x152F mash:A:scene=START_BOARD")
    t.eq(data.currentBoard, board, "selected board")
    h.steps("mash:A:board mash:A:scene=TRANSITION until:board")
    t.check(data.currentScene == SCENE.CHILLY_WATERS_BOARD + board, "the board's scene: " .. data.currentScene)
  end}
end

local function drain(lines)
  for _, text in ipairs(test.sent("log")) do
    lines.n = lines.n + 1
    t.note("LOG ", text)
  end
end

local function arg()
  local a = t.arg() or ""
  local board, turns = a:match("^(%d+),(%d+)$")
  return tonumber(board) or 1, tonumber(turns) or 10
end

M.tests = {}
for board, name in ipairs(NAMES) do
  M.tests[#M.tests + 1] = {name = "event_log_boards.game_" .. name, config = {event_log = true},
   state = "mp3/boards/" .. name, frames = 60 * 60 * 240, seconds = 6000, run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 0) -- (the CPUs' minigames are played, not simulated)
    mem.set_u8(0x800CD06B, 0) -- (no minigame explanations)
    local _, turns = arg()
    mem.set_u8(0x800CD05A, turns)
    local lines = {n = 0}
    t.wait_until(function()
      drain(lines)
      return game.scene() == game.SCENE.FINAL_RESULTS
    end, "the final results", 60 * 60 * 230)
    for _ = 1, 30 do
      t.wait(20)
      drain(lines)
    end
    t.note("lines: ", lines.n)
    t.check(lines.n > 0, "the package sent lines")
  end}
end

-- Each board's spaces line (event_log sends it once the board is loaded): "LOG {...spaces...}" in the notes
for board, name in ipairs(NAMES) do
  M.tests[#M.tests + 1] = {name = "event_log_boards.spaces_" .. name, config = {event_log = true},
   state = "mp3/boards/" .. name, frames = 600, run = function()
    local found = false
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        if text:find('"spaces"', 1, true) then
          t.note("LOG ", text)
          found = true
        end
      end
      return found
    end, "the spaces line", 300)
  end}
end

-- Board menu code shares addresses with minigames. Hyper Hydrants runs the instruction at
-- Waluigi's Island's menu address in a tight loop in its opening animation.
M.tests[#M.tests + 1] = {name = "event_log_boards.hyper_hydrants", config = {event_log = true, ai_decide = true},
 state = "mp3/chilly/round_end", run = function()
  h.all_cpu()
  local function check_hooks(scene, active)
    for _, module in ipairs({"marioparty3.event_log", "marioparty3.ai_decide"}) do
      local s = state_of(module)
      t.eq(s.overlay_scene, scene, module .. " follows the scene")
      t.eq(#s.overlay_hooks > 0, active, module .. " only hooks its own overlays")
    end
  end
  check_hooks(SCENE.CHILLY_WATERS_BOARD, true)
  t.eq(#state_of("marioparty3.event_log").choice_hooks, 2, "Chilly Waters menu hooks after a vanilla state load")
  h.set_colors({1, 1, 2, 2})
  h.force_minigame(SCENE.HYPER_HYDRANTS)
  -- The rules screen waits for the four CPU difficulty decisions.
  local answers = {}
  t.wait_until(function()
    for _, text in ipairs(test.sent("decide")) do
      local m = json.decode(text)
      if m.type == "question" and not answers[m.player] then
        t.eq(m.kind, "minigame_level", "rules screen question")
        answers[m.player] = true
        test.message(json.encode(json.object{type = "answer", id = m.id, choice = 0}), "decide")
      end
    end
    return game.scene() == SCENE.HYPER_HYDRANTS
  end, "Hyper Hydrants", 2400)
  for player = 1, 4 do t.check(answers[player], "difficulty requested for P" .. player) end
  local reached = false
  t.once(0x8010B4C4, function() reached = true end)
  t.wait_until(function() return reached end, "the opening animation", 600)
  check_hooks(SCENE.HYPER_HYDRANTS, false)
  t.eq(#state_of("marioparty3.event_log").choice_hooks, 0, "no board menu hooks in the animation")
  t.load("mp3/chilly/round_end")
  check_hooks(SCENE.CHILLY_WATERS_BOARD, true)
  t.eq(#state_of("marioparty3.event_log").choice_hooks, 2, "Chilly Waters menu hooks after returning to the board")
end}

-- Use a Reverse Mushroom and pick a target. The log must identify the caller from this board's overlay.
local reverse_callers = {"80117860", "801173C8", "80117938", "80117400", "80116E0C", "80118BF0"}
local menu_config = {event_log = true, ai_decide = true}
for i, name in ipairs(NAMES) do
  M.tests[#M.tests + 1] = {name = "event_log_boards.reverse_" .. name, config = menu_config,
   state = "mp3/boards/" .. name, run = function()
    h.all_cpu()
    game.players[data.currentPlayerIndex].items[0] = game.ITEM.REVERSE_MUSHROOM
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local m = json.decode(text)
        if m.type == "question" then
          local choice = m.kind == "item_use" and 1 or 0
          test.message(json.encode(json.object{type = "answer", id = m.id, choice = choice}), "decide")
        end
      end
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.choice ~= nil then
          t.eq(line.at, reverse_callers[i], "Reverse Mushroom target caller")
          t.eq(line.choice, 0, "the first target")
          return true
        end
      end
    end, "the target choice", 1200)
  end}
end

-- Deep Bloober Sea's torpedo buttons: the all-CPU game up to the shark's first visit (P2, turn 6), with screenshots from
-- its message until boardData's byte 1 (the buttons pressed, a bit each) changes, and after: which bit is which color
M.tests[#M.tests + 1] = {name = "event_log_boards.dbs_buttons", config = {event_log = true}, state = "mp3/boards/dbs",
 frames = 60 * 60 * 30, seconds = 900, run = function()
  for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
  mem.set_u8(0x800CD06E, 0)
  mem.set_u8(0x800CD06B, 0)
  mem.set_u8(0x800CD05A, 20)
  local seen
  t.wait_until(function()
    for _, text in ipairs(test.sent("log")) do
      if text:find('"m":1536', 1, true) then seen = test.frame() end
    end
    return seen ~= nil
  end, "the shark's message", 60 * 60 * 25)
  local before = mem.u8(0x800CD097)
  local n = 0
  t.wait_until(function()
    if (test.frame() - seen) % 20 == 0 and n < 14 then
      n = n + 1
      t.screenshot("shark" .. n)
    end
    return mem.u8(0x800CD097) ~= before
  end, "a button pressed", 60 * 30)
  t.note("pressed: ", string.format("%02x -> %02x", before, mem.u8(0x800CD097)))
  for k = 1, 4 do
    t.wait(15)
    t.screenshot("after" .. k)
  end
end}

local function sent_has(lines, pattern)
  for _, text in ipairs(test.sent("log")) do lines[#lines + 1] = text end
  for _, text in ipairs(lines) do if text:find(pattern, 1, true) then return true end end
  return false
end

-- Game Guy's Magic Boxes (the all-CPU game's turn 3 has one): its player made human at the game, the cursor moved left
-- and right with RAM snapshots between: the variable that says which chest (find_vars, in the notes)
M.tests[#M.tests + 1] = {name = "event_log_boards.magic_boxes", config = {event_log = true}, state = "mp3/boards/dbs",
 frames = 60 * 60 * 20, seconds = 900, run = function()
  for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
  mem.set_u8(0x800CD06E, 0)
  mem.set_u8(0x800CD06B, 0)
  mem.set_u8(0x800CD05A, 20)
  t.wait_until(function() return mem.u8(0x800CD068) == 69 end, "Magic Boxes", 60 * 60 * 10)
  local who = data.currentPlayerIndex
  game.players[who].flags = game.players[who].flags & 0xFE
  local port = game.players[who].controller
  t.note("player ", who + 1, " port ", port)
  local lines, start = {}, test.frame()
  t.wait_until(function()
    local f = test.frame() - start
    local chest = sent_has(lines, '"m":11268')
    t.hold(port, (not chest and f % 12 < 3) and t.PAD.A or 0)
    return chest
  end, "choose a chest", 60 * 60 * 3)
  t.release(port)
  t.wait(60)
  t.press(port, t.PAD.A, 3)
  t.wait(330) -- (START, then the countdown: the hand on the left chest)
  t.screenshot("countdown")
  local function stick(x, pad, tag)
    t.hold(port, pad, x, 0)
    t.wait(6)
    t.release(port)
    t.wait(40)
    t.snap(tag)
    t.screenshot(tag)
  end
  t.snap("left") -- (the hand starts on the left chest)
  for _ = 1, 3 do stick(-80, t.PAD.LEFT, "left") stick(80, t.PAD.RIGHT, "right") end
  stick(-80, t.PAD.LEFT, "left")
  local snaps = test.vars()._snaps
  for base = 0x80000000, 0x80700000, 0x80000 do
    test.vars()._snaps = snaps
    for _, v in ipairs(t.find_vars({max = 30, from = base, to = base + 0x80000})) do t.note("var ", v) end
    t.wait(1) -- (each range in its own frame: the script's time is per frame)
  end
  t.screenshot("left")
  t.wait(400)
  t.screenshot("picked")
end}

-- The map views on P1's first turn (P1 made human): R (the map scrolled), then Z (the whole map): their map lines
M.tests[#M.tests + 1] = {name = "event_log_boards.map_views", config = {event_log = true}, state = "mp3/boards/dbs",
 frames = 60 * 60 * 3, run = function()
  for i = 1, 3 do game.players[i].flags = game.players[i].flags | 1 end
  game.players[0].flags = game.players[0].flags & 0xFE
  local lines = {}
  t.wait_until(function() return sent_has(lines, '"m":12290') end, "P1's dice block menu", 60 * 30)
  local port = game.players[0].controller
  t.note("P1 port ", port)
  t.wait(60)
  t.hold(port, t.PAD.R)
  t.wait(10)
  t.release(port)
  t.wait(60)
  t.screenshot("after R")
  t.wait_until(function() return sent_has(lines, '"map":"scroll"') end, "the scroll map's line", 300)
  t.press(port, t.PAD.B, 4)
  t.wait(90)
  t.hold(port, t.PAD.Z)
  t.wait(10)
  t.release(port)
  t.wait(60)
  t.screenshot("after Z")
  t.wait_until(function() return sent_has(lines, '"map":"full"') end, "the whole map's line", 300)
  for _, text in ipairs(lines) do if text:find('"map"', 1, true) then t.note("LOG ", text) end end
end}

-- Magic Boxes' pick: the candidates (from event_log_boards.magic_boxes' find_vars: 0 with the hand on the left chest, 1
-- on the right) read through the countdown's end, the hand left on one side
local BOX_CANDIDATES = {0x800ABA8B, 0x800B2583, 0x8010C209, 0x8010C9E1}
local function boxes_end(side)
  return function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 0)
    -- Enter through the same rules screen as the other Game Guy tests.
    -- A random CPU game may never roll Magic Boxes.
    test.on_exec(0x800FE478, function() gpr.v0 = 2 end)
    t.wait_until(function() return game.scene() == game.SCENE.MINIGAME_RULES end, "rules", 8000)
    mem.set_u8(0x800CD068, 69)
    t.wait_until(function() return game.scene() == game.SCENE.GAME_GUYS_MAGIC_BOXES end, "Magic Boxes", 5000)
    local who = data.currentPlayerIndex
    game.players[who].flags = game.players[who].flags & 0xFE
    local port = game.players[who].controller
    local lines, start = {}, test.frame()
    t.wait_until(function()
      local chest = sent_has(lines, '"m":11268')
      t.hold(port, (not chest and (test.frame() - start) % 12 < 3) and t.PAD.A or 0)
      return chest
    end, "choose a chest", 60 * 60 * 3)
    t.release(port)
    t.wait(60)
    t.press(port, t.PAD.A, 3)
    t.wait(330)
    if side == "right" then
      t.hold(port, t.PAD.RIGHT, 80, 0)
      t.wait(6)
      t.release(port)
    end
    local function show(label)
      local parts = {}
      for _, a in ipairs(BOX_CANDIDATES) do parts[#parts + 1] = string.format("%08X=%d", a, mem.u8(a)) end
      t.note(label, " ", table.concat(parts, " "))
    end
    for k = 1, 40 do
      t.wait(60)
      show("t" .. k)
    end
    t.screenshot("end " .. side)
    -- (event_log's line for the pick)
    local ok = sent_has(lines, '"boxes":"' .. side .. '"')
    for _, text in ipairs(lines) do
      if text:find('"boxes"', 1, true) or text:find('"m":', 1, true) then t.note("LOG ", text:sub(1, 160)) end
    end
    t.check(ok, "event_log sent the " .. side .. " pick")
  end
end
M.tests[#M.tests + 1] = {name = "event_log_boards.boxes_left", config = {event_log = true}, state = "mp3/items_on_final_turn/item_space",
 frames = 60 * 60 * 20, seconds = 900, run = boxes_end("left")}
M.tests[#M.tests + 1] = {name = "event_log_boards.boxes_right", config = {event_log = true}, state = "mp3/items_on_final_turn/item_space",
 frames = 60 * 60 * 20, seconds = 900, run = boxes_end("right")}

return M
