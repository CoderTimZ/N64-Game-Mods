-- Drive the human item menu. Cancel on the same item, then return to it
-- and confirm. The use must be present on the very first used frame.
local t = require "rmg.test"
local game = require "marioparty3"
local json = require "rmg.json"
local tests = {}

local function play(item, alternate)
  local p = game.data.currentPlayerIndex
  local me = game.players[p]
  me.flags = me.flags & ~1
  me.coins = 80
  for i=0,3 do
    game.players[i].controller = (i-p)%4
    if i ~= p then game.players[i].flags = game.players[i].flags | 1 end
  end
  local port = me.controller
  local slot = item % 3
  for i = 0, 2 do me.items[i] = i == slot and item or (item + i + 1) % 19 end
  game.players[(p+1)%4].items[0] = 1
  local uses, used, message, target = 0, false, nil, false
  local function drain()
    for _, text in ipairs(test.sent("log")) do
      t.note("LOG ", text)
      local l = json.decode(text)
      if l.m == 23553 or l.m == 23554 then target = true end
      if l.m == 12301 or l.m == 12303 then message = l.m end
      if not l.full and l.c and l.c.used == 1 then
        t.check(l.use ~= nil, "missing dispatch on used frame")
        used = true
      end
      if l.use then
        uses = uses + 1
        t.eq(l.use.p, p+1, "player")
        t.eq(l.use.item, item, "item")
        t.eq(l.use.slot, slot+1, "slot")
      end
    end
  end
  local function menu(id)
    t.wait_until(function() drain() return message == id end, "menu "..id, 500)
    message = nil
    if id == 12301 then t.wait_until(function() return mem.u16(0x800CDD64) ~= 0 end,"item input enabled",180) end
    t.wait(6)
  end
  local function select_item(index)
    t.press(port,t.PAD.B)
    menu(12303)
    for i = 1,index do t.press(port,t.PAD.RIGHT) end
    t.eq(mem.u32(0x80100F90),index,"highlight")
  end
  menu(12301)
  select_item(alternate and (slot+1)%3 or slot)
  t.press(port,t.PAD.B)
  menu(12301)
  t.eq(uses,0,"cancelled selection")
  t.eq(me.items[slot],item,"item retained")
  if alternate == "roll" then
    t.press(port,t.PAD.A)
    t.wait_until(function() drain() return mem.s32(0x800D41C0)>0 end,"rolled",400)
    t.eq(uses,0,"roll after cancel")
    return
  end
  select_item(slot)
  t.press(port,t.PAD.A)
  t.wait_until(function() drain() return used end,"use",150)
  t.eq(uses,1,"confirmed once")
  -- The suit transformation opens a global result window. Let MP3 advance it.
  if item == 13 then me.flags = me.flags | 1 end
  t.wait_until(function()
    -- The first opponent row is the user (disabled). Move to P2.
    local phase = test.frame()%20
    if target and phase==0 then t.hold(port,t.PAD.DOWN,0,-80)
    else t.hold(port,phase==10 and t.PAD.A or 0) end
    drain()
    return me.items[0] ~= item and me.items[1] ~= item and me.items[2] ~= item
  end,"consumed",3500)
  t.release(port)
  t.wait(3)
  drain()
  t.eq(uses,1,"no second dispatch")
end

for i=0,18 do
  tests[#tests+1] = {name="item_dispatch.item"..i, config={event_log=true},
    state="mp3/boards/chilly", frames=5500, seconds=40, run=function() play(i) end}
end
for _,mode in ipairs({"switch","roll"}) do
  tests[#tests+1] = {name="item_dispatch."..mode, config={event_log=true},
    state="mp3/boards/chilly", frames=5500, run=function() play(10,mode) end}
end
return {tests=tests}
