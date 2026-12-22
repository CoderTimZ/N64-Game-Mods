-- Use a real Lucky Charm. Only the game selection and prize RNG are forced.
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"
local h = require "marioparty3.mp3_test"
local tests = {}
local function charm(mg, name, target, mode)
  -- P3 is Luigi in this save. Distinguish his profile from P1's.
  local native = mode=="native"
  tests[#tests+1]={name="charm."..name, state="mp3/boards/chilly", frames=12000, seconds=120,
    config={ai_decide=true, event_log=true, ai_provider="OpenAI", ai_customize=true,
            ai_luigi_provider=native and "CPU" or "ChatGPT"}, run=function()
    h.all_cpu()
    mem.set_u8(0x800CD06E,0)
    mem.set_u8(0x800CD06B,0)
    for i=0,3 do
      local p=game.players[i]
      p.coins,p.controller=30+i,i
      for j=0,2 do p.items[j]=-1 end
    end
    game.players[0].items[0]=game.ITEM.LUCKY_CHARM
    test.on_write(0x800CD068,"s8",function(v) if v>=67 and v<=70 then return mg end end)
    local played,asked,seen=false,0,{}
    local human = mode=="human"
    if human then
      game.players[0].controller=target
      h.set_cpu(target,false,0)
    end
    if mode=="caller" then
      h.set_cpu(0,false,0)
      local function message(id)
        t.wait_until(function()
          for _,line in ipairs(test.sent("log")) do
            if json.decode(line).m==id then return true end
          end
        end,"message "..id,800)
      end
      message(12301)
      t.wait_until(function() return mem.u16(0x800CDD64)~=0 end,"item menu ready",200)
      t.press(0,t.PAD.B)
      message(12303)
      t.wait(6)
      t.press(0,t.PAD.A)
      message(23552)
      local w
      test.on_exec(0x8005E1D8,function()
        if game.is_board_scene(game.scene()) then w=mem.u32(0x800CC69C)+gpr.a0*0x27C end
      end)
      t.wait_until(function()
        if w and mem.s8(w+0x31)==target then return true end
        local down=test.frame()%21<3
        t.hold(0,down and t.PAD.DOWN or 0,0,down and -80 or 0)
      end,"choose Charm target",400)
      t.release(0)
    end
    local rolls=0
    test.on_exec(0x80106C6C,function()
      if game.scene()==game.SCENE.GAME_GUYS_LUCKY_7 then
        rolls=rolls+1
        gpr.v0=({5,4,1})[rolls]
      end
    end)
    test.on_exec(0x80105D8C,function()
      if game.scene()==game.SCENE.GAME_GUYS_MAGIC_BOXES then gpr.v0=0 end
    end)
    local pending,confirmed,logged=nil,0,false
    test.sent("decide")
    t.wait_until(function()
      local scene=game.scene()
      for _,line in ipairs(test.sent("log")) do
        local entry=json.decode(line)
        if entry.c and entry.c.gambler and entry.c.gambler>0 then
          t.eq(entry.c.gambler,target+1,"logged contestant")
          logged=true
        end
        if entry.action=="roulette" or entry.action=="cake" then
          t.eq(entry.p,target+1,"logged minigame action")
        end
      end
      if scene==mg-1 and not played then
        played=true
        t.eq(game.players[target].gameCoinsExtra,30+target,"wager debited from contestant")
        t.eq(game.players[target].minigameGroup,0,"contestant is in group zero")
      end
      if human or mode=="caller" then
        local phase=test.frame()%23
        if human and phase<3 then t.hold(0,t.PAD.RIGHT,80,0)
        else t.hold(0,phase>=11 and phase<14 and t.PAD.A or 0) end
      end
      for _,line in ipairs(test.sent("decide")) do
        local q=json.decode(line)
        if q.type=="answered" and q.id==pending then
          t.eq(q.by,"ai","CPU used AI answer")
          pending=nil
          confirmed=confirmed+1
        elseif q.type=="question" and not seen[q.id] then
          seen[q.id]=true
          local pick=0
          if q.kind=="item_use" then
            t.check(mode~="caller","human controls the Charm")
            t.eq(q.player,1,"item user")
            pick=1
          elseif q.message==23552 then
            t.eq(q.player,1,"Charm user chooses the target")
            for i,c in ipairs(q.choices) do if c.target==target+1 then pick=i-1 end end
          else
            t.check(not human and not native,"no decisions for a human or native CPU")
            if target==2 then t.eq(q.ai.provider,"chatgpt","contestant profile") end
            t.eq(q.player,target+1,"contestant owns "..q.kind)
            t.eq(q.character,q.players[target+1].character,"contestant character")
            t.eq(q.game_guy_bet,30+target,"actual wager")
            t.eq(q.kind,({"roulette_bet","menu","magic_box","sweet_surprise"})[mg-66],"question type")
            if mg==69 then pick=q.box_round==1 and 1 or 2 end
            pending=q.id
            asked=asked+1
          end
          test.message(json.encode(json.object{type="answer", id=q.id, choice=pick}),"decide")
        end
      end
      return played and game.is_board_scene(scene)
    end,"Lucky Charm returns to the board",11000)
    if human or mode=="caller" then t.release(0) end
    t.check(logged,"contestant was logged")
    t.eq(asked,(human or native) and 0 or mg==69 and 2 or 1,"Game Guy decisions")
    t.eq(confirmed,asked,"all decisions applied")
    if not human and not native and mg==68 then t.eq(rolls,3,"rolled again") end
  end}
end
for mg,name in ipairs({"roulette","seven","boxes","cake"}) do
  charm(mg+66,name.."_caller",1,"caller")
  charm(mg+66,name,2)
  charm(mg+66,name.."_human",2,"human")
  charm(mg+66,name.."_native",2,"native")
end
charm(68,"self",0)
charm(69,"last_seat",3)
return {tests=tests}

