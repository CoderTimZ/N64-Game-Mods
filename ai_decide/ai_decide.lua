-- AI Players (see manifest.lua). The protocol, on the "decide" server:
--   package -> {"type": "question", "id": "q1", "kind": "junction", "player": 1..4, "character": "MARIO",
--               "superstars_minigames": true | false, "turn": n, "text": "Which way at this junction?", "choices": [{"index": 0, "label": "...", ...}, ...],
--               "players": [{"player": 1, "character", "coins", "stars", "items", "space"}, ...],
--               "ai": {"provider": "chatgpt" | "openai" | "anthropic", "cap": "large" | "medium" | "small"}, ...the kind's facts}
--              or, for a number ("kind": "duel_wager"): "min" and "max" instead of "choices"; a menu in a dialog
--              with a portrait has "speaker": who asks ("Toad", "Baby Bowser", "Boo"...)
--              sent when the question comes up, and again every RESEND frames until it's answered (the match server
--              may have restarted, and lost it; its answer may have been lost on the way)
--   every package message also has "game": event_log's game id (the match server's), once it has one
--   decider -> {"type": "answer", "id": "q1", "choice": index}   (an index of the question's choices, or the number)
--              {"type": "hello"}                                 (the package says its own hello, {"type": "hello",
--                                                                "package", "bingo": the room's address, "keys":
--                                                                the API keys set, by provider}, then
--                                                                sends the open question)
--   package -> {"type": "answered", "id": "q1", "choice": index, "by": "ai" | "cpu"}
--
-- Where: mario-party-ai/docs/research/cpu-decisions/survey*.md. Each decision point is a place in the game's code where the CPU's answer is in
-- a register: a menu's count of presses (the entry + 1) just before the presses are queued, or a decision function's
-- result (v0) right after the call. The answer replaces it.
--
-- Waiting: decisions are made by game processes (board events, the turn, menus run as cooperative processes). At a
-- decision point the package holds the process there: it calls the game's one-frame sleep (HuPrcVSleep) with the
-- return address set to the decision point, so the process comes back there next frame, and so on until the answer is
-- in. At every point only callee-saved registers (kept across the sleep) are live, or the one the answer sets; the
-- functions reload ra from their stack before returning.
local game = require "marioparty3"
local mp = require "mp_lib"
local json = require "rmg.json"

local M = {}

local S = state {
  overlay_hooks = {}, overlay_scene = -1,
  travel = nil,    -- Committed walk since the preceding route decision
  n = 0,           -- Questions asked so far (their ids: "q1", "q2", ...)
  panels = nil,    -- The panels' colors (0..3: 1 blue, 2 red) when the game last decided the round's teams
  open = nil,      -- The open question: {id, pc, kind, player, values, extras, min, max, facts, sent, answer}
  arrows = nil,    -- The arrows the game last put up at a junction: {player, spaces, frame}
  arg_characters = {}, -- By window: {[n] = character} for each argument <n + 1> the game set to a character's name
  menu = nil,      -- The menu being asked: {win, w (the window), wait, entry (the answer's), at (the hand there), q}
  portraits = {},  -- Each dialog window's portrait, by window index (none: nil)
  text = nil,      -- The last message with choices: {id, text, frame}
  loading = 0,     -- The message being loaded (its id)
  duel_with = nil, -- The duel's opponent (until back on the board)
  duel_coins = nil, -- The duelists' coins when the opponent was settled, by player (the wager: what they've paid since)
  wheel = nil,     -- Winner's Wheel's plan: {slot, error, ring (last frame's angle), done}
  ahead = {},      -- Questions asked before the CPU makes its choice, by id: {q..., use, answer}
  levels = {},     -- The players' own CPU levels while a minigame is played lower, by player
  scene = -1,      -- The scene last frame
  junction = nil,  -- The junction being asked: {work (the arrow window), message, ra (the call's), q, answer}
  board = nil,     -- The board last sent (its binary key), and whether its code was sent: {text, code}
  board_check = 0, -- The frame the board was last looked at
  board_pending = nil, -- A board read that differs from the one sent, not yet steady: {text, since (its frame)}
  practice = nil,  -- Item practice: player, last observed prize, then result on return to rules
  held = nil,      -- Rules screen barrier. Only an automatic start needs a temporary human.
  game = nil,      -- The game id last seen (game_id): when it changes, the new game's decisions get the board again
}

local HU_PRC_VSLEEP = 0x8004F074   -- HuPrcVSleep: the calling process sleeps one frame
local ARROWS_CREATE = 0x800D76A0   -- func_800D76A0_shared_board(player, s16 spaces[], ending negative): junction arrows
local ARROWS_MESSAGE = 0x800D7250  -- func_800D7250_shared_board(arrows, message): -2 next, -4 confirm, n: arrow n
local GW_PLAYER, GW_PLAYER_SIZE = 0x800D1108, 0x38
local MB_WALK_NUM = 0x800D41C0     -- mbWalkNum (s32): the steps left
local USED_ITEM = 0x800CD0A8       -- GwSystem.cur_player_used_item (u16, bit 0)
-- The dice block's hit (func_800DCDD4_shared_board): a CPU hits as soon as GWBoardFlagCheck(0x11) is 0, here its
-- result; the item question comes while the dice block is up, so the hit waits for it
local DICE_FLAG_CHECKED = 0x800DCF78
-- Menus (every board's, and anything else's): a window's choice is func_8005E1D8_main(win, start, no_cancel). A CPU's
-- answer is queued as presses for it first (the window's flags +0x38 bit 1: driven by the queue): "down" as many times
-- as the entry, then A. The key queue: 32 entries of {s16 keys[4] (by controller), u16 frames} at 0x800CDA88, written
-- at the u8 index 0x800D1F34, read at 0x800D6A26. The window: +0x30 its entries (s8), +0x31 the entry the hand is on
-- (s8), entry i's state at +0xF4 + 16i (2: disabled), +0x9A the hand's state (3: moving between entries).
-- func_8005E1D8 puts up the hand (on the start entry), then sleeps a frame at a time while the window's process runs
-- the choice (func_8005E348, each frame): the buttons read (s4), the entry they move the hand to (s3), then at
-- CHOICE_MOVE the hand moved there (with its sound and glide) if it's another, then A chooses (B cancels).
local CHOICE_GET = 0x8005E1D8
local CHOICE_MOVE = 0x8005ED24
local WINDOWS, WINDOW_SIZE = 0x800CC69C, 0x27C -- (TextWindow* base)
local KEYS, KEYS_WRITE, KEYS_READ = 0x800CDA88, 0x800D1F34, 0x800D6A26
local KEY_DOWN, KEY_A = 0x0400, 0x8000
-- Who speaks: a dialog window with a portrait is made by func_80061188_main(portrait, ...), which keeps the portrait at
-- +0x276 (here, WINDOW_PORTRAIT_SET: s2 the window, s6 the portrait); func_80061934_main(win, portrait) changes it
-- (without +0x276). Every window is made by func_8005A968_main (here, WINDOW_MADE: s1 the window), a window with no
-- portrait too, so the package keeps each window's portrait itself.
local WINDOW_MADE, WINDOW_PORTRAIT_SET, WINDOW_PORTRAIT_CHANGE = 0x8005AC28, 0x800612B0, 0x80061934
-- The portraits that are speakers, by their index into the portrait table (D_800A25D0; the decomp's CHARACTER_IMAGES).
-- Checked in the test RMG: 2 the Koopa Bank's Koopa, 3 Toad, 5 Baby Bowser, 6 the duel's Goomba, 7 Boo, 55 Chilly
-- Waters' Snowman, 56 the Skeleton Key (at a gate). The items' portraits (in the shops' descriptions) aren't speakers.
local PORTRAITS = {[1] = "Koopa", [2] = "Koopa", [3] = "Toad", [4] = "Bowser", [5] = "Baby Bowser", [6] = "Goomba",
  [7] = "Boo", [8] = "Thwomp", [9] = "Snifit", [10] = "Game Guy", [11] = "Bob-omb", [12] = "Whomp", [13] = "Toad",
  [21] = "Tumble", [22] = "Millennium Star", [23] = "Koopa", [24] = "Goomba", [25] = "Toad", [26] = "Bob-omb",
  [27] = "Boo", [28] = "Whomp", [29] = "Snifit", [30] = "Piranha Plant", [31] = "Chain Chomp", [32] = "Thwomp",
  [33] = "Mr. Blizzard", [55] = "Snowman", [56] = "Skeleton Key", [58] = "Blooper", [60] = "Genie",
  [61] = "Monty Mole", [62] = "Woody"}
local MESSAGE_LOAD = 0x800364DC    -- func_800364DC(id): a window's message (and message arguments)
local MESSAGE_COPIED = 0x800365BC  -- ... the message's copy, as shown: s2 (s1 bytes)
local RULES_ITEMS_SET = 0x80106E90 -- The rules screen (inst): an item minigame's items are set (help screen next)
local MINIGAME_INDEX = 0x800CD068  -- GwSystem.minigame_index (s8)
local MINIGAME_INDEX_BASE = 0      -- (the index is game.MINIGAMES' number)
local AHEAD_POINTS, GAME_GUY_BETS -- (below)
local RESEND = 120
local CHAIN_COUNT, CHAINS = 0x80105212, 0x80105218 -- (u16; LinkData*: {s16 length, s16, s16* spaces} each)
-- The board's spaces: u16 count, Space* (0x24 bytes each: +0x01 type, +0x08 x, y, z (f32), +0x20 its events: 8 bytes
-- each, {s16 activation, s16 execution, function}, up to activation 0)
local SPACE_COUNT, SPACES, SPACE_SIZE = 0x80105210, 0x80105214, 0x24
local STAR_TYPE, BLUE_TYPE, LUCKY_TYPE = 0x0E, 0x01, 0x10
local SPACE_TYPES = {[0] = "START", "BLUE", "RED", "INVISIBLE", "HAPPENING", "CHANCE", "ITEM", "BANK", "INVIS_2",
  "BATTLE", "UNKNOWN_1", "UNKNOWN_2", "BOWSER", "ARROW", "STAR", "GAME_GUY", "LUCKY"}
-- The board's code, sent once a board for the server to read the junctions of a board it doesn't know (a custom one):
-- the board overlay (loaded here on every board, as much as the biggest board's), and the RAM around the spaces'
-- event functions that are elsewhere (a PartyPlanner64 board's code is high in RAM), from the first one's page
local BOARD_CODE_AT, BOARD_CODE_SIZE = 0x801059A0, 0x20000
local MORE_CODE_SIZE = 0x40000

local ITEM_NAMES = {[0] = "Mushroom", "Skeleton Key", "Poison Mushroom", "Reverse Mushroom", "Cellular Shopper",
  "Warp Block", "Plunder Chest", "Bowser Phone", "Dueling Glove", "Lucky Lamp", "Golden Mushroom", "Boo Bell",
  "Boo Repellent", "Bowser Suit", "Magic Lamp", "Koopa Kard", "Barter Box", "Lucky Charm", "Wacky Watch", "Item Bag"}
local ITEM = {MUSHROOM = 0, KEY = 1, CELLULAR_SHOPPER = 4, PLUNDER_CHEST = 6, DUELING_GLOVE = 8, BOO_BELL = 11,
              BOO_REPELLENT = 12, KOOPA_KARD = 15, BARTER_BOX = 16, POISON = 2, REVERSE = 3, LUCKY_CHARM = 17}

-- --- The board ---

-- The space (index) at a chain's index, or -1
local function chain_space(chain, index)
  if chain < 0 or index < 0 or chain >= mem.u16(CHAIN_COUNT) then return -1 end
  local link = mem.u32(CHAINS) + chain * 8
  if index >= mem.s16(link) then return -1 end
  return mem.s16(mem.u32(link + 4) + index * 2)
end

-- The space the Star is on, or -1: on every board the game makes it a Star space (MBMasuTypeSet(space, 0xE))
local function star_space(after)
  local n, base = mem.u16(SPACE_COUNT), mem.u32(SPACES)
  if n == 0 or n > 512 or not mem.valid(base) then return -1 end
  for i = after and after + 1 or 0, n - 1 do
    if mem.u8(base + i * SPACE_SIZE + 1) == STAR_TYPE then return i end
  end
  return -1
end

-- Whether space i is a Lucky Space (the extra spaces' own value: in memory it stays a Blue Space)
local function extra_spaces()
  local ok, st = pcall(state_of, "mp_lib.mp_extra_spaces")
  return ok and st and st.spaces
end

-- The board as it is now (board.json's format): {board, spaces: [{index, type, x, y, z, events}], chains}; nil when
-- no board is loaded
local function board_now()
  local n, base = mem.u16(SPACE_COUNT), mem.u32(SPACES)
  local chains_n = mem.u16(CHAIN_COUNT)
  if n == 0 or n > 512 or chains_n == 0 or chains_n > 64 or not mem.valid(base) or not mem.valid(mem.u32(CHAINS)) then
    return nil
  end
  local spaces, chains = {}, {}
  local custom = extra_spaces()
  for i = 0, n - 1 do
    local at = base + i * SPACE_SIZE
    local t = mem.u8(at + 1)
    if t == BLUE_TYPE and custom and custom[i + 1] == LUCKY_TYPE then t = LUCKY_TYPE end
    local events, e = {}, mem.u32(at + 0x20)
    while mem.valid(e) and mem.s16(e) ~= 0 and #events < 16 do
      events[#events + 1] = {mem.s16(e), mem.s16(e + 2), string.format("0x%08X", mem.u32(e + 4))}
      e = e + 8
    end
    spaces[#spaces + 1] = json.object({index = i, type = SPACE_TYPES[t] or ("TYPE_" .. t),
      x = mem.f32(at + 8), y = mem.f32(at + 12), z = mem.f32(at + 16), events = events})
  end
  for c = 0, chains_n - 1 do
    local link, list = mem.u32(CHAINS) + c * 8, {}
    for k = 0, mem.s16(link) - 1 do list[#list + 1] = mem.s16(mem.u32(link + 4) + k * 2) end
    chains[#chains + 1] = list
  end
  return {board = game.data.currentBoard, spaces = spaces, chains = chains}
end

-- RAM as hex: size bytes from at
local function hex_of(at, size)
  if mem.hex and size > 0 then return mem.hex(at, size - size % 4) end
  local parts = {}
  for a = at, at + size - 4, 4 do parts[#parts + 1] = string.format("%08X", mem.u32(a)) end
  return table.concat(parts)
end

-- The board's code: [{at, hex}], the overlay's, then from the lowest event function outside it (b: board_now's)
local function board_code(b)
  local code = {json.object({at = string.format("0x%08X", BOARD_CODE_AT), hex = hex_of(BOARD_CODE_AT, BOARD_CODE_SIZE)})}
  local low
  for _, s in ipairs(b.spaces) do
    for _, e in ipairs(s.events) do
      local fn = tonumber(e[3]:sub(3), 16)
      if (fn < BOARD_CODE_AT or fn >= BOARD_CODE_AT + BOARD_CODE_SIZE) and fn >= 0x80000000 and (low == nil or fn < low) then
        low = fn
      end
    end
  end
  if low ~= nil then
    local at = low & ~0xFFF
    local size = math.min(MORE_CODE_SIZE, 0x80800000 - at)
    code[2] = json.object({at = string.format("0x%08X", at), hex = hex_of(at, size)})
  end
  return code
end

local function current_player() return game.data.currentPlayerIndex end
-- A player's (0..3) character's settings key: "mario", "luigi"... (nil for none)
local function character_key(i)
  local c = mp.CHARACTER_KEYS[game.players[i].character]
  return c and c ~= "UNDEFINED" and c:lower() or nil
end
-- The same selection controls questions, seat reports and which API keys are sent.
local function profile(name)
  if not name then return nil end
  local id = "ai_" .. name
  if not config.ai_customize or config[id .. "_provider"] == "Global" then id = "ai" end
  if config[id .. "_provider"] ~= "CPU" then return id end
end
local function asks_for(i)
  return profile(character_key(i)) ~= nil
end
local CAPS = {Large = "large", Medium = "medium", Small = "small"}
local EFFORTS = {Low = "low", Medium = "medium", High = "high", ["Extra high"] = "xhigh"}
local function ai_of(i)
  local id = profile(character_key(i))
  if not id then return nil end
  return json.object {provider = config[id .. "_provider"]:lower(),
                      cap = CAPS[config[id .. "_cap"]], effort = EFFORTS[config[id .. "_effort"]]}
end
local function last_turn() return game.data.currentTurn >= game.data.totalTurns end

local function items_of(i)
  local list = {}
  for k = 0, 2 do
    local item = game.players[i].items[k]
    if item >= 0 then list[#list + 1] = ITEM_NAMES[item] or ("item " .. item) end
  end
  return list
end

-- (players are named by their place in the turn order and character, "P1 Mario": characters may repeat, and cards'
-- names are any text, so never by the card)
local function player_name(i)
  return "P" .. (i + 1) .. " " .. (mp.CHARACTER_NAMES[game.players[i].character] or "?")
end

local function players_facts()
  local list = {}
  for i = 0, 3 do
    local p = game.players[i]
    list[#list + 1] = json.object {player = i + 1, character = mp.CHARACTER_KEYS[p.character] or "UNDEFINED",
                                   coins = p.coins, stars = p.stars, items = items_of(i),
                                   space = chain_space(p.chain, p.chainIndex)}
  end
  return list
end

-- --- The decision points ---
-- Each point's ask() returns the question, or nil when it isn't one (a human's turn, nothing to choose): {kind, text,
-- player, choices = {{label, value}, ...} (or min, max), cpu = the CPU's value, facts}. The answer's value goes into
-- the point's register.

local function ask_duel_wager()
  local max = gpr.s2
  if max < 1 then return nil end
  return {kind = "duel_wager", player = current_player(), min = 1, max = max, cpu = gpr.s3}
end

-- Whether a held item can be used now (the CPU's own rules for the items whose use can be refused)
local function item_usable(i, item)
  local p = game.players[i]
  local others_with = function(test)
    for j = 0, 3 do if j ~= i and test(game.players[j], j) then return true end end
    return false
  end
  if item == ITEM.CELLULAR_SHOPPER then return p.coins >= 5 and not last_turn() end
  if item == ITEM.BOO_BELL then
    return p.coins >= 5 and others_with(function(o) return o.coins > 0 or o.stars > 0 end)
  end
  if item == ITEM.PLUNDER_CHEST or item == ITEM.BARTER_BOX then
    return others_with(function(_, j) return #items_of(j) > 0 end)
  end
  if item == ITEM.DUELING_GLOVE then return p.coins > 0 and others_with(function(o) return o.coins > 0 end) end
  return true
end

local function ask_item_use()
  if mem.u16(USED_ITEM) & 1 ~= 0 then return nil end
  local player = current_player()
  local choices = {{value = -1}} -- (no item: roll)
  for k = 0, 2 do
    local item = game.players[player].items[k]
    if item >= 0 then
      -- (every held item is offered, even one that can do nothing now: using it then just gets rid of it, and a
      -- bingo square may want that. use: what using it from the menu does: "thrown_away" (the items only used where
      -- they're needed), "nothing" (it can do nothing now), "any_player" (its target, any player, is asked next),
      -- "foe" (a foe is asked next); none: it just works)
      local use
      if item == ITEM.KEY or item == ITEM.BOO_REPELLENT or item == ITEM.KOOPA_KARD then
        use = "thrown_away"
      elseif not item_usable(player, item) then
        use = "nothing"
      elseif item == ITEM.POISON or item == ITEM.REVERSE or item == ITEM.LUCKY_CHARM then
        use = "any_player"
      elseif item == ITEM.PLUNDER_CHEST or item == ITEM.BARTER_BOX or item == ITEM.DUELING_GLOVE or item == ITEM.BOO_BELL then
        use = "foe"
      end
      choices[#choices + 1] = {value = k, item = ITEM_NAMES[item] or "?", use = use}
    end
  end
  if #choices == 1 then return nil end
  local v0 = gpr.v0
  return {kind = "item_use", player = player, choices = choices, cpu = v0 >= 0x80000000 and v0 - 0x100000000 or v0}
end


-- --- Deep Bloober Sea (w02): the Sushi's buttons and the Blowfish ---
-- (mario-party-ai/docs/research/cpu-decisions/survey-events.md §12a; tests/test_blowfish.lua.) The board's code is its own overlay,
-- so each hook also checks the instruction at its address: a custom map in Deep Bloober Sea's slot runs other code
-- there, and is left alone
local DBS_CODE = {
  [0x801181F0] = 0x1200001D, -- func_80117E70 (the button picker), a CPU's countdown: beqz s0, the press (s1: the button)
  [0x80118214] = 0x1602FFEF, -- and its wandering: bne s0, v0 (taken unless s0 is 9, 6 or 3, when the hand may move)
  [0x80119ED0] = 0x0040F021, -- func_80119DB0 (the Blowfish): move s8, v0 just after MBRand(7) picks the arrow
  [0x8011A7F8] = 0x8E0200C0, -- and each player taking part: lw v0, 192(s0), their presses (s2: the player)
}
local SUSHI_BUTTONS = 0x800CD096 -- (u16: the buttons pressed since the last torpedo, bit k the k-th from the left)
local SUSHI_COLORS = {[0] = "Green", "White", "Red", "Blue"}

-- The Sushi's buttons: the CPU's countdown has reached 0 (s0), about to press button s1. Asked here, with the game
-- held: a person has no time limit at the buttons either. The choices: the buttons not yet pressed
local function ask_sushi_button()
  if gpr.s0 & 0xFFFFFFFF ~= 0 then return nil end
  local player = current_player()
  local pressed = mem.u16(SUSHI_BUTTONS)
  local choices = {}
  for k = 0, 3 do
    if pressed & (1 << k) == 0 then choices[#choices + 1] = {value = k, button = SUSHI_COLORS[k]} end
  end
  if #choices < 2 then return nil end
  local gone = {}
  for k = 0, 3 do
    if pressed & (1 << k) ~= 0 then gone[#gone + 1] = SUSHI_COLORS[k] end
  end
  -- (the torpedo's button is always random, at a game's start too (the organizer, 2026-12-11; a test state read 0
  -- only because the game hadn't set it yet): each free button is 1 in N)
  return {kind = "sushi_button", player = player, cpu = gpr.s1 & 0xFF, choices = choices,
          facts = {buttons_left = #choices, pressed = gone}}
end

-- pc = {ask, the register the answer goes into, where (CHILLY: Chilly Waters' code; BOARD: the shared board code;
-- DBS: Deep Bloober Sea's)}
local CHILLY, BOARD, DBS = "chilly", "board", "dbs"
-- Bowser's process after the wheel is drawn, before greeting the spinner.
-- A Phone call can qualify two different players. Neither controls the wheel.
local function prediction(caller)
  local spinner = mem.s32(0x801094F4)
  if spinner < 0 or spinner > 3 or not config.decide_wait then return end
  local player = caller and current_player() or spinner
  if caller and player == spinner then return end
  local human = game.players[player].flags & 1 == 0
  if human and (not caller or game.players[spinner].flags & 1 == 0 or not S.human_bowser) then return end
  return {kind="bowser_guess", player=player, cpu=0, choices={{value=0}},
          facts={human_caller=human or nil, spinner=spinner+1, broke=game.players[spinner].coins==0, wheel={table.unpack(S.wheel_options or {})}}}
end
local POINTS = {
  [0x80108F40] = {prediction, nil, "bowser"},
  [0x80108F48] = {function() return prediction(true) end, nil, "bowser"},
  [0x800FB1A4] = {ask_duel_wager, "s3", BOARD},       -- MBKettouExec: the wager, clamped to 1..s2
  [0x800FF344] = {ask_item_use, "v0", BOARD},         -- func_800FF158: MBComItemDecide's result (slot, or -1)
  [0x801181F0] = {ask_sushi_button, "s1", DBS},       -- func_80117E70: the button a CPU presses
}
-- (Chilly Waters' own hooks, likewise: the instruction at each)
local CHILLY_CODE = {
  [0x801192B0] = 0x00021400, -- MB1Ev_SnowmanRoll: sll v0, v0, 16, on MBComTreeExec's result
  [0x8011A964] = 0x0C0469D9, -- MB1Ev_SnowmanStart, jal 0x8011A764
}
local function in_place(where, pc)
  local scene = game.scene()
  if where == "bowser" then return scene == game.SCENE.BOWSER_EVENT end
  if where == CHILLY then
    return scene == game.SCENE.CHILLY_WATERS_BOARD and (pc == nil or mem.u32(pc) == CHILLY_CODE[pc])
  end
  if where == DBS then
    return scene == game.SCENE.DEEP_BLOOBER_SEA_BOARD and (pc == nil or mem.u32(pc) == DBS_CODE[pc])
  end
  return game.is_board_scene(scene)
end

-- The CPU's hand wanders as its countdown runs (at 9, 6 and 3 it may move a button left or right) before the press
-- at 0, where it's asked: for a player the AI decides for, it stays put instead, on the button it started on, until
-- the answer moves it there and presses (no jump to a button the CPU happened to wander to first)
local SUSHI_WANDER = 0x80118214
function M.on_sushi_wander()
  if not config.decide_wait or not in_place(DBS, SUSHI_WANDER) then return end
  if not asks_for(current_player()) then return end
  gpr.v0 = (gpr.s0 & 0xFFFFFFFF) + 1 -- (bne s0, v0: taken, back to the next frame without moving)
end

-- The game this is, as event_log knows it (the match server's id for it, which save states keep), or nil (not yet, or
-- no event_log): every message says it, so the server takes it to that game's decisions, with or without a bingo room
local function game_id()
  local ok, st = pcall(state_of, "event_log.event_log")
  local id = ok and type(st) == "table" and st.game_id or ""
  return id ~= "" and id or nil
end
local function send(t)
  t.game = game_id()
  server.send(json.encode(json.object(t)), "decide")
end

-- The board, to the decider when it changes (this game's space types: the mods', the Star's), and its code once
-- (BOARD_CHECK frames apart; force: now, the code too). A change is sent only once the board has read the same for
-- BOARD_STEADY frames: as a board loads, the spaces the mods change read as the game's own (Blue) for up to about a
-- second, until the mods set them again (seen in every game so far)
local BOARD_CHECK, BOARD_PENDING_CHECK, BOARD_STEADY = 30, 10, 90
-- Compare exactly the data that goes into a report, in a compact binary
-- form. A pointer can change without changing a chain or event (and vice
-- versa). Keep the contents and lengths, including custom Lucky Spaces.
local function board_key()
  local n, base = mem.u16(SPACE_COUNT), mem.u32(SPACES)
  local count, links = mem.u16(CHAIN_COUNT), mem.u32(CHAINS)
  if n == 0 or n > 512 or count == 0 or count > 64 or not mem.valid(base) or not mem.valid(links) then return end
  local custom = extra_spaces()
  local parts = {string.pack(">I2I2I2", game.data.currentBoard, n, count)}
  for i = 0, n - 1 do
    local at = base + i * SPACE_SIZE
    local t = mem.u8(at + 1)
    if t == BLUE_TYPE and custom and custom[i + 1] == LUCKY_TYPE then t = LUCKY_TYPE end
    local e, size = mem.u32(at + 0x20), 0
    while size < 128 and mem.valid(e + size) and mem.s16(e + size) ~= 0 do size = size + 8 end
    parts[#parts + 1] = string.char(t, size)
    parts[#parts + 1] = mem.bytes(at + 8, 12)
    if size ~= 0 then parts[#parts + 1] = mem.bytes(e, size) end
  end
  for c = 0, count - 1 do
    local link = links + c * 8
    local len = math.max(0, mem.s16(link))
    parts[#parts + 1] = string.pack(">I2", len)
    if len > 0 then parts[#parts + 1] = mem.bytes(mem.u32(link + 4), len * 2) end
  end
  return table.concat(parts)
end

local function report_board(force)
  local every = S.board_pending ~= nil and BOARD_PENDING_CHECK or BOARD_CHECK
  if not force and emu.frame() - S.board_check < every then return end
  S.board_check = emu.frame()
  if not game.is_board_scene(game.scene()) then S.board_pending = nil; return end
  local text = board_key()
  if text == nil then S.board_pending = nil; return end
  local same_board = S.board ~= nil and S.board.number == game.data.currentBoard
  if not force and same_board and S.board.text == text then S.board_pending = nil; return end
  if not force then
    if S.board_pending == nil or S.board_pending.text ~= text then
      S.board_pending = {text = text, since = emu.frame()}
      return
    end
    if emu.frame() - S.board_pending.since < BOARD_STEADY then return end
  end
  S.board_pending = nil
  local b = board_now()
  local m = json.object({type = "board", board = b.board, spaces = b.spaces, chains = b.chains})
  if force or not same_board or not S.board.code then
    m.code = board_code(b)
  end
  send(m)
  S.board = {number = b.board, text = text, code = true}
end
M.report_board = report_board

-- (the questions carry facts only: the words are the match server's (server/wording.mjs). A menu's own text is the
-- game's: game_text, and each entry's label)
-- A question's choices, {value = the register's value, any facts about it}: its values, and the facts sent with each
-- Same commit point as event_log. Include invisible nodes and remaining
-- steps so two walks to the same fork cannot share an answer by accident.
function M.on_walk_commit()
  if S.travel and in_place(BOARD) then
    S.travel = S.travel .. (gpr.s5 & 0xFFFF) .. ":" .. mem.s32(MB_WALK_NUM) .. ","
  end
end

local function set_choices(q, choices, observing)
  if not observing then
    if q.kind == "junction" or q.kind == "menu" then
      q.facts.travel = S.travel
      S.travel = ""
    else
      S.travel = nil
    end
  end
  q.values, q.extras = {}, {}
  for i, c in ipairs(choices) do
    local extra = {}
    for k, v in pairs(c) do if k ~= "value" then extra[k] = v end end
    q.values[i], q.extras[i] = c.value, extra
  end
end

local function question_message(q)
  local p = game.players[q.player]
  local m = {type = "question", id = q.id, kind = q.kind, player = q.player + 1,
             character = mp.CHARACTER_KEYS[p.character] or "UNDEFINED", turn = game.data.currentTurn,
             turns = game.data.totalTurns, game_text = q.game_text, players = players_facts(), ai = ai_of(q.player)}
  if q.facts and q.facts.human_caller then m.ai=nil end
  if q.kind=="menu" or q.kind=="item_game" then
    m.seats={}
    for i=0,3 do
      local flags=S.held and S.held.player==i and S.held.flags or game.players[i].flags
      m.seats[i+1]=flags & 1==0 and "human" or asks_for(i) and ai_of(i) or "cpu"
    end
    if q==S.foe_window then m.type,m.ai="foe-window",nil end
  end
  -- Match the roulette's enabled check. Recompute on resends, including after a load.
  local mods = config_of("marioparty3") or {}
  -- Only gameplay options travel with a question. Exclude addresses, names and credentials.
  local rules = json.object{ai_decide=true, decide_wait=config.decide_wait, decide_levels=config.decide_levels}
  for _, key in ipairs({
    "extra_spaces","lucky_spaces","lucky_space_ratio","lucky_space_item_chance","reveal_hidden_blocks",
    "reveal_hidden_blocks_on_remaining_turns","reverse_junctions","reverse_junctions_mode","random_bonus",
    "prevent_repeat_minigames","blocked_minigames","single_use_battle_spaces","last_place_double_roll",
    "always_duel","double_coin_minigames","mpiq_permadeath","balance_super_hard_cpu","battle_coin_distribution",
    "random_chance_order","chance_swap_instead_of_transfer","chance_time_fix","chance_prize_replace",
    "toad_shop_chance","toad_chance","random_item_shop_rank_and_phase","items_on_final_turn",
    "increase_item_game_variety","replace_wacky_watch","replace_wacky_watch_before_remaining_turns",
    "improve_last_five_turns_bonus","uniform_random_targets","team_scores","team_minigames","rank_players_by_bingo_score"
  }) do rules[key] = mods[key] end
  for _, k in ipairs({"red","happening","chance","item","bank","battle","bowser","game_guy"}) do
    rules[k.."_space_ratio"] = mods[k.."_space_ratio"]
  end
  for _, k in ipairs({"1st","2nd","3rd","4th"}) do rules["battle_coins_"..k] = mods["battle_coins_"..k] end
  for _, k in ipairs({"coins_all","coins_30","coins_20","coins_10","coins_1","stars_all","stars_3","stars_2","stars_1"}) do
    rules["chance_prize_"..k] = mods["chance_prize_"..k]
  end
  if rules.random_bonus then
    for i=0,11 do
      local k = "bonus_"..game.BONUS_KEYS[i]:lower()
      rules[k] = mods[k]
    end
  end
  if mods.superstars_minigames and mp.bingo_on() then
    rules.blocked_superstars_minigames = mods.blocked_superstars_minigames
  end
  rules.rank_players_by_bingo_score = rules.rank_players_by_bingo_score and mp.bingo_on()
  m.game_rules = rules
  if S.practice and S.practice.result and (q.use == "level" or q.use == "item_game") then
    m.practice_result = S.practice.result
  end
  m.superstars_minigames = mods.superstars_minigames == true and mp.bingo_on()
  -- (where the Star is, on every question asked on the board: a junction's facts give it too)
  if in_place(BOARD) then
    m.star_space = star_space()
    -- Use the renderer's ordered space list, never the individual prize
    -- addresses. The turn check also protects a question during a reload.
    if mods.reveal_hidden_blocks and m.turns-m.turn+1 <= (mods.reveal_hidden_blocks_on_remaining_turns or 1) then
      local ok, draw = pcall(state_of, "marioparty3.mp3_extra_spaces")
      local gold = ok and draw and draw.active and draw.space_lists[game.HIDDEN+1]
      if gold and #gold > 0 then m.revealed_blocks = {table.unpack(gold)} end
    end
    -- A question may arrive before the logger's board snapshot. Only the two
    -- clock bytes are needed. The server checks the layout before using them.
    if game.custom_board() and mem.u16(SPACE_COUNT)==147 then
      m.season_clock = string.format("%02x%02x",mem.u8(0x800CD099),mem.u8(0x800CD09A))
    end
    -- Two identical visible Star spaces in Spiny Desert. Keep them in map
    -- index order so the question gives no clue which one is the mirage.
    if game.scene() == 74 and m.star_space >= 0 then
      local second = star_space(m.star_space)
      if second >= 0 then m.second_star = second end
    end
  end
  m.speaker = q.speaker -- (who asks, in a dialog with a portrait: "Toad", "Baby Bowser"...)
  if q.values then
    local choices = {}
    for i in ipairs(q.values) do
      local c = {index = i - 1}
      for k, v in pairs(q.extras[i] or {}) do c[k] = v end
      choices[i] = json.object(c)
    end
    m.choices = choices
  else
    m.min, m.max = q.min, q.max
  end
  for k, v in pairs(q.facts or {}) do m[k] = v end
  return m
end

-- --- Menus (every board's: the shared choice window) ---

local function window_at(win) return mem.u32(WINDOWS) + win * WINDOW_SIZE end

-- A player's name as the game shows it (bingo_player_names: their card's name, colored by its character's color,
-- <SKIP_NEXT> and the character's number) becomes the player's place in the turn order and character, as "P2 Peach":
-- a card's name is any text. If two players have that character: "P2 Peach or P4 Peach"; none: the character
local function players_with(c)
  local out = {}
  for i = 0, 3 do
    if game.players[i].character == c then out[#out + 1] = player_name(i) end
  end
  return out
end
local function player_label(name, players_of) -- (players_of: the players lookup, for the tests)
  players_of = players_of or players_with
  -- (the whole text: a name alone, as the game inserts it or a menu entry is; trailing codes allowed)
  return (name:gsub("^<SKIP_NEXT>(%d)([^<]*)(.*)$", function(d, rest, tail)
    if tail:gsub("<[%u_%d]+>", "") ~= "" then return nil end
    local c = tonumber(d)
    local character = mp.CHARACTER_NAMES[c]
    if character == nil then return nil end
    local who = players_of(c)
    return #who > 0 and table.concat(who, " or ") or character
  end))
end
M.player_label = player_label -- (for the tests)

-- (<SKIP_NEXT>: the window skips the byte after it, as in a color's code (<SKIP_NEXT> and its digit): never shown;
-- a player's name, colored so, is their place in the turn order: player_label)
local function plain(text)
  return (player_label(text):gsub("<SKIP_NEXT>.", ""):gsub("<[%u_%d]+>", " "):gsub("%s+", " "):gsub("^ ", "")
                            :gsub(" $", ""))
end

-- func_8005B6BC (a0: the window, a1: a message ID or a pointer to text, a2: the argument, 0 for <1>): a player's name
-- goes in as their character's: its name message (0x1B10 + character) or its name as text, maybe colored. (The card's
-- name takes its place only when the message is loaded: bingo_player_names.) So which player an argument is comes
-- from here, not from the name shown, which is any text.
local WINDOW_ARG_SET = 0x8005B6BC
local NAME_MESSAGE = 0x1B10
local function character_of_arg(a1)
  if a1 >= NAME_MESSAGE and a1 <= NAME_MESSAGE + 7 then return a1 - NAME_MESSAGE end
  if a1 < 0x80000000 or a1 >= 0x80800000 then return nil end
  local text = mem.bytes(a1, 32)
  text = text:sub(1, (text:find("\0", 1, true) or 33) - 1):gsub("^\x0B", ""):gsub("\x19$", ""):gsub("^[\x01-\x08]", "")
  for c = 0, 7 do
    if text:upper() == mp.CHARACTER_NAMES[c]:upper() then return c end
  end
  return nil
end
function M.on_window_arg()
  local win, n = gpr.a0 & 0xFFFF, gpr.a2 & 0xFF
  if win >= 0x8000 or n >= 5 then return end
  local chars = S.arg_characters[win] or {}
  chars[n] = character_of_arg(gpr.a1 & 0xFFFFFFFF)
  S.arg_characters[win] = chars
end

-- The text with the window's insertions (<1>..<5>: names, numbers... set by func_8005B6BC, kept at +0xB8 + 4 * slot);
-- a player's name as who they are (on_window_arg)
local function with_inserts(text, w, win)
  return (text:gsub("<([1-5])>", function(d)
    local c = win and (S.arg_characters[win] or {})[tonumber(d) - 1]
    if c ~= nil then
      local who = players_with(c)
      return #who > 0 and table.concat(who, " or ") or mp.CHARACTER_NAMES[c]
    end
    local ptr = mem.u32(w + 0xB8 + 4 * (tonumber(d) - 1))
    if ptr < 0x80000000 or ptr >= 0x80800000 then return "" end
    local bytes = mem.bytes(ptr, 64)
    bytes = bytes:sub(1, (bytes:find("\0", 1, true) or 65) - 1)
    -- (a character's name given as a message, as custom boards' menus do in capitals: that character's player)
    local shown = plain(mp.unformat_text(bytes))
    for c = 0, 7 do
      if shown:upper() == mp.CHARACTER_NAMES[c]:upper() then
        local who = players_with(c)
        if #who > 0 then return table.concat(who, " or ") end
      end
    end
    return player_label(mp.unformat_text(bytes))
  end))
end

-- A message's question (the text before its first entry) and entries (<CHOICE>...<CHOICE_END>)
local function parse_choices(text)
  local first = text:find("<CHOICE>", 1, true)
  if not first then return plain(text), {} end
  local entries = {}
  for entry in text:gmatch("<CHOICE>(.-)<CHOICE_END>") do entries[#entries + 1] = plain(entry) end
  return plain(text:sub(1, first - 1)), entries
end

function M.on_board_text()
  if not in_place(BOARD) or not game.custom_board() then return end
  local ptr = gpr.a1 & 0xFFFFFFFF
  if ptr < 0x80000000 or ptr >= 0x80800000 then return end
  local bytes = mem.bytes(ptr, math.min(1024, 0x80800000-ptr)):match("^[^%z]*")
  if not bytes or #bytes == 0 then return end
  if bytes:find("\x0C", 1, true) then
    S.text = {id = -1, text = mp.unformat_text(bytes), frame = emu.frame()}
  end
end

function M.on_message_load()
  S.loading = gpr.a0 & 0xFFFF
  if S.wheel_options and S.loading >= 16896 and S.loading <= 16905 then
    table.insert(S.wheel_options, S.loading - 16896)
  end
end

function M.on_message_copied()
  if gpr.s2 == 0 then return end
  local bytes = mem.bytes(gpr.s2, gpr.s1):gsub("%z+$", "")
  if not bytes:find("\x0C", 1, true) then return end
  S.text = {id = S.loading, text = mp.unformat_text(bytes), frame = emu.frame()}
end

-- Entries that only show something and come back to the same menu (the map, the shop's item descriptions): not
-- choices
local INFO_ENTRIES = {"view map", "item descriptions"}
local function info_entry(label)
  label = label:lower()
  for _, e in ipairs(INFO_ENTRIES) do if label:find(e, 1, true) then return true end end
  return false
end

-- The CPU's presses queued for a window (from the read index on): their entries, and the controller A is pressed on
local function queued_presses()
  local list, pad = {}, nil
  local k = mem.u8(KEYS_READ)
  while k ~= mem.u8(KEYS_WRITE) and #list < 32 do
    local at = KEYS + k * 10
    local e = {keys = {}, frames = mem.u16(at + 8)}
    for c = 0, 3 do
      e.keys[c] = mem.u16(at + 2 * c)
      if e.keys[c] == KEY_A then pad = c end
    end
    list[#list + 1] = e
    k = (k + 1) & 31
  end
  return list, pad
end

local function window_index(w) return (w - mem.u32(WINDOWS)) // WINDOW_SIZE end

-- Who speaks in a window: its portrait's name (nil: no portrait, or not a speaker's)
local function speaker_of(win)
  local portrait = S.portraits[win]
  return portrait and PORTRAITS[portrait] or nil
end

function M.on_window_made()
  local win = window_index(gpr.s1 & 0xFFFFFFFF)
  S.portraits[win] = nil
  if win ~= nil then S.arg_characters[win] = nil end -- (a new window: no arguments yet)
end
function M.on_window_portrait()
  local portrait = gpr.s6 & 0xFFFF
  if portrait >= 0x8000 then portrait = nil end -- (-1: none)
  S.portraits[window_index(gpr.s2 & 0xFFFFFFFF)] = portrait
end
function M.on_window_portrait_change()
  local win, portrait = gpr.a0 & 0xFFFF, gpr.a1 & 0xFFFF
  if win < 0x8000 then S.portraits[win] = portrait < 0x8000 and portrait or nil end
end

-- The four Game Guy tutorials are local menus. Hold them for any outstanding bet
-- before selecting No, so the countdown cannot start while the model is deciding.
local RULES_MESSAGES = {[11009] = true, [11265] = true, [11521] = true, [11777] = true}
local function rules_menu(mg, msg, question)
  if mg < 67 or mg > 70 then return false end
  local text = question:lower()
  return RULES_MESSAGES[msg] or text:find("hear the rules", 1, true) ~= nil
      or text:find("hear how this game works", 1, true) ~= nil
end

local function decline_rules(q)
  for i, entry in ipairs(q.extras) do
    if entry.label:lower() == "no" then return i - 1 end
  end
  -- The original Yes/No windows put No second. Only select an enabled entry.
  for i, value in ipairs(q.values) do if value == 1 then return i - 1 end end
  return -1
end

local function bet_waiting(player)
  for _, a in pairs(S.ahead) do
    if GAME_GUY_BETS[a.use] and a.player == player and a.answer == nil then return true end
  end
  return false
end

-- A CPU's menu: asked as the game puts up the hand (on the start entry), the game then waiting for buttons as for a
-- person's (the CPU's presses are taken out of the queue); the answer moves the hand and chooses (on_choice_move)
-- Mirror only actionable human menus. No controller changes, queued
-- inputs or waits. The owning choice call closes its window on return.
function M.close_foe_window()
  if S.foe_window then
    send({type="foe-close", id=S.foe_window.id})
    S.foe_window=nil
  end
end

local function observe(player,kind,choices,id,key)
  M.close_foe_window()
  S.foe_seq=(S.foe_seq or 0)+1
  local q={kind=kind,player=player,id="h"..S.foe_seq,facts={message=id,minigame=key}}
  set_choices(q,choices,true)
  S.foe_window=q
  send(question_message(q))
end

function M.on_choice_window()
  local win = gpr.a0 & 0xFFFF
  if win >= 0x8000 then return end
  local w = window_at(win)
  local human=mem.u32(w + 0x38) & 2 == 0
  if human and not in_place(BOARD) then return end
  local n = mem.s8(w + 0x30)
  if n <= 0 then return end
  local player = current_player()
  local text = S.text
  local question, entries = "", {}
  if text ~= nil then question, entries = parse_choices(with_inserts(text.text, w, win)) end
  local choices = {}
  for i = 0, n - 1 do
    local label = entries[i + 1] or ("Entry " .. (i + 1))
    if mem.u8(w + 0xF4 + i * 16) ~= 2 and not info_entry(label) then
      choices[#choices + 1] = {value = i, label = label}
    end
  end
  local id=text and text.id
  local turn=game.data.currentTurn
  if id==14849 then S.shopper={player=player,turn=turn} end
  local called=S.shopper and S.shopper.player==player and S.shopper.turn==turn
  local stock=question:find("What item can I get",1,true) or question:find("What'll it be",1,true)
  local feed=question:find("WHAT'S FOR DINNER",1,true)
  if feed and (not S.feed or S.feed.player~=player or S.feed.turn~=turn) then
    S.feed={player=player,turn=turn,count=#choices}
  end
  -- A second feeding can still have two items. Only the initial offer counts.
  local eligible=id==14849 or (stock and called) or (feed and #choices>=3 and #choices==S.feed.count)
  if human then
    if game.players[player].flags & 1 ~= 0 or #choices==0 then return end
    if eligible then
      observe(player,"menu",choices,id)
      on_exec_once(gpr.ra & 0xFFFFFFFF,M.close_foe_window)
    end
    return
  end
  if #choices == 0 or not asks_for(player) then return end
  local presses, pad = queued_presses()
  pad = pad or game.players[player].controller
  -- (the CPU's own entry: its "down" presses)
  local cpu = 0
  for _, e in ipairs(presses) do if e.keys[pad] == KEY_DOWN then cpu = cpu + 1 end end
  cpu = cpu % n
  -- (the CPU's presses are taken out: the answer moves the hand instead)
  mem.set_u8(KEYS_READ, mem.u8(KEYS_WRITE))
  local q = {pc = CHOICE_GET, kind = "menu", player = player, game_text = question, cpu = cpu,
             speaker = speaker_of(win), facts = {message = text and text.id or -1}, sent = emu.frame()}
  if (stock or feed) and not eligible then q.facts.no_foe_choice=true end
  -- Keep the original opponent slot when disabled entries disappear.
  if (q.facts.message >= 23552 and q.facts.message <= 23554) or q.facts.message == 14858 then
    for _, choice in ipairs(choices) do choice.target = choice.value + 1 end
  end
  if in_place(BOARD) then q.facts.steps_left = mem.s32(MB_WALK_NUM) end
  set_choices(q, choices)
  -- (in Game Guy's games (minigames 67-70) his bet has already taken all the player's coins, so the coins they're
  -- shown read 0: the question says what was bet. gameCoinsExtra: the bet, seen in the LKKXCF game's log: 68, then 0
  -- coins, at the Magic Boxes P4 played)
  local mg = mem.s8(MINIGAME_INDEX) + MINIGAME_INDEX_BASE
  local me = game.players[player]
  if mg >= 67 and mg <= 70 then q.facts.game_guy_game = game.MINIGAME_KEYS[mg] end
  -- (Lucky 7's "hit the Dice Block again?": where the player and Game Guy stand on the 7-step stair (0x8010D776, the
  -- player's step: seen at the prompt before beating him, step 3 below his 6, where stopping lost the bet))
  if mg == 68 and game.scene() == game.SCENE.GAME_GUYS_LUCKY_7 then
    local step, his = mem.u16(0x8010D776), mem.u16(0x8010D774)
    if step >= 1 and step <= 7 and his >= 1 and his <= 7 then
      q.facts.step, q.facts.game_guy_step = step, his
    end
  end
  -- (Magic Boxes' "Try to double your money?" (message 11270) comes after each right guess, so its count is the rounds won
  -- so far. "Want to hear the rules?" (11265) starts each of his games)
  local msg = q.facts.message
  if msg == 11265 then S.magic_wins = 0 end
  if mg == 69 and msg == 11270 and game.scene() == game.SCENE.GAME_GUYS_MAGIC_BOXES then
    S.magic_wins = (S.magic_wins or 0) + 1
    q.facts.rounds_won = S.magic_wins
  end
  if mg >= 67 and mg <= 70 and me.coins == 0 and (me.gameCoinsExtra or 0) > 0 then
    q.facts.game_guy_bet = me.gameCoinsExtra
  end
  local wait = presses[1] and presses[1].frames or 10
  if rules_menu(mg, msg, question) then
    q.id, q.auto = "rules", true
    -- Sweet Surprise has drawn and displayed both multipliers by this screen.
    -- Hold the local No until we have a Chomp pick, before the countdown starts.
    if mg == 70 and game.scene() == game.SCENE.GAME_GUYS_SWEET_SURPRISE and config.decide_wait then
      local times = mem.u16(0x8010CF70)
      if times == 4 or times == 8 or times == 16 or times == 32 or times == 64 then
        local no = q.values[decline_rules(q) + 1] or q.cpu
        q = {kind = "sweet_surprise", player = player, pc = CHOICE_GET, sent = emu.frame(),
             tutorial_no = no, cpu = mem.u16(0x8010CF6A)}
        set_choices(q, {{value = 0, times = 2}, {value = 1, times = times}})
      else
        log.warn("ai_decide: unknown Little Chomp payout, leaving the bet to the CPU")
      end
    end
  end
  -- Choose the side while the preceding dialog can still wait. The double
  -- offer combines continuing and choosing a side in a single decision.
  if mg == 69 and game.scene() == game.SCENE.GAME_GUYS_MAGIC_BOXES and config.decide_wait
      and (q.auto or msg == 11270) then
    local round = q.auto and 1 or S.magic_wins + 1
    local entry = q.auto and q.values[decline_rules(q)+1] or 0
    local options = {{value=entry,label="Left"},{value=entry,label="Right"}}
    if not q.auto then options[3]={value=1,label="Stop"} end
    q = {kind="magic_box",player=player,pc=CHOICE_GET,sent=emu.frame(),cpu=q.cpu,
         facts={box_round=round},game_text="Magic Boxes round "..round}
    set_choices(q,options)
  end
  if not q.auto then
    S.n = S.n + 1
    q.id = "q" .. S.n
  end
  -- Keep one copy of the menu across a save-state load.
  S.menu, S.open = {win = win, w = w, wait = math.max(wait, 1), id = q.id}, q
  if q.auto then
    log.info(string.format("ai_decide: skipping %s's Game Guy tutorial once the bet is in", player_name(player)))
    return
  end
  send(question_message(q))
  log.info(string.format("ai_decide: %s %s for %s: %s%s", q.id, q.kind, player_name(player),
                         q.speaker and (q.speaker .. ": ") or "", q.game_text or ("Little Chomp x" .. q.extras[2].times)))
  if not config.decide_wait then q.answer = -1 end
end

-- Each frame of the asked menu's choice (see CHOICE_MOVE): no buttons until the answer is in; then the hand is moved to
-- its entry, and once it's there (and the CPU's wait has passed), A
function M.on_choice_move()
  local h = S.menu
  if h == nil then return M.orphan_menu() end
  if (gpr.s0 & 0xFFFFFFFF) ~= h.w then return end
  local q = S.open
  if q == nil or q.id ~= h.id then S.menu = nil; return end
  gpr.s4 = 0
  if q.auto and q.answer == nil and not bet_waiting(q.player) then q.answer = decline_rules(q) end
  if q.answer == nil then
    gpr.s3 = mem.s8(h.w + 0x31) -- (the hand stays: nothing moves it but the answer)
    return
  end
  if h.entry == nil then
    local entry = q.tutorial_no or (q.answer >= 0 and q.values[q.answer + 1] or q.cpu)
    -- (the CPU's own entry, when it's one that can't be chosen: the first that can)
    if q.answer < 0 and mem.u8(h.w + 0xF4 + entry * 16) == 2 then entry = q.values[1] end
    h.entry = entry
    log.info(string.format("ai_decide: %s answered: entry %d", q.id, entry))
  end
  if mem.s8(h.w + 0x31) ~= h.entry then
    gpr.s3 = h.entry -- (the game moves the hand there)
    h.at = nil
    return
  end
  if mem.s16(h.w + 0x9A) == 3 then return end -- (still moving)
  h.at = h.at or emu.frame()
  if emu.frame() - h.at < h.wait then return end
  gpr.s4 = KEY_A
  if not q.auto then
    local value = h.entry
    if q.kind == "magic_box" and q.answer >= 0 then
      -- CPU cursor target array, read at 80107EF4. Leave chest contents alone.
      if q.answer < 2 then mem.set_u8(0x8010C9E3 + q.facts.box_round - 1, q.answer) end
      value = q.answer
    elseif q.kind == "sweet_surprise" then
      -- The game reads its CPU target at 0x80106A80, after confirming No.
      value = q.values[q.answer + 1]
      mem.set_u16(0x8010CF6A, value)
    end
    send({type = "answered", id = q.id, choice = q.answer, value = value, cpu = q.cpu,
          by = q.answer >= 0 and "ai" or "cpu"})
  end
  S.menu, S.open = nil, nil
end

-- A CPU's menu left with no presses and no question (the question was lost, as when the scripts were reloaded
-- without their state, after its presses had been taken out): once it has sat a second, the first entry that can be
-- chosen, as for a CPU's entry that can't be
function M.orphan_menu()
  local w = gpr.s0 & 0xFFFFFFFF
  if mem.u32(w + 0x38) & 2 == 0 or mem.u8(KEYS_READ) ~= mem.u8(KEYS_WRITE) then S.orphan = nil; return end
  local o = S.orphan
  if o == nil or o.w ~= w then S.orphan = {w = w, since = emu.frame()}; return end
  if emu.frame() - o.since < 60 then return end
  local entry
  for i = 0, mem.s8(w + 0x30) - 1 do
    if mem.u8(w + 0xF4 + i * 16) ~= 2 then entry = i; break end
  end
  if entry == nil then return end
  gpr.s4 = 0
  if mem.s8(w + 0x31) ~= entry then gpr.s3 = entry; return end
  if mem.s16(w + 0x9A) == 3 then return end -- (still moving)
  gpr.s4 = KEY_A
  S.orphan = nil
  log.warn(string.format("ai_decide: a CPU's menu was left with nothing to press: entry %d chosen", entry))
end

-- --- Junctions (every board: the shared arrow window) ---
-- A junction puts up its arrows (func_800D76A0) and, for a CPU, its event sends the arrow window messages: "next" (-2)
-- as many times as the CPU's choice, then "confirm" (-4). At the first of those the package asks and holds the event;
-- then each "next" becomes "arrow n" (the answer), and at "confirm" the selected arrow is set to it too (for a choice
-- of the first arrow there's no "next"). The arrow window: +0 flags (bit 0: a CPU's), +2 the arrows, +0xC the selected
-- one, +0x68 the player (GwPlayer*).

local function ask_junction(work)
  local arrows = S.arrows
  local n = mem.s16(work + 2)
  local player = (mem.u32(work + 0x68) - GW_PLAYER) // GW_PLAYER_SIZE
  if arrows == nil or #arrows.spaces ~= n or player < 0 or player > 3 then
    log.warn("ai_decide: a junction without its arrows: the CPU decides")
    return nil
  end
  local p = game.players[player]
  local choices = {}
  for i, space in ipairs(arrows.spaces) do
    -- Both approaches to the cactus path put arrow 115 first. Plan both jumps
    -- in the unlimited junction question, before the Action Time process starts.
    if game.scene() == 74 and mem.u32(0x80119324) == 0x00021400 and space == 115
        and chain_space(p.chain, p.chainIndex) == 114 then
      for jumps = 0, 2 do choices[#choices + 1] = {value = i - 1, space = space, jumps = jumps} end
    else choices[#choices + 1] = {value = i - 1, space = space} end
  end
  return {kind = "junction", player = player, choices = choices, cpu = -1,
          facts = {space = chain_space(p.chain, p.chainIndex), steps_left = mem.s32(MB_WALK_NUM),
                   star_space = in_place(BOARD) and star_space() or -1}}
end

-- The register's value for an answer
local function value_of(q, answer)
  if q.values then return q.values[answer + 1] end
  return answer
end

local function set_register(reg, value)
  gpr[reg] = value < 0 and value + 0x10000000000000000 or value
end

-- The arrows a junction puts up (a1: the spaces they point to, a negative-ended s16 list)
function M.on_arrows()
  local list, a = {}, gpr.a1 & 0xFFFFFFFF
  for k = 0, 7 do
    local s = mem.s16(a + 2 * k)
    if s < 0 then break end
    list[#list + 1] = s
  end
  S.arrows = {player = gpr.a0 & 0xFF, spaces = list, frame = emu.frame()}
end

-- A decision point: ask, then hold the process here until the answer comes, and put it in the register
function M.on_point(pc)
  local point = POINTS[pc]
  if not in_place(point[3], pc) then return end
  local q = S.open
  if q ~= nil and q.pc ~= pc then
    log.warn(string.format("ai_decide: %s (%s) was left open: dropped", q.id, q.kind))
    S.open, q = nil, nil
  end
  if q == nil then
    local asked = point[1]()
    if asked == nil or not (asks_for(asked.player) or (asked.facts and asked.facts.human_caller)) then return end
    S.n = S.n + 1
    q = {id = "q" .. S.n, pc = pc, kind = asked.kind, player = asked.player, cpu = asked.cpu,
         min = asked.min, max = asked.max, facts = asked.facts, sent = emu.frame()}
    if asked.choices then set_choices(q, asked.choices) end
    S.open = q
    send(question_message(q))
    log.info(string.format("ai_decide: %s %s for %s", q.id, q.kind, player_name(q.player)))
    if not config.decide_wait then
      send({type = "answered", id = q.id, value = q.cpu, by = "cpu"})
      S.open = nil
      return
    end
  end
  if q.answer ~= nil then
    local value = value_of(q, q.answer)
    if point[2] then set_register(point[2], value) end
    send({type = "answered", id = q.id, choice = q.answer, value = value, cpu = q.cpu,
          by = q.facts and q.facts.human_caller and "human" or "ai"})
    log.info(string.format("ai_decide: %s answered %d: value %s", q.id, q.answer, tostring(value)))
    S.open = nil
    return
  end
  -- (no answer yet: sleep a frame, then come back here)
  gpr.ra = pc
  emu.jump(HU_PRC_VSLEEP)
end

-- A message to a junction's arrow window (see above)
function M.on_arrow_message()
  if not in_place(BOARD) then return end
  local back = (gpr.ra & 0xFFFFFFFF) == ARROWS_MESSAGE -- (back from the package's one-frame sleep)
  local j = S.junction
  if back and j == nil then return end
  if not back then
    local work, message = gpr.a0 & 0xFFFFFFFF, gpr.a1 & 0xFFFFFFFF
    if message >= 0x80000000 then message = message - 0x100000000 end
    if mem.s16(work) & 1 == 0 or message == -1 then return end -- (a human's arrows; the CPU's "nothing")
    if j ~= nil and j.work == work and j.answer ~= nil then -- (the rest of the CPU's messages)
      if message == -2 then
        gpr.a1 = j.answer
      elseif message == -4 then
        mem.set_u16(work + 0xC, j.answer)
        S.junction = nil
      end
      return
    end
    local asked = ask_junction(work)
    S.arrows = nil
    if asked == nil or not asks_for(asked.player) then return end
    S.n = S.n + 1
    local q = {id = "q" .. S.n, pc = ARROWS_MESSAGE, kind = asked.kind, player = asked.player, cpu = asked.cpu,
               facts = asked.facts, sent = emu.frame()}
    set_choices(q, asked.choices)
    j = {work = work, message = message, ra = gpr.ra & 0xFFFFFFFF, id = q.id} -- (the question itself: in S.open)
    S.junction, S.open = j, q
    send(question_message(q))
    log.info(string.format("ai_decide: %s %s for %s", q.id, q.kind, player_name(q.player)))
    if not config.decide_wait then
      send({type = "answered", id = q.id, by = "cpu"})
      S.junction, S.open = nil, nil
      return
    end
  end
  local q = S.open
  if q == nil or q.id ~= j.id then S.junction = nil; return end
  if q.answer ~= nil then
    -- (on with the call the package held: its arguments, the first message turned into the answer)
    j.answer = value_of(q, q.answer)
    S.cactus = q.extras[q.answer + 1].jumps
    gpr.ra, gpr.a0 = j.ra, j.work
    if j.message == -4 then
      mem.set_u16(j.work + 0xC, j.answer)
      gpr.a1 = -4
      S.junction = nil
    else
      gpr.a1 = j.answer
    end
    send({type = "answered", id = q.id, choice = q.answer, value = j.answer, by = "ai"})
    log.info(string.format("ai_decide: %s answered %d: space %s", q.id, q.answer,
                           tostring(q.extras[q.answer + 1] and q.extras[q.answer + 1].space)))
    S.open = nil
    return
  end
  gpr.ra = ARROWS_MESSAGE
  emu.jump(HU_PRC_VSLEEP)
end

-- The dice block waits while the item question is open
function M.on_dice_check()
  local q = S.open
  if q ~= nil and q.kind == "item_use" then gpr.v0 = 1 end
end

-- --- Asked ahead (minigames): the answer is used when the game gets there ---
-- Levels and item games hold the rules screen. Roulette holds the later tutorial
-- offer. Sweet Surprise asks directly at that offer once the payout is visible.

local LEVEL_NAMES = {[0] = "Easy", "Normal", "Hard", "Super Hard"}
-- (the roulette's bets: the value is the game's bet number, k for x2^(k+1))
local ROULETTE_BETS = {}
for k = 0, 5 do ROULETTE_BETS[k + 1] = {value = k, times = 2 << k} end

-- Only human participants prevent MP3 from starting automatically. If
-- everyone playing is a CPU, temporarily make one human until the rules
-- screen closes. Avoid port 0 for this temporary seat (ai_match).
local SKIP_EXPLANATIONS = 0x800CD06B
local function hold_rules_screen(q, playing)
  if not config.decide_wait then return end
  if S.held ~= nil then S.held.wait[q.id] = true; return end
  local h = {player = q.player, wait = {[q.id] = true}}
  S.held = h
  if mem.u8(SKIP_EXPLANATIONS) == 1 then
    h.skip = true
    mem.set_u8(SKIP_EXPLANATIONS, 0)
  end
  -- With a human at the controls, keep their seat intact. Block input
  -- until every reply arrives, then give Start back to the human.
  if playing then
    for i = 0, 3 do
      if playing[i] and game.players[i].flags & 1 == 0 then
        h.human = game.players[i].controller
        return
      end
    end
  end
  local p = game.players[q.player]
  h.flags, h.controller = p.flags, p.controller
  if p.controller == 0 then p.controller = 3 end
  p.flags = p.flags & ~1
  log.info(string.format("ai_decide: %s held as a person on the rules screen until %s is answered",
                         player_name(q.player), q.id))
end
-- (the held player's controller: START pressed every other two frames once every question is answered)
local START = 0x0010
function M.input(port, buttons)
  local h = S.held
  if h == nil or game.scene() ~= game.SCENE.MINIGAME_RULES then return nil end
  for _ in pairs(h.wait) do return 0 end
  if h.human ~= nil then
    if h.skip and port == h.human then return emu.frame() % 4 < 2 and START or 0 end
    return nil
  end
  if port ~= game.players[h.player].controller then
    if S.practice then return 0 end
    return nil
  end
  if S.practice and not S.practice.result then
    -- Rules overlay: R opens practice, A accepts the confirmation.
    local handler = mem.u32(0x8010DCA4)
    if handler == 0x8010C124 then return 0x1000 end
    if handler == 0x8010C5C4 and emu.frame() % 4 < 2 then return 0x0080 end
    return 0
  end
  return emu.frame() % 4 < 2 and START or 0
end
local function release_rules_screen(why)
  local h = S.held
  if h == nil then return end
  S.held = nil
  if h.skip then mem.set_u8(SKIP_EXPLANATIONS, 1) end
  if h.human ~= nil then return end
  local p = game.players[h.player]
  p.flags, p.controller = h.flags, h.controller
  log.info(string.format("ai_decide: %s a CPU again (%s)", player_name(h.player), why))
end

local function make_question(asked, use)
  S.n = S.n + 1
  local q = {id = "q" .. S.n, kind = asked.kind, player = asked.player, cpu = asked.cpu, facts = asked.facts,
             sent = emu.frame(), use = use}
  set_choices(q, asked.choices)
  return q
end

local function ask_ahead(asked, use)
  local q = make_question(asked, use)
  S.ahead[q.id] = q
  send(question_message(q))
  log.info(string.format("ai_decide: %s %s for %s (asked ahead)", q.id, q.kind, player_name(q.player)))
  return q
end

-- The Snowman's snowball (Chilly Waters). Its route is two stretches of path (D_8011E63C_ChillyWaters[k]: s16 spaces
-- in rolling order, ending with -1): it crosses the top path, rolling right (0: 134 ... 144) or left (2: 127 ... 17),
-- then rolls down the side path at that end (1: 31 ... 38; 3: 16 ... 8). MB1Ev_SnowmanStart stores
-- the chosen top path at sp+0x54. Ask once at the start, before either stretch.
-- Ask each player how many times to ride before jumping (riding the top stretch sets you down on the
-- side path's first space, where it reaches you again [seen: 143 -> 16 -> 45]). As the ball reaches each player,
-- MB1Ev_SnowmanRoll (its own process) asks the CPU decision tree whether they jump (0x801192B0: v0, not 0 = jump):
-- the answer's part for that pass goes there. Not in yet: the CPU's own, for the rest of the ride too (a later
-- answer is ignored), and the game never waits.
local SNOWBALL_ROLL = 0x801192B0
local SNOWBALL_START, SNOWBALL_PATHS = 0x8011A964, 0x8011E63C
local function snowball_stretch(k)
  local out, list = {}, mem.u32(SNOWBALL_PATHS + 4 * k)
  for j = 0, 200 do
    local space = mem.s16(list + 2 * j)
    if space == -1 then break end
    out[#out + 1] = space
  end
  return out
end
local function has(list, x)
  for _, v in ipairs(list) do if v == x then return true end end
  return false
end
function M.on_snowball_start()
  if not in_place(CHILLY, SNOWBALL_START) or not config.decide_wait then return end
  local path = mem.u32((gpr.sp & 0xFFFFFFFF) + 0x54)
  local top, side = snowball_stretch(path), snowball_stretch(path + 1)
  for id, a in pairs(S.ahead) do
    if a.use == "snowball" then S.ahead[id] = nil end
  end
  for i = 0, 3 do
    local p = game.players[i]
    local space = chain_space(p.chain, p.chainIndex)
    if p.flags & 1 ~= 0 and asks_for(i) and (has(top, space) or has(side, space)) then -- (a person jumps for themselves)
      -- (the value: how many times they ride before jumping. path: the snowball's path number, the top path's (0
      -- rolling right, 2 left); the side path's is the next)
      local on_top = has(top, space)
      local choices = on_top and {{value = 0}, {value = 1}, {value = 2}} or {{value = 0}, {value = 1}}
      ask_ahead({kind = "snowball", player = i, cpu = -1, choices = choices,
                 facts = {space = space, path = path, top = top, side = side, on = on_top and "top" or "side"}},
                "snowball")
    end
  end
end
-- (each pass: jump once the player has ridden as many times as they chose; no answer yet: the CPU's own)
function M.on_snowball()
  if not in_place(CHILLY, SNOWBALL_ROLL) then return end
  local player = mem.s16(gpr.s2 + 2)
  for _, a in pairs(S.ahead) do
    if a.use == "snowball" and a.player == player then
      if a.answer == nil then
        S.ahead[a.id] = nil
        send({type = "answered", id = a.id, by = "cpu", late = true})
        log.info(string.format("ai_decide: %s wasn't answered in time: the CPU's choice", a.id))
        return
      end
      a.passes = (a.passes or 0) + 1
      local jump = a.passes > a.values[a.answer + 1]
      gpr.v0 = jump and 1 or 0
      log.info(string.format("ai_decide: %s, pass %d: %s", a.id, a.passes, jump and "jump" or "ride"))
      return
    end
  end
end

-- The answered question asked ahead for this use (and player), taken out; an unanswered one is dropped (too late)
local function take_ahead(use, player)
  for id, q in pairs(S.ahead) do
    if q.use == use and (player == nil or q.player == player) then
      S.ahead[id] = nil
      if q.answer == nil then
        send({type = "answered", id = id, by = "cpu", late = true})
        log.info(string.format("ai_decide: %s wasn't answered in time: the CPU's choice", id))
        return nil
      end
      send({type = "answered", id = id, choice = q.answer, value = q.values[q.answer + 1], by = "ai"})
      return q
    end
  end
end

-- US overlay entry and CPU input sites. Keep the game's timers running.
-- At the trees the shuffled fruit IDs at sp+60 are 0 coins and 1 dice.
-- At the gear change only the intended direction before the accuracy rolls.
local actions = {
  [0x80119324] = {74, 0x00021400, "cactus"},
  [0x801183D4] = {75, 0x27BDFF28, "woody", "start"},
  [0x801191B8] = {75, 0x27BDFF28, "warukio", "start"},
  [0x80118B18] = {75, 0x127E001E, "woody"},
  [0x80119904] = {75, 0x127E001E, "warukio"},
  [0x80119F7C] = {76, 0x27BDFF90, "mine_cart", "start"},
  [0x8011A288] = {76, 0x00021400, "mine_cart"},
  [0x801091EC] = {77, 0x27BDFF50, "gear", "start"},
  [0x8010947C] = {77, 0x3C028012, "gear"},
}
function M.on_action(pc)
  local a = actions[pc]
  if not config.decide_wait or game.scene() ~= a[1] or mem.u32(pc) ~= a[2] then return end
  local i, kind = current_player(), a[3]
  if i < 0 or i > 3 or game.players[i].flags & 1 == 0 or not asks_for(i) then return end
  if kind == "cactus" then
    if S.cactus ~= nil then
      mem.set_u32((gpr.sp & 0xFFFFFFFF) + 0x34, S.cactus >= 1 and 0 or 1)
      gpr.v0 = S.cactus == 2 and 0 or 1
      S.cactus = nil
    end
    return
  end
  if a[4] then
    take_ahead(kind, i)
    local choices = {{value = 0}, {value = 1}}
    if kind == "gear" then choices = {{value = 0}, {value = 1}, {value = 2}, {value = 3}} end
    ask_ahead({kind = kind, player = i, cpu = -1, choices = choices,
      facts = {steps_left = mem.s32(MB_WALK_NUM)}}, kind)
    return
  end
  if kind == "woody" or kind == "warukio" then
    -- Fruit falls until Y < 20. Keep the CPU's first selection as fallback
    -- while the player still has time to answer with left/right.
    for _, pending in pairs(S.ahead) do
      if pending.use == kind and pending.player == i and pending.answer == nil then
        if gpr.s3 ~= gpr.fp and not pending.fallback then pending.fallback = gpr.s3 end
        local fruit = mem.u32((gpr.sp & 0xFFFFFFFF) + 0x48)
        if mem.f32(fruit + 0x10) > 22 then gpr.s3 = gpr.fp; return end
        gpr.s3 = pending.fallback or gpr.s3
      end
    end
  end
  local q = take_ahead(kind, i)
  if not q then return end
  local value = q.values[q.answer + 1]
  if kind == "gear" then gpr.s4 = value
  elseif kind == "mine_cart" then
    -- A zero tree result boards the cart. Leave that roll alone for a jump.
    if value == 1 then gpr.v0 = 1 end
  else
    gpr.s3 = mem.u8((gpr.sp & 0xFFFFFFFF) + 0x60) == value and 0 or 1
  end
end

-- The Blowfish (Deep Bloober Sea's ? spaces 80-85): its arrow is picked (MBRand(7) at 0x80119EC8: 0 -> space 4,
-- 1-3 -> 68, 4-6 -> the Start, 103) and spun to a stop before anyone mashes; everyone on 80-85 then mashes A for 4
-- seconds, and who has 25 presses at the end stays, the rest are sucked in and spat out at the arrow's space. A
-- timed decision, like the snowball: each CPU on 80-85 is asked as the arrow is picked, and an answer in by the end
-- of the mashing sets their presses (25: stay; 0: ride to the arrow). If not, the CPU's own mashing (a press a frame
-- with chance 1/5: it stays 45% of the time; always with the Star on 86)
local BLOWFISH_SPACES = {[80] = true, [81] = true, [82] = true, [83] = true, [84] = true, [85] = true}
local BLOWFISH_ARROW = {[0] = 4, 68, 68, 68, 103, 103, 103}
local BLOWFISH_PICKED, BLOWFISH_CHECK = 0x80119ED0, 0x8011A7F8
function M.on_blowfish_arrow()
  if not config.decide_wait or not in_place(DBS, BLOWFISH_PICKED) then return end
  for id, a in pairs(S.ahead) do
    if a.use == "blowfish" then S.ahead[id] = nil end
  end
  local arrow = BLOWFISH_ARROW[gpr.v0 & 0xFF]
  if arrow == nil then return end
  for i = 0, 3 do
    local p = game.players[i]
    if p.flags & 1 ~= 0 and asks_for(i) and BLOWFISH_SPACES[chain_space(p.chain, p.chainIndex)] then
      -- (the value: the presses set, 25 to stay, 0 to go)
      ask_ahead({kind = "blowfish", player = i, cpu = -1, facts = {arrow_space = arrow},
                 choices = {{value = 25, stay = true}, {value = 0, stay = false}}}, "blowfish")
    end
  end
end
function M.on_blowfish_check()
  if not in_place(DBS, BLOWFISH_CHECK) then return end
  local q = take_ahead("blowfish", gpr.s2 & 0xFF)
  if q == nil then return end
  mem.set_u32((gpr.s0 & 0xFFFFFFFF) + 192, q.values[q.answer + 1])
  log.info(string.format("ai_decide: %s applied: %d presses", q.id, q.values[q.answer + 1]))
end

-- Difficulty: asked on each minigame's rules screen, for each CPU above Easy; a lower level is set at once and kept
-- until the board again
-- Who plays the minigame numbered n: everyone, the player whose turn it is (item games; duels: and the opponent), or no
-- one (Game Guy's games and Chance Time: luck, no level)
local function players_in(n)
  local T, type = game.MINIGAME_TYPE, game.minigame_type(n)
  if type == T.GAMBLE or type == T.SPECIAL or type == nil then return {} end
  if type == T.ITEM then return {[current_player()] = true} end
  if type == T.DUEL then
    local playing = {[current_player()] = true}
    if S.duel_with then playing[S.duel_with] = true end
    return playing
  end
  return {[0] = true, true, true, true}
end

-- The duel's opponent, once settled (picked, random, or the only one): MBKettouExec's s4
local DUEL_OPPONENT = 0x800FB0E0
function M.on_duel_opponent()
  if game.is_board_scene(game.scene()) and gpr.s4 >= 0 and gpr.s4 <= 3 then
    S.duel_with = gpr.s4
    S.duel_coins = {[current_player()] = game.players[current_player()].coins, [gpr.s4] = game.players[gpr.s4].coins}
  end
end

-- The server describes each game's payout from its number. Only the mod
-- knows whether the optional multiplier is enabled for this round.
local TYPE_LABELS = {[0] = "1 vs 3", "2 vs 2", "4-player", "Battle", "Duel", "Item", "Game Guy", "special"}

-- A battle's shares of the pot by place, in percent (marioparty3's Battle Coin Distribution, or the game's own)
local function battle_shares()
  local c = config_of("marioparty3") or {}
  local shares = {70, 30, 0, 0}
  if c.battle_coin_distribution == true then
    for k, key in ipairs({"1st", "2nd", "3rd", "4th"}) do
      local v = c["battle_coins_" .. key]
      if type(v) == "number" then shares[k] = v <= 1 and math.floor(v * 100 + 0.5) or v end
    end
  end
  return shares
end

local function minigame_facts(n)
  local T, type = game.MINIGAME_TYPE, game.minigame_type(n)
  -- Pending questions survive rollback. Keep plain data here: json.object
  -- adds a metatable, and the encoder already recognizes these named fields.
  local f = {number = n, name = (game.MINIGAMES[n] or {})[2] or ("minigame " .. n),
             type = TYPE_LABELS[type] or "?"}
  -- Random Bonus Stars draws only from named categories. With fewer
  -- than three, the mod leaves the game's normal categories in place.
  local mods = config_of("marioparty3") or {}
  f.bonus_pool = false
  if mods.random_bonus == true then
    local pool = {}
    for i = 0, 11 do
      local key = game.BONUS_KEYS[i]:lower()
      local name = mods["bonus_" .. key]
      if name and name ~= "" then pool[#pool + 1] = key end
    end
    if #pool >= 3 then f.bonus_pool = pool end
  end
  if type == T.ONE_V_THREE or type == T.TWO_V_TWO then
    -- (the teams by space color, blue 1 or red 2; a player on a green space (or none) joins a side so that the
    -- sides fit the minigame's type: 1 and 3, or 2 and 2. More than one way: the game hasn't said, so not told)
    -- (S.panels: the panels' colors as the game read them to decide the teams, greens flipped by then; else the
    -- spaces')
    local fixed, open = {}, {}
    for i = 0, 3 do
      local c = S.panels and S.panels[i] or game.players[i].color
      if c == 1 or c == 2 then fixed[i] = c else open[#open + 1] = i end
    end
    local fits = {}
    for mask = 0, (1 << #open) - 1 do
      local side = {}
      for i, c in pairs(fixed) do side[i] = c end
      for k, i in ipairs(open) do side[i] = (mask >> (k - 1)) & 1 == 1 and 2 or 1 end
      local blue = 0
      for i = 0, 3 do if side[i] == 1 then blue = blue + 1 end end
      if (type == T.TWO_V_TWO and blue == 2) or (type == T.ONE_V_THREE and (blue == 1 or blue == 3)) then
        fits[#fits + 1] = side
      end
    end
    local by = {}
    for i = 0, 3 do
      local c = #fits == 1 and fits[1][i] or 0
      by[c] = by[c] or {}
      table.insert(by[c], i)
    end
    local teams = {}
    if #fits == 1 then for _, list in pairs(by) do teams[#teams + 1] = list end end
    table.sort(teams, function(a, b) return #a < #b or (#a == #b and a[1] < b[1]) end)
    -- (teams: the players on each side, the smaller first; none: not settled yet, as when a player on a green space
    -- could still join either side)
    if #fits == 1 then
      f.teams = {}
      for k, list in ipairs(teams) do
        local team = {}
        for _, i in ipairs(list) do team[#team + 1] = i + 1 end
        f.teams[k] = team
      end
    end
  end
  local turn = game.data.currentTurn
  if type == T.ONE_V_THREE or type == T.TWO_V_TWO or type == T.FOUR_PLAYER then
    -- MP3 advances the counter before the end-of-round rules screen.
    turn = turn - 1
    f.double = mods.double_coin_minigames == true and turn % 5 == 0
  elseif type == T.BATTLE then
    f.initiator = current_player() + 1
    f.pot = game.data.battleCoinTotal
    f.shares = battle_shares()
  elseif type == T.DUEL then
    local cur, opp = current_player(), S.duel_with
    if opp ~= nil then
      f.duel = {cur + 1, opp + 1}
      local paid = S.duel_coins and S.duel_coins[cur] and S.duel_coins[cur] - game.players[cur].coins
      if paid and paid > 0 then f.wager = paid end
    end
  end
  return {turn = turn, minigame = f}
end

local function restore_levels()
  for i, level in pairs(S.levels) do game.players[i].cpuDifficulty = level end
  S.levels = {}
end

local function ask_levels()
  if not config.decide_levels then return end
  local n = mem.s8(MINIGAME_INDEX) + MINIGAME_INDEX_BASE
  local playing = players_in(n)
  for i = 0, 3 do
    local p = game.players[i]
    if playing[i] and p.flags & 1 ~= 0 and asks_for(i) and p.cpuDifficulty > 0 then
      local choices = {}
      for level = p.cpuDifficulty, 0, -1 do
        choices[#choices + 1] = {value = level, level = LEVEL_NAMES[level], yours = level == p.cpuDifficulty}
      end
      local q = ask_ahead({kind = "minigame_level", player = i, cpu = p.cpuDifficulty, choices = choices,
                           facts = minigame_facts(n)}, "level")
      hold_rules_screen(q, playing)
    end
  end
end

function M.answered_ahead(q)
  if q.use == "snowball" then -- (kept until the snowball has rolled past: it may reach a player twice)
    send({type = "answered", id = q.id, choice = q.answer, value = q.values[q.answer + 1], by = "ai"})
    log.info(string.format("ai_decide: %s answered: %d rides", q.id, q.values[q.answer + 1]))
    return
  end
  if S.held ~= nil and S.held.wait[q.id] then
    S.held.wait[q.id] = nil
    log.info(string.format("ai_decide: %s answered on the rules screen (%s)", q.id, player_name(q.player)))
  end
  if S.held and q.use == "item_game" and q.extras[q.answer + 1].practice then
    S.practice = {player=q.player}
  end
  if q.use == "level" and game.scene() == game.SCENE.MINIGAME_RULES then
    S.ahead[q.id] = nil
    local level, p = q.values[q.answer + 1], game.players[q.player]
    if level < p.cpuDifficulty then
      S.levels[q.player] = S.levels[q.player] or p.cpuDifficulty
      p.cpuDifficulty = level
      log.info(string.format("ai_decide: %s plays this minigame at %s", player_name(q.player), LEVEL_NAMES[level]))
    end
    send({type = "answered", id = q.id, choice = q.answer, value = level, by = "ai"})
  end
end

-- The shared board's team decision (func_800F52C4: counts the panels' blue and red, every green flipped by then; any
-- left: no teams yet): the colors it read, kept for the level question on the rules screen, where the panels are
-- cleared
local DETERMINE_TEAMS = 0x800F52C4
function M.on_determine_teams()
  if not in_place(BOARD) then return end
  local c = {}
  for i = 0, 3 do c[i] = game.panels[i].color end
  for i = 0, 3 do if c[i] ~= 1 and c[i] ~= 2 then return end end
  S.panels = c
end

function M.scene_changed(from, to)
  M.close_foe_window()
  if from == game.SCENE.MINIGAME_RULES then
    release_rules_screen("rules screen left")
    -- A level can only be applied on the rules screen. Retire any
    -- unresolved requests now, even if a reply raced the scene change.
    for id, a in pairs(S.ahead) do
      if a.use == "level" then
        S.ahead[id] = nil
        send({type = "answered", id = id, by = "cpu", late = true})
      end
    end
  end
  if to == game.SCENE.MINIGAME_RULES then
    log.info(string.format("ai_decide: rules screen, minigame index %d", mem.s8(MINIGAME_INDEX)))
    if S.practice then
      restore_levels()
      S.practice.result = ITEM_NAMES[S.practice.prize] or "no item"
      take_ahead("item_game", S.practice.player)
    end
    ask_levels()
  elseif game.is_board_scene(to) then
    restore_levels()
    S.practice = nil
    -- (an answer kept for reuse, like a snowball's for each time the ball reaches the player, was used: not late)
    for id, a in pairs(S.ahead) do
      if a.answer == nil then send({type = "answered", id = id, by = "cpu", late = true}) end
    end
    S.ahead, S.duel_with, S.duel_coins, S.wheel, S.panels = {}, nil, nil, nil, nil
  end
end

local ITEM_GAMES = {WINNERS_WHEEL = true, BOBBING_BOW_LOONS = true, HEY_BATTER_BATTER = true, DORRIE_DIP = true, SWINGING_WITH_SHARKS = true,
                    SWING_N_SWIPE = true}

-- The rules screen is ready (an item minigame's five items are set): the questions for an item minigame (which item
-- its player goes for) and Game Guy's (the bet)
function M.on_item_game_items()
  if game.scene() ~= game.SCENE.MINIGAME_RULES then return end
  S.magic_wins = 0
  local key = game.MINIGAME_KEYS[mem.s8(MINIGAME_INDEX) + MINIGAME_INDEX_BASE]
  local player = current_player()
  -- (a person picks for themselves; a CPU held as a person for its level question is still a CPU)
  local flags = (S.held and S.held.player == player) and S.held.flags or game.players[player].flags
  if flags & 1 == 0 then
    if ITEM_GAMES[key] then
      local choices={}
      for k=0,4 do choices[k+1]={value=k,item=ITEM_NAMES[game.data.itemMinigameItems[k]]} end
      observe(player,"item_game",choices,nil,key)
    end
    return
  end
  if not asks_for(player) then return end
  -- Roulette asks here. Sweet Surprise waits for the payout in on_choice_window.
  if key == "GAME_GUYS_ROULETTE" then
    ask_ahead({kind = "roulette_bet", player = player, cpu = -1, choices = ROULETTE_BETS}, "roulette")
  end
  -- Magic Boxes and Lucky 7 use their own dialogs inside the game.
  local offer = config.decide_wait and not S.practice
  if not ITEM_GAMES[key] then return end
  local choices = {}
  for k = 0, 4 do
    local item = game.data.itemMinigameItems[k]
    choices[#choices + 1] = {value = k, item = ITEM_NAMES[item] or ("item " .. item)}
  end
  if offer then
    for k = 0, 4 do
      choices[#choices + 1] = {value=k, item=choices[k+1].item, practice=true}
    end
  end
  local q = ask_ahead({kind = "item_game", player = current_player(), cpu = -1, choices = choices,
                       facts = {minigame = key}}, "item_game")
  hold_rules_screen(q)
end

local WHEEL_COUNTDOWN = 0x8010A490 -- (Winner's Wheel: the CPU's frames until it presses stop; see below)

-- The slot (of 6) holding the item at position k, in a game with a dud slot
local function slot_of(k, slots, dud)
  local item = game.data.itemMinigameItems[k]
  for j = 0, 5 do
    if j ~= dud and mem.s32(slots + 4 * j) == item then return j end
  end
  return k + (k >= dud and 1 or 0)
end

local function dud_slot(slots)
  for j = 0, 5 do if mem.s32(slots + 4 * j) == 17 then return j end end
  return 5
end

-- pc = {scene, use, apply(answer value)}: where each game makes the CPU's choice (survey-games.md)
AHEAD_POINTS = {
  -- (Winner's Wheel: the press is planned once the wheel turns, below; here, the slot and the CPU's timing error)
  [0x801075A0] = {"WINNERS_WHEEL", "item_game", function(k)
    local slot = slot_of(k, 0x8010A468, dud_slot(0x8010A468))
    local error = mem.s32(WHEEL_COUNTDOWN) - mem.s32(gpr.sp + 88 + 4 * gpr.s1) -- (its countdown - the slot's frames)
    S.wheel = {slot = slot, error = error}
  end},
  -- (Hey, Batter, Batter!'s pitches 20..24 are the items backwards: checked in the test RMG)
  [0x80105F04] = {"HEY_BATTER_BATTER", "item_game", function(k) mem.set_u16(0x80109ED6, 24 - k) end},
  -- Reverse display order. MP3 still times the shot, including jitter and obstructions.
  [0x801077F8] = {"BOBBING_BOW_LOONS", "item_game", function(k) gpr.v1 = 4 - k end},
  [0x80109A4C] = {"DORRIE_DIP", "item_game", function(k) gpr.s0 = slot_of(k, 0x8010A208, mem.s32(0x8010A200)) end},
  [0x80105E74] = {"SWINGING_WITH_SHARKS", "item_game", function(k) gpr.v0 = 52 * k end},
  -- (Swing 'n' Swipe's store is at the same address as Swinging with Sharks' rand8 return: the scene tells them apart)
  [0x801060AC] = {"GAME_GUYS_ROULETTE", "roulette", function(bet) mem.set_u16(0x8010AB52, bet) end},
}
local SWING_N_SWIPE = function(k) mem.set_u16(0x8010C160, k) end

-- Winner's Wheel. The wheel turns 20 degrees a frame (+4 of 0x8010A4C0's work), the ring of items the other way
-- (+16 of 0x8010A49C's, about 2.4 a frame), and the CPU presses stop when its countdown (0x8010A490) runs out. Then the
-- wheel coasts 0, 40 or 80 degrees (the game's draw: 3, 14 and 3 in 20) and the ring stops on its next 20-degree
-- notch at least 20 on; the slot is trunc((wheel + 370 - ring) / 60) % 6. So the press is planned from the angles, for
-- the AI's slot with the usual 40-degree coast, landing mid-slot; the CPU's timing error (its countdown minus its
-- table's frames for its slot) is added, and the coast stays the game's. (The frames table the CPU uses doesn't
-- account for the ring: it aims nowhere in particular.)
local function wheel_angles()
  return mem.f32(mem.u32(mem.u32(0x8010A4C0) + 92) + 4), mem.f32(mem.u32(mem.u32(0x8010A49C) + 92) + 16)
end
local function wheel_slot_after(w, r, v, k, coast)
  local wf = w - 20 * k - coast
  local rf = 20 * math.ceil((r + v * k + 20) / 20) + 0.2
  local rel = (wf + 370 - rf) % 360
  return math.floor(rel / 60) % 6, rel % 60
end
function M.on_wheel_countdown()
  local plan = S.wheel
  if plan == nil or plan.done or game.scene() ~= game.SCENE.WINNERS_WHEEL then return end
  local w, r = wheel_angles()
  if plan.ring == nil then
    plan.ring = r
    return
  end
  local v = (r - plan.ring) % 360
  for k = math.max(0, -plan.error), 120 do
    local slot, within = wheel_slot_after(w, r, v, k, 40)
    if slot == plan.slot and within > 20 and within < 40 then
      mem.set_u32(WHEEL_COUNTDOWN, k + 1 + plan.error) -- (pressed k frames on, then the error)
      plan.done = true
      log.info(string.format("ai_decide: Winner's Wheel: slot %d, press in %d frames (error %d)", plan.slot, k,
                             plan.error))
      return
    end
  end
  plan.done = true
  log.warn("ai_decide: Winner's Wheel: no press found for slot " .. plan.slot)
end

local function ahead_handler(scene, pc, point)
  if pc == 0x80105E74 and scene == game.SCENE.SWING_N_SWIPE then return SWING_N_SWIPE end
  if scene == game.SCENE[point[1]] then return point[3] end
end

function M.on_ahead_point(pc)
  local point = AHEAD_POINTS[pc]
  local apply = ahead_handler(game.scene(), pc, point)
  if not apply then return end
  local bet = GAME_GUY_BETS[point[2]]
  if bet then
    -- (not answered yet: the CPU's pick is made, and its cursor waits for the answer: see GAME_GUY_BETS)
    for _, a in pairs(S.ahead) do
      if a.use == point[2] and a.answer == nil then
        a.picked = apply
        return
      end
    end
  end
  local q = take_ahead(point[2])
  if q == nil then return end
  apply(q.values[q.answer + 1])
  log.info(string.format("ai_decide: %s used: value %s", q.id, tostring(q.values[q.answer + 1])))
end

-- Roulette fallback if the tutorial is absent: the game counts down while its player picks (a person has 10 seconds).
-- The CPU picks at once, then moves its cursor to its pick and presses A; while the bet's question is unanswered its
-- cursor is kept where it is (its step counter held back) as the countdown runs. The answer, when it comes, is the
-- pick; with too little time left for the cursor to get anywhere, the CPU's own pick goes ahead, and a later answer
-- is ignored. {the countdown (seconds left), the seconds the cursor needs at most, keeping the cursor where it is}
GAME_GUY_BETS = {
  roulette = {function() return mem.u8(0x8010A657) end, 3, function() mem.set_u8(0x8010A655, 0) end},
}

-- (each frame: a picked bet's cursor kept waiting for its answer)
local function wait_for_bets()
  for id, a in pairs(S.ahead) do
    local bet = GAME_GUY_BETS[a.use]
    if bet and a.picked then
      if a.answer ~= nil then
        S.ahead[id] = nil
        a.picked(a.values[a.answer + 1])
        send({type = "answered", id = id, choice = a.answer, value = a.values[a.answer + 1], by = "ai"})
        log.info(string.format("ai_decide: %s used: value %s", id, tostring(a.values[a.answer + 1])))
      elseif bet[1]() <= bet[2] then
        S.ahead[id] = nil
        send({type = "answered", id = id, by = "cpu", late = true})
        log.info(string.format("ai_decide: %s wasn't answered in time: the CPU's choice", id))
      else
        bet[3]()
      end
    end
  end
end

-- S.open also holds local tutorials. Keep them off the wire during retries,
-- reconnects and save-state loads, and ignore stale replies addressed to them.
local function server_question()
  local q = S.open
  if q and not q.auto then return q end
end

function M.message(text)
  local ok, m = pcall(json.decode, text)
  if not ok or type(m) ~= "table" then return end
  if m.type=="foe-notice" then
    if math.type(m.asker)=="integer" and math.type(m.foe)=="integer" and m.asker>=1 and m.asker<=4 and m.foe>=1 and m.foe<=4 then
      local notice=player_name(m.foe-1)..", "..player_name(m.asker-1).." needs your choice on mp.bingo"
      if log.osd then log.osd(notice) else log.info(notice) end
    end
    return
  end
  local q = server_question()
  if m.type == "bowser-notice" and q and m.id == q.id and q.facts and q.facts.human_caller then
    local notice = player_name(q.player) .. ": Guess " .. table.concat(m.squares, "/") .. " on mp.bingo to continue"
    if log.osd then log.osd(notice) else log.info(notice) end
    return
  end
  if m.type == "hello" then
    S.human_bowser = m.human_bowser == true
    -- (the package's own hello first: the bingo room's address, for the match server to know whose game this is)
    local c = config_of("marioparty3") or {}
    local h = {type = "hello", package = "ai_decide"}
    if c.connect_to_bingo == true and (c.bingo_url or "") ~= "" then h.bingo = c.bingo_url end
    -- (the AI players' API keys: the match server keeps them in memory, never in its files)
    -- (no next() in the Game Mods sandbox: count them)
    local keys, any = {}, false
    for _, name in ipairs({"mario","luigi","peach","yoshi","wario","dk","waluigi","daisy"}) do
      local id = profile(name)
      if id then
        local service = config[id .. "_provider"]:lower()
        if service ~= "chatgpt" then
          local key = tostring(config[service .. "_key"] or ""):match("^%s*(.-)%s*$")
          if key ~= "" then keys[service] = key; any = true end
        end
      end
    end
    if any then h.keys = json.object(keys) end
    send(h)
    if S.foe_window then send(question_message(S.foe_window)) end
    -- (a new connection: the server may know nothing of the board, so what was sent is forgotten and it goes again,
    -- now if the game is on the board, else once it's back there)
    S.board = nil
    report_board(true)
    if q ~= nil then send(question_message(q)) end
    for _, a in pairs(S.ahead) do
      if a.answer == nil then send(question_message(a)) end
    end
    return
  end
  if m.type == "answer" and S.ahead[m.id] then q = S.ahead[m.id] end
  if m.type == "answer" and q ~= nil and m.id == q.id then
    local c = math.tointeger(m.choice)
    local lo, hi = 0, q.values and #q.values - 1 or nil
    if not q.values then lo, hi = q.min, q.max end
    if c ~= nil and c >= lo and c <= hi then
      q.answer = c
      if q.use and S.ahead[q.id] then M.answered_ahead(q) end
    else
      send({type = "error", id = q.id, error = string.format("choice out of range: %d..%d", lo, hi)})
    end
  end
end


-- A save state was loaded: question ids start again from the state's, so the decider forgets the ones it has (what's
-- open in the state is resent)
function M.on_state_loaded()
  M.overlay_changed(game.scene())
  send({type = "loaded"})
  if S.foe_window then send(question_message(S.foe_window)) end
  S.board, S.board_pending = nil, nil
  local q = server_question()
  if q then q.sent = emu.frame() - RESEND end
  for _, a in pairs(S.ahead) do a.sent = emu.frame() - RESEND end
end

function M.frame()
  -- (the game's id came, or changed (another game's state loaded): its decisions hear the board; the questions open
  -- are sent again below, with the id, as always)
  if emu.frame() % 30 == 0 and game_id() ~= S.game then
    S.game = game_id()
    if S.game ~= nil then S.board = nil; report_board(true) end
  end
  local q = server_question()
  if q ~= nil and q.answer == nil and emu.frame() - q.sent >= RESEND then
    q.sent = emu.frame()
    send(question_message(q))
  end
  if not empty(S.ahead) then
    for _, a in pairs(S.ahead) do
      if a.answer == nil and emu.frame() - a.sent >= RESEND then
        a.sent = emu.frame()
        send(question_message(a))
      end
    end
    wait_for_bets()
  end
  report_board(false)
  local scene = game.scene()
  if S.practice and not S.practice.result and game.minigame_type(scene) == game.MINIGAME_TYPE.ITEM then
    -- Same final pre-return field used by the event logger (gc2).
    S.practice.prize = game.players[S.practice.player].gameCoinsMain
  end
  if scene ~= S.scene then
    M.scene_changed(S.scene, scene)
    S.scene = scene
  end
end

-- Only register instructions belonging to the overlay currently in memory. The scene
-- store precedes its entry point, which can run before the next frame callback.
function M.overlay_changed(scene)
  if S.overlay_scene == scene then return end
  S.overlay_scene = scene
  local hooks = S.overlay_hooks
  for i = #hooks, 1, -1 do
    remove_hook(hooks[i])
    hooks[i] = nil
  end
  local function hook(pc, handler, ...)
    hooks[#hooks + 1] = on_exec(pc, handler, ...)
  end
  local sc = game.SCENE
  S.wheel_options = nil
  if scene == sc.BOWSER_EVENT then
    S.wheel_options = {}
    hook(0x80108F40, M.on_point, 0x80108F40)
    hook(0x80108F48, M.on_point, 0x80108F48)
  elseif scene == sc.CHILLY_WATERS_BOARD then
    hook(SNOWBALL_START, M.on_snowball_start)
    hook(SNOWBALL_ROLL, M.on_snowball)
  elseif scene == sc.DEEP_BLOOBER_SEA_BOARD then
    hook(BLOWFISH_PICKED, M.on_blowfish_arrow)
    hook(BLOWFISH_CHECK, M.on_blowfish_check)
    hook(SUSHI_WANDER, M.on_sushi_wander)
    for pc, point in pairs(POINTS) do
      if point[3] == DBS then hook(pc, M.on_point, pc) end
    end
  elseif scene == sc.MINIGAME_RULES then
    hook(RULES_ITEMS_SET, M.on_item_game_items)
  elseif scene == sc.WINNERS_WHEEL then
    hook(0x80106114, M.on_wheel_countdown)
  end
  for pc, action in pairs(actions) do
    if action[1] == scene then hook(pc, M.on_action, pc) end
  end
  for pc, point in pairs(AHEAD_POINTS) do
    if ahead_handler(scene, pc, point) then
      hook(pc, M.on_ahead_point, pc)
    end
  end
end

function M.setup()
  on_write(game.data, "currentScene", M.overlay_changed)
  on_exec(0x800FD570, M.on_walk_commit)
  on_exec(ARROWS_CREATE, M.on_arrows)
  on_exec(ARROWS_MESSAGE, M.on_arrow_message)
  on_exec(DICE_FLAG_CHECKED, M.on_dice_check)
  on_exec(CHOICE_GET, M.on_choice_window)
  on_exec(CHOICE_MOVE, M.on_choice_move)
  on_exec(WINDOW_MADE, M.on_window_made)
  on_exec(WINDOW_PORTRAIT_SET, M.on_window_portrait)
  on_exec(WINDOW_PORTRAIT_CHANGE, M.on_window_portrait_change)
  on_exec(DUEL_OPPONENT, M.on_duel_opponent)
  on_exec(DETERMINE_TEAMS, M.on_determine_teams) -- (the round's teams: the panels' colors, for the level question)
  -- Custom boards can hand the window raw text instead of a message ID.
  on_exec(0x8005B43C, M.on_board_text)
  on_exec(MESSAGE_LOAD, M.on_message_load)
  on_exec(WINDOW_ARG_SET, M.on_window_arg) -- (which player each name argument is)
  on_exec(MESSAGE_COPIED, M.on_message_copied)
  for pc, point in pairs(POINTS) do
    if point[3] == BOARD then on_exec(pc, M.on_point, pc) end
  end
  on_server_message("decide", M.message)
  on_frame(M.frame)
  on_input(M.input)
end

return M
