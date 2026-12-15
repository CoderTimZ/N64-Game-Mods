-- ai_decide on Deep Bloober Sea: the Blowfish (stay or ride, a timed question asked as its arrow is picked) and the
-- Sushi's buttons (which button, the game held until the answer). Set up as tests/test_blowfish.lua's: the board's
-- state, the first mover put where the event happens.
--   tools\test.ps1 mp3 dbs_decisions.blowfish -Notes
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"
local h = require "marioparty3.mp3_test"

local M = {}

local CODE = {0x801181F0, 0x80119ED0, 0x8011A7F8} -- (ai_decide's DBS_CODE: the words it checks there)
local BUTTONS = 0x800CD096 -- u16: the pressed buttons (bits 0-3); the torpedo's button at +2
local SUSHI_PICKED = 0x80118608 -- the button picker has returned (v0: the button)
local CHECK = 0x8011A7F8 -- the Blowfish: each taking part, their presses (s0 + 192) checked (s2: the player)

-- (every character set to AI: ai_decide asks only for a character whose "AI" setting is on)
local function all_ai(c)
  for _, k in ipairs({"mario", "luigi", "peach", "yoshi", "wario", "dk", "waluigi", "daisy"}) do c["ai_" .. k .. "_on"] = true end
  return c
end

local function key(m) return table.concat({m.id, m.kind, m.player, m.turn or ""}, " ") end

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

-- The questions sent since the last call, new ones only
local function questions(seen)
  local out = {}
  for _, text in ipairs(test.sent("decide")) do
    local ok, m = pcall(json.decode, text)
    if ok and type(m) == "table" and m.type == "question" and not seen[key(m)] then
      seen[key(m)] = true
      out[#out + 1] = m
    end
  end
  return out
end

-- Any other question (an item to use, a junction): the choice that does least, else the first
local function answer_other(q)
  for _, c in ipairs(q.choices or {}) do
    if q.kind == "item_use" and c.item == nil then return answer(q, c.index) end
    local l = label_of(c)
    if l:match("^No") or l:match("^Don't") or l:match("[Nn]one") then return answer(q, c.index) end
  end
  answer(q, 0)
end

local function notes_code()
  local parts = {}
  for _, a in ipairs(CODE) do parts[#parts + 1] = string.format("%08X=%08X", a, mem.u32(a)) end
  t.note("code words: ", table.concat(parts, " "))
end

local function start()
  h.all_cpu()
  mem.set_u8(0x800CD06E, 0)
  mem.set_u8(0x800CD06B, 1) -- (no minigame explanations)
  local first = mem.s8(0x800CD067)
  if first < 0 or first > 3 then first = 0 end
  return first
end

-- The Blowfish: the first mover lands on 82, two other CPUs stand on 81 and 84. The lander answers Stay, the one on
-- 81 Go (to the arrow's space), the one on 84 isn't answered (the CPU's own mashing)
local function blowfish()
  local first = start()
  local others = {}
  for i = 0, 3 do if i ~= first then others[#others + 1] = i end end
  local go, own = others[1], others[2]
  h.put(go, 10, 2) -- (chain 10: 79 80 81 82 83 84 85 86 87)
  h.put(own, 10, 5)
  h.land_on(first, 82)
  local counts, seen, asked, arrow = {}, {}, {}, nil
  test.on_exec(CHECK, function() counts[gpr.s2] = mem.u32((gpr.s0 & 0xFFFFFFFF) + 192) end)
  test.on_exec(0x80119ED0, function()
    arrow = gpr.v0
    notes_code()
  end)
  t.wait_until(function()
    for _, q in ipairs(questions(seen)) do
      t.note(string.format("%s %s P%d: %s: %s", q.id, q.kind, q.player, text_of(q), labels(q)))
      if q.kind == "blowfish" then
        asked[q.player - 1] = true
        if q.player - 1 == first then answer(q, 0) elseif q.player - 1 == go then answer(q, 1) end
      else
        answer_other(q)
      end
    end
    return counts[first] ~= nil and counts[go] ~= nil and counts[own] ~= nil
  end, "the presses checked", 60 * 60 * 5)
  local dest = ({[0] = 4, 68, 68, 68, 103, 103, 103})[arrow]
  t.note("arrow ", arrow, " (space ", dest, "); presses: lander ", counts[first], ", go ", counts[go], ", own ",
         counts[own])
  t.check(asked[first] and asked[go] and asked[own], "the three on 80-85 were asked")
  t.eq(counts[first], 25, "the lander's Stay: 25 presses")
  t.eq(counts[go], 0, "Go: 0 presses")
  -- (watched as it happens: the next turn may be one of theirs, walking on from there)
  local reached = false
  t.wait_until(function()
    reached = reached or h.space_of(go) == dest
    return reached and h.space_of(own) ~= 84 or false
  end, "Go spat out at the arrow's space", 60 * 12)
  t.note("now: lander on ", h.space_of(first), ", go on ", h.space_of(go), ", own on ", h.space_of(own))
  t.eq(h.space_of(first), 82, "the lander stayed")
  t.screenshot("after")
end

-- The Sushi: the first mover on 9, heading for 10, rolls 4: the junction (12 or 42), then the buttons, all free, the
-- torpedo under Blue (3). The answer: `pick` (a button, 0-3), after 2 seconds: meanwhile the game must wait
local function sushi(pick)
  local first = start()
  mem.set_u16(BUTTONS, 0)
  mem.set_u16(BUTTONS + 2, 3)
  h.put(first, 2, 13, 14) -- (chain 2 ends 8 9 10: on 9, heading for 10)
  h.force_roll(4)
  local seen, picked, q_at, q = {}, nil, nil, nil
  test.on_exec(SUSHI_PICKED, function() picked = gpr.v0 end)
  -- (the hand: the picker's cursor, s1, each frame of its loop until the question: it must not wander first)
  local hand, moved = nil, {}
  t.eq(mem.u32(0x80118214), 0x1602FFEF, "the picker's wandering branch is where ai_decide expects it")
  test.on_exec(0x801181DC, function()
    if q ~= nil then return end
    local at = gpr.s1 & 0xFF
    if hand ~= nil and at ~= hand then moved[#moved + 1] = hand .. "->" .. at end
    hand = at
  end)
  t.wait_until(function()
    for _, m in ipairs(questions(seen)) do
      t.note(string.format("%s %s P%d: %s: %s", m.id, m.kind, m.player, text_of(m), labels(m)))
      if m.kind == "sushi_button" then
        q, q_at = m, test.frame()
        t.eq(m.buttons_left, 4, "the odds: each free button 1 in 4")
        t.note("the hand before the question: ", hand, #moved > 0 and (", moved " .. table.concat(moved, " ")) or ", never moved")
        t.eq(#moved, 0, "the hand stayed put until the question")
        notes_code()
        t.screenshot("asked")
      else
        answer_other(m)
      end
    end
    if q and q_at and test.frame() - q_at == 120 then
      t.check(picked == nil and mem.u16(BUTTONS) == 0, "held: no button pressed while the decider thinks")
      local choice
      local color = ({[0] = "Green", "White", "Red", "Blue"})[pick]
      for _, c in ipairs(q.choices) do if c.button == color then choice = c.index end end
      t.check(choice ~= nil, "button " .. pick .. " is a choice")
      answer(q, choice)
    end
    return picked ~= nil
  end, "the button pressed", 60 * 60 * 5)
  t.note("pressed ", picked, "; buttons now ", mem.u16(BUTTONS), ", torpedo ", mem.u16(BUTTONS + 2))
  t.eq(picked, pick, "the button answered was pressed")
  t.wait(30)
  t.screenshot("pressed")
  if pick == 3 then
    t.wait_until(function() return mem.u16(BUTTONS) == 0 end, "the torpedo: the buttons reset", 60 * 30)
  else
    t.eq(mem.u16(BUTTONS), 1 << pick, "a miss: only that button stays pressed")
  end
end

M.tests = {
  -- (Chilly Waters' snowball hooks: the instructions ai_decide checks there, CHILLY_CODE)
  {name = "dbs_decisions.chilly_code", config = {}, state = "mp3/boards/chilly", frames = 600, run = function()
    t.wait(60)
    t.note(string.format("8011A964=%08X 801192B0=%08X", mem.u32(0x8011A964), mem.u32(0x801192B0)))
    t.eq(mem.u32(0x8011A964), 0x0C0469D9, "MB1Ev_SnowmanStart's jal")
    t.eq(mem.u32(0x801192B0), 0x00021400, "MB1Ev_SnowmanRoll's sll")
  end},
  {name = "dbs_decisions.blowfish", config = all_ai {ai_decide = true, decide_wait = true}, state = "mp3/boards/dbs",
   frames = 60 * 60 * 10, seconds = 600, run = blowfish},
  {name = "dbs_decisions.sushi_hit", config = all_ai {ai_decide = true, decide_wait = true}, state = "mp3/boards/dbs",
   frames = 60 * 60 * 10, seconds = 600, run = function() sushi(3) end},
  {name = "dbs_decisions.sushi_miss", config = all_ai {ai_decide = true, decide_wait = true}, state = "mp3/boards/dbs",
   frames = 60 * 60 * 10, seconds = 600, run = function() sushi(2) end},
}

return M
