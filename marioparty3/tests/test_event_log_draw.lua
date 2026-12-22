local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"
local tests = {}

local function round(mg, idle, miss)
  tests[#tests + 1] = {
    name = "draw.game_" .. mg .. (idle and "_idle" or miss and "_miss" or ""),
    config = {event_log = true}, state = "mp3/chilly/round_end",
    frames = 24000, seconds = 300,
    run = function()
      for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
      mem.set_u8(0x800CD06E, 0)
      for i = 0, 3 do
        game.players[i].color = 1
        game.panels[i].color = 1
      end
      local landed
      test.on_exec_done(0x800DF120, function() game.data.minigameRoulette[gpr.v0] = mg; landed = mg end)
      t.wait_until(function() return landed ~= nil end, "the roulette to land", 3000)
      local start = test.frame()
      t.wait_until(function()
        local f = test.frame() - start
        t.hold(0, game.data.currentScene == game.SCENE.MINIGAME_RULES and f % 10 < 3 and t.PAD.START or 0)
        return game.data.currentScene == mg
      end, "the minigame", 2400)
      t.release(0)
      if idle then
        for i = 0, 3 do game.players[i].flags = game.players[i].flags & 0xFE end
      elseif miss then
        -- Curtain Call: after the first player falls, give the remaining
        -- players a wrong answer at the next comparison. The game handles
        -- their simultaneous elimination and the draw.
        test.on_exec(0x801079C4, function()
          if game.scene() == mg and test.frame() > 3300 then gpr.v1 = (gpr.v0 + 1) % 3 end
        end)
      elseif mg == 22 or mg == 23 then
        -- Give the CPUs one more second after a knockout. The game still
        -- decides who goes out, handles the timeout and awards the result.
        test.on_exec(0x800E732C, function()
          if game.scene() ~= mg then return end
          local left = (gpr.v0 & 0xFFFFFFFF) + 0x1E
          local lost = mg == 23 and mem.u16(0x8010DE8C) == 3 or mg == 22 and mem.u8(0x8010F616) > 0
          if lost and mem.u16(left) > 60 then mem.set_u16(left, 60) end
        end)
      end
      t.wait_until(function() return game.is_board_scene(game.scene()) end, "board", 18000)
      t.wait(30)
      local starts, seen = 0, {}
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.tracking == mg then starts = starts + 1 end
        if line.out then
          t.eq(line.mg, mg, "knockout game")
          t.eq(seen[line.out] == nil, true, "first knockout for slot")
          seen[line.out] = true
        end
        if line.f then t.note("LOG ", text) end
      end
      t.eq(starts, 1, "one tracking start")
    end,
  }
end

round(34, false, true)
round(34, true)
round(38, true)
round(23, true)
for _, mg in ipairs({21, 22, 23, 24, 25, 32, 34, 40}) do round(mg) end
return {tests = tests}
