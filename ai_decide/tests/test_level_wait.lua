-- Mixed rules screens: real controller input must not race delayed replies.
local t = require "rmg.test"
local h = require "marioparty3.mp3_test"
local game = require "marioparty3"
local json = require "rmg.json"
local tests = {}
local RULES = game.SCENE.MINIGAME_RULES

local function scenario(name,opt)
  local cfg={ai_decide=true,decide_wait=not opt.observe,decide_levels=true}
  for _,c in ipairs({"mario","luigi","peach","yoshi","wario","dk","waluigi","daisy"}) do
    cfg["ai_"..c.."_on"]=true
  end
  tests[#tests+1]={name="level_wait."..name,state=opt.round and "mp3/chilly/round_end" or "mp3/boards/chilly",config=cfg,frames=12000,seconds=100,run=function()
    h.all_cpu()
    mem.set_u8(0x800CD06E,0)
    mem.set_u8(0x800CD06B,opt.skip and 1 or 0)
    for i=0,3 do
      local p=game.players[i]
      p.coins,p.cpuDifficulty,p.controller=50,3,i
    end
    h.set_cpu(1,false,1)
    local mg=opt.round and 1 or 49
    if opt.round then
      game.data.currentPlayerIndex=3
      h.set_colors({2,1,1,1})
      h.force_minigame(mg)
    else
      game.players[0].items[0]=game.ITEM.DUELING_GLOVE
      -- CPU drives setup. Recreate q239's human initiator at overlay entry.
      if not opt.spectator then
        test.on_write(0x800CE200,"s32",function(v)
          if v==RULES then h.set_cpu(0,false,0) end
        end)
      end
      test.on_write(0x800CD068,"s8",function(v)
        if v>=46 and v<=58 then return mg end
      end)
    end
    local seen,levels,acks={}, {}, {}
    local function answer(m,choice)
      test.message(json.encode(json.object{type="answer",id=m.id,choice=choice}),"decide")
    end
    local function drain()
      for _,text in ipairs(test.sent("decide")) do
        local m=json.decode(text)
        if m.type=="question" and not seen[m.id] then
          seen[m.id]=m
          t.note(m.id," ",m.kind," P",m.player)
          if m.kind=="minigame_level" then
            t.eq(m.minigame.number,mg,"game")
            levels[#levels+1]=m
          else
            local pick=0
            if m.kind=="item_use" and not opt.round then pick=1
            elseif m.kind=="menu" then pick=#m.choices-2
            elseif m.kind=="duel_wager" then pick=31 end
            answer(m,pick)
          end
        elseif m.type=="answered" and seen[m.id] then
          local q=seen[m.id]
          if q.kind=="minigame_level" then
            t.check(not acks[m.id],"single acknowledgement")
            acks[m.id]=m
          end
        end
      end
    end
    test.sent("decide")
    t.wait_until(function()
      if opt.round then t.hold(1,test.frame()%10<3 and t.PAD.A or 0) end
      drain()
      return #levels>0
    end,"level request",3000)
    t.eq(#levels,opt.round and 3 or opt.spectator and 2 or 1,"AI participants")
    local function start(frame)
      for i=0,3 do t.hold(i,frame%10<3 and t.PAD.START or 0) end
    end
    local function hold(frames)
      for f=1,frames do
        start(f)
        t.wait(1)
        drain()
        t.eq(game.scene(),RULES,"rules left with unanswered request at +"..f)
      end
      for i=0,3 do t.hold(i,0) end
    end
    if opt.observe then
      t.wait_until(function() start(test.frame()) drain() return game.scene()==mg end,"unblocked game",1200)
      answer(levels[1],2)
      t.wait(5)
      drain()
      for _,q in ipairs(levels) do
        local a=acks[q.id]
        t.check(a and a.by=="cpu" and a.late,"late fallback recorded")
        t.eq(game.players[q.player-1].cpuDifficulty,3,"late reply ignored")
      end
      return
    end
    hold(720)
    for i=#levels,1,-1 do
      local q=levels[i]
      local choice=opt.keep and 0 or 2
      answer(q,choice)
      t.wait_until(function() drain() return acks[q.id] end,"ack",60)
      local a=acks[q.id]
      t.eq(a.by,"ai","applied")
      t.eq(a.choice,choice,"choice")
      t.eq(a.value,3-choice,"level")
      answer(q,choice)
      if i>1 then hold(120) end
    end
    if not opt.skip and not opt.spectator then
      t.wait(120)
      t.eq(game.scene(),RULES,"human still controls Start")
    end
    t.wait_until(function()
      if not opt.skip and not opt.spectator then start(test.frame()) end
      drain()
      return game.scene()==mg
    end,"game begins",1200)
    for i=0,3 do t.release(i) end
    for _,q in ipairs(levels) do
      t.eq(game.players[q.player-1].cpuDifficulty,opt.keep and 3 or 1,"actual difficulty")
    end
    for i=0,3 do
      t.eq(game.players[i].controller,i,"port restored")
      local human=i==1 or (i==0 and not opt.round and not opt.spectator)
      t.eq(game.players[i].flags & 1,human and 0 or 1,"seat restored")
    end
    t.eq(mem.u8(0x800CD06B),opt.skip and 1 or 0,"skip restored")
  end}
end
scenario("duel",{})
scenario("unchanged",{keep=true})
scenario("spectator",{spectator=true})
scenario("round",{round=true})
scenario("skip",{skip=true})
scenario("observe",{round=true,observe=true})
return {tests=tests}
