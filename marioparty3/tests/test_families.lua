-- Deterministic MP3 board turns. The emulator runs the overlays and event_log.
-- Select one or more cases with tools/test.ps1 mp3 families.<name>.
local t = require "rmg.test"
local h = require "marioparty3.mp3_test"
local json = require "rmg.json"
local game = require "marioparty3"
local dice = require "marioparty3.board_dice"
local tests = {}
local config = {event_log = true, ai_decide = true}
config.ai_provider = "Anthropic"

local function scenario(name, s)
  tests[#tests+1] = {name = (s.live and "live." or "families.") .. name, config = s.config or config,
    rom = s.rom, state = s.state or "mp3/boards/" .. (s.board or "chilly"), frames = 18000, seconds = 180, run = function()
    h.all_cpu()
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 0)
    local p = game.data.currentPlayerIndex
    local me = game.players[p]
    for i = 0, 3 do
      local q = game.players[i]
      q.coins = s.coins or 50
      for k = 0, 2 do q.items[k] = (i == p and (s.items or {}) or s.foes or {})[k+1] or -1 end
    end
    if s.turn then game.data.currentTurn = s.turn end
    local initial = s.finishOn and me[s.finishOn]
    if s.space then dice.land(p, s.space, s.dice)
    elseif s.dice then dice.roll(p, s.dice) end
    local tick = s.init and s.init(me,p) or s.tick
    -- The save resets question IDs. Discard messages from the previous
    -- overlay before remembering any answers for this turn.
    test.sent("decide")
    local menu, start, seen, levels = 0, test.frame(), {}, {}
    local trace = (t.arg() or ""):match("^policy")
    local script = trace and t.arg():match(";"..name.."=([%d,]+)")
    local answers = {}
    if script then for n in script:gmatch("%d+") do answers[#answers+1]=tonumber(n) end end
    local windows,closed,drive,opened=0,0,nil,nil
    local handedOff = false
    local hold, replied, callerDone
    local boxes, spins, menus, wheel = {}, {}, {}, {}
    local targets, victims, visitor, advanced = {}, {}, nil, nil
    local function drain()
      for _,text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.f then t.note("LOG ", text) end
        if line.advance then advanced=line.advance end
        if s.target and line.action=="target" then
          t.eq(line.p,p+1,"item user")
          t.eq(line.detail,s.items[1],"item")
          targets[#targets+1]=line.value
        end
        if line.c and (line.c.spinner or 0)>0 then
          visitor=line.c.spinner
          t.eq(visitor,mem.s16(0x800CD0B2)+1,"Bowser visitor")
        end
        if s.victims and line.coin and line.coin.suit then
          t.eq(line.coin.suit,p+1,"suit wearer")
          if line.coin.d<0 then victims[#victims+1]=line.coin.p end
        end
        if s.boxes and line.boxes then boxes[#boxes+1]=line.boxes end
        if s.spins and line.m and line.m>=16896 and line.m<=16905 then wheel[#wheel+1]=line.m-16896 end
        -- Match the replay's turn boundary. An item can temporarily change
        -- the current player, but only the new dice menu confirms a handoff.
        if s.handoff and line.m == 12290 and game.data.currentPlayerIndex+1 == s.handoff then
          handedOff = true
        end
      end
    end
    t.wait_until(function()
      drain()
      for _,text in ipairs(test.sent("decide")) do
        local m = json.decode(text)
        if s.observe and (m.type=="foe-window" or m.type=="foe-close") then
          t.note("FOE ",text)
          if m.type=="foe-window" then
            windows=windows+1
            opened=test.frame()
            for i=1,4 do t.eq(m.seats[i],"human","all human") end
            t.check(#m.choices>=2,"menu choices")
          else
            t.check(test.frame()-opened>=120,"menu stayed open without input")
            closed=closed+1
            opened=nil
          end
        end
        if s.rom and not s.score and m.type == "board" and m.code then
          for k=1,#text,4000 do t.note("LAYOUT ",text:sub(k,k+3999)) end
        end
        if s.caller and m.type=="answered" and hold and m.id==hold.id then
          t.eq(m.by,"human","caller released")
          t.release(me.controller)
          me.flags=me.flags | 1
          callerDone=true
        end
        if m.type == "question" and not seen[m.id] then
          seen[m.id] = true
          if s.boxes and m.kind=="magic_box" then
            t.eq(m.box_round,#boxes+1,"next box")
            t.eq(#m.choices,m.box_round==1 and 2 or 3,"stop after a win")
          elseif s.spins and m.kind=="bowser_guess" then
            t.eq(table.concat(m.wheel,","),table.concat(wheel,","),"displayed wheel")
            t.check(#wheel>0,"prediction after options")
            local ai = state_of("marioparty3.ai_decide")
            t.check(ai.open.facts.wheel ~= ai.wheel_options,"rollback needs a separate wheel for the pending question")
            t.eq(m.broke,s.coins==0,"gift vs spin")
            t.eq(m.spinner,visitor,"prompt and logged visitor agree")
            t.eq(m.spinner,mem.s32(0x801094F4)+1,"Bowser overlay player")
            spins[#spins+1]=m.player
            if s.caller and m.player==p+1 then
              t.check(m.human_caller and not m.ai,"human caller never asks a model")
              hold={id=m.id,start=test.frame()}
              test.message(json.encode(json.object{type="bowser-notice",id=m.id,squares={"E6"}}),"decide")
            end
          elseif s.ticket and m.kind=="menu" then menus[#menus+1]=m.game_text end
          if s.levelFacts and m.kind=="minigame_level" then
            s.levelFacts(m,p+1)
            levels[m.player]=true
          end
          local c,labels = 0,{}
          for _,v in ipairs(m.choices or {}) do labels[#labels+1] = v.label or v.item or v.button or tostring(v.index) end
          if m.kind == "item_use" then
            if (not s.skip and s.items and m.player == p+1) or m.player==s.usePlayer then c = 1 end
          elseif m.kind == "duel_wager" then c = m.max
          elseif m.kind == "menu" then
            menu = menu + 1
            c = (s.menu or {})[menu] or 0
            if c == -1 then c = #labels - 1 end
            if s.buyBag and m.choices then
              for j,label in ipairs(labels) do if label:match("Item Bag") then c=j-1 end end
            end
          elseif s[m.kind] then c = s[m.kind] end
          if s.observe and m.kind=="item_use" then drive=test.frame()+4 end
          if s.choose then c=s.choose(m,c) end
          if trace then
            if script then
              t.check(#answers>0,"unexpected question "..m.id)
              c=table.remove(answers,1)
            end
            t.note("DECIDE ",c," ",text)
          end
          t.note("Q ", m.kind, " ", table.concat(labels,"/"), " -> ",c)
          if not m.human_caller then
            test.message(json.encode(json.object{type="answer", id=m.id, choice=c}),"decide")
          end
        end
      end
      if s.caller and not callerDone then
        if not hold and game.scene()==game.SCENE.BOWSER_EVENT then
          me.flags=me.flags & ~1
        elseif hold and not replied then
          local open=state_of("marioparty3.ai_decide").open
          t.check(open and open.id==hold.id,"roulette held for caller")
          if s.caller=="buttons" then t.hold(me.controller,test.frame()%2==0 and (t.PAD.Z | t.PAD.A) or 0) end
          if test.frame()-hold.start>=180 then
            replied=true
            test.message(json.encode(json.object{type="answer",id=hold.id,choice=0}),"decide")
          end
        end
      end
      if drive and test.frame()>=drive then
        for i=0,3 do game.players[i].flags=game.players[i].flags & ~1 end
        local press = not opened or test.frame()-opened>=120
        t.hold(me.controller,press and test.frame()%31==0 and t.PAD.A or 0)
        if closed>=s.observe then
          t.release(me.controller)
          t.eq(windows,closed,"all requests closed")
          return true
        end
        return false
      end
      if tick then tick(me,p) end
      if s.levelFacts then return levels[1] and levels[2] and levels[3] and levels[4] end
      if s.handoff then return handedOff end
      if s.finishOn then return me[s.finishOn] > initial end
      if s.done then return s.done(me,p) end
      return test.frame() > start+60 and game.is_board_scene(game.scene()) and game.data.currentPlayerIndex == (p+1)%4 and mem.u16(0x800CD0A8) & 1 == 0
    end, "next player", 15500)
    if script then t.eq(#answers,0,"unused answers") end
    if not s.handoff then t.wait(5) end
    if s.handoff then t.eq(advanced,s.handoff,"MBNextPlayerTurn committed before dice menu") end
    if s.target then t.eq(table.concat(targets,","),tostring(s.target),"resolved target") end
    if s.victims then t.eq(table.concat(victims,","),s.victims,"suit victims") end
    if s.spinner or s.spins then t.eq(visitor,s.spinner or tonumber(s.spins:sub(1,1)),"logged spinner") end
    if s.boxes then t.eq(table.concat(boxes,","),s.boxes,"actual cursor choices") end
    if s.caller then t.check(callerDone,"human caller waited and continued") end
    if s.spins then t.eq(table.concat(spins,","),s.spins,"spinner then caller") end
    if s.ticket then
      t.check(menus[1]:find("Taxi Ticket"),"ticket offer")
      if s.ticket~="save" then t.check(menus[2]:find("Select your dice roll"),"roll selector") end
      if s.ticket=="back" then t.check(menus[3]:find("Taxi Ticket"),"back to offer") end
    end
    if s.verify then s.verify(me,p) end
    drain()
  end}
end

scenario("phone", {finishOn="blueSpaces",items={4}, space=119, menu={0,0,1}})
scenario("chest", {items={6}, foes={2}, menu={-1}, space=3})
scenario("bell", {finishOn="blueSpaces",items={11}, foes={12}, menu={0,0}, space=3})
scenario("snow", {finishOn="happeningSpaces",items={13}, space=143, init=function()
  h.put(1,10,6,7)
  h.put(2,10,7,8)
end})
scenario("glove", {finishOn="blueSpaces",items={8,0}, coins=5, space=3})
scenario("frost", {items={2}, menu={0}, dice={2},space=71, init=function()
  -- Choose the success branch after Chilly Waters' slope probability roll.
  test.on_exec(0x801183A4,function() gpr.v0 = 1 end)
end})
scenario("double", {space=143,dice={9},snowball=1,junction=1,handoff=2,init=function()
  -- Ride west to 16 and walk back via 141. Send the second ball east.
  local west=true
  test.on_exec(0x8011A934,function()
    gpr.v0=west and 1 or 0
    west=false
  end)
end})
scenario("mirage", {finishOn="happeningSpaces",board="spiny",items={14}, space=3})
scenario("genie", {finishOn="happeningSpaces",board="spiny",items={9}, space=3, init=function() mem.set_u16(0x800CD096,65535) end})
scenario("bank", {board="spiny",dice={2},space=95,init=function() mem.set_u16(0x800CD0B4,5) end,
  done=function(me) return mem.u16(0x800CD0B4)==10 and me.coins==45 end})
scenario("sign", {board="woody",space=12})
scenario("fruit", {board="woody",space=73})
scenario("pay", {board="woody",space=33})
scenario("whomp", {board="creepy",space=2})
scenario("offer", {board="creepy",space=142,items={13,1,1}})
scenario("bridge", {board="waluigi",space=28})
scenario("hole", {finishOn="battleSpaces",board="waluigi",space=123})
scenario("exit", {board="waluigi",space=114})
scenario("gate", {board="creepy",space=135,items={1},skip=true})
scenario("color", {init=function()
  for i=0,3 do dice.land(i,2) end
  test.on_exec_done(0x800DF120,function() game.data.minigameRoulette[gpr.v0] = 39 end)
end, done=function() return game.data.currentTurn >= 2 and game.is_board_scene(game.scene()) end})
local function live(name,s)
  s.live=true
  scenario(name,s)
end
local function climb()
  test.on_exec(0x801183A4,function() gpr.v0 = 1 end)
end
local function rolled() return game.is_board_scene(game.scene()) and h.steps_left()>0 end
live("gold22",{items={10},dice={7,7,8},done=rolled})
live("pair19",{items={0},dice={9,10},done=rolled})
live("mushroom",{items={0},dice={5,5},coins=55,done=rolled})
live("ridge",{items={10},dice={8,9,10},space=71,menu={1,1},init=climb,
  done=function(me) return h.chain_space(me.chain,me.chainIndex)==91 end})
live("warp",{done=rolled,items={5},init=function(me) me.coins=20 end})
live("ice",{space=59,init=function() h.move_before(1,60) end})
live("empty",{done=rolled,items={16}})
live("key",{items={13,1},space=121})
live("toss",{finishOn="blueSpaces",items={12},space=4})
live("cold",{finishOn="happeningSpaces",space=146,init=function(me) me.directionFlags=2 end})
live("star",{finishOn="happeningSpaces",space=94,menu={1}})
live("blowfish",{board="dbs",space=83,blowfish=1})
local function shark()
  mem.set_u16(0x800CD096,0)
  mem.set_u16(0x800CD098,3)
  h.put(0,2,13,14)
end
live("sushi",{board="dbs",dice={4},init=shark,sushi_button=3})
live("safe",{board="dbs",dice={4},init=shark,sushi_button=1,items={13}})
live("spike",{space=14})
local function lottery(amount,question)
  local cfg={lucky_spaces=true,lucky_space_item_chance=question and 1 or 0,event_log=true}
  return {config=cfg,state="mp3/chilly/turn1",init=function()
    local extra=h.extra_spaces()
    for _,space in ipairs(h.reachable_spaces(game.SPACE.BLUE)) do
      if extra[space+1]==game.LUCKY then
        dice.land(0,space)
        test.on_exec_done(0x800FE29C,function() gpr.s0=amount or 12 end)
        return
      end
    end
    t.fail("no reachable Lucky Space")
  end}
end
live("lucky",lottery())
live("fortune",{space=64,init=function()
  for i=0,3 do game.players[i].stars=1 end
end})
live("shopping",{space=71,dice={8},menu={1,1},init=function() climb() h.toads_shop() end,finishOn="happeningSpaces"})
live("reverse",{done=rolled,items={3},menu={-1},foes={0}})
live("backboo",{items={3},menu={0},space=146})
live("sit",{finishOn="happeningSpaces",space=143,snowball=0})
live("duel",{done=rolled,items={8},coins=60,menu={1}})
live("ring",{space=71,dice={2},items={11},menu={0,1},init=function()
  climb()
  for i=1,3 do game.players[i].coins=12 end
end})
live("dark",{finishOn="blueSpaces",items={7},space=4,menu={0}})
live("light",{done=rolled,items={9},init=function()
  h.move_before(1,94)
  h.move_before(2,94)
end})
live("rich",{done=rolled,items={4,1},foes={0,1,2},menu={0,0,6}})
local function multi(rolls,spaces)
  for i,faces in ipairs(rolls) do
    if spaces[i] then dice.land(i-1,spaces[i],faces)
    else dice.roll(i-1,faces) end
  end
end
local function third() return game.data.currentPlayerIndex==2 end
local function shop()
  multi({1,1},{2,5})
  game.players[1].items[0]=4
end
live("second",{init=shop,usePlayer=2,menu={0,1},handoff=3})
-- After the lamp, walk from the Millennium Star past 12, 13 and
-- 14 to the first blue space. The actual block awards the item or star.
live("drop",{items={14},coins=5,dice={4},handoff=2,init=function()
  game.data.itemHiddenBlock=15
end})
live("dropstar",{items={14},menu={1},dice={4},handoff=2,init=function()
  game.data.starHiddenBlock=15
end})
live("pocket",{items={5,1,1},dice={2},init=function()
  for i=1,3 do h.move_before(i,48) end
end})
live("cash",{items={1},skip=true,space=23,dice={2},done=function(me) return me.coins==69 end,init=function()
  for i=0,3 do game.players[i].coins=({74,300,11,70})[i+1] end
  game.players[2].stars=1
end})
live("packed",{turn=18,items={4,1},foes={1,2,3},menu={1,0},buyBag=true,space=5})
live("quiz",{space=1,init=function() test.on_exec(0x800FE478,function() gpr.v0=0 end) end})
live("baby",{space=1,init=function() test.on_exec(0x800FE478,function() gpr.v0=1 end) end})
live("potluck",{done=rolled,items={7},menu={0},init=function()
  test.on_write(0x80109568,"s32",function(v)
    if game.scene()==game.SCENE.BOWSER_EVENT and v>=0 and v<8 then return 1 end
  end)
end})
live("swim",{board="dbs",space=83,blowfish=0,handoff=2})
-- Supply the prizes before the rules screen. The item game still
-- determines which slot is won and awards it through normal gameplay.
local function itemPool(set)
  for i,x in ipairs(set) do
    test.on_write(0x800A11D0+2*(i-1),"s16",function(v) if v>=0 and v<19 then return x end end)
  end
end
live("twofish",{board="dbs",sushi_button=0,init=function()
  mem.set_u16(0x800CD096,0)
  mem.set_u16(0x800CD098,3)
  h.put(0,2,13,14)
  h.put(1,2,13,14)
  game.players[1].items[0]=2
  itemPool({7,12,4,14,10})
  multi({2,3},{})
end,usePlayer=2,menu={1},done=third})
live("war",{space=9,coins=100,init=function()
  for i=0,4 do mem.set_u16(0x80101E44+2*i,30) end
  for i=0,3 do game.players[i].cpuDifficulty=({2,3,0,0})[i+1] end
end})
local function solo(win)
  return {state="mp3/chilly/round_end",init=function()
    h.set_colors({2,1,1,1})
    h.force_minigame(1)
    for i=0,3 do game.players[i].cpuDifficulty=((i==0)==win) and 3 or 0 end
  end,done=function() return game.is_board_scene(game.scene()) and game.data.currentTurn>=2 and game.data.currentPlayerIndex==0 end}
end
live("solo",solo(true))
live("team",solo(false))
live("final",{state="mp3/chilly/round_end",items={1,1},coins=100,init=function()
  game.data.currentTurn=game.data.totalTurns
  h.set_colors({1,1,1,1})
  h.force_minigame(39)
end,done=function() return game.scene()==112 end})
live("boxes",{space=37,coins=100})
live("game",{space=1,foes={1,2,3},init=function()
  test.on_exec(0x800FE478,function() gpr.v0=2 end)
  itemPool({0,1,2,3,7})
end})
live("duo",{items={3},menu={-1},init=function()
  multi({1,1,1,1},{2,5,5,5})
end,handoff=4})
local function at(space)
  for c=0,h.chain_count()-1 do
    for k=0,h.chain_length(c)-1 do
      if h.chain_space(c,k)==space then return c,k end
    end
  end
  t.fail("unknown space "..space)
end
for i,top in ipairs({72,91,121}) do
  live("down"..top,{init=function(me)
    h.put(0,at(top))
    me.prevChain,me.prevChainIndex=at(({117,116,118})[i])
    me.directionFlags=0x80
    dice.roll(0,6)
  end,done=function() return h.steps_left()==4 or game.data.currentPlayerIndex==1 end})
end
live("up",{dice={6},space=71,init=climb,done=function() return h.steps_left()==4 end})
live("fall",{dice={6},space=71,init=function()
  test.on_exec(0x801183A4,function() gpr.v0=0 end)
end})
live("collect",{dice={1},space=23,init=function() mem.set_u16(0x800CD0B4,35) end})
live("sixty",{space=5,coins=66})
live("eleven",{space=5,coins=8,init=function(me) me.stars=1 end})
live("first",{items={2},dice={1},done=rolled})
live("ride",{space=143,items={0},dice={9,10},snowball=2,menu={0,1},handoff=2,init=function()
  t.once(0x8011A934,function() gpr.v0=0 end)
  t.once(0x8010B7D0,function() gpr.v0=0 end)
end})
local function boost(second)
  return {usePlayer=2,init=function()
    multi({1,{2,second}},{2})
    game.players[1].items[0]=0
  end,handoff=3}
end
live("boost",boost(6))
live("boost7",boost(5))
live("credits",{state="mp3/chilly/round_end",coins=100,init=function()
  game.data.currentTurn=game.data.totalTurns
  for i=0,3 do game.players[i].stars=i end
  h.set_colors({1,1,1,1})
  h.force_minigame(39)
end,done=function() return game.scene()==85 end})
-- Lucky 7 chooses a zero-based face before it draws the die and
-- animates one jump per pip. The first roll belongs to Game Guy.
local function lucky7(coins, faces)
  -- The mod declines the tutorial. The only menu here asks for a second roll.
  return {space=37,coins=coins,menu={#faces==2 and 1 or 0},init=function()
    test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 68 end end)
    local n=0
    test.on_exec(0x80106C6C,function()
      if game.scene() ~= game.SCENE.GAME_GUYS_LUCKY_7 then return end
      n=n+1
      t.eq(mem.u16(0x8010D772), n==1 and 0 or 1, "Lucky 7 roller")
      t.check(faces[n] and faces[n]>=1 and faces[n]<=6, "Lucky 7 die")
      gpr.v0=faces[n]-1
    end)
  end}
end
live("seven",lucky7(100,{4,1,3}))
live("jackpot",lucky7(50,{5,1,6}))
live("short",lucky7(50,{5,1,1}))
-- Select a real Baby Bowser reward table and the first prize drawn from it.
live("gift",{space=1,init=function()
  local picking,first=false,true
  test.on_exec(0x800FE478,function() gpr.v0=1 picking=true end)
  test.on_exec(0x800EEF80,function()
    if not picking then return end
    if fpr.f12==10 then t.once(gpr.ra & 0xFFFFFFFF,function() gpr.v0=6 end)
    elseif fpr.f12==9 and first then
      first=false
      t.once(gpr.ra & 0xFFFFFFFF,function() gpr.v0=6 end)
    end
  end)
end})
live("coinblock",{space=5,init=function() game.data.coinHiddenBlock=5 end})
live("container",{items={16},foes={2,1},menu={-1},space=5})
live("discard",{items={1},space=5})
live("melt",{dice={2},space=71,init=function()
  h.move_before(1,60)
  test.on_exec(0x801183A4,function() gpr.v0=0 end)
end})
live("gamble",{target=1,items={17},space=5,menu={0}})
-- Fix the game's random choice of eater, not the outcome. Let MP3 animate
-- and count every bite, finish the race and settle the bet.
local function cakeRace(littleBites)
  return function()
    local n=0
    test.on_exec(0x80106F84,function()
      if game.scene()~=game.SCENE.GAME_GUYS_SWEET_SURPRISE then return end
      n=n+1
      gpr.v0=n<=littleBites and 9 or 0
    end)
    test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 70 end end)
  end
end
-- Bet on Little Chomp. Big Chomp wins after the little one eats twice.
live("sweets",{space=37,choose=function(m,c)
  if m.kind~="sweet_surprise" then return c end
  t.eq(m.choices[2].times,16,"Little Chomp multiplier")
  return 1
end,init=cakeRace(2)})
live("wheel",{space=37,init=function()
  test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 67 end end)
end})
live("stolenstar",{items={11},coins=70,space=5,menu={1,0},init=function()
  for i=1,3 do game.players[i].stars=1 end
end})
live("borrow",{items={2},menu={-1},foes={0},space=5})
live("hit",{board="dbs",space=15})
live("shove",{board="dbs",space=59})
live("fly",{board="dbs",space=82,blowfish=1,init=function() h.put(1,10,2) end})
live("sandnorth",{board="spiny",space=3})
live("sandsouth",{board="spiny",space=38})
live("ledge",{board="spiny",dice={2},space=28,init=function() mem.set_u16(0x800CD0B4,5) end,
  done=function(me) return mem.u16(0x800CD0B4)==10 and me.coins==45 end})
live("nomirage",{done=rolled,board="spiny",items={14},init=function() mem.set_u16(0x800CD096,65535) end})
live("false",{board="spiny",items={9},space=5})
live("redsign",{board="woody",space=12,init=function() mem.set_u16(0x800CD098,0) end})
live("track",{board="creepy",space=5})
live("leftbridge",{board="waluigi",space=56,init=function() mem.set_u16(0x800CD096,1) end})
live("bomb",{board="waluigi",space=4,init=function() mem.set_u16(0x800CD098,1) end})
live("fuse",{board="waluigi",space=4})
live("bluff",{finishOn="battleSpaces",board="waluigi",space=123,junction=1})
for pick=0,3 do
  live("gear"..pick,{board="waluigi",space=119,dice={10},gear=pick,
    done=function() return h.steps_left()==7 or game.data.currentPlayerIndex==1 end})
end
live("gold21",{items={10},dice={6,7,8},done=rolled})
live("gold19",{items={10},dice={2,8,9},done=rolled})
live("low",{items={10},dice={1,2,3},done=rolled})
live("oddprize",lottery(15))
live("luckyitem",lottery(nil,true))
live("kardpass",{space=23,dice={3},items={15},skip=true,init=function() mem.set_u16(0x800CD0B4,35) end})
live("broke",{space=23,coins=0})
live("dry",{space=23,dice={1}})
live("warpto",{items={5},dice={3},init=function()
  for i=1,3 do h.put(i,at(23)) end
end})
live("warpfull",{items={5},foes={1,2},dice={2},init=function()
  for i=1,3 do h.put(i,at(14)) end
end})
live("chestbox",{items={6},foes={16},menu={-1},space=5})
live("girl",{items={4},menu={1,0,0},space=5})
live("buy",{finishOn="happeningSpaces",space=94,menu={0}})
live("wind",{items={0},dice={5,6},space=71,init=climb,done=function() return h.steps_left()==9 end})
live("reach",{finishOn="happeningSpaces",items={13},space=146,menu={1}})
live("curse",{items={2},dice={3},init=function(me) me.directionFlags=0x80 end,done=rolled})
live("cure",{items={0},dice={3,4},init=function(me) me.directionFlags=0x80 end,done=rolled})
live("victory",{items={8},coins=12,space=5,menu={1}})
live("bloop",{board="dbs",space=47,turn=3})
live("north",{board="dbs",space=25,turn=3})
live("bystander",{board="dbs",space=82,blowfish=1,turn=2,init=function() h.put(1,10,4) end})
live("other",{board="dbs",space=83,blowfish=1,turn=3,init=function()
  test.on_exec(0x80119ED0,function() gpr.v0=0 end)
end})
live("rollfish",{board="dbs",dice={1,3},init=shark,sushi_button=2,items={0}})
live("tunnel",{board="creepy",space=65,init=function() h.put(1,at(65)) end})
live("whomptwo",{board="creepy",space=142,items={2,2,2},skip=true,init=function() mem.set_u16(0x800CD098,2) end})
live("whompzero",{board="creepy",space=142,items={0,0,0},skip=true,init=function() mem.set_u16(0x800CD098,1) end})
live("downbridge",{board="waluigi",space=28,init=function() mem.set_u16(0x800CD096,1) end})
live("sandsix",{board="spiny",dice={6},junction=1,init=function()
  h.put(0,2,3,4) -- 89 toward 1, through the mirage to junction 132
end})
live("sandback",{board="spiny",dice={3},items={3},menu={0},junction=0,init=function(me)
  h.put(0,2,4,5)
  me.prevChain,me.prevChainIndex=2,3
end})
live("cart",{board="creepy",space=150,mine_cart=0})
live("duck",{board="creepy",space=150,mine_cart=1})
for i,board in ipairs({"chilly","dbs","spiny","woody","creepy","waluigi"}) do
  live("control"..i,{board=board,coins=10,init=function(_,p)
    dice.land(p,h.reachable_spaces(game.SPACE.BLUE)[1])
  end})
end
live("kardempty",{space=23,dice={3},items={15},skip=true})
live("kardno",{space=23,dice={3},items={15},skip=true,menu={1},init=function() mem.set_u16(0x800CD0B4,35) end})
live("deposit",{dice={3},space=23,init=function() mem.set_u16(0x800CD0B4,20) end})
live("depositlow",{dice={3},space=23,init=function() mem.set_u16(0x800CD0B4,19) end})
live("smallpot",{dice={1},space=23,init=function() mem.set_u16(0x800CD0B4,14) end})
live("exactpot",{dice={1},space=23,init=function() mem.set_u16(0x800CD0B4,15) end})
live("three",{items={4},menu={0,0},buyBag=true,space=5})
live("darkbag",{items={4},menu={1,0},buyBag=true,space=5})
-- Deliberately skip the invisible link in this one regression. With
-- this alignment, the video interrupt falls inside the positioning loop.
live("skip91",{init=function(me)
  h.put(0,at(91))
  me.prevChain,me.prevChainIndex=at(90)
  me.directionFlags=0x80
  dice.roll(0,6)
end,done=function() return h.steps_left()==4 end})
for i,board in ipairs({"chilly","dbs","spiny","woody","creepy","waluigi"}) do
  live("walk"..i,{board=board,dice={6},done=function()
    return h.steps_left()==3 or game.data.currentPlayerIndex==1
  end})
end
-- Control the two CPU accuracy draws (hit the intended arrow, never
-- jump early). The rotating gear, jump animation and exit are native.
for _,exit in ipairs({0,1,3}) do
  live("exit"..exit,{board="waluigi",space=119,dice={10},gear=exit,init=function()
    test.on_exec(0x8010949C,function() gpr.v0=0 end)
    test.on_exec(0x801094C8,function() gpr.v0=99 end)
    test.on_exec(0x80109510,function() t.eq(mem.u32(0x8011E338),exit,"arrow on takeoff") end)
    test.on_exec(0x80109600,function() t.eq(mem.u32(0x8011E334),exit,"arrow on landing") end)
  end,done=function() return h.steps_left()==7 or game.data.currentPlayerIndex==1 end})
end
-- Exercise missing die totals, including a full Golden Mushroom turn.
for _,faces in ipairs({{5,7},{6,7},{7,8},{7,9},{8,9},{8,10},{10,10},{7,8,10}}) do
  local sum=faces[1]+faces[2]+(faces[3] or 0)
  live("sum"..sum,{items={#faces==3 and 10 or 0},dice=faces,done=rolled})
end
-- A complete first turn gives the replay a verified start for P2's no-map tests.
local function fullTurn(item,faces,menu)
  return {usePlayer=2,menu=menu,handoff=3,init=function()
    multi({1,faces},{2})
    game.players[1].items[0]=item
  end}
end
live("goldwalk",fullTurn(10,{3,4,5},{1}))
live("lampwalk",fullTurn(14,7,{1}))
-- P4 finishes a lamp turn. Stop at the round roulette, before any rules
-- screen or next-player handoff can make the test pass late.
live("lampround",{usePlayer=4,menu={1},init=function()
  multi({1,1,1,4},{2,2,2})
  game.players[3].items[0]=14
end,done=function()
  return game.data.currentPlayerIndex==3 and game.is_board_scene(game.scene())
    and mem.u32(0x80102C04)~=0 and mem.u8(0x80102C0D)<=game.MINIGAME_TYPE.FOUR_PLAYER
end})
live("luckwalk",fullTurn(9,7))
live("backwalk",fullTurn(3,4,{1}))
live("backlong",fullTurn(3,6,{1}))
live("reversewalk",{items={3},menu={0},dice={6},handoff=2,init=function(me)
  h.put(0,at(43))
  me.prevChain,me.prevChainIndex=at(42)
  me.coins=46
end})
live("rightup",{dice={4},space=62,init=climb,done=function() return h.steps_left()==2 end})
live("luckyeight",lottery(8))
live("suitwalk",{items={13},dice={8},handoff=2})
live("southgate",{board="creepy",space=115,skip=true,items={1}})
live("sixsteps",lucky7(50,{6,1,2}))
live("onestep",lucky7(50,{6,1}))
live("warodd",{space=9,coins=60,init=function(me)
  me.coins=9
  for i=0,4 do mem.set_u16(0x80101E44+2*i,50) end
  for i=0,3 do game.players[i].cpuDifficulty=i==0 and 0 or 3 end
end})
live("warlow",{space=9,coins=20,init=function()
  for i=0,4 do mem.set_u16(0x80101E44+2*i,10) end
  for i=0,3 do game.players[i].cpuDifficulty=0 end
end})
-- Each set is held before the final minigame begins.
local function finalItems(sets)
  return {state="mp3/chilly/round_end",init=function()
    game.data.currentTurn=game.data.totalTurns
    for i,items in ipairs(sets) do
      for slot,item in ipairs(items) do game.players[i-1].items[slot-1]=item end
    end
    h.set_colors({1,1,1,1})
    h.force_minigame(39)
  end,done=function() return game.scene()==112 end}
end
live("finalshop",finalItems({{0,2,14},{3,4,5},{6,7,8},{9,10,11}}))
live("finalrare",finalItems({{0,9,14},{12,13,15},{16,17,18},{0,1,12}}))
for n=1,3 do
  live("timer"..n,{board="waluigi",space=4,init=function() mem.set_u16(0x800CD098,n+1) end})
end
live("pay20",{space=23,dice={2},init=function() mem.set_u16(0x800CD0B4,15) end})
live("bellwalk",{items={11},space=146,menu={0,0,1}})
live("bellkey",{items={11,1},space=121,menu={0,0,0},finishOn="chanceSpaces"})
local function throughGate(me) return h.chain_space(me.chain,me.chainIndex)==63 end
live("mushkey",{items={0,1},space=121,dice={1,1},done=throughGate})
live("goldkey",{items={10,1},space=121,dice={1,2,1}})
live("shopkey",{items={4,1},space=121,menu={0,1,0},finishOn="chanceSpaces"})
live("keyslot3",{items={13,0,1},skip=true,space=121,done=throughGate})
for n=2,4 do
  live("shop"..(n+1),{items={4},menu={0,0,n},foes={1,0,4},done=rolled})
end
live("latebag",{items={4},turn=28,menu={0,0},buyBag=true,init=function() game.data.totalTurns=30 end,done=rolled})
live("latebagdark",{items={4},turn=28,menu={1,0},buyBag=true,init=function() game.data.totalTurns=30 end,done=rolled})
live("ridewest",{space=143,snowball=2,handoff=2,init=function()
  t.once(0x8011A934,function() gpr.v0=1 end)
end})
-- In Three Door Monty P3 and P4 give no answer. Let the game assign
-- places and divide the pot.
live("shared",{space=9,coins=100,init=function()
  for i=0,4 do mem.set_u16(0x80101E44+2*i,30) end
  test.on_write(0x800CD068,"s8",function(v) if v==47 then return 43 end end)
end,tick=function()
  for i=2,3 do h.set_cpu(i,game.scene()~=43,i) end
end})
for _,exit in ipairs({0,1,3}) do
  live("gearwalk"..exit,{board="waluigi",gear=exit,handoff=3,init=function()
    multi({1,exit==0 and 2 or 1},{2,119})
    test.on_exec(0x8010949C,function() gpr.v0=0 end)
    test.on_exec(0x801094C8,function() gpr.v0=99 end)
  end})
end
live("gearpick",{board="waluigi",space=119,gear=0,finishOn="itemSpaces",init=function()
  test.on_exec(0x8010949C,function() gpr.v0=0 end)
  test.on_exec(0x801094C8,function() gpr.v0=99 end)
end})
live("gearswitch",{board="waluigi",space=119,gear=3,dice=4,finishOn="happeningSpaces",init=function()
  test.on_exec(0x8010949C,function() gpr.v0=0 end)
  test.on_exec(0x801094C8,function() gpr.v0=99 end)
end})
live("repel2",{items={11},foes={1,12},space=5,menu={0,0}})
live("repel3",{items={11},foes={1,1,12},space=5,menu={0,0}})
live("chestlamp",{items={6},foes={9},menu={-1},done=rolled})
live("chestbell",{items={6},foes={11},menu={-1},done=rolled})
live("chestsuit",{items={6},foes={13},menu={-1},done=rolled})
live("chestgold",{items={6},foes={10},menu={-1},done=rolled})
live("shopmatch",{items={4},menu={0,0,0},foes={0,1,12},done=rolled})
live("warpboo",{items={5},dice=2,finishOn="happeningSpaces",init=function()
  for i=1,3 do h.put(i,at(37)) end
  game.players[0].coins=30
  game.players[1].coins=20
  game.players[2].coins=40
end})
live("warpshop",{items={5},menu={1},init=function()
  for i=1,3 do h.put(i,at(2)) end
  h.toads_shop()
end})
live("warpstar",{items={5},menu={1},dice=3,init=function()
  for i=1,3 do h.put(i,at(93)) end
end})
live("warpbaby",{items={5},menu={1},init=function()
  for i=1,3 do h.put(i,at(2)) end
  t.once(0x8010B7D0,function() gpr.v0=0 end)
end})
for _,gate in ipairs({133,135}) do
  live("sea"..gate,{board="dbs",space=gate,items={1},skip=true,finishOn="chanceSpaces"})
end
for n=1,3 do
  live("buttons"..n,{board="dbs",dice=4,sushi_button=0,init=function()
    shark()
    mem.set_u16(0x800CD096,1<<n)
    mem.set_u16(0x800CD098,n==3 and 2 or 3)
  end})
end
live("evenhit",{board="dbs",turn=2,dice=4,init=shark,sushi_button=3})
live("warprank",{items={5},dice=1,init=function(me)
  for i=1,3 do h.put(i,at(2)) end
  me.coins=20
  game.players[1].coins=10
  game.players[2].coins=40
end,menu={1}})
live("poisonthird",{items={2},menu={0},dice=3,done=rolled,init=function(me)
  me.coins=20
  game.players[1].coins=10
end})
live("suitzero",{items={13},dice=3,handoff=2,init=function()
  for i=1,3 do h.put(i,at(55)) end
end})
live("warpitem",{items={5},dice=2,init=function()
  for i=1,3 do h.put(i,at(88)) end
end,finishOn="itemSpaces"})
live("secondkey",{items={4,1},menu={0,0,1},done=rolled})
live("thirdkey",{items={4,0,2},menu={0,0,1},done=rolled})
live("thirdshroom",{items={4,0,2},menu={0,0,0},done=rolled})
live("onebag",{items={4,0,2},menu={0,0},buyBag=true,done=rolled})
live("repelled",{items={11},coins=70,foes={12},menu={1,0},done=rolled,init=function()
  for i=1,3 do game.players[i].stars=1 end
end})
live("nearstar",{items={9},dice=1,init=function()
  for i=0,3 do h.move_before(i,94) end
end})
live("nearlamp",{items={14},dice=1,menu={1},init=function() h.move_before(0,94) end})
live("longduel",{items={8},coins=100,menu={0},done=rolled})
live("prevduel",{items={8},coins=100,menu={2},done=rolled})
live("longsuit",{victims="2,3,4",items={13},dice=6,init=function()
  for i=1,3 do h.put(i,at(i*11)) end
end})

live("sandlong",{board="spiny",space=31,dice=6})
live("phonegift",{board="spiny",space=29,init=function()
  test.on_write(0x80109568,"s32",function(v)
    if game.scene()==game.SCENE.BOWSER_EVENT and v>=0 and v<8 then return 3 end
  end)
end})
live("aiphone",{spins="2,1",items={7},menu={1},space=3})
for _,mode in ipairs({"guess","buttons"}) do
  live("phonecaller_"..mode,{spins="2,1",items={7},menu={1},space=3,caller=mode,init=function()
    test.message(json.encode(json.object{type="hello",human_bowser=true}),"decide")
  end})
end
local function rightWins()
  -- Set the winning side independently of the CPU cursor.
  test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 69 end end)
  test.on_exec(0x80105D8C,function() if game.scene()==game.SCENE.GAME_GUYS_MAGIC_BOXES then gpr.v0=0 end end)
end
live("aiboxstop",{boxes="right",space=37,coins=50,init=rightWins,choose=function(m,c)
  if m.kind=="magic_box" then return m.box_round==1 and 1 or 2 end
  return c
end,verify=function(me) t.eq(me.coins,100,"cash out at double") end})
live("aiboxlose",{boxes="left",space=37,coins=50,magic_box=0,init=rightWins,
  verify=function(me) t.eq(me.coins,0,"wrong side loses stake") end})
live("aibroke",{spins="1",board="dbs",space=37,coins=0})
live("shuffle",{spins="1",board="dbs",space=37,init=function()
  test.on_write(0x80109568,"s32",function(v)
    if game.scene()==game.SCENE.BOWSER_EVENT and v>=0 and v<8 then return 6 end
  end)
end})
live("othercake",{space=37,sweet_surprise=1,init=cakeRace(math.huge)})
live("bigwheel",{space=37,roulette_bet=5,init=function()
  test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 67 end end)
end})
live("shopclimb",{space=71,dice=5,menu={1},init=function()
  climb()
  t.once(0x8010B7D0,function() gpr.v0=0 end)
end})
live("shiftstar",{items={9},done=rolled,init=function()
  -- 94 -> 18 moves out of range of 90 and 60, into range of 12.
  for i,v in ipairs({90,12,60}) do h.put(i,at(v)) end
end})
live("warpgate",{items={5,1},dice=2,init=function()
  for i=1,3 do h.put(i,at(62)) end
end,done=throughGate})
live("poisonkey",{items={2,1},menu={0},space=121,dice=2,done=throughGate})
live("fishse",{board="dbs",dice=6,space=78,blowfish=1,init=function()
  test.on_exec(0x80119ED0,function() gpr.v0=4 end)
end})
live("fishsouth",{board="dbs",dice=6,space=78,blowfish=1,init=function()
  test.on_exec(0x80119ED0,function() gpr.v0=0 end)
end})
live("toadwheel",{space=37,roulette_bet=4,init=function()
  test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 67 end end)
end})
live("nextquiz",{space=1,menu={1},init=function() test.on_exec(0x800FE478,function() gpr.v0=0 end) end})
live("lastquiz",{space=1,menu={2},init=function() test.on_exec(0x800FE478,function() gpr.v0=0 end) end})
live("nextbaby",{space=1,menu={1},init=function() test.on_exec(0x800FE478,function() gpr.v0=1 end) end})
live("digits",{coins=108,space=5,init=function(me) me.stars=1 end})
live("cycle",{items={7},menu={0},init=function()
  multi({3,1,2,1},{})
  test.on_write(0x80109568,"s32",function(v)
    if game.scene()==game.SCENE.BOWSER_EVENT and v>=0 and v<8 then return 4 end
  end)
end,done=function() return game.data.currentPlayerIndex==3 and rolled() end})
-- Cover both directions independently. Use the assigned map, not the
-- visible color, because Lucky spaces are still blue in MP3's space table.
for _,offset in ipairs({-1,1}) do
  live(offset==-1 and "nextlucky" or "beforelucky",{config={lucky_spaces=true,event_log=true},
    state="mp3/chilly/turn1",init=function()
    local extra=h.extra_spaces()
    for _,space in ipairs(h.reachable_spaces(game.SPACE.BLUE)) do
      local c,k=at(space)
      local neighbor=h.chain_space(c,k+offset)
      if extra[space+1]~=game.LUCKY and extra[neighbor+1]==game.LUCKY then
        dice.land(0,space)
        game.data.coinHiddenBlock=space
        t.note("LUCKY ",space," ",neighbor)
        return
      end
    end
    t.fail("no reachable blue next to a Lucky Space")
  end})
end
-- Open the scroll map as P2, then hand back to the CPU for the same
-- 2 + 6 Mushroom turn as live.boost.
local mapped=boost(6)
local setup=mapped.init
mapped.init=function()
  setup()
  h.set_cpu(1,false,0)
  local opened,closed=false,false
  t.once(0x8010067C,function()
    opened=true
    t.once(gpr.ra & 0xFFFFFFFF,function()
      closed=true
      h.set_cpu(1,true)
    end)
  end)
  return function()
    if game.data.currentPlayerIndex==1 and not closed then
      t.hold(0,test.frame()%8<4 and (opened and t.PAD.B or t.PAD.R) or 0)
    else t.release(0) end
  end
end
live("mapped",mapped)
-- Start during the walk into the shop. Select the host and the stock row,
-- then have MP3 charge the player and put the purchase in the empty slot.
local function stock(toad,late)
  t.once(0x8010B7D0,function() gpr.v0=toad and 1 or 0 end)
  t.once(h.STOCK_RETURN,function()
    gpr.s1=late and 2 or 0
    gpr.v0=late and 2 or 0
  end)
end
-- Indexed by item to buy. Each row is the inventory *before* purchase.
local purchases = {
  [0]={{3,4},{5,6},{7,8},{9,10},{11,12},{13,14}},
  [1]={{3,4},{5,6},{7,8},{9,10},{11,12},{13,14},{0,1},{13,1}},
  [2]={{14,8},{0,1},{2,3},{4,5},{6,7},{9,10},{11,12},{13}},
  [3]={{0,4},{3,5},{7,8},{10,11},{12,13},{14}},
  [4]={{0,1},{2,3},{4,5},{6,7},{8,9},{10,11},{12,13},{14}},
  [5]={{1,2},{3,4},{6,7},{8,9},{11,12},{13,14}},
  [6]={{6,8},{0,1},{4,7},{9,10},{11,12},{13,14}},
  [7]={{0,1},{2,3},{4,5},{6,8},{7,9},{10,12},{13,14}},
  [8]={{0,1},{2,3},{4,5},{6,7},{8,9},{10,11},{12,13},{14}},
  [9]={{0,1},{2,3},{4,5},{7,8},{9,10},{11,12},{13,14}},
  [10]={{2,3},{4,5},{6,7},{8,9},{10,11},{13}},
  [11]={{0,1},{2,3},{4,5},{6,7},{8,9},{10,12},{11,13},{14}},
  [12]={{1,11},{0,2},{3,4},{7,8},{9,10},{12,13}},
  [13]={{0,1},{2,4},{5,6},{7,8},{9,10},{12,14},{13}},
  [14]={{0,2},{4,8},{0,1},{2,3},{5,6},{7,9},{10,11},{12,13},{14}},
 }
-- Host, late stock, zero-based menu index.
local offers = {
  [0]={true,false,0}, {true,false,1}, {false,false,1}, {false,false,2},
  {true,false,2}, {true,false,3}, {false,false,3}, {false,true,3},
  {true,true,2}, {false,true,4}, {true,false,4}, {false,false,5},
  {true,true,4}, {false,false,4}, {true,false,5}
}
for id=0,14 do
  local offer=offers[id]
  for _,held in ipairs(purchases[id]) do
    live("buy"..id.."_"..table.concat(held,"_"),{state="mp3/shop/walking",items=held,
      init=function() stock(offer[1],offer[2]) end,menu={0,offer[3]},
      done=function(me) return me.items[#held]~=-1 or game.data.currentPlayerIndex~=0 end})
  end
end
-- Warp to a real stop and let MP3 walk the entire second leg.
local luckyConfig={lucky_spaces=true}
for k,v in pairs(config) do luckyConfig[k]=v end
for _,pair in ipairs({
  {0,2,"redSpaces"},
  {1,1,"redSpaces"},
  {5,1,"luckySpaces"},
  {6,1,"luckySpaces"},
  {9,1,"blueSpaces"},
  {10,1,"happeningSpaces"},
  {20,2,"bankSpaces"},
  {21,1,"bankSpaces"},
  {22,1,"luckySpaces"},
  {27,1,"battleSpaces"},
  {36,1,"gameGuySpaces"},
  {37,2,"blueSpaces"},
  {39,1,"bowserSpaces"},
  {40,1,"luckySpaces"},
  {43,1,"luckySpaces"},
  {44,1,"bankSpaces"},
  {55,8,"chanceSpaces"},
  {57,1,"luckySpaces"},
  {70,1,"blueSpaces"},
  {78,1,"battleSpaces"},
  {78,2,"luckySpaces"},
  {91,1,"gameGuySpaces"},
  {96,1,"chanceSpaces"},
  {97,1,"blueSpaces"},
}) do
  local first,steps,field=table.unpack(pair)
  local desert=first==55
  live("stop"..first.."_"..steps,{items={5},dice=steps,board=desert and "spiny" or nil,
    state=not desert and "mp3/chilly/turn1" or nil,config=not desert and luckyConfig or nil,
    menu={1},init=function()
      -- A Warp Block copies the destination player's next link too.
      local c,k=at(first)
      for i=1,3 do
        h.put(i,c,k,k+1)
        local nextSpace=({[78]=93,[97]=83})[first]
        if nextSpace then
          local q=game.players[i]
          q.nextChain,q.nextChainIndex=at(nextSpace)
        end
      end
    end,done=function(me)
      if field=="luckySpaces" then return game.lucky_space_count(0)>0 or game.data.currentPlayerIndex~=0 end
      return me[field]>0 or game.data.currentPlayerIndex~=0
    end})
end
-- A Suit takes at most 20 per victim. Two victims give exact totals above 20.
for amount=18,30 do
  if amount~=20 then
    live("suit"..amount,{items={13},dice=4,done=function(me) return me.coins>=50+amount or game.data.currentPlayerIndex~=0 end,init=function()
      for i=1,3 do h.put(i,at(i==1 and 11 or i==2 and 22 or 55)) end
      game.players[1].coins=10
      game.players[2].coins=amount-10
    end})
  end
end
for i,pair in ipairs({{10,2},{10,3},{0,14},{0,2},{0,3}}) do
  live("swaplot"..i,{items={16},foes=pair,menu={-1},done=rolled})
end
-- Control the rank-weighted Random draw, not the victim or their counters.
local function targetDraw(n)
  t.once(0x800EF160,function() gpr.v0=n end)
end
-- Identical positions, inventories, or balances must not hide the recipient.
live("target_warp",{items={5},target=4,done=rolled,init=function(me)
  for i=1,3 do h.put(i,me.chain,me.chainIndex) end
  test.on_exec(0x800ECD00,function()
    t.eq(mem.s16(0x80102C52),3,"P4 selected in warp data")
  end)
end})
live("target_suit",{items={13},dice=4,victims="2,3,4",done=function(me) return me.coins>=110 end,init=function()
  for i=1,3 do h.put(i,at(11)) end
end})
live("target_broke",{items={17},menu={2},target=3,done=rolled,init=function()
  for i=1,3 do game.players[i].coins=0 end
end})
live("target_charm",{items={17},menu={-1},target=2,done=rolled,init=function()
  for i=0,3 do game.players[i].coins=0 end
  targetDraw(45)
end})
live("target_gift",{items={7},menu={3},spinner=4,done=rolled,init=function() game.players[3].coins=0 end})
live("target_self",{items={7},menu={0},spinner=1,done=rolled})
live("target_phone",{items={7},menu={-1},spinner=4,done=rolled,init=function()
  -- The built-in CPU can sample the picker before choosing Random.
  for i=0,3 do game.players[i].coins=50-i end
  test.on_exec(0x800EF160,function() gpr.v0=99 end)
end})
for _,board in ipairs({"chilly","dbs","spiny","woody","creepy","waluigi"}) do
  live("target_box_"..board,{board=board,items={16,1},foes={1},menu={1},target=3,done=rolled})
  live("target_chest_"..board,{board=board,items={6},menu={0},target=2,done=rolled})
end
live("swapsecond",{target=3,items={5},done=rolled,init=function()
  for i,coins in ipairs({20,40,30}) do
    game.players[i].coins=coins
    h.put(i,at(2))
  end
  targetDraw(45)
end})
for _,item in ipairs({2,3}) do
  local draw=item==3 and 94 or 45
  live("random"..item.."_"..draw,{target=item==3 and 4 or 2,items={item},menu={-1},done=rolled,init=function() targetDraw(draw) end})
end
live("randomglove",{items={8},menu={-1},done=function()
  local scene=game.scene()
  return scene>=49 and scene<=58
end})

for _,draw in ipairs({73,81}) do
  live("hidden"..draw,{space=5,init=function()
    game.data.itemHiddenBlock=5
    t.once(0x800FDE84,function() gpr.v0=draw end)
  end})
end

-- Supply the prize faces as Chance Time builds its block. Let the CPU
-- stop all three blocks and the game carry out the transfers.
for _,prize in ipairs({0,1,2,5,7}) do
  for _,swap in ipairs({true,false}) do
    if swap==(prize==5) or prize==0 then
      live("prize"..prize..(swap and "swap" or "give"),{space=64,
        config={event_log=true,chance_swap_instead_of_transfer=swap},
        init=function()
          for i=0,3 do
            game.players[i].coins=40+i*9
            game.players[i].stars=i+2
          end
          test.on_exec_done(0x8010D190,function()
            if game.scene()==game.SCENE.CHANCE_TIME then gpr.v0=prize end
          end)
        end})
    end
  end
end

-- Magic Boxes picks the winning side and the CPU's planned choices
-- during setup. Exercise the actual animation, dialogs and payout.
for side=0,1 do
  live("boxrun"..side,{space=37,coins=50,magic_box=side,boxes=side==0 and "left,left,left" or "right,right,right",init=function()
    test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return 69 end end)
    for _,addr in ipairs({0x80105D8C,0x80105E2C,0x80105E50,0x80105E8C}) do
      test.on_exec(addr,function()
        if game.scene()==game.SCENE.GAME_GUYS_MAGIC_BOXES then
          gpr.v0=addr==0x80105D8C and 1-side or addr==0x80105E8C and 1-side or 2
        end
      end)
    end
  end})
end
-- Loop from cactus 1 via 99 back to junction 114 three times, then jump.
live("cactusloop",{board="spiny",space=114,items={10},dice={7,7,10},menu={1,1,1},choose=function(m,c)
    if m.kind~="junction" then return c end
    if m.space==114 then
      local jump=h.steps_left()<=8 and 1 or 0
      for j,v in ipairs(m.choices) do if v.jumps==jump then return j-1 end end
    elseif m.space==111 then
      for j,v in ipairs(m.choices) do if v.space==99 then return j-1 end end
    end
    return c
  end})
live("cactusbank",{board="spiny",space=114,dice=3,junction=1})
live("sandduel",{board="spiny",items={8},menu={1},space=3})
live("monty",{board="woody",space=104,items={13},handoff=2})
live("whompboo",{board="creepy",space=2,init=function() mem.set_u16(0x800CD096,1) end})
local function starSlot(slot)
  local current=0x800CD05E+mem.u8(0x800CD05D)
  for i=0,7 do
    if mem.u8(0x800CD05E+i)==slot then
      mem.set_u8(0x800CD05E+i,mem.u8(current))
      mem.set_u8(current,slot)
      return
    end
  end
end
live("trackstar",{board="creepy",space=5,init=function() starSlot(2) end})
live("trackwest",{board="creepy",space=30})
for j=0,1 do
  live("pit"..j,{board="waluigi",space=123,junction=j,init=function()
    test.on_exec(0x800EEFE0,function()
      if gpr.ra==0x8010A900 then gpr.v0=0 end
    end)
  end})
end
live("pipecross",{board="waluigi",items={0},dice={7,8},space=118,menu={1},done=function() return h.steps_left()==11 end})
live("southwest",{board="waluigi",items={1},skip=true,space=149,junction=1,finishOn="bowserSpaces"})
live("lowerbridge",{board="waluigi",space=151,junction=1,items={2},dice=1,menu={0},init=function()
  mem.set_u16(0x800CD096,1)
end})
live("upperbridge",{board="waluigi",space=116,junction=1,init=function()
  mem.set_u16(0x800CD096,0)
end})
live("reversebridge",{board="waluigi",items={3},menu={0},dice=2,junction=1,init=function(me)
  h.put(0,11,6,7)
  me.prevChain,me.prevChainIndex=11,5
  mem.set_u16(0x800CD096,0)
end})
live("reversegate",{items={3,1},dice=2,finishOn="battleSpaces",menu={0,0},init=function(me)
  h.put(0,9,6,7)
  me.prevChain,me.prevChainIndex=9,5
end})
live("revolution",{space=40,init=function(me)
  me.coins=100
  for i=1,3 do game.players[i].coins=4 end
  test.on_write(0x80109568,"s32",function(v)
    if game.scene()==game.SCENE.BOWSER_EVENT and v>=0 and v<8 then return game.BOWSER_EVENT.REVOLUTION end
  end)
end})

for _,id in ipairs({0,2,3,5,7,9,10,11,13}) do
  local row=offers[id]
  local s={items={id},coins=100,space=119,dice=id==0 and {1,1} or id==10 and {1,1,1} or 1,
    menu=id==11 and {0,1} or (id==2 or id==3 or id==7) and {1} or {},
    choose=function(m,c)
      if m.kind=="menu" then
        for _,v in ipairs(m.choices) do
          if (v.label or ""):match("Item Bag") then return row[3] end
        end
      end
      return c
    end,init=function()
      stock(row[1],row[2])
      if id==5 then for i=1,3 do h.move_before(i,119) end end
    end}
  if id==5 then s.space=nil end
  live("rebuy"..id,s)
end
live("twoshops",{items={4},menu={1,1,1},space=119,init=function() stock(false,false) end})
live("repellant",{state="mp3/shop/walking",menu={0,4},init=function() stock(true,true) end,
  done=function(me) return me.items[0]~=-1 end})
live("bagglove",{state="mp3/shop/walking",buyBag=true,init=function()
  h.toads_shop()
  t.once(0x8010C1D8,function() gpr.v0=96 end)
end})
local function dip(pool,miss)
  return {space=1,foes={11},init=function()
    test.on_exec(0x800FE478,function() gpr.v0=2 end)
    itemPool(pool)
    if miss then
      test.on_exec(0x80109A54,function() if game.scene()==62 then gpr.v0=0 end end)
    end
  end}
end
live("dipbell",dip({11,9,0,10,14}))
live("diplucky",dip({9,11,0,10,14}))
live("dipmagic",dip({14,0,4,8,2}))
live("dipmiss",dip({1,0,4,8,2},true))


-- Enter practice with R and confirm with A on the rules screen. The
-- practice player was human when the AI would normally plan its target.
-- Aim for the Key here, then let MP3 move Dorrie and decide the prize.
local function practice(miss)
  return {space=1,init=function()
    test.on_exec(0x800FE478,function() gpr.v0=2 end)
    itemPool({1,0,4,8,2})
    local played,scene,start=0,0,0
    test.on_exec(0x80109A4C,function()
      if game.scene()~=62 or played~=1 then return end
      for j=0,5 do
        if j~=mem.s32(0x8010A200) and mem.s32(0x8010A208+4*j)==1 then
          gpr.s0=j
          return
        end
      end
      t.fail("no Skeleton Key")
    end)
    test.on_exec(0x80109A54,function()
      if game.scene()==62 then
        gpr.v0=(miss and played==2) and 0 or 99
      end
    end)
    return function()
      local now=game.scene()
      if now~=scene then
        scene,start=now,test.frame()
        if now==62 then
          played=played+1
          t.release(0)
          h.set_cpu(0,true,0)
        end
      end
      if played==0 and (now==71 or now==112) then h.set_cpu(0,false,0) end
      if now==112 then
        local elapsed=test.frame()-start
        if played==0 then
          local handler=mem.u32(0x8010DCA4)
          t.hold(0,handler==0x8010C124 and t.PAD.R or handler==0x8010C5C4 and elapsed%8<4 and t.PAD.A or 0)
        end
        t.check(elapsed<650,"start game")
      end
    end
  end}
end
live("practicemiss",practice(true))
live("practicematch",practice(false))
live("otherglove",{items={8},menu={-1},init=function()
  game.players[1].coins=0
end,done=function() local sc=game.scene() return sc>=49 and sc<=58 end})
local function gearLand(name,exit,n,field,path,lucky)
  live(name,{board="waluigi",gear=exit,dice=n,space=119,config=lucky and luckyConfig or nil,
    menu={1,1},init=function()
      test.on_exec(0x8010949C,function() gpr.v0=0 end)
      test.on_exec(0x801094C8,function() gpr.v0=99 end)
    end,choose=function(m,c)
      if m.kind=="junction" then
        for j,v in ipairs(m.choices) do if path[v.space] then return j-1 end end
      end
      return c
    end,done=function(me)
      return game.data.currentPlayerIndex~=0 or (field and me[field]>0) or (lucky and game.lucky_space_count(0)>0)
    end})
end
gearLand("gearbattle",1,5,"battleSpaces",{[89]=true})
gearLand("gearbowser",0,5,"bowserSpaces",{[59]=true})
gearLand("gearchance",0,9,"chanceSpaces",{[59]=true,[52]=true})
gearLand("gearguy",1,4,"gameGuySpaces",{[92]=true})
gearLand("gearred",0,4,"redSpaces",{[60]=true})
gearLand("gearlucky",1,1,nil,{},true)
live("islandguess",{board="waluigi",init=function()
  multi({1,1,1,1},{42,5,7,9})
end,done=function() return mem.u16(0x800CD09A)~=3 end})
-- Land on the first bank, then warp to a foe one space before the
-- other bank next turn. Both bank stops and the transfer are MP3's.
live("banksagain",{items={5},choose=function(m,c)
  if m.kind=="item_use" and m.turn==1 then return 0 end
  return c
end,init=function()
  multi({1,1,1,1},{23,44,44,44})
  test.on_exec_done(0x800DF120,function() game.data.minigameRoulette[gpr.v0]=39 end)
  local ready=false
  return function()
    if not ready and game.data.currentTurn>=2 and game.scene()==72 then
      dice.roll(0,1)
      ready=true
    end
  end
end,done=function(me) return me.bankSpaces>=2 or game.data.currentTurn==2 and game.scene()==72 and game.data.currentPlayerIndex==1 end})


live("thirtybank",{space=23,dice=2,done=function() return mem.u16(0x800CD0B4)==30 end,init=function() mem.set_u16(0x800CD0B4,25) end})
live("thirdstar",{space=5,init=function(me)
  me.stars=2
  game.data.starHiddenBlock=5
end})
live("whomptriple",{board="creepy",items={0,0},skip=true,space=8,init=function()
  mem.set_u16(0x800CD098,1)
  test.on_exec(0x80109A54,function() if game.scene()==62 then gpr.v0=99 end end)
  test.on_exec(0x800FE478,function() gpr.v0=2 end)
  itemPool({0,1,2,3,7})
end})


-- Real choice windows for the server's combined decision tests.
-- Force only the snowball's direction. The unmodified AI Players mod
-- still asks at the ordinary timed window, after the walk.
local function snowWalk(name,chain,index,roll,direction,s)
  s.dice,s.handoff=roll,2
  s.init=function(me,p)
    h.put(p,chain,index,index+1)
    t.once(0x8011A934,function()
      gpr.v0=direction
      if s.change then me.coins=me.coins-1 end
    end)
  end
  live("policysnow"..name,s)
end
snowWalk("fork",15,8,5,1,{junction=1,snowball=1})
snowWalk("miss",15,8,5,0,{junction=1})
snowWalk("shop",8,4,3,0,{menu={0,0},snowball=2})
snowWalk("west",8,4,3,1,{menu={0,0},snowball=1})
snowWalk("change",8,4,3,0,{menu={0,0},change=true,snowball=0})
snowWalk("direct",10,6,4,0,{snowball=1})
snowWalk("item",10,6,4,1,{items={1},skip=true,snowball=0})
live("policyback",{state="mp3/shop/walking",menu={0,-1,1},init=function() stock(true,false) end})
live("policyroute",{board="spiny",space=132,dice=4,junction=1,finishOn="battleSpaces"})
local function routeTo(a,b)
  return function(m,c)
    if m.kind=="junction" then
      for i,v in ipairs(m.choices) do
        if v.space==a or v.space==b then return i-1 end
      end
    end
    return c
  end
end
-- Walk from Start through the shop to the first Spiny Desert junction.
live("policybuyroute",{board="spiny",dice=6,coins=10,menu={0,2},choose=routeTo(65)})
live("policybackroute",{board="spiny",dice=6,coins=10,menu={0,-1,1},choose=routeTo(65)})
live("policycactusshop",{board="spiny",space=71,dice=7,coins=10,menu={0,0},choose=routeTo(99)})
live("policycactustwo",{board="spiny",space=114,dice=2,junction=2})
for jumps=0,2 do
  local exit = routeTo(({57,24,86})[jumps+1])
  live("policycactusrev"..jumps,{board="spiny",dice=2,items={3},menu={0},
    finishOn=jumps==0 and "chanceSpaces" or nil,init=function(me)
    h.put(0,9,14,15) -- 75, after the fork at 114
    me.prevChain,me.prevChainIndex=9,13
  end,choose=function(m,c)
    if m.kind~="junction" then return c end
    if m.space==114 then return jumps end
    return exit(m,c)
  end})
end
live("policygate",{board="spiny",space=138,dice=5,items={1},skip=true,menu={0},choose=routeTo(49,50),finishOn="bowserSpaces"})
live("policybank",{board="creepy",space=130,dice=7,choose=routeTo(67,73)})
live("policykard",{board="creepy",space=130,dice=7,items={15},skip=true,menu={1},choose=routeTo(67,73)})
live("policyshop",{space=108,dice=5,menu={1},choose=routeTo(77)})
live("policyboo",{space=145,dice=4,menu={0,0},choose=routeTo(35),finishOn="happeningSpaces"})
live("policyphone",{items={4},menu={1,0,1},done=rolled})
-- Same 1v3 with both provider assignments. Check actual difficulty after
-- leaving the rules screen, including decisions that select a third level.
local function levelTest(name, swap, levels)
  local cfg={}
  for k,v in pairs(config) do cfg[k]=v end
  for i,k in ipairs({"luigi","peach","daisy","mario"}) do
    cfg.ai_customize=true
    cfg.ai_effort="High"
    cfg["ai_"..k.."_provider"] = ((i<=2)~=swap) and (i%2==1 and "ChatGPT" or "OpenAI") or "Global"
    cfg["ai_"..k.."_cap"]="Large"
    cfg["ai_"..k.."_effort"]="High"
  end
  live(name,{config=cfg,state="mp3/chilly/round_end",init=function()
    for i=0,3 do game.players[i].cpuDifficulty=3 end
    h.set_colors({2,1,1,1})
    h.force_minigame(1)
  end,choose=function(m,c)
    if m.kind=="minigame_level" then return 3-levels[m.player] end
    return c
  end,done=function()
    if game.scene()~=1 then return false end
    for i=0,3 do t.eq(game.players[i].cpuDifficulty,levels[i+1],"P"..(i+1).." level played") end
    return true
  end})
end
levelTest("policylevel",false,{0,2,3,1})
levelTest("policyreview",true,{3,2,3,3})

-- Capture all four live prompts while MP3 advances the round counter.
-- The Battle case walks to the space instead and keeps the lander's turn.
local function levelFacts(name, turn, mg, colors, enabled, doubled)
  local cfg={double_coin_minigames=enabled,random_bonus=enabled}
  if name=="round29" then cfg.bonus_red="" end
  for k,v in pairs(config) do cfg[k]=v end
  live("policy"..name,{config=cfg,turn=turn,state=mg and "mp3/chilly/round_end" or nil,
    space=not mg and 9 or nil,init=function()
      game.data.totalTurns=30
      for i=0,3 do game.players[i].cpuDifficulty=3 end
      if mg then
        h.set_colors(colors)
        h.force_minigame(mg)
      else
        -- Keep the Battle roulette from cancelling the game with a zero stake.
        for i=0,4 do mem.set_u16(0x80101E44+2*i,20) end
      end
    end,choose=function(m,c)
      if not mg and m.kind=="minigame_level" and m.player==m.minigame.initiator then return 3 end
      return c
    end,verify=function(_,p)
      if mg then return end
      for i=0,3 do
        t.eq(game.players[i].cpuDifficulty,i==p and 0 or 3,"only the Battle lander plays Easy")
      end
    end,levelFacts=function(m,lander)
      t.eq(m.turn,turn,"actual turn")
      t.eq(m.turns,30,"total turns")
      if enabled then
        t.eq(#m.minigame.bonus_pool,name=="round29" and 11 or 12,"enabled bonus categories")
      else
        t.check(m.minigame.bonus_pool==false,"standard bonuses")
      end
      if mg then
        t.eq(m.minigame.number,mg,"selected game")
        t.eq(m.minigame.double,doubled,"double coins")
      else
        t.eq(m.minigame.type,"Battle","in-turn game")
        t.eq(m.minigame.pot,80,"four 20-coin stakes")
        t.eq(m.minigame.initiator,lander,"same initiator for every player")
        t.check(m.minigame.double==nil,"no Battle multiplier")
      end
    end})
end
levelFacts("round29",29,9,{2,1,1,1},true,false)
levelFacts("round30",30,10,{2,1,1,1},true,true)
levelFacts("paddle",5,17,{2,2,1,1},true,true)
levelFacts("parasol",5,28,{1,1,1,1},false,false)
levelFacts("battlefacts",5,nil,nil,true,nil)

-- Paths integration tests set the approach and visible board state. MP3
-- resolves the junction, item payment, relocation and remaining walk.
for _,fork in ipairs({124,142}) do
  for _,flag in ipairs({0,1}) do
    for _,mode in ipairs({"none","give","keep"}) do
      live("fork"..fork..flag..mode,{board="creepy",space=fork,dice=2,skip=true,junction=fork==142 and 1 or 0,
        items=mode=="none" and {} or {1},menu={mode=="keep" and 1 or 0},
        init=function() mem.set_u16(0x800CD096,flag) mem.set_u16(0x800CD098,0) end,
        done=function(me)
          local here=h.chain_space(me.chain,me.chainIndex)
          return here==35 or here==5 or here==90 or here==80
        end})
    end
  end
end
for _,mask in ipairs({3,7}) do
  live("torpedo"..mask,{board="dbs",dice=4,sushi_button=0,init=function()
    shark()
    mem.set_u16(0x800CD096,mask)
  end})
end
for _,chain in ipairs({4,6}) do
  for pick=0,2 do
    live("backsushi"..chain..pick,{board="dbs",items={3},menu={0},dice=2,junction=pick,
      init=function(me)
        h.put(0,chain,1,2)
        me.prevChain,me.prevChainIndex=chain,0
        mem.set_u16(0x800CD096,7)
        mem.set_u16(0x800CD098,3)
      end,
      done=function(me)
        local here=h.chain_space(me.chain,me.chainIndex)
        return here==10 or here==87 or here==(chain==4 and 42 or 12)
      end})
  end
end
for _,pick in ipairs({0,1}) do
  live("uppercart"..pick,{board="creepy",space=112,mine_cart=pick,
    init=function() mem.set_u16(0x800CD09E,0) end,
    done=function(me) local s=h.chain_space(me.chain,me.chainIndex) return s==39 or s==94 end})
end
live("nocart",{board="creepy",space=150,init=function() mem.set_u16(0x800CD09C,1) end,
  done=function(me) return h.chain_space(me.chain,me.chainIndex)==30 end})
live("upperaway",{board="creepy",space=112,done=function(me) return h.chain_space(me.chain,me.chainIndex)==39 end})
live("dryice",{space=59})
live("woodsign",{board="woody",space=116})
live("islandbank",{board="waluigi",space=34})
live("islandtile",{board="waluigi",space=42})
for _,s in ipairs({15,17,18,25,27,47,51,52,59,61}) do
  live("tentacle"..s,{board="dbs",space=s==17 and 132 or s})
end
for _,pick in ipairs({0,1}) do
  live("woodland"..pick,{rom="mp3_seasonal_woodland",state="mp3/sharper_custom_board_maps/sw_turn1",
    space=14,dice=1,junction=pick,done=function(me)
      local here=h.chain_space(me.chain,me.chainIndex)
      return here==5 or here==10
    end})
  live("woodsplit"..pick,{rom="mp3_seasonal_woodland",state="mp3/sharper_custom_board_maps/sw_turn1",
    space=19,dice=1,junction=pick,done=function(me)
      local here=h.chain_space(me.chain,me.chainIndex)
      return here==106 or here==20
    end})
end
live("woodgate",{rom="mp3_seasonal_woodland",state="mp3/sharper_custom_board_maps/sw_turn1",
  space=14,dice=2,junction=0,finishOn="itemSpaces"})
live("woodstart",{rom="mp3_seasonal_woodland",state="mp3/sharper_custom_board_maps/sw_turn1",
  dice=1,done=function(me) return h.chain_space(me.chain,me.chainIndex)==16 end})

-- Start at the real item prompt. Leave the initial position alone from
-- that prompt through the walk so the preview can predict the actual roll.
local function preview(name, board, roll, items, start, pick, dir)
  local custom = board=="woodland"
  live("preview"..name,{board=board,rom=custom and "mp3_seasonal_woodland" or nil,
    state=custom and "mp3/sharper_custom_board_maps/sw_turn1" or nil,
    dice=roll,items=items,skip=true,junction=pick or 0,init=function(me,p)
      if start then
        local chain,index=at(start)
        h.put(p,chain,index,index+1)
        if dir==0x80 then me.prevChain,me.prevChainIndex=chain,index-1 end
      end
      if dir then me.directionFlags=dir end
    end,handoff=2})
end
for _,board in ipairs({"chilly","dbs","spiny","woody","creepy","waluigi","woodland"}) do
  preview(board,board,2,{1,0})
end
-- Start one turn earlier so MP3 consumes the flag and builds P2's
-- poisoned die before asking about the Mushroom.
for _,use in ipairs({false,true}) do
  live(use and "previewcure" or "previewpoison",{dice=1,items={2},menu={1},foes={0},usePlayer=use and 2 or nil,
    handoff=3,init=function()
      dice.roll(1,use and {1,3} or 3)
    end})
end
preview("back","chilly",3,{1},91,nil,0x80)
preview("fork0","woodland",1,{1},40,0)
preview("fork1","woodland",1,{1},40,1)
preview("bounce","woodland",2,{0},40,0)
-- Two external duels in one turn. Use the Glove on P2 and then land on
-- P3. Submit both results through the same message handler as the site.
local function external_duels(name, winner)
  local mods = h.bingo(config)
  mods.superstars_minigames = true
  live(name, {config=mods, items={8}, coins=100, space=5, turn=19, menu={0},
    choose=function(m,c)
      if m.kind == "duel_wager" then return math.min(80,m.max) end
      return c
    end,
    init=function()
      game.data.totalTurns = 20
      game.players[1].coins = 12
      h.put(2,at(5))
      local submitted = 0
      return function()
        local m = h.sent().superstars
        if not m or m.game == "" or m.submitted then return end
        submitted = submitted + 1
        t.check(submitted <= 2 and m.players[1].participant and m.players[submitted+1].participant,
                "Glove against P2, then landing duel against P3")
        t.note("Superstars ", submitted, " ", m.game, " winner ", winner)
        h.from_site({type="superstars-results", game=m.game, winner=winner})
      end
    end})
end
external_duels("repeatwin",1)
external_duels("repeatdraw",0)

-- Seasonal Woodland. The save starts on turn one, before the roll.
local function seasonal(name, season, s)
  s.rom="mp3_seasonal_woodland"
  s.state="mp3/sharper_custom_board_maps/sw_turn1"
  local setup=s.init
  s.init=function(me)
    mem.set_u8(0x800CD099,season)
    mem.set_u8(0x800CD09A,((s.turn or 1)-1)%5)
    if s.turn then game.data.totalTurns=40 end
    if s.reverse then
      h.put(0,at(s.reverse[1]))
      me.prevChain,me.prevChainIndex=at(s.reverse[2])
      me.directionFlags=128
    end
    if setup then return setup(me) end
  end
  live((s.score and "season_" or "sw_")..name..season,s)
end
seasonal("targetbox",0,{items={16,1},foes={1},menu={1},target=3,done=rolled})
seasonal("targetchest",0,{items={6},menu={0},target=2,done=rolled})
for season=0,3 do
  seasonal("fork",season,{space=21,dice=2,done=function(me)
    local at=h.chain_space(me.chain,me.chainIndex)
    return at==33 or at==34 or at==35 or at==123
  end})
  seasonal("fork2_",season,{space=22,dice=2,done=function(me)
    local at=h.chain_space(me.chain,me.chainIndex)
    return at==63 or at==64 or at==77 or at==122
  end})
  seasonal("event",season,{space=6,dice=1,skip=true,items={0,10,1},menu={0,0,0,0}})
  seasonal("tree",season,{space=29,dice=2,skip=true,items={1}})
  seasonal("river",season,{space=51,dice=3,junction=1,menu={0}})
  seasonal("boo",season,{space=111,dice=2,foes={12,0},menu={0,0,0}})
end
seasonal("refuse",0,{space=6,skip=true,items={5,1},menu={2}})
seasonal("one",0,{space=6,skip=true,items={1,5},menu={0,1}})
seasonal("decline",0,{space=51,dice=3,junction=1,menu={1}})
seasonal("clear",2,{space=51,dice=9,junction=1,menu={0}})
seasonal("slip",3,{space=51,dice=9,junction=1})
seasonal("taxi",1,{space=55,dice=1})
seasonal("bet",2,{space=6,dice=1,menu={0}})
seasonal("gift",3,{space=6,dice=1})
-- The two bridges, both seasonal closures and their open alternatives.
for season=0,3 do
  seasonal("upper",season,{space=90,dice=2,junction=0,menu={0}})
  seasonal("west",season,{space=69,dice=2,junction=0})
  seasonal("east",season,{space=47,dice=2,junction=0})
end
seasonal("winterblock",3,{space=69,dice=2,junction=1})
seasonal("ice",3,{space=51,dice=5,junction=1})
seasonal("jump",2,{space=51,dice=6,junction=1})
seasonal("fruit",2,{space=29,dice=6})
seasonal("empty",0,{space=6,dice=1})
seasonal("red",1,{space=108,dice=1})
seasonal("blue",1,{space=109,dice=1})
seasonal("bell",3,{space=17,items={11},menu={0,-1}})
seasonal("poor",0,{space=51,dice=3,junction=1,coins=5})
for season=0,3 do
  seasonal("back",season,{reverse={35,34},dice=2})
  seasonal("backtree",season,{reverse={30,29},dice=2})
end
local mixed={}
for k,v in pairs(config) do mixed[k]=v end
mixed.toad_shop_chance=true
mixed.toad_chance=0.75
mixed.items_on_final_turn=true
mixed.random_bonus=true
mixed.bonus_blue="Ocean"
seasonal("mixed",0,{config=mixed,items={0,10},skip=true,space=6})
-- A second cycle in a 40-turn game. A 15 with one counted step to
-- the river leaves 14 on the ice in the final tier.
seasonal("middle",3,{turn=21,space=51,dice=10,junction=1})
seasonal("late",3,{turn=39,space=51,dice={7,8},items={0},junction=1})
seasonal("end",1,{turn=40,space=21,dice=2})
-- Landing scripts select the next reverse predecessor for these endpoints.
seasonal("endpoint",0,{reverse={34,24},dice=2})
seasonal("endpoint",2,{reverse={34,35},dice=2})
seasonal("endpoint",1,{reverse={54,55},dice=2})
seasonal("endpoint",3,{reverse={55,54},dice=3})
-- Play the round and Battle all the way through the results screen.
for n=0,3 do
  -- On turn 11 P3 owns the current season. Use the normal roulette
  -- and CPU result, with a nonzero wager in every slot.
  seasonal("battle",n,{score=true,space=84,turn=n==1 and 11 or nil,init=function(me)
    me.cpuDifficulty=3
    for i=1,3 do game.players[i].cpuDifficulty=0 end
    for i=0,4 do mem.set_u16(0x80101E44+2*i,20) end
  end,handoff=2})
  -- Last player of day five, a real 1v3 and payout, then the next board.
  -- A 10-coin solo win creates or breaks matching digits. P2 retains 22.
  seasonal("boundary",n,{score=true,turn=25,init=function()
    game.data.currentPlayerIndex=3
    h.set_colors({2,1,1,1})
    for i=0,3 do
      local player=game.players[i]
      player.cpuDifficulty=i==0 and 3 or 0
      player.stars=2
      player.coins=(i==2 or (i==0 and n%2==0)) and 12 or 22
    end
    h.force_minigame(1)
    dice.land(3,17)
  end,done=function()
    return game.data.currentTurn==26 and game.data.currentPlayerIndex==0 and game.is_board_scene(game.scene())
  end})
  seasonal("team",n,{score=true,init=function()
    game.data.currentPlayerIndex=3
    h.set_colors({2,1,1,1})
    game.players[0].cpuDifficulty=3
    for i=1,3 do game.players[i].cpuDifficulty=0 end
    h.force_minigame(1)
    dice.land(3,17)
  end,done=function() return game.data.currentTurn==2 and game.data.currentPlayerIndex==0 and game.is_board_scene(game.scene()) end})
  seasonal("lucky",n,{score=true,config=luckyConfig,init=function()
    local extra=h.extra_spaces()
    for _,space in ipairs(h.reachable_spaces(game.SPACE.BLUE)) do
      if extra[space+1]==game.LUCKY then dice.land(0,space) return end
    end
    t.fail("no reachable Lucky Space")
  end,done=function() return game.lucky_space_count(0)>0 end})
end
-- Aim the legal die faces before the dice appear. MP3 must spend the
-- items, apply the curse, walk, land and settle the rewards itself.
for n=0,3 do
  seasonal("three",n,{score=true,items={2},menu={0},dice=3,done=rolled})
  seasonal("five",n,{score=true,reverse={115,114},dice=5,done=rolled})
  seasonal("suit",n,{score=true,items={13},space=16,finishOn="redSpaces"})
  -- Use is complete when the game hands off to the Genie or duel.
  seasonal("lamp",n,{score=true,items={14},done=function() return game.scene()==game.SCENE.GENIE end})
  seasonal("glove",n,{score=true,items={8},coins=60,menu={1},
    done=n==0 and rolled or function() return game.scene()==game.SCENE.MINIGAME_RULES end})
  seasonal("star",n,{score=true,items={11},coins=60,menu={1,0},init=function()
    game.players[1].stars=1
  end,done=rolled})
  seasonal("digits",n,{score=true,space=17,coins=8,init=function(me) me.stars=1 end})
  seasonal("bowser",n,{score=true,space=87,finishOn="bowserSpaces"})
  seasonal("item",n,{score=true,space=97,finishOn="itemSpaces"})
  seasonal("chance",n,{score=true,space=13,finishOn="chanceSpaces"})
  if n~=2 then
    seasonal("bag",n,{score=true,items={4},menu={0,0},buyBag=true,space=29,dice=2})
  end
end
-- The existing combined-value threshold occurs only in the 40-turn
-- pool. Start at 297 and let MP3 apply the blue-space award.
seasonal("total",1,{score=true,turn=40,space=17,coins=97,init=function(me) me.stars=4 end})
seasonal("owner",0,{score=true,turn=6,items={11},menu={0,-1},init=function()
  game.players[2].coins=0
  game.players[3].coins=0
end,done=rolled})
seasonal("other",0,{score=true,turn=6,items={6},menu={-1},init=function()
  game.players[1].items[0]=0
end,done=rolled})
-- Distinct sets of three from real Barter Box exchanges before the
-- Autumn wager. The board event draws the result of the bet.
for i,items in ipairs({{10,14,6},{9,0,2},{5,1,11}}) do
  seasonal("trade"..i.."_",2,{score=true,items={16},foes=items,menu={0,0},space=6})
end
seasonal("feast",0,{score=true,items={14,7,11},foes={7},skip=true,space=6,menu={0,0,0}})
seasonal("last",0,{score=true,items={5,1},skip=true,space=6,menu={0,1}})
seasonal("south",1,{score=true,space=102})
-- Stop on the far bank before another board event can intervene.
local function reached(space)
  return function(me) return h.chain_space(me.chain,me.chainIndex)==space end
end
seasonal("north",2,{score=true,space=90,dice=9,junction=0,menu={0},done=reached(6)})
for left=5,7 do
  seasonal("paid"..left.."_",0,{score=true,space=51,dice=left+1,junction=1,menu={0},done=reached(54)})
end
seasonal("theft",0,{score=true,turn=16,items={6},foes={1},menu={-1},done=rolled})
-- Compare the actual board questions to the gold spaces drawn by the mod.
local function goldblocks(name, turn, threshold, visible, woodland, collect)
  local cfg={reveal_hidden_blocks=threshold>0,reveal_hidden_blocks_on_remaining_turns=math.max(1,threshold),lucky_spaces=true}
  for k,v in pairs(config) do cfg[k]=v end
  local s={config=cfg,turn=turn,items={1},foes={1},skip=true,
    init=function()
      game.data.totalTurns=40
      if not collect then return end
      h.extra_spaces()
      local target=game.data.coinHiddenBlock
      t.check(h.find_reachable(target)>=0,"reachable coin block "..target)
      dice.land(0,target)
    end,
    choose=function(m,c)
      if m.kind~="item_use" then return c end
      local draw=state_of("marioparty3.mp3_extra_spaces")
      local gold=draw.active and draw.space_lists[game.HIDDEN+1] or {}
      t.eq(#gold,visible and 3 or 0,"gold spaces drawn")
      if visible then
        t.eq(#m.revealed_blocks,#gold,"visible count")
        for i,space in ipairs(gold) do t.eq(m.revealed_blocks[i],space,"gold space") end
      else t.eq(m.revealed_blocks,nil,"no hidden information") end
      return c
    end,
    done=function() return game.data.currentPlayerIndex==(collect and 1 or 0) and rolled() end}
  if woodland then
    s.rom="mp3_seasonal_woodland"
    s.state="mp3/sharper_custom_board_maps/sw_turn1"
  else s.state="mp3/chilly/turn1" end
  live("goldblocks_"..name,s)
end
goldblocks("off",40,0,false,true)
goldblocks("before",35,5,false,true)
goldblocks("first",36,5,true,true)
goldblocks("last",40,5,true,true)
goldblocks("short",36,1,false,true)
goldblocks("chilly",40,1,true,false)
goldblocks("collect",36,5,true,true,true)
for _,mode in ipairs({"use","back","save"}) do
  seasonal("ticket"..mode,1,{ticket=mode,turn=36,menu=mode=="use" and {0,3} or mode=="back" and {0,5,1} or {1},
    init=function() mem.set_u8(0x800CD09C,game.data.currentPlayerIndex) end})
end
seasonal("fulltree",3,{score=true,items={0,1,10},skip=true,space=29,dice=2,menu={0}})
seasonal("fullkeep",3,{score=true,items={0,1,10},skip=true,space=29,dice=2,menu={3}})
seasonal("fullgift",3,{score=true,items={0,1,10},foes={0,1,10},skip=true,space=6})
seasonal("rareplant",0,{score=true,items={15,16,17},skip=true,space=6,menu={0,0,0}})
-- Three successive replacement prompts for a single Slots win.
seasonal("fullbet",2,{score=true,items={0,1,10},skip=true,space=107,dice=3,coins=60,
  menu={0,0,0,0},init=function(me) me.stars=1 end})
-- Use real practice and scored games. Dorrie fixtures fix accuracy
-- (not the prize). Other games retain their native CPU outcomes.
local function aiPractice(name,mixed,mode,gameId)
  local cfg={}
  for k,v in pairs(config) do cfg[k]=v end
  live("aipractice"..name,{config=cfg,space=1,
    choose=function(m,c)
      if m.kind=="item_game" then
        if not m.practice_result then return 5 end
        return (mode=="different" or gameId==61) and 1 or 0
      end
      if m.kind=="minigame_level" then
        if mode=="fixed" then return 0 end
        if mode=="nativeEasy" then return m.practice_result and 3 or 0 end
        return m.practice_result and 0 or 2
      end
      return c
    end,
    init=function(me)
      me.cpuDifficulty=3
      local port=me.controller
      if mixed then for i=1,3 do h.set_cpu(i,false,i) end end
      test.on_exec(0x800FE478,function() gpr.v0=2 end)
      itemPool({1,0,4,8,2})
      local played,scene=0,0
      local shots=0
      if gameId==61 then
        test.on_exec(0x801077FC,function()
          if game.scene()~=61 then return end
          local balloon=mem.s32(0x80109B14)
          shots=shots+1
          t.eq(balloon,played==1 and 4 or 3,"balloon aimed at")
          t.eq(mem.s32(0x80109B40+4*balloon),game.data.itemMinigameItems[played-1],"selected balloon prize")
        end)
      end
      if gameId then
        -- Select the game before the first help screen and logger snapshot.
        test.on_write(0x800CD068,"s8",function(v) if v>=59 and v<=64 then return gameId end end)
      else
        test.on_exec(0x80109A54,function()
          if game.scene()~=62 then return end
          local miss=(mode=="miss" and played==2) or (mode=="empty" and played==1)
          gpr.v0=miss and 0 or 99
        end)
      end
      return function()
        if scene==game.scene() then return end
        scene=game.scene()
        if scene==(gameId or 62) then
          played=played+1
          t.check(played<=2,"no second practice")
          t.eq(me.flags & 1,1,"AI plays as CPU")
          t.eq(me.controller,port,"CPU port restored")
          local expected=played==1 and mode~="fixed" and 1 or 3
          if mode=="nativeEasy" then expected=played==1 and 3 or 0 end
          t.eq(me.cpuDifficulty,expected,"independent difficulty")
          for i=1,3 do t.eq(game.players[i].flags & 1,mixed and 0 or 1,"spectator") end
        elseif game.is_board_scene(scene) and played>0 then
          if gameId==61 then t.eq(shots,2,"both targets applied") end
          t.eq(played,2,"one practice and one scored game")
          t.eq(me.cpuDifficulty,3,"difficulty restored")
        end
      end
    end})
end
for _,mode in ipairs({"match","miss"}) do
  aiPractice(mode,false,mode)
  aiPractice(mode.."mixed",true,mode)
end
aiPractice("different",true,"different")
aiPractice("empty",false,"empty")
aiPractice("fixed",true,"fixed")
aiPractice("native",false,"nativeEasy",62)
for _,n in ipairs({59,60,61,63,64}) do aiPractice(tostring(n),true,"native",n) end
live("foeshop",{observe=2,items={4},space=119})
seasonal("foe",0,{observe=1,items={1,5},space=6,skip=true})

return {tests=tests}
