-- event_log: each frame, the watched fields are read and compared with last frame's; the changes go to the scorer as
-- one line, {"f": frame, "c": {field: value, ...}}. The first line after the game starts (or a save state loads) has
-- every field ({"f", "c", "full": true}), so the scorer always knows the whole state. Fields that only mean something
-- on a board (the space a player is on, the steps left...) are left out elsewhere: their key is absent, not null.
--
-- Field names (players are 1..4, as on screen):
--   scene, turn, turns, cur (the player whose turn it is), used (the current player has used an item this turn),
--   round_roulette (P4's end-of-round minigame list is on screen),
--   mg (the minigame's number), pot (a battle's coins), ig (an item minigame's five items), chance (Chance Time:
--   "player1,player2,prize"), bowser (Bowser's event), spinner (1..4, 0 outside the visit)
--   on a board: walk (steps left), rolls (dice blocks this turn), star (the Star's spawn index), bank (the Koopa Bank's coins, any board's)
--   steps (beside c when walking): ordered {p,to,walk,counted} commits before this frame's final positions
--   bd (GwSystem.boardData's 18 bytes, hex: each board's own state), board (the
--   board: 0 Chilly Waters .. 5 Waluigi's Island; a custom map, the one it replaces), dice (the dice hit this turn, "a,b,c": each block's value as it's hit; once they're added up, the
--   first is the total and the rest 0), dmode (the dice block made for it: 0 a normal block, 2 a Mushroom's two,
--   3 a Poison Mushroom's 1-2-3 block, 4 a Golden Mushroom's three, 5 blank)
--   pN.char (the character), pN.coins, pN.stars, pN.items ("a,b,c", -1 empty), pN.dir (direction flags), pN.mgc (minigame coins total),
--   pN.maxc (most coins held), pN.gc1/pN.gc2 (a minigame's coins / a battle's share and place), pN.color (the space's color they stopped on: 1 blue, 2 red, 4 green), pN.panel (their panel's: a green turned blue or red), and the space
--   counters pN.blue, red, happening, chance, bowser, battle, item, bank, gameguy, lucky; on a board pN.space
--
-- Each message the game shows is a line of its own: {"f", "m": id, "text"}.
--
-- Each call of the game's coin functions is a line of its own, sent as it's called: {"f", "coin": {"p": player
-- (1..4), "d": the change asked, "to": the total it ends at, "how": "gradual" (counted out a coin at a time) or
-- "instant", "at": the caller (hex)}}. So the scorer knows a total the moment it's awarded, not only once the count is
-- done. Changes the game makes by setting the coins itself (Chance Time, the minigame and battle results) aren't
-- calls: the scorer reads those from the coins field.
--
-- The board's spaces, once each time one loads: {"f", "spaces": "type,x,y,z;..." by space index, "board"}
--
-- A junction (any board's: the shared board's arrows): {"f", "junction": the player (1..4)} as its arrows show, and
-- {"f", "junction", "pick": the arrow taken (0 the first)} once one's taken
--
-- A map view opened (any board's: the shared board's two views): {"f", "map": "scroll" (R, or a menu's "View Map") or
-- "full" (Z), "p": whose turn it is (1..4: only they can open one)}
--
-- Game Guy's Magic Boxes, each round's pick (any board's: Game Guy's room): {"f", "boxes": "left" or "right"}, sent with
-- the first message after "All right, choose a chest." (11268). The player is the game's gambler.
--
-- Game Guy's Lucky 7 (any board's: Game Guy's room): where the player and Game Guy stand on its 7-step stair, as the
-- game starts and at each change: {"f", "lucky7": {"you": the player's step, "gg": Game Guy's}} (0: not on it yet;
-- the player's past 7: they went over).
-- The player is the game's gambler.
--
-- Chilly Waters' snowball, as it starts (paid for, or from a ? space): {"f", "snow": path, "spaces": "a,b,c,d"}, path 0
-- (it rolls east, then south: spaces 17..30, then 31..38) or 2 (west, then south: 30..17, then 16..8), and each player's
-- space as it starts. Each snow_contact action identifies the rider, the stretch
-- (0 east, 2 west, 1 or 3 south) and whether the player jumped (detail).
--
-- Four-player elimination games: {"f", "tracking": minigame} at overlay entry,
-- then {"f", "out": player (1..4), "mg": minigame} once per knockout.
-- Equal frames identify simultaneous eliminations. No tracking line means
-- the survivor list is unknown, even if there are no knockout lines.
--
-- 1v3 elimination games: each player of the 3 knocked out, as the game counts them: {"f", "out": player (1..4), "mg":
-- the minigame}. For the carry (the only one of the 3 left when they win): Hand, Line and Sinker, Crazy Cogs, Hide and
-- Sneak, Tidal Toss.
--
-- 1v3 games whose clutch is one player's move: {"f", "clutch": player (1..4), "mg"}. Coconut Conk: the player whose
-- coconut conked the solo (the conk that ends the game; the coconut is the one shaken from the tree under it, by the
-- last player who shook that tree). Boulder Ball: the first of the 3 up the hill (the game ends there).
--
-- Save states: the lines sent are counted in `state`, which a save state keeps, so the line after a load says where
-- its timeline picks up: {"f", "c", "full": true, "load": {"n": the count when the state was saved}} ("load": {} if
-- the state was saved without this package). The scorer replays only the timeline the game goes on with.
local game = require "marioparty3"
local mp = require "mp_lib"
local json = require "rmg.json"

local M = {}

local S = state {
  overlay_hooks = {}, overlay_scene = -1,
  game_id = "", -- The game's id, as the match server named it ("" until it has: a save state keeps it)
  last = {}, -- Field -> value, as last sent
  full = true, -- The next line has every field (the game started, or a save state loaded)
  positioning = -1, -- Player whose chain fields are temporarily borrowed by MBPlayerPosFixSet
  origin = -1, steps = {}, before_walk = 0,
  loading = -1, -- The message being loaded (its id)
  knocked_out = 0, -- Four-player slots already reported in this overlay
  lucky7 = "", -- Lucky 7's steps as last sent ("you,gg"; "" outside it)
  bites = {0,0}, -- Sweet Surprise. A bite removes one or two pieces.
  boxes_wait = false, -- Magic Boxes asked to choose a chest: its pick is sent at the next message...
  boxes_pick = -1, -- ... the cursor as last seen (0 left, 1 right; -1 not seen)
  shown_now = {}, -- The messages shown this frame ({id, text}), sent with its changes
  n = 0, -- Lines sent on this timeline
  load = false, -- A save state was loaded: the next line says so...
  load_n = -1, -- ... and the line count it was saved at (-1: it had no state of this package)
  junction = 0, -- Whose junction's arrows are open (1-4; 0 none)
  spaces_sent = "", -- The board whose spaces line was sent last (its index, space count and table's address)
  choice_hooks = {}, -- Dynamic menu hooks for the current board, saved with the overlay
  ask = nil, -- The menu being asked: who called its wrapper (the return address, hex)
  shaken = {}, -- Coconut Conk: each tree (1..6) shaken, {x: the player's x, p: their index} (this game's)
}

local MB_WALK_NUM = 0x800D41C0   -- mbWalkNum (s32): the steps left
local USED_ITEM = 0x800CD0A8     -- GwSystem.cur_player_used_item (u16, bit 0)
local MINIGAME_INDEX = 0x800CD068
-- MBMgCallListCreate sets the category and creates the roulette object.
-- MBMgCallClose clears the object, even when the next game repeats.
local ROULETTE_OBJECT, ROULETTE_TYPE = 0x80102C04, 0x80102C0D
local CURRENT_STAR_SPAWN, STAR_SPAWN_INDICES = 0x800CD05D, 0x800CD05E
local BANK = 0x800CD0B4          -- GwSystem.bank_coins: the Koopa Bank's coins (every board's)
local BOARD_DATA = 0x800CD096    -- GwSystem.boardData: 18 bytes each board keeps its own state in
local DICE = 0x800CDBD5           -- D_800CDBD0_main[0] +0x05: the value of each die hit this turn (u8 each: 3, a Golden
                                 -- Mushroom's most; +0x08 counts the dice hit). One record per player, DICE_SIZE apart
                                 -- (the decomp's UnkDiceRelated[5], indexed by the rolling player: only P1's is at +0)
local DICE_SIZE = 0x4C
local CHAIN_COUNT, CHAINS = 0x80105212, 0x80105218
local SNOWBALL_START = 0x8011A964  -- in MB1Ev_SnowmanStart, its path just picked (ai_decide asks its questions here)
local CHOICE_GET = 0x8005E1D8    -- HuWinChoiceGet(win, start, noCancel): a menu's answer (the index; -1: B)
-- The menu's window (TextWindow*s at WINDOWS, WINDOW_SIZE each): +0x30 its entries (s8), entry i's state at
-- +0xF4 + 16i (2: disabled, greyed out: a target menu's players it can't be used on)
local WINDOWS, WINDOW_SIZE = 0x800CC69C, 0x27C
-- The caller of a menu wrapper identifies the question (yes/no, item target, Plunder Chest...).
-- The shared board's two wrappers are in setup. Each party board loads its own at these addresses.
local CHOICE_WRAPPERS = {
  [game.SCENE.CHILLY_WATERS_BOARD]    = {0x8010A134, 0x80113364},
  [game.SCENE.DEEP_BLOOBER_SEA_BOARD] = {0x80109C98, 0x80112ECC},
  [game.SCENE.SPINY_DESERT_BOARD]     = {0x801098C8, 0x80109F44, 0x8011343C},
  [game.SCENE.WOODY_WOODS_BOARD]      = {0x80109690, 0x80109CD4, 0x80112F04},
  [game.SCENE.CREEPY_CAVERN_BOARD]    = {0x801096DC, 0x80112910},
  [game.SCENE.WALUIGIS_ISLAND_BOARD]  = {0x8010AE78, 0x8010B4C4, 0x801146F4},
}
local MESSAGE_LOAD = 0x800364DC  -- func_800364DC(id): a window's message
local MESSAGE_COPIED = 0x800365BC -- ... the message's copy, as shown: s2 (s1 bytes)
-- The coin functions (the shared board overlay's; see the marioparty3 decomp, 105D50.c and 106A50.c):
local COIN_ADD = 0x800F21C0      -- MBPlayerCoinAdd(player, change): at once; the total clamped to 0..999
local COIN_COUNT = 0x800F5BF4    -- MBCoinTakeCreateSound(player, change, sound): counted out a coin a time by an
                                 -- object calling MBPlayerCoinAdd(+-1); a loss stops at 0. If that player's count is
                                 -- already going, it adds the change at once and the count goes on. MBCoinTakeCreate
                                 -- (0x800F5D44) calls it, so this one hook has both
local COIN_COUNT_CODE = {0x800F59B4, 0x800F5D44} -- the count's tick and MBCoinTakeCreateSound: their MBPlayerCoinAdd
                                 -- calls are a count already logged, not new changes
local COIN_COUNTS = 0x801055E8   -- each player's count going (an object, 0 if none): trans.x (+0x18) the coins left
-- 1v3 elimination games: where the game counts a player of the 3 out (read from the ROM: these overlays aren't
-- decompiled; found in the test RMG). Each: the minigame's number, the hook, the word of an instruction near it (the
-- overlay is the one loaded), and where the player's GwPlayer index is (`who`, below)
local ELIMINATIONS = {
  [1] = {at = 0x801085C8, check = 0x801085D8, word = 0xA422C10C, who = 3}, -- Hand, Line and Sinker: the catch count
  [5] = {at = 0x801099B8, check = 0x801099C8, word = 0xA022B997, who = 1}, -- Crazy Cogs: the count of those out
  [6] = {at = 0x8010A138, check = 0x8010A14C, word = 0xA022E1AD, who = 2}, -- Hide and Sneak: the count of those found
  [10] = {at = 0x80109D24, check = 0x80109D24, word = 0xA2A2002A, who = 4}, -- Tidal Toss: the player's "out" flag
}
-- The player, by `who`: 1, [s0] is the object, its index at +0x4C; 2, s0 is the object; 3, s0 is the object, the
-- index the first byte of its work struct at +0x5C; 4, s3 is the work struct, the index at +0x59; 5, s0 is the object,
-- its work struct at +0x5C, the index at +0x59
local function player_of(who)
  local s0 = gpr.s0 & 0xFFFFFFFF
  if who == 1 then return mem.u32(mem.u32(s0) + 0x4C) end
  if who == 2 then return mem.u32(s0 + 0x4C) end
  if who == 3 then return mem.s8(mem.u32(s0 + 0x5C)) end
  if who == 4 then return mem.s8((gpr.s3 & 0xFFFFFFFF) + 0x59) end
  return mem.s8(mem.u32(s0 + 0x5C) + 0x59)
end
-- Boulder Ball: the store of the "up the hill" flag, s0 the player's object (who = 5)
local BOULDER_TOP, BOULDER_TOP_WORD = 0x80107280, 0xAC22975C
-- Coconut Conk: a tree shaken (its coconut's state set; a1 the tree, s0 the player's object: x at +0x18, the index at
-- +0x4C), and the conk (s0 the falling coconut's slot, whose first word is its object: x at +0x18)
local COCONUT_SHAKE, COCONUT_SHAKE_WORD = 0x801097AC, 0xA4620004
local COCONUT_CONK, COCONUT_CONK_WORD = 0x80107CBC, 0xA034B1CC
-- (other overlays load their code at these addresses too: the shared board's is there when MBCoinTakeCreate's call of
-- MBCoinTakeCreateSound is)
local SHARED_BOARD_CHECK, SHARED_BOARD_WORD = 0x800F5D4C, 0x0C03D6FD
-- The map views (the shared board's, so every board's, custom maps' too): MBMapScrollExec(pad), the map scrolled around
-- (R, or a menu's "View Map"), and MBMapFullExec(pad), the whole map (Z)
local MAP_SCROLL, MAP_FULL = 0x8010067C, 0x800D86F0
-- A junction's arrows (the shared board's, which every board's junction events call): func_800D76A0(player, spaces)
-- opens them, func_800D7518(win) returns the arrow picked (0 the first)
local JUNCTION_OPEN, JUNCTION_PICK = 0x800D76A0, 0x800D7518
-- (Lucky 7: its minigame number, and the steps the player and Game Guy stand on (u16 each: seen in ai_decide's
-- game_guy test, the player on 3 below Game Guy's 6 at "hit the Dice Block again?"))
local LUCKY_7, LUCKY_7_YOU, LUCKY_7_GG = 68, 0x8010D776, 0x8010D774
local MAGIC_BOXES, MAGIC_BOXES_ASK, MAGIC_BOXES_PICK = 69, 11268, 0x8010C209 -- (its minigame number, its "choose a chest"
-- message, and the chest the hand is on: 0 left, 1 right)

local COUNTERS = {blue = "blueSpaces", red = "redSpaces", happening = "happeningSpaces", chance = "chanceSpaces",
                  bowser = "bowserSpaces", battle = "battleSpaces", item = "itemSpaces", bank = "bankSpaces",
                  gameguy = "gameGuySpaces"}

-- The space at (chain, index) on the loaded board (-1: none)
local function chain_space(chain, index)
  if chain < 0 or index < 0 or chain >= mem.u16(CHAIN_COUNT) then return -1 end
  local link = mem.u32(CHAINS) + chain * 8
  if index >= mem.s16(link) then return -1 end
  return mem.s16(mem.u32(link + 4) + index * 2)
end

local SCENE_KEYS = {"chance", "chance_swap", "bowser", "walk", "rolls", "star", "bank", "bd", "board", "p1.space", "p2.space", "p3.space", "p4.space"}

local function on_board(scene)
  return game.is_board_scene(scene) and game.data.spaceCount > 0 and game.data.spaceCount < 256
end

-- The shared walk temporarily replaces clink/cidx with nlink/nidx while
-- it positions the other players. A frame can end inside that loop. Keep
-- sampling at frame end, masking only the two borrowed fields.
function M.begin_positioning()
  if not config.event_log or not on_board(game.scene()) then return end
  local i = game.data.currentPlayerIndex
  if i < 0 or i > 3 then return end
  local p = game.players[i]
  S.positioning, S.origin = i, chain_space(p.chain, p.chainIndex)
  S.before_walk = mem.s32(MB_WALK_NUM)
end

function M.end_positioning() S.positioning = -1 end

-- A committed step ends after MBMasuCurSet and the optional decrement.
-- Queue it until the frame sample so any further displacement (a warp,
-- slide or ride) cannot hide the space we passed through on the way.
function M.commit_step()
  if S.positioning < 0 then return end
  local left = mem.s32(MB_WALK_NUM)
  S.steps[#S.steps+1] = {p=S.positioning+1, to=gpr.s5 & 0xFFFF, walk=left, counted=left < S.before_walk}
  M.end_positioning()
end

-- Every watched field's value now
local function fields()
  local f = {}
  local scene = game.scene()
  local d = game.data
  f.scene, f.turn, f.turns = scene, d.currentTurn, d.totalTurns
  f.cur = d.currentPlayerIndex + 1
  f.used = mem.u16(USED_ITEM) & 1
  f.mg = mem.s8(MINIGAME_INDEX)
  -- Keep the turn owner intact. A Lucky Charm can send someone else.
  f.gambler = 0
  if f.mg >= 67 and f.mg <= 70 and (scene == game.SCENE.MINIGAME_RULES or scene == f.mg - 1) then
    local player = game.game_guy_player()
    if player then f.gambler = player + 1 end
  end
  f.pot = d.battleCoinTotal
  local ig = {}
  for k = 0, 4 do ig[#ig + 1] = d.itemMinigameItems[k] end
  f.ig = table.concat(ig, ",")
  if scene == game.SCENE.CHANCE_TIME then
    f.chance_swap = config.chance_swap_instead_of_transfer == true
    f.chance = string.format("%d,%d,%d", d.chanceCharacter1, d.chanceCharacter2, d.chancePrize)
  end
  -- The board sets the visitor before entering Bowser. The overlay copies
  -- this field to 801094F4. Outside this scene it doubles as other data.
  f.spinner = 0
  if scene == game.SCENE.BOWSER_EVENT then
    f.bowser = d.bowserEventType
    local p = d.bowserPlayer
    if p >= 0 and p < 4 then f.spinner = p + 1 end
  end
  -- (the current player's dice record: each player rolls from their own)
  local dice, at = {}, DICE + DICE_SIZE * math.max(0, math.min(3, d.currentPlayerIndex))
  for k = 0, 2 do dice[#dice + 1] = mem.u8(at + k) end
  f.dice = table.concat(dice, ",")
  f.dmode = mem.s8(at + 5) -- (the record's +0x0A, the dice mode: the game picks it as the block is made)
  local board = on_board(scene)
  -- Only the three normal round categories end P4's board turn.
  f.round_roulette = board and f.cur == 4 and mem.u32(ROULETTE_OBJECT) ~= 0
      and mem.u8(ROULETTE_TYPE) <= game.MINIGAME_TYPE.FOUR_PLAYER
  if board then
    f.walk = S.positioning >= 0 and S.before_walk or mem.s32(MB_WALK_NUM)
    f.rolls = d.numberOfRolls
    f.star = mem.s8(STAR_SPAWN_INDICES + mem.s8(CURRENT_STAR_SPAWN))
    f.bank = mem.u16(BANK)
    S.shaken = {} -- (back on the board: the last Coconut Conk's shakes are over)
    -- (the board's own data, whatever board: the 18 bytes of GwSystem.boardData, hex. Each board keeps its own things
    -- there: Chilly Waters' slope, Deep Bloober Sea's torpedo buttons... The scorer reads them by board)
    local bd = {}
    for k = 0, 17 do bd[#bd + 1] = string.format("%02x", mem.u8(BOARD_DATA + k)) end
    f.bd = table.concat(bd)
    f.board = d.currentBoard
  end
  for i = 0, 3 do
    local p = game.players[i]
    local k = "p" .. (i + 1) .. "."
    f[k .. "coins"], f[k .. "stars"], f[k .. "char"] = p.coins, p.stars, p.character
    f[k .. "items"] = p.items[0] .. "," .. p.items[1] .. "," .. p.items[2]
    f[k .. "dir"] = p.directionFlags
    f[k .. "mgc"], f[k .. "maxc"] = p.minigameCoins, p.maxCoins
    f[k .. "gc1"], f[k .. "gc2"] = p.gameCoinsExtra, p.gameCoinsMain
    f[k .. "color"] = p.color -- (their minigame color, from the space they stopped on: 1 blue, 2 red, 4 green; 0 none)
    f[k .. "panel"] = game.panels[i].color -- (their panel's color: a green's turned blue or red for the minigame)
    for name, field in pairs(COUNTERS) do f[k .. name] = p[field] end
    local ok, lucky = pcall(game.lucky_space_count, i)
    if ok and lucky then f[k .. "lucky"] = lucky end
    if board then
      f[k .. "space"] = S.positioning == i and S.origin or chain_space(p.chain, p.chainIndex)
    end
  end
  return f
end

-- (each line starts with its frame: when it happened)
-- Hooks can fire before the first frame callback after a load. Keep those
-- lines behind the fork, or replay will discard them with the previous branch.
local pending = {}
local function send(m)
  if S.load then pending[#pending + 1] = m; return end
  S.n = S.n + 1
  server.send(json.encode(json.object(m, {"f"})), "log")
end

-- The board's spaces, once each time a board is loaded (and after a load or the game's start): {f, spaces: "type,x,y,z;
-- ..." (by space index, as pN.space; the map position rounded: x east, z south)}. Any board's, custom maps' too: the
-- scorer reads where an event moved a player (up, down, left of something) from them
local function send_spaces(f, board)
  if not board then return end
  local n, at = mem.u16(0x80105210), game.data.spaces
  local key = mem.u8(0x800CD059) .. ":" .. n .. ":" .. at
  if key == S.spaces_sent or at < 0x80000000 or at >= 0x80800000 then return end
  -- A restored board can be visible before the extra-spaces mod assigns
  -- Lucky spaces. Send the base map once, then refresh on assignment.
  -- Lucky spaces keep the Blue type in the game's own table.
  local ok, extra = pcall(state_of, "mp_lib.mp_extra_spaces")
  local assigned = ok and extra and extra.board == game.data.currentBoard
      and extra.spaces and #extra.spaces == n
  if ok and extra and not assigned then key = key .. ":base" end
  if S.spaces_sent == key then return end
  S.spaces_sent = key
  local out = {}
  for i = 0, n - 1 do
    local a = at + i * game.SPACE_SIZE
    local kind = mem.u8(a + 1)
    if kind == 1 and assigned and extra.spaces[i + 1] == game.LUCKY then kind = 0x10 end
    out[#out + 1] = string.format("%d,%d,%d,%d", kind, math.floor(mem.f32(a + 8) + 0.5),
                                  math.floor(mem.f32(a + 12) + 0.5), math.floor(mem.f32(a + 16) + 0.5))
  end
  send({f = f, spaces = table.concat(out, ";"), board = game.data.currentBoard})
end

local function finish_box(f)
  S.boxes_wait = false
  if S.boxes_pick >= 0 then send({f = f, boxes = S.boxes_pick == 0 and "left" or "right"}) end
  S.boxes_pick = -1
end

-- In a quiet board frame, compare the watched fields as bytes before
-- allocating and sorting a table of over 100 named values. Keep following
-- pointers and in-flight walks: the player record alone is not enough.
local function player_fields()
  local ranges = {
    {0x800CE200, 4}, {0x800CD059, 3}, {0x800CD067, 2}, -- scene, board, turns, player, minigame
    {USED_ITEM, 2}, {0x800CC698, 2}, {0x800A11D0, 10}, -- battle pot and item minigame
    {MB_WALK_NUM, 4}, {0x8010570E, 1}, {BANK, 2}, {BOARD_DATA, 18},
    {ROULETTE_OBJECT, 4}, {ROULETTE_TYPE, 1},
  }
  for i = 0, 3 do
    local at = game.PLAYERS + i * game.PLAYER_SIZE
    ranges[#ranges + 1] = {at + 3, 26}  -- character through panel color
    ranges[#ranges + 1] = {at + 40, 13} -- bonus totals and space counts
    ranges[#ranges + 1] = {0x801057E4 + i * game.PANEL_SIZE, 1}
  end
  if mem.reader then return mem.reader(ranges) end
  return function()
    local parts = {}
    for i, r in ipairs(ranges) do parts[i] = mem.bytes(r[1], r[2]) end
    return table.concat(parts)
  end
end
local read_fields = player_fields()
local function player_space(i)
  if S.positioning == i then return S.origin end
  local at = game.PLAYERS + i * game.PLAYER_SIZE
  return chain_space(mem.s8(at + 15), mem.s8(at + 16))
end

local lucky_count = game.lucky_space_count or function() return -1 end
local function board_sample()
  local count = mem.u16(0x80105210)
  if count == 0 or count >= 256 or not game.is_board_scene(mem.u32(0x800CE200)) then return end
  local dice = DICE + DICE_SIZE * math.min(mem.u8(0x800CD067), 3)
  return read_fields() .. mem.bytes(dice, 6) .. string.pack(">bi4i4i4i4i4i4i4i4i4i4",
    mem.s8(STAR_SPAWN_INDICES + mem.s8(CURRENT_STAR_SPAWN)), S.positioning, S.before_walk,
    player_space(0), player_space(1), player_space(2), player_space(3),
    lucky_count(0) or -1, lucky_count(1) or -1, lucky_count(2) or -1, lucky_count(3) or -1)
end

-- MBItemSel calls MBItemFunctions[item + 1] only on confirmation. The
-- empty-slot handler can return to the menu. B and item help skip the call.
-- Read the slot before any handler can consume or rearrange the inventory.
function M.on_item_dispatch()
  if not config.event_log then return end
  local p, slot = game.data.currentPlayerIndex, mem.u32(0x80100F90)
  if p < 0 or p > 3 or slot > 2 then return end
  local item = game.players[p].items[slot]
  if item >= 0 and item <= 18 then
    if item == game.ITEM.LUCKY_CHARM or item == game.ITEM.POISON_MUSHROOM or item == game.ITEM.REVERSE_MUSHROOM
        or item == game.ITEM.BARTER_BOX or item == game.ITEM.PLUNDER_CHEST then M.watch_targets() end
    S.use = {p = p + 1, slot = slot + 1, item = item}
  end
end

-- MBNextPlayerTurn returns after the last player wraps to P1. The raw
-- current player can temporarily change during an item, without a turn.
function M.on_turn_advanced()
  if config.event_log then S.advance = game.data.currentPlayerIndex + 1 end
end

function M.frame()
  if not config.event_log then return end
  local f = emu.frame()
  -- (Magic Boxes' cursor, each frame of the pick while it's the game on: kept for the next message, which may come
  -- once its overlay is gone)
  local now_mg = mem.s8(MINIGAME_INDEX)
  if S.boxes_wait and now_mg == MAGIC_BOXES and game.scene() == game.SCENE.GAME_GUYS_MAGIC_BOXES then
    local pick = mem.u8(MAGIC_BOXES_PICK)
    if pick <= 1 then S.boxes_pick = pick end
  elseif S.boxes_wait and game.scene() == game.SCENE.GAMBLE_GAME_RESULTS then
    -- The last round can go straight to payouts with no further dialog.
    finish_box(f)
  end
  -- (Lucky 7's steps, each frame of its scene: sent when they change)
  if now_mg == LUCKY_7 and game.scene() == game.SCENE.GAME_GUYS_LUCKY_7 then
    local you, gg = mem.u16(LUCKY_7_YOU), mem.u16(LUCKY_7_GG)
    local now = you .. "," .. gg
    if you <= 13 and gg <= 7 and now ~= S.lucky7 then -- (past 7, up to 13: the player went over)
      S.lucky7 = now
      send({f = f, lucky7 = json.object {you = you, gg = gg}})
    end
  else
    S.lucky7 = ""
  end
  local sample = board_sample()
  if sample and sample == S.sample and not S.full and not S.load and not S.use and not S.advance and #S.steps == 0 and #S.shown_now == 0 then
    send_spaces(f, true)
    return
  end
  S.sample = sample
  local now = fields()
  local last = S.last
  local full = S.full
  local changes, any = {}, false
  for k, v in pairs(now) do
    if last[k] ~= v then
      changes[k], any = v, true
      last[k] = v
    end
  end
  for _, k in ipairs(SCENE_KEYS) do
    if now[k] == nil then last[k] = nil end -- (off the board: the field comes back as a change)
  end
  local m = (any or S.use or S.advance or #S.steps > 0) and {f = f, c = json.object(changes)} or nil
  if S.advance then m.advance, S.advance = S.advance, nil end
  if S.use then
    m.use = json.object(S.use)
    S.use = nil
  end
  if #S.steps > 0 then
    m.steps = {}
    for i, step in ipairs(S.steps) do m.steps[i] = json.object(step) end
    S.steps = {}
  end
  -- (a full line says what this version logs that older ones didn't: "map", the map views. A log without it may have
  -- had views it didn't see)
  if m and full then m.full, m.logs = true, "map,junction,color,panel,bd,spaces,boxes,lucky7,use,targets,advance" end
  if m and S.load then
    -- (after a load, its line comes first: the frame's messages are the new timeline's)
    m.load = json.object(S.load_n >= 0 and {n = S.load_n} or {})
    S.load = false
    send(m)
    for _, line in ipairs(pending) do send(line) end
    pending = {}
    m = nil
  end
  for _, s in ipairs(S.shown_now) do send({f = f, m = s.id, text = s.text, shown = true}) end
  S.shown_now = {}
  if m then send(m) end
  if any and full then S.spaces_sent = "" end
  if any then S.full = false end
  send_spaces(f, sample ~= nil)
end

-- The game's messages, as shown: {"f", "m": id, "text"} (the text without its markup: names and numbers put in
-- later are missing). They're kept until the frame ends, then sent before its changes, with the same frame number.
function M.on_message_load()
  -- Window text and its inserts share the loader with the two layout
  -- routines. Ignore measurement reads, even when display is much later.
  local caller = gpr.ra & 0xFFFFFFFF
  if caller == 0x8005B4F8 or caller == 0x8005B77C then
    S.loading = gpr.a0 & 0xFFFF
  else
    S.loading = -1
  end
end

function M.on_message_copied()
  if not config.event_log or S.loading < 0 or gpr.s2 == 0 or gpr.s1 <= 0 or gpr.s1 > 2048 then return end
  local bytes = mem.bytes(gpr.s2, gpr.s1):gsub("%z+$", "")
  local text = mp.unformat_text(bytes):gsub("<[%u_%d]+>", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  S.shown_now[#S.shown_now + 1] = {id = S.loading, text = text}
  -- (Game Guy's Magic Boxes: "All right, choose a chest." (11268), then the countdown; at the next message the pick
  -- is made: {f, boxes: "left" or "right"}. Its overlay's cursor, 0 left, 1 right: found in the test RMG,
  -- tests/test_event_log_boards.lua's boxes tests)
  if S.loading == MAGIC_BOXES_ASK then
    S.boxes_wait, S.boxes_pick = true, -1
  elseif S.boxes_wait then
    finish_box(emu.frame())
  end
end

-- Coins: a call of a coin function, with the total it ends at: the player's coins, plus what's left of their count
-- going (if any), plus the change, clamped as the game clamps (0..999)
local function s32(v)
  v = v & 0xFFFFFFFF
  return v >= 0x80000000 and v - 0x100000000 or v
end
function M.on_coin_call(how)
  if not config.event_log or mem.u32(SHARED_BOARD_CHECK) ~= SHARED_BOARD_WORD then return end
  local ra = gpr.ra & 0xFFFFFFFF
  if how == "instant" and ra >= COIN_COUNT_CODE[1] and ra < COIN_COUNT_CODE[2] then return end
  local i, d = gpr.a0 & 0xFFFFFFFF, s32(gpr.a1)
  if i > 3 or d == 0 then return end
  local left = 0
  local count = mem.u32(COIN_COUNTS + i * 4)
  if count >= 0x80000000 and count < 0x80800000 then left = math.floor(mem.f32(count + 0x18) + 0.5) end
  local to = math.max(0, math.min(999, game.players[i].coins + left + d))
  -- MBCoinTakeCreate saves its caller at sp+0x10 before calling the
  -- sound variant. The Suit charges each victim then credits the wearer
  -- once. Record the actual wearer (s6) on both sides of that transfer.
  local suit
  if ra == 0x800F5D54 then
    local caller = mem.u32((gpr.sp & 0xFFFFFFFF) + 0x10)
    if caller == 0x800E47E4 or caller == 0x800E4880 then
      local wearer = gpr.s6 & 0xFFFFFFFF
      if wearer < 4 then suit = wearer + 1 end
    end
  end
  send({f = emu.frame(), coin = json.object({p = i + 1, d = d, to = to, how = how, suit = suit, at = string.format("%08X", ra)})})
end

-- US overlays share code addresses. Verify the elimination instruction at
-- entry as well as at each hit. An explicit start distinguishes zero KOs
-- from a recording made without these hooks.
local four = {
  [21] = {0x80107334, 0xA022AF84}, -- Treadmill Grill: out byte
  [22] = {0x801095F0, 0xA022F616}, -- Toadstool Titan: crushed flag
  [23] = {0x80107768, 0xA422DE8C}, -- Aces High: remaining planes
  [24] = {0x80107E84, 0xA422AEBC}, -- Bounce 'n' Trounce: remaining players
  [25] = {0x80106BE0, 0xAC2085FC}, -- Ice Rink Risk: active slot cleared
  [32] = {0x8010933C, 0xA022C31C}, -- The Beat Goes On: remaining players
  [34] = {0x801098F8, 0xA022CF01}, -- Curtain Call: wrong answers in the round
  [38] = {0x8010C598, 0xA4620030}, -- Cheep Cheep Chase: swimmers eaten
  [40] = {0x8010C674, 0x2C42005A}, -- Snowball Summit: survivor test
}

function M.on_four_start()
  if not config.event_log then return end
  local mg = mem.s8(MINIGAME_INDEX)
  local site = four[mg]
  if not site or game.scene() ~= mg or mem.u32(site[1]) ~= site[2] then return end
  S.knocked_out = 0
  send({f = emu.frame(), tracking = mg})
end

function M.on_four_out(mg)
  if not config.event_log or mem.s8(MINIGAME_INDEX) ~= mg then return end
  local site = four[mg]
  if game.scene() ~= mg or mem.u32(site[1]) ~= site[2] then return end
  local i
  if mg == 21 then i = gpr.s4
  elseif mg == 22 then i = mem.u8((gpr.s0 & 0xFFFFFFFF) + 0x59)
  elseif mg == 23 then i = mem.u16((gpr.s0 & 0xFFFFFFFF) + 2)
  elseif mg == 24 then i = mem.u16(gpr.s3 & 0xFFFFFFFF)
  elseif mg == 25 then i = gpr.v0 >> 2
  elseif mg == 32 then i = mem.u8((gpr.s4 & 0xFFFFFFFF) + 0x59)
  elseif mg == 34 then i = mem.u32(mem.u32(gpr.a1 & 0xFFFFFFFF) + 0x4C)
  elseif mg == 38 then i = gpr.s0
  elseif mg == 40 then
    if (gpr.v0 & 0xFFFFFFFF) < 90 then return end
    local slot = 0x8010F9B8 + 0x9C * gpr.v1
    i = mem.u32(mem.u32(slot + 0x78) + 0x4C)
  end
  if i < 0 or i > 3 or S.knocked_out & (1 << i) ~= 0 then return end
  S.knocked_out = S.knocked_out | (1 << i)
  send({f = emu.frame(), out = i + 1, mg = mg})
end

-- A player of the 3 knocked out of a 1v3 elimination game
function M.on_eliminated(mg)
  local e = ELIMINATIONS[mg]
  if not config.event_log or mem.s8(MINIGAME_INDEX) ~= mg or mem.u32(e.check) ~= e.word then return end
  local i = player_of(e.who)
  if i < 0 or i > 3 then return end
  send({f = emu.frame(), out = i + 1, mg = mg})
end

-- Boulder Ball: the first of the 3 up the hill
function M.on_boulder_top()
  if not config.event_log or mem.s8(MINIGAME_INDEX) ~= 4 or mem.u32(BOULDER_TOP) ~= BOULDER_TOP_WORD then return end
  local i = player_of(5)
  if i < 0 or i > 3 then return end
  send({f = emu.frame(), clutch = i + 1, mg = 4})
end

-- Coconut Conk: who shook each tree last (by the x the coconut falls at), and whose coconut conked the solo
local function coconut_conk() return mem.s8(MINIGAME_INDEX) == 2 end
function M.on_coconut_shake()
  if not config.event_log or not coconut_conk() or mem.u32(COCONUT_SHAKE) ~= COCONUT_SHAKE_WORD then return end
  local obj = gpr.s0 & 0xFFFFFFFF
  S.shaken[(gpr.a1 & 0xFFFF) + 1] = {x = mem.f32(obj + 0x18), p = mem.u32(obj + 0x4C)}
end
function M.on_coconut_conk()
  if not config.event_log or not coconut_conk() or mem.u32(COCONUT_CONK) ~= COCONUT_CONK_WORD then return end
  local x = mem.f32(mem.u32(gpr.s0 & 0xFFFFFFFF) + 0x18)
  local best
  for _, s in pairs(S.shaken) do
    if s.p <= 3 and (not best or math.abs(s.x - x) < math.abs(best.x - x)) then best = s end
  end
  S.shaken = {}
  if best and math.abs(best.x - x) < 20 then send({f = emu.frame(), clutch = best.p + 1, mg = 2}) end
end

-- Read the chosen direction once in MB1Ev_SnowmanStart. The game also
-- queries paths while checking for riders on each stretch.
function M.on_snowball_start()
  if not config.event_log or game.scene() ~= game.SCENE.CHILLY_WATERS_BOARD then return end
  local path = mem.u32((gpr.sp & 0xFFFFFFFF) + 0x54)
  local spaces = {}
  for i = 0, 3 do
    local p = game.players[i]
    spaces[#spaces + 1] = chain_space(p.chain, p.chainIndex)
  end
  send({f = emu.frame(), snow = path, spaces = table.concat(spaces, ",")})
end

-- Menus: a known wrapper's caller, then the answer, when the menu returns to its wrapper. A line {f, choice: index,
-- at: the wrapper's caller (hex: which question; "" if no wrapper we know)}
function M.on_choice_wrapper()
  if config.event_log then S.ask = string.format("%08X", gpr.ra & 0xFFFFFFFF) end
end

-- Minigames reuse the board overlay's addresses. A scene check inside the callback still enters Lua
-- for every iteration of Hyper Hydrants' opening loop at 0x8010B4C4.
local function board_menus(scene)
  local hooks = S.choice_hooks
  for i = #hooks, 1, -1 do
    remove_hook(hooks[i])
    hooks[i] = nil
  end
  local wrappers = CHOICE_WRAPPERS[scene]
  if wrappers and game.is_us() then
    for i, addr in ipairs(wrappers) do hooks[i] = on_exec(addr, M.on_choice_wrapper) end
  end
end

-- (ai_decide's hold of a menu sleeps a frame with ra = HuWinChoiceGet and comes
-- back to its entry, again and again: those entries aren't calls, and their "return" isn't an answer. Only the real
-- call's return to its caller is)
function M.on_choice_get()
  local ra = gpr.ra & 0xFFFFFFFF
  if not config.event_log or ra == CHOICE_GET then return end
  -- (the entries disabled as the menu opens, "1,3" (0-based); "" none)
  local win, off = gpr.a0 & 0xFFFF, {}
  if win < 0x8000 then
    local w = mem.u32(WINDOWS) + win * WINDOW_SIZE
    for i = 0, math.min(mem.s8(w + 0x30), 16) - 1 do
      if mem.u8(w + 0xF4 + i * 16) == 2 then off[#off + 1] = tostring(i) end
    end
  end
  S.off = table.concat(off, ",")
  on_exec_once(ra, M.on_choice_made)
end
-- Resolve a pick where the manual and Random paths rejoin. The item
-- routines move between boards, but share these instructions in vanilla
-- and PartyPlanner overlays. Locate them once per board on first use.
local I = game.ITEM
-- register holding the chosen seat, offset from the random-player call,
-- instruction at that offset. Keyed by the branch/setup two words before it.
local targets = {
  [0x16820004] = {"s4", 0x0C, 0x0C03929F, I.BARTER_BOX},
  [0x16220005] = {"s1", 0x10, 0x00511023, I.PLUNDER_CHEST},
  [0x16420005] = {"s2", 0x34, 0xAFA20020, I.LUCKY_CHARM},
}

function M.watch_targets()
  if S.targets_ready then return end
  S.targets_ready = true
  for _, pc in ipairs(mem.find(0x0C03BC36)) do -- jal func_800EF0D8
    if pc >= 0x801059A0 and pc < 0x807FFFC0 and (mem.u32(pc+4) == 0x00002021 or mem.u32(pc+4) == 0x24040001) then
      local site = targets[mem.u32(pc-8)]
      if mem.u32(pc-8) == 0x06010004 then
        local move = mem.u32(pc+8)
        if move == 0x00408821 then site = {"s1", 0x0C, 0x3C05800D, I.POISON_MUSHROOM}
        elseif move == 0x00409021 then site = {"s2", 0x0C, 0x00122400, I.REVERSE_MUSHROOM} end
      end
      if site and mem.u32(pc+site[2]) == site[3] then
        local hooks = S.overlay_hooks
        hooks[#hooks+1] = on_exec(pc+site[2], M.on_target, site[1], site[4])
      end
    end
  end
end

-- For a target action, p used the item (detail), value is the resolved seat.
-- This is visible even when there is no inventory, movement or balance change.
function M.on_target(reg, item)
  if not config.event_log or not game.is_board_scene() then return end
  local p = item == I.WARP_BLOCK and (gpr.a0 & 0xFFFFFFFF) or game.data.currentPlayerIndex
  local other = gpr[reg] & 0xFFFFFFFF
  if p > 3 or other > 3 then return end
  send({f=emu.frame(), action="target", p=p+1, value=other+1, detail=item})
end

function M.on_choice_made()
  local v = gpr.v0 & 0xFF
  if v >= 0x80 then v = v - 0x100 end
  send({f = emu.frame(), choice = v, at = S.ask or "", off = S.off, confirmed = true})
  S.ask, S.off = nil, nil
end

-- The match server's hello (when the connection opens): this package's own, which isn't a log line. It names the game
-- (its id, once the server has given one) and the bingo room's address, marioparty3's Connect to Bingo setting, so the
-- server knows which room to mark without anyone telling it. (The address lets whoever has it mark: the server never
-- writes it down.)
local function hello()
  local m = {type = "hello", package = "event_log", game = "mp3"}
  if config.connect_to_bingo and config.bingo_url ~= "" then m.bingo = config.bingo_url end
  if S.game_id ~= "" then m.id = S.game_id end
  server.send(json.encode(json.object(m)), "log")
end
function M.on_server(text)
  local ok, m = pcall(json.decode, text)
  if not ok or type(m) ~= "table" then return end
  if m.type == "hello" then hello()
  elseif m.type == "game" and type(m.id) == "string" then S.game_id = m.id end
end

-- A save state was loaded (or the package reloaded, which is like loading a state saved just before): S is the
-- state's, its line count and game id included. The next line has every field again, and says where it picks up. The
-- server hears the state's game (another game's state goes on in that game's log).
function M.on_state_loaded(restored)
  -- RMG restores dynamic hooks and their IDs together. Older saves need the current scene installed.
  M.overlay_changed(game.scene())
  pending = {}
  S.load, S.load_n = true, restored and S.n or -1
  S.last, S.full, S.shown_now, S.sample = {}, true, {}, nil
  hello()
end

-- A map view opened: {f, map: "scroll" or "full", p: whose turn it is (1-4; only they can open it)}
function M.on_map_view(kind)
  if not config.event_log or mem.u32(SHARED_BOARD_CHECK) ~= SHARED_BOARD_WORD or not game.is_board_scene(game.scene()) then
    return
  end
  send({f = emu.frame(), map = kind, p = game.data.currentPlayerIndex + 1})
end

-- A junction reached (its arrows shown), and the arrow taken: {f, junction: the player (1-4)} then {f, junction, pick}
local function on_shared_board()
  return mem.u32(SHARED_BOARD_CHECK) == SHARED_BOARD_WORD and game.is_board_scene(game.scene())
end
-- Direct text bypasses the message loader. Capture only the displayed board window.
function M.on_board_text()
  if not config.event_log or not on_shared_board() or not game.custom_board() then return end
  local ptr = gpr.a1 & 0xFFFFFFFF
  if ptr < 0x80000000 or ptr >= 0x80800000 then return end
  local bytes = mem.bytes(ptr, math.min(1024, 0x80800000-ptr)):match("^[^%z]*")
  if not bytes or #bytes == 0 then return end
  local text = mp.unformat_text(bytes):gsub("<[%u_%d]+>", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
  if text ~= "" then S.shown_now[#S.shown_now + 1] = {id = -1, text = text} end
end
function M.on_junction_open()
  if not config.event_log or not on_shared_board() then return end
  S.junction = (gpr.a0 & 0xFF) + 1
  send({f = emu.frame(), junction = S.junction})
end
function M.on_junction_pick()
  if not config.event_log or not on_shared_board() or S.junction == 0 then return end
  on_exec_once(gpr.ra & 0xFFFFFFFF, M.on_junction_picked)
end
function M.on_junction_picked()
  send({f = emu.frame(), junction = S.junction, pick = gpr.v0 & 0xFF})
  S.junction = 0
end

-- Outcomes that cannot be recovered from movement alone. Record bets only
-- at payout, after the game reveals its result. Never publish a future spin.
local action_sites = {
  [0x801192C0] = {72, "snow_contact"},
  [0x80119ED0] = {73, "angler"},
  [0x80119668] = {74, "jump", 1},
  [0x80119894] = {74, "jump", 2},
  [0x80119AEC] = {74, "collision"},
  [0x8011A2A0] = {76, "ride"},
  [0x80119C7C] = {77, "bomb_loss"},
  [0x801091EC] = {77, "gear"},
  [0x8010A900] = {77, "hole"},
  [0x8010BD5C] = {game.SCENE.STACKED_DECK, "deck"},
  [0x801088B0] = {game.SCENE.GAME_GUYS_ROULETTE, "roulette"},
  [0x80107A40] = {game.SCENE.GAME_GUYS_SWEET_SURPRISE, "reset_cake"},
  [0x80106FD8] = {game.SCENE.GAME_GUYS_SWEET_SURPRISE, "bite", 1},
  [0x80107058] = {game.SCENE.GAME_GUYS_SWEET_SURPRISE, "bite", 2},
  [0x801072B4] = {game.SCENE.GAME_GUYS_SWEET_SURPRISE, "cake"},
}
function M.on_action(pc)
  local a = action_sites[pc]
  if not config.event_log or game.scene() ~= a[1] then return end
  local p, value, detail = game.data.currentPlayerIndex, a[3], nil
  -- Both controller and CPU decisions converge here in SnowmanRoll.
  -- One player can ride the top stretch, then jump on the side stretch.
  if a[2] == "snow_contact" then
    p, value, detail = mem.s32(gpr.s2 & 0xFFFFFFFF), gpr.s5 & 3, gpr.s0 == 1
  elseif a[2] == "angler" then value = ({[0]=4,68,68,68,103,103,103})[gpr.v0 & 0xFF]
  elseif a[2] == "collision" then value = (gpr.fp & 1) + 1
  elseif a[2] == "bomb_loss" then
    if (gpr.a1 & 0xFFFF) == 0 then return end
    p, value = gpr.a0, gpr.a1 & 0xFFFF
  elseif a[2] == "hole" then value = gpr.v0 & 1
  elseif a[2] == "deck" then
    -- Read only the revealed card. The active player has turn index zero.
    -- The reveal animation holds the face for seven ticks.
    if mem.u16((gpr.s1 & 0xFFFFFFFF) + 0x12) ~= 0 then return end
    local card = mem.u32((gpr.s0 & 0xFFFFFFFF) + 0x50)
    if card ~= 1 and card ~= 3 then return end
    value, p = (card == 1 and 0 or 1), nil
    for i = 0, 3 do
      local obj = mem.u32(0x8010F838 + i * 0x84)
      if obj ~= 0 and mem.u32(obj + 0x50) == 0 then
        p = mem.s16(obj + 0x4E)
        break
      end
    end
    if not p or p < 0 or p > 3 then return end
  elseif a[2] == "roulette" then
    p = mem.u8(0x8010AAD6)
    value, detail = mem.u8(0x8010AB51), mem.u8(0x8010AB57)
  elseif a[2] == "reset_cake" then S.bites = {0,0}; return
  elseif a[2] == "bite" then S.bites[value] = S.bites[value] + 1; return
  elseif a[2] == "cake" then
    p = mem.s16(0x8010CF58)
    local pick = mem.s16(0x8010CF68)
    local small = mem.s16(0x8010CF6C) == 1
    value = pick == 0 and 2 or mem.s16(0x8010CF70)
    detail = json.object {small = small, bites = S.bites[small and 1 or 2]}
  end
  if not p or p < 0 or p > 3 then return end
  send({f = emu.frame(), action = a[2], p = p + 1, value = value, detail = detail})
end

-- Only register instructions belonging to the overlay currently in memory. The scene
-- store precedes its entry point, which can run before the next frame callback.
function M.overlay_changed(scene)
  if S.overlay_scene == scene then return end
  S.overlay_scene = scene
  S.targets_ready = false
  local hooks = S.overlay_hooks
  for i = #hooks, 1, -1 do
    remove_hook(hooks[i])
    hooks[i] = nil
  end
  local function hook(pc, handler, ...)
    hooks[#hooks + 1] = on_exec(pc, handler, ...)
  end
  board_menus(scene)
  -- The minigame engine also reuses the shared board area (Boulder Ball at 0x800D7518).
  if game.is_board_scene(scene) then
    hook(0x800F9334, M.on_turn_advanced)
    hook(0x800E3CBC, M.on_item_dispatch)
    hook(0x800E2570, M.on_target, "a1", I.WARP_BLOCK) -- MBPlayerMasuSwap(user, partner)
    hook(JUNCTION_OPEN, M.on_junction_open)
    hook(JUNCTION_PICK, M.on_junction_pick)
  end
  local sc = game.SCENE
  if scene == sc.CHILLY_WATERS_BOARD then
    hook(SNOWBALL_START, M.on_snowball_start)
  elseif scene == sc.BOULDER_BALL then
    hook(BOULDER_TOP, M.on_boulder_top)
  elseif scene == sc.COCONUT_CONK then
    hook(COCONUT_SHAKE, M.on_coconut_shake)
    hook(COCONUT_CONK, M.on_coconut_conk)
  end
  local site = four[scene]
  if site then
    hook(0x801059A0, M.on_four_start)
    hook(site[1], M.on_four_out, scene)
    if scene == sc.ICE_RINK_RISK then hook(0x80106F8C, M.on_four_out, scene) end
    if scene == sc.SNOWBALL_SUMMIT then hook(0x8010C39C, M.on_four_out, scene) end
  end
  local elimination = ELIMINATIONS[scene]
  if elimination then hook(elimination.at, M.on_eliminated, scene) end
  for pc, action in pairs(action_sites) do
    if action[1] == scene then hook(pc, M.on_action, pc) end
  end
end

function M.setup()
  on_write(game.data, "currentScene", M.overlay_changed)
  on_frame(M.frame)
  on_server_message("log", M.on_server)
  on_exec(0x800FD228, M.begin_positioning) -- before the first temporary store
  on_exec(0x800FD268, M.end_positioning)   -- after both fields are restored
  on_exec(0x800FD4A8, M.begin_positioning) -- commit writes clink and cidx separately
  on_exec(0x800FD570, M.commit_step)
  on_exec(0x8005B43C, M.on_board_text)
  on_exec(MESSAGE_LOAD, M.on_message_load)
  on_exec(MESSAGE_COPIED, M.on_message_copied)
  on_exec(CHOICE_GET, M.on_choice_get)
  on_exec(MAP_SCROLL, M.on_map_view, "scroll")
  on_exec(MAP_FULL, M.on_map_view, "full")
  on_exec(COIN_ADD, M.on_coin_call, "instant")
  on_exec(COIN_COUNT, M.on_coin_call, "gradual")
  on_exec(0x800F7240, M.on_choice_wrapper) -- Item Space question
  on_exec(0x800FA104, M.on_choice_wrapper) -- Duel opponent
end

return M
