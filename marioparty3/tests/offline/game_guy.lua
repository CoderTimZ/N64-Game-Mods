-- Run from the repository root with Lua 5.4. No emulator, sockets or model clients.
-- Drive the real menu and resend hooks with a fake two-entry CPU window.
local frame, window, ram, sent, S = 0, 0x1000, {}, {}
local function read(addr) return ram[addr] or 0 end
local function write(addr, v) ram[addr] = v end
local function identity(v) return v end
local game = {
  game_guy_player = function() return 2 end,
  players = {}, data = {currentPlayerIndex = 0, currentTurn = 1, totalTurns = 30},
  MINIGAME_KEYS = {[67] = "GAME_GUYS_ROULETTE", [68]="GAME_GUYS_LUCKY_7", [69]="GAME_GUYS_MAGIC_BOXES", [70] = "GAME_GUYS_SWEET_SURPRISE"},
  SCENE = {MINIGAME_RULES = 99, GAME_GUYS_ROULETTE=67, GAME_GUYS_MAGIC_BOXES=69, GAME_GUYS_LUCKY_7 = 68, GAME_GUYS_SWEET_SURPRISE = 70},
  scene = function() return ram[0x800CD068] end, is_board_scene = function() return false end,
}
for i = 0, 3 do
  game.players[i] = {flags = 1, controller = i, character = 0, chain = -1, chainIndex = 0, items = {[0] = -1, -1, -1}}
end
local modules = {
  marioparty3 = game, mp_lib = {CHARACTER_KEYS = {[0] = "MARIO"}, CHARACTER_NAMES = {[0] = "Mario"}},
  ["rmg.json"] = {object = identity, encode = identity, decode = identity},
}
local gpr = {a0 = 0, s0 = window}
local env = setmetatable({
  require = function(name) return assert(modules[name]) end,
  on_exec = function() return 1 end, remove_hook = function() end,
  empty = function(s) return next(s) == nil end,
  state = function(s) S = s; return s end,
  config = {ai_provider = "OpenAI", ai_cap = "Large", ai_effort = "Medium"}, gpr = gpr,
  emu = {frame = function() return frame end}, log = {info = function() end},
  mem = {u8 = read, s8 = read, u16 = read, s16 = read, u32 = read, set_u8 = write, set_u16 = write},
  server = {send = function(m) sent[#sent + 1] = m end},
}, {__index = _G})
local mod = assert(loadfile("marioparty3/ai_decide.lua", "t", env))()
ram[0x800CC69C], ram[window + 0x38], ram[window + 0x30] = window, 2, 2

local function menu(mg, id, text)
  ram[0x800CD068], ram[window + 0x31] = mg, 0
  S.text = {id = id, text = text .. " <CHOICE>Yes<CHOICE_END> <CHOICE>No<CHOICE_END>"}
  S.scene, sent = mg, {}
  mod.on_choice_window()
end

local function tutorial(mg, id, prompt, bet)
  local betId
  if bet then
    sent = {}
    ram[0x800CD068] = mg
    game.scene = function() return game.SCENE.MINIGAME_RULES end
    mod.on_item_game_items()
    game.scene = function() return ram[0x800CD068] end
    assert(#sent == 1 and sent[1].kind == bet and sent[1].player == 3)
    betId = sent[1].id
  end
  local beforeMenu = S.n
  menu(mg, id, prompt)
  assert(#sent == 0 and S.n == beforeMenu, "tutorial was asked or numbered")
  frame = frame + 180
  mod.frame()
  mod.message({type = "hello"})
  mod.on_state_loaded()
  mod.frame()
  mod.message({type = "answer", id = "rules", choice = 0})
  local repeats = 0
  for _, m in ipairs(sent) do
    assert(m.id ~= "rules", "tutorial leaked to the server")
    if m.type == "question" then
      assert(bet and m.id == betId)
      repeats = repeats + 1
    end
  end
  if bet then
    assert(repeats == 3, "real bet must survive retries, reconnect and load")
    mod.on_choice_move()
    assert(gpr.s4 == 0 and gpr.s3 == 0 and not S.menu.entry, "bet still pending")
    mod.message({type = "answer", id = betId, choice = 1})
    assert(S.ahead[betId].answer == 1)
    S.ahead[betId] = nil
  end
  local before = #sent
  mod.on_choice_move()
  assert(gpr.s3 == 1 and gpr.s4 == 0, "move to No even when the CPU picked Yes")
  ram[window + 0x31] = gpr.s3
  mod.on_choice_move()
  frame = frame + 12
  mod.on_choice_move()
  assert(gpr.s4 == 0x8000 and not S.menu and not S.open, "confirm No")
  assert(#sent == before, "no acknowledgment for a local choice")
end

-- A human or built-in CPU target keeps their own inputs, even with an AI caller.
game.players[2].character = 1
game.players[2].coins, game.players[2].gameCoinsExtra = 0, 127
modules.mp_lib.CHARACTER_KEYS[1] = "LUIGI"
env.config.ai_customize = true
env.config.ai_mario_provider = "Global"
for _, mode in ipairs({"human", "CPU"}) do
  game.players[2].flags = mode == "human" and 0 or 1
  env.config.ai_luigi_provider = mode == "human" and "Global" or "CPU"
  ram[0x800CD068] = 67
  game.scene = function() return game.SCENE.MINIGAME_RULES end
  mod.on_item_game_items()
  assert(#sent == 0 and not next(S.ahead))
  game.scene = function() return ram[0x800CD068] end
  for mg, id in ipairs({11521,11014,11265,11777}) do
    menu(66+mg,id,"Choose")
    assert(#sent == 0 and not S.open and not S.menu)
  end
end
env.config.ai_customize = false
tutorial(67, 11521, "Want to hear the rules?", "roulette_bet")
tutorial(68, 11009, "Would you like to hear how this game works?")
-- The tutorial also holds the first real Magic Boxes pick.
menu(69, 11265, "Want to hear the rules?")
local first = sent[1]
assert(#sent == 1 and first.kind == "magic_box" and first.player == 3 and first.box_round == 1 and first.game_guy_bet == 127)
mod.message({type="answer", id=first.id, choice=1})
mod.on_choice_move()
assert(gpr.s3 == 1)
ram[window + 0x31] = gpr.s3
mod.on_choice_move()
frame = frame + 12
mod.on_choice_move()
assert(ram[0x8010C9E3] == 1 and not S.menu and not S.open)

tutorial(68, -1, "Would you like to hear how this game works?")
-- Sweet Surprise cannot ask at the pregame screen. The payout isn't shown yet.
sent = {}
ram[0x800CD068] = 70
local scene = game.scene
game.scene = function() return game.SCENE.MINIGAME_RULES end
mod.on_item_game_items()
game.scene = scene
assert(#sent == 0, "no pregame threshold")

for _, payout in ipairs({4, 8, 16, 32, 64}) do
  for pick = 0, 1 do
    ram[0x8010CF70], ram[0x8010CF6A] = payout, 1 - pick
    menu(70, 11777, "Want to hear the rules?")
    local q = sent[1]
    assert(#sent == 1 and q.kind == "sweet_surprise" and q.id ~= "rules")
    assert(not q.game_text and #q.choices == 2)
    assert(q.choices[1].times == 2 and q.choices[2].times == payout)
    mod.message({type = "hello"})
    mod.on_state_loaded()
    for i = 1, 3600 do
      frame = frame + 1
      mod.frame()
      mod.on_choice_move()
      assert(gpr.s4 == 0 and S.menu.entry == nil, "hold the tutorial for the bet")
    end
    for _, m in ipairs(sent) do
      assert(m.type ~= "answered" and m.id ~= "rules")
      if m.type == "question" then
        assert(m.player == 3 and m.id == q.id and m.kind == q.kind and m.choices[2].times == payout)
      end
    end
    mod.message({type = "answer", id = q.id, choice = pick})
    mod.on_choice_move()
    assert(gpr.s3 == 1, "both bets decline the tutorial")
    ram[window + 0x31] = gpr.s3
    mod.on_choice_move()
    frame = frame + 12
    mod.on_choice_move()
    assert(gpr.s4 == 0x8000 and not S.open and not S.menu)
    assert(ram[0x8010CF6A] == pick, "apply the selected Chomp regardless of multiplier")
    local ack = sent[#sent]
    assert(ack.type == "answered" and ack.id == q.id and ack.by == "ai")
    assert(ack.choice == pick and ack.value == pick, "acknowledge the bet, not the tutorial entry")
  end
end

local prior = S.n
for i, data in ipairs({
  {68, 11014, "Do you want to hit the Dice Block again?"},
  {69, 11270, "Try to double your money?"},
  {1, 11009, "Want to hear the rules?"},
}) do
  menu(table.unpack(data))
  assert(#sent == 1 and sent[1].id == "q" .. (prior + i), "real choice must reach the model")
  if i <= 2 then assert(sent[1].player == 3 and sent[1].game_guy_bet == 127) end
  if i == 2 then assert(sent[1].box_round == 2) end
  if i == 3 then assert(sent[1].player == 1 and not sent[1].game_guy_bet) end
  frame = frame + 120
  mod.frame()
  assert(#sent == 2 and sent[2].id == sent[1].id, "repeat an unanswered gameplay menu")
  mod.message({type = "answer", id = sent[1].id, choice = 0})
  mod.on_choice_move()
  frame = frame + 12
  mod.on_choice_move()
  assert(sent[3].type == "answered" and sent[3].choice == 0 and sent[3].by == "ai")
end
print("Game Guy offline tests passed: contestant ownership, tutorial retries, all four wagers and ordinary menus")
