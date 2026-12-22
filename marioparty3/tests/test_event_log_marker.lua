-- Batch inventory snapshots in a single RMG session. This tests the real
-- game's player fields, logger and replay, not the way the items were won.
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"
local tests = {}

local function drain()
  for _, text in ipairs(test.sent("log")) do
    if json.decode(text).f then t.note("LOG ", text) end
  end
end

tests[#tests+1] = {name = "marker.inventory", config = {event_log = true},
  state = "mp3/chilly/turn1", frames = 900, run = function()
    t.wait(2)
    drain()
    local items = game.players[0].items
    local function hold(a,b,c)
      items[0],items[1],items[2] = a,b,c or -1
      t.wait(1)
      drain()
    end
    for a = 0,18 do
      for b = 0,18 do hold(a,b) end
    end
    -- Repeat with an unrelated item in the middle. Cover non-adjacent
    -- pairs without touching either required copy, including a == b.
    for a = 0,18 do
      for b = 0,18 do
        local middle = 0
        while middle == a or middle == b do middle = middle + 1 end
        hold(a,middle,b)
      end
    end
    for _,lot in ipairs({{0,2,3},{0,6,11},{1,1,1},{0,1,1},{2,5,11},{14,10,0},{11,0,1},{1,1,0},{8,8,8},{10,10,10},
                         {14,14,14},{0,0,3},{2,1,11},{5,5,5},{3,6,0},{2,2,2}}) do
      hold(lot[1],lot[2],lot[3])
    end
  end}

for _,swap in ipairs({true,false}) do
  tests[#tests+1] = {name = "marker.chance_" .. tostring(swap),
    config = {event_log = true, chance_swap_instead_of_transfer = swap},
    state = "mp3/chance_time/blocks", frames = 120, run = function()
      t.wait(3)
      local seen
      for _,text in ipairs(test.sent("log")) do
        local e = json.decode(text)
        if e.c and e.c.chance_swap ~= nil then seen = e.c.chance_swap end
      end
      t.eq(seen,swap,"Chance Time icon mode in logger")
    end}
end
-- Drive the item practice/result fields one frame at a time. This exercises
-- the logger and rules screen transitions without playing the item minigame.
local function practice(name,actual)
  tests[#tests+1] = {name = "marker."..name, config = {event_log = true},
  state = "mp3/chilly/turn1", frames = 60, run = function()
    t.wait(2)
    drain()
    local function sample(scene, prize)
      game.data.currentScene = scene
      mem.set_u8(0x800CD068, 59)
      game.players[0].gameCoinsMain = prize
      t.wait(1)
      drain()
    end
    -- Use distinct prizes. The second practice wins a different item,
    -- so an implementation that only remembers the last try fails.
    for i,item in ipairs({0,1,2,3,7}) do mem.set_u16(0x800A11D0+2*(i-1),item) end
    sample(112,65535)
    sample(59,1)
    sample(112,65535)
    sample(59,0)
    sample(112,65535)
    sample(59,actual)
    sample(72,actual)
  end}
end
practice("practice",65535)
practice("repeat",1)
practice("different",0)
-- One frame per distinct evidence point, shared across all four players.
-- Supplied only by the family runner. Keep ordinary test discovery independent
-- of the MP3 recordings and their Node decoder.
if (t.arg() or ""):match("^samples:") then
  tests[#tests+1] = {name = "marker.samples", config = {event_log = true},
    state = "mp3/chilly/turn1", frames = 1200, run = function()
      t.wait(2)
      drain()
      local n = 0
      for row in t.arg():sub(9):gmatch("[^;]+") do
        local value = row:gmatch("%-?%d+")
        local function take() return assert(tonumber(value())) end
        for i=0,3 do
          local p = game.players[i]
          p.coins, p.stars = take(), take()
          for j=0,2 do p.items[j] = take() end
          p.gameCoinsExtra, p.gameCoinsMain, p.directionFlags = take(), take(), take()
        end
        t.wait(1)
        drain()
        n = n + 1
        t.note("LOG ",json.encode(json.object{f=test.frame()-1,sample=n}))
      end
    end}
end
return {tests=tests}
