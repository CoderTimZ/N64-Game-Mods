local t = require "rmg.test"
local h = require "marioparty3.mp3_test"
local json = require "rmg.json"
local game = require "marioparty3"
local config = {event_log = true, ai_decide = true, decide_wait = true}
for _, k in ipairs({"mario","luigi","peach","yoshi","wario","dk","waluigi","daisy"}) do
  config["ai_" .. k .. "_on"] = true
end

local dice = require "ai_decide.board_dice"
local tests = {}
local function scenario(board, space, kind, pick, pc, check)
  tests[#tests+1] = {name = "actions." .. kind .. "_" .. pick, config = config,
    state = "mp3/boards/" .. board, frames = 12000, seconds = 120, run = function()
    h.all_cpu()
    local first = mem.s8(0x800CD067)
    if first < 0 or first > 3 then first = 0 end
    dice.land(first, space)
    local asked, used, result
    local jumps, collision = 0, 0
    local fruit_msg, extra_roll
    local native
    if kind == "mine_cart" then
      test.on_exec(0x8011A288, function() native = (gpr.v0 & 0xFFFF) == 0 and 0 or 1 end)
    end
    test.on_exec(pc, function() result = check() end)
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local m = json.decode(text)
        if m.type == "question" then
          local choice = 0
          t.note(m.kind, " ", m.space or "", " ", m.game_text or "")
          if m.kind == kind and (kind ~= "junction" or m.space == 114) then
            asked = m.id
            choice = pick
            if kind == "junction" then t.eq(m.choices[pick+1].jumps, pick, "jump count") end
          elseif m.kind == "item_use" then
            for _, c in ipairs(m.choices) do if not c.item then choice = c.index end end
          end
          if choice >= 0 then test.message(json.encode(json.object {type="answer", id=m.id, choice=choice}), "decide") end
        elseif m.type == "answered" and asked and m.id == asked then
          used = m.by; t.note("source ", used)
        end
      end
      for _, text in ipairs(test.sent("log")) do
        local e = json.decode(text)
        if t.arg() == "marker" and e.f then t.note("LOG ", text) end
        if board == "woody" and pick == 1 then
          if e.m == (kind == "woody" and 0x902 or 0x907) then fruit_msg = e.f end
          if fruit_msg and e.c and e.c.walk and e.c.walk > 0 then extra_roll = e.c.walk end
        end
        if e.action == "jump" then jumps = jumps + 1 end
        if e.action == "collision" then collision = e.value end
      end
      if kind == "junction" and (jumps < pick or (pick < 2 and collision == 0)) then return false end
      if board == "woody" and pick == 1 and not extra_roll then return false end
      return result ~= nil and used ~= nil
    end, "action completed", 9000)
    if kind == "junction" then
      t.eq(jumps, pick, "successful jumps")
      t.eq(collision, pick == 2 and 0 or pick + 1, "cactus struck")
    end
    t.eq(used, pick < 0 and "cpu" or "ai", "decision source")
    if kind == "mine_cart" and pick == 0 then t.eq(result, native, "native CPU jump roll")
    elseif pick >= 0 then t.eq(result, pick, "game received answer") end
  end}
end
for jumps=0,2 do
  scenario("spiny",114,"junction",jumps,0x80119334,function()
    local sp = gpr.sp & 0xFFFFFFFF
    return mem.u32(sp+0x34) ~= 0 and 0 or mem.u32(sp+0x3C) ~= 0 and 1 or 2
  end)
end
local function fruit() return mem.u8((gpr.sp & 0xFFFFFFFF) + 0x60 + gpr.s3) end
scenario("woody",73,"woody",-1,0x80118BC0,function() return gpr.s3 end)
scenario("woody",73,"woody",1,0x80118B28,fruit)
scenario("woody",33,"warukio",0,0x80119914,fruit)
scenario("woody",33,"warukio",1,0x80119914,fruit)
scenario("creepy",150,"mine_cart",0,0x8011A298,function() return gpr.s0 == 1 and 0 or 1 end)
scenario("creepy",150,"mine_cart",1,0x8011A298,function() return gpr.s0 == 1 and 0 or 1 end)
for pick=-1,3 do scenario("waluigi",119,"gear",pick,0x80109484,function() return gpr.s4 end) end
-- Let five seconds pass on each untimed question before answering.
for _, pick in ipairs({0,1}) do
  tests[#tests+1] = {name="actions.whomp_" .. pick, config=config, state="mp3/boards/creepy",
    frames=6000, seconds=90, run=function()
    h.all_cpu()
    local first = game.data.currentPlayerIndex
    if first < 0 or first > 3 then first = 0 end
    game.players[first].items[0] = game.ITEM.SKELETON_KEY
    dice.land(first,142)
    local pending, start, answer
    t.wait_until(function()
      for _, text in ipairs(test.sent("decide")) do
        local m = json.decode(text)
        if m.type == "question" then
          if m.kind == "menu" and m.message == 0xC02 then
            pending, start = m.id, start or test.frame()
          else
            local choice = 0
            if m.kind == "item_use" then
              for _, c in ipairs(m.choices) do if not c.item then choice = c.index end end
            end
            test.message(json.encode(json.object {type="answer",id=m.id,choice=choice}), "decide")
          end
        end
      end
      if pending and test.frame() - start >= 300 then
        test.message(json.encode(json.object {type="answer",id=pending,choice=pick}), "decide")
        pending = nil
      end
      for _,text in ipairs(test.sent("log")) do
        local e = json.decode(text)
        if t.arg() == "marker" and e.f then t.note("LOG ", text) end
        if e.choice ~= nil then t.note(text) end
        if e.at == "80118740" then answer = e.choice end
      end
      return answer ~= nil
    end,"king's question",5000)
    t.check(start and test.frame()-start >= 300,"waited for the answer")
    t.eq(answer,pick,"king received the choice")
  end}
end
return {tests=tests}
