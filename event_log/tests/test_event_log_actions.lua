-- Use the existing item-space fixture to enter the target overlay through
-- the rules screen, then let the CPUs play the game to its natural end.
local t = require "rmg.test"
local h = require "marioparty3.mp3_test"
local game = require "marioparty3"
local json = require "rmg.json"
local tests = {}
for _, scenario in ipairs({{"deck",42},{"roulette",67},{"cake",70}}) do
  local kind, number = scenario[1], scenario[2]
  tests[#tests+1] = {name = "log_actions." .. kind, config = {event_log = true},
    state = "mp3/items_on_final_turn/item_space", frames = 24000, seconds = 150, run = function()
    h.all_cpu()
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 0)
    test.on_exec(0x800FE478, function() gpr.v0 = 2 end)
    local switched, playing, seen = false, false, 0
    t.wait_until(function()
      if game.scene() == game.SCENE.MINIGAME_RULES and not switched then
        switched = true
        mem.set_u8(0x800CD068, number)
      end
      if switched and game.scene() == game.SCENE[kind == "deck" and "STACKED_DECK" or
          kind == "roulette" and "GAME_GUYS_ROULETTE" or "GAME_GUYS_SWEET_SURPRISE"] then
        if not playing and kind ~= "deck" then game.players[0].gameCoinsExtra, game.players[0].coins = 40, 0 end
        playing = true
      end
      for _,text in ipairs(test.sent("log")) do
        local e = json.decode(text)
        if e.action == kind then
          t.note(text)
          t.check(e.p >= 1 and e.p <= 4, "player in range")
          if kind == "deck" then t.check(e.value == 0 or e.value == 1,"card")
          elseif kind == "roulette" then t.check(e.value <= 5 and e.detail <= 5,"roulette pick and result")
          else t.check(e.value >= 2 and e.value <= 64 and e.detail.bites >= 0 and e.detail.bites <= 5,"odds and bites") end
          seen = seen + 1
        end
      end
      return playing and game.scene() == game.SCENE.TRANSITION
    end, "game finished", 22000)
    t.check(seen > 0, "logged the outcome")
    if kind == "deck" then t.check(seen <= 12,"one record per card") else t.eq(seen,1,"one bet") end
  end}
end
return {tests=tests}
