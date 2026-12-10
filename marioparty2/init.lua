-- Mario Party 2 (US): where the game keeps what the features use, the game's data, and its scenes. It
-- registers the game with the shared mp_lib package (see its init.lua), whose mp_* modules have the features
-- every Mario Party game has.
--
-- Its interface, what other packages (yours or someone else's) can rely on, is listed here: it only grows, and each
-- time it does, the manifest's version goes up (a package that needs the addition requires
-- {"marioparty2", version = N}). Everything else in it is the package's own, and can change.
--   The game, as mp_lib has it (see mp_lib's init.lua): data, players, panels, SCENE, SCENE_NAMES, is_board_scene,
--   is_score_scene, is_minigame_scene, last_character, temp_heap, RANDOM_BYTE_RETURN, name, add_player_items,
--   override_items
--   Spaces: SPACE, SPACE_NAMES, space(i), space_index(...), space_of(...), is_solid(type)
--   Boards and items: BOARD, BOARD_KEYS, ITEM, ITEM_KEYS, items_of(i), items_full(i)
--   Minigames: MINIGAME_TYPE, MINIGAME_TYPE_NAMES, MINIGAMES, MINIGAME, MINIGAME_KEYS, MINIGAME_NAMES,
--   MINIGAME_NAMED, minigame_type(...), minigames_of(type), DUEL_MINIGAMES, ITEM_MINIGAMES
--   Bonus stars: BONUS, BONUS_KEYS, bonus_stat(...)
local mp = require "mp_lib"

local M = {}

M.name = "Mario Party 2" -- (for mp_lib's warnings)

-- Any ROM named MarioParty2 is matched (custom boards and other hacks): each feature that hooks or patches the game's
-- code checks the US version's words there (mp.known_code), and is off with a warning where they aren't. This package
-- has no is_known_version (see mp_lib): the features that only use the game's data stay on.

-- --- Spaces ---

M.SPACE = {START = 0x00, BLUE = 0x01, RED = 0x02, INVIS_1 = 0x03, HAPPENING = 0x04, CHANCE = 0x05, ITEM = 0x06,
           BANK = 0x07, INVIS_2 = 0x08, BATTLE = 0x09, UNKNOWN_1 = 0x0A, UNKNOWN_2 = 0x0B, BOWSER = 0x0C, ARROW = 0x0D,
           STAR = 0x0E, BLACK_STAR = 0x0F, TOAD = 0x10, BABY_BOWSER = 0x11}
M.SPACE_NAMES = {}
for name, value in pairs(M.SPACE) do M.SPACE_NAMES[value] = name end

-- The extra spaces' own values (mp_lib's EXTRA_SPACE has DEFAULT and LOCKED): a Lucky Space, and a revealed
-- hidden block (drawn only; never in the extra spaces)
M.LUCKY, M.HIDDEN = 0x12, 0x13

local Space = struct {
  type     = {0x01, "s8"},
  x        = {0x08, "f32"},
  y        = {0x0C, "f32"},
  z        = {0x10, "f32"},
  eventPtr = {0x20, "u32"}, -- The space's events (Event*: {u16 activationType; u16 executionType; void* routine})
  size = 0x24,
}

function M.is_solid(type)
  local SPACE = M.SPACE
  return type == SPACE.BLUE or type == SPACE.RED or type == SPACE.HAPPENING or type == SPACE.CHANCE or
         type == SPACE.ITEM or type == SPACE.BANK or type == SPACE.BATTLE or type == SPACE.BOWSER
end

-- --- Players ---

local PlayerData = struct {
  controller      = {0x03, "u8"},
  character       = {0x04, "s8"},
  flags           = {0x07, "u8"},
  coins           = {0x08, "u16"},
  stars           = {0x0E, "u16"},
  chain           = {0x10, "u16"},
  space           = {0x12, "u16"},
  nextChain       = {0x14, "u16"}, -- Where the player moves next
  nextSpace       = {0x16, "u16"},
  item            = {0x19, "s8"},  -- (ITEM; NONE = -1)
  color           = {0x1B, "u8"},  -- (PANEL_COLOR)
  minigameCoins   = {0x28, "u16"},
  maxCoins        = {0x2A, "u16"},
  happeningSpaces = {0x2C, "u8"},
  redSpaces       = {0x2D, "u8"},
  blueSpaces      = {0x2E, "u8"},
  chanceSpaces    = {0x2F, "u8"},
  bowserSpaces    = {0x30, "u8"},
  battleSpaces    = {0x31, "u8"},
  itemSpaces      = {0x32, "u8"},
  bankSpaces      = {0x33, "u8"},
  size = 0x34,
}

local PlayerPanel = struct {
  color = {0x04, "u8"}, -- (PANEL_COLOR)
  size = 0x48,
}

M.PLAYER_SIZE, M.PANEL_SIZE = PlayerData.size, PlayerPanel.size

-- The game's random byte routine's return (its jr ra; the delay slot's andi v0, v0, 0xFF keeps v0 a byte)
M.RANDOM_BYTE_RETURN = 0x80018B28

M.data = globals {
  openItemMenuRoutine      = {0x8004DE7C, "u32"},
  determineTeams           = {0x80060A1C, "u32"},
  duelRoutine              = {0x80064200, "u32"}, -- Checks the player can duel, then asks for the duel scene
  duelCancelRoutine        = {0x80064478, "u32"}, -- In duelRoutine: shows why there is no duel
  randomState              = {0x800C99B4, "u32"},
  itemPrices               = {0x800CC000, "u8", 10},
  numberOfRolls            = {0x800DF645, "u8"},
  minigameRoulette         = {0x800DF6C0, "u8", 5},
  booRoutinePtr            = {0x800DF718, "u32"},
  plunderChestRoutinePtr   = {0x800DF724, "u32"},
  mapX                     = {0x800E18A8, "f32"},
  mapY                     = {0x800E18AC, "f32"},
  spaceCount               = {0x800E18D0, "u16"},
  chainCount               = {0x800E18D2, "u16"},
  spaces                   = {0x800E18D4, "u32"}, -- (Space*)
  chains                   = {0x800E18D8, "u32"}, -- (Chain*: {u16 length; u16 pad; u16* spaces}, 8 bytes each)
  spaceTypeTexturePointers = {0x800E18E0, "u32", 18},
  noHiddenBlockSpaces      = {0x800E1B68, "s16", 16}, -- Spaces the board keeps hidden blocks off
  noHiddenBlockSpaceCount  = {0x800E1B88, "s16"},
  itemMenuOpen             = {0x800F851A, "s8"},
  flags9                   = {0x800F8CE1, "u8"},  -- Flags 0x48-0x4F (_CheckFlag): 0x40 = hidden blocks are on (0x4E)
  finalPlayerRankOrder     = {0x800F8CE4, "s16", 4},
  currentBoard             = {0x800F93AA, "u16"}, -- (BOARD)
  totalTurns               = {0x800F93AE, "u16"},
  currentTurn              = {0x800F93B0, "u16"},
  currentPlayerIndex       = {0x800F93C6, "u16"},
  coinHiddenBlock          = {0x800FA608, "s16"}, -- The hidden blocks' spaces (-1: none)
  currentScene             = {0x800FA63C, "u32"},
  starHiddenBlock          = {0x800FD418, "s16"},
  chancePlayer1            = {0x80110180, "u8"},
  chancePlayer2            = {0x80110181, "u8"},
  chancePrize              = {0x80110182, "u8"},
}

M.players = array(PlayerData, 4, 0x800FD2C0)
M.panels = array(PlayerPanel, 4, 0x80101510)

-- (the temporary heap: HuMemMemoryAllocTemp, HuMemMemoryFreeTemp)
M.temp_heap = {alloc = 0x80040E74, free = 0x80040E98}

M.last_character = mp.CHARACTER.DK

-- A board space's view (the board's spaces, while one is loaded)
function M.space(i)
  return at(Space, M.data.spaces + i * Space.size)
end

-- The space a player is on (their chain's entry), or -1 (also when the chain's pointers aren't in
-- RDRAM)
function M.space_index(i)
  if i == nil then return -1 end
  local chains = M.data.chains
  if not mem.valid(chains) then return -1 end
  local p = M.players[i]
  local chainSpaces = mem.u32(chains + p.chain * 8 + 4)
  if not mem.valid(chainSpaces) then return -1 end
  return mem.s16(chainSpaces + p.space * 2)
end

-- The view of the space a player is on, or nil (also for a space past the board's)
function M.space_of(i)
  local s = M.space_index(i)
  if s < 0 or s >= M.data.spaceCount or not mem.valid(M.data.spaces) then return nil end
  return M.space(s)
end

-- --- Items ---

M.ITEM = {NONE = -1, MUSHROOM = 0, SKELETON_KEY = 1, PLUNDER_CHEST = 2, BOWSER_BOMB = 3, DUELING_GLOVE = 4,
          WARP_BLOCK = 5, GOLDEN_MUSHROOM = 6, BOO_BELL = 7, BOWSER_SUIT = 8, MAGIC_LAMP = 9}
M.ITEM_KEYS = {}
for name, value in pairs(M.ITEM) do M.ITEM_KEYS[value] = name end

-- --- Boards ---

M.BOARD = {WESTERN = 0, PIRATE = 1, HORROR = 2, SPACE = 3, MYSTERY = 4, BOWSER = 5}
M.BOARD_KEYS = {[0] = "WESTERN", "PIRATE", "HORROR", "SPACE", "MYSTERY", "BOWSER"}

-- --- Scenes ---

M.SCENE = {
  BOOT = 0, BOWSER_SLOTS = 1, ROLL_OUT_THE_BARRELS = 2, COFFIN_CONGESTION = 3, HAMMER_SLAMMER = 4,
  GIVE_ME_A_BRAKE = 5, MALLET_GO_ROUND = 6, GRAB_BAG = 7, LAVA_TILE_ISLE = 8, BUMPER_BALLOON_CARS = 9,
  RAKE_EM_IN = 10, DAY_AT_THE_RACES = 11, HOT_ROPE_JUMP = 12, HOT_BOB_OMB = 13, BOWL_OVER = 14, RAINBOW_RUN = 15,
  CRANE_GAME = 16, MOVE_TO_THE_MUSIC = 17, BOB_OMB_BARRAGE = 18, LOOK_AWAY = 19, SHOCK_DROP_OR_ROLL = 20,
  LIGHTS_OUT = 21, FILET_RELAY = 22, ARCHER_IVAL = 23, TOAD_BANDSTAND = 24, BOBSLED_RUN = 25, HANDCAR_HAVOC = 26,
  BALLOON_BURST = 27, SKY_PILOTS = 28, SPEED_HOCKEY = 29, CAKE_FACTORY = 30, DUNGEON_DASH = 31, MAGNET_CARTA = 32,
  FACE_LIFT = 33, SHELL_SHOCKED = 34, CRAZY_CUTTERS = 35, TOAD_IN_THE_BOX = 36, MECHA_MARATHON = 37, ROLL_CALL = 38,
  ABANDON_SHIP = 39, PLATFORM_PERIL = 40, TOTEM_POLE_POUND = 41, BUMPER_BALLS = 42, BOMBS_AWAY = 43,
  TIPSY_TOURNEY = 44, HONEYCOMB_HAVOC = 45, HEXAGON_HEAT = 46, SKATEBOARD_SCAMPER = 47, SLOT_CAR_DERBY = 48,
  SHY_GUY_SAYS = 49, SNEAK_N_SNORE = 50, DRIVERS_ED = 51, CHANCE_TIME = 52, LOONEY_LUMBERJACKS = 53,
  DIZZY_DANCING = 54, TILE_DRIVER = 55, QUICKSAND_CACHE = 56, BOWSERS_BIG_BLAST = 57, TORPEDO_TARGETS = 58,
  DESTRUCTION_DUET = 59, DEEP_SEA_SALVAGE = 60, TRANSITION = 61,
  WESTERN_LAND_BOARD = 62,
  WESTERN_LAND_DUEL = 63, -- Each board's duel: picking the opponent, the wager, the duel and the payout
  LAST_FIVE_TURNS = 64, PIRATE_LAND_BOARD = 65, PIRATE_LAND_DUEL = 66, HORROR_LAND_BOARD = 67, HORROR_LAND_DUEL = 68,
  SPACE_LAND_BOARD = 69, SPACE_LAND_DUEL = 70, MYSTERY_LAND_BOARD = 71, MYSTERY_LAND_DUEL = 72,
  BOWSER_LAND_BOARD = 73, BOWSER_LAND_DUEL = 74, RULES_LAND = 77, FINAL_RESULTS = 81, FINISH_BOARD = 82,
  BOWSER_EVENT = 83, START_BOARD = 85, OPENING_CREDITS = 87, GAME_SETUP = 88, MAIN_MENU = 91, MINIGAME_LAND = 92,
  MINIGAME_PARK = 93, MINIGAME_RULES_2 = 95, MINIGAME_RULES = 96, TITLE_SCREEN = 98, FINAL_MINIGAME_COASTER = 109,
  MINIGAME_COASTER = 110, BATTLE_GAME_RESULTS = 111, MINIGAME_RESULTS = 112, MESSAGE_TEST = 113, CREDITS = 114,
}
M.SCENE_NAMES = {}
for name, value in pairs(M.SCENE) do M.SCENE_NAMES[value] = name end

local SCENE = M.SCENE

local BOARD_SCENES = {}
for _, s in ipairs({SCENE.WESTERN_LAND_BOARD, SCENE.PIRATE_LAND_BOARD, SCENE.HORROR_LAND_BOARD, SCENE.SPACE_LAND_BOARD,
                    SCENE.MYSTERY_LAND_BOARD, SCENE.BOWSER_LAND_BOARD}) do
  BOARD_SCENES[s] = true
end

-- The scenes around the board that change scores. The wager is taken and the pot paid out in the duel scenes (by
-- func_8005DCC8, which adds to a player's coins), so teammates get the duel's coins there. The duelist's teammates
-- have no coins until then, so they can't be picked (see mp_lib's mp_team_duels).
local SCORE_SCENES = {}
for _, s in ipairs({SCENE.CHANCE_TIME, SCENE.FINISH_BOARD, SCENE.BOWSER_EVENT, SCENE.START_BOARD,
                    SCENE.BATTLE_GAME_RESULTS, SCENE.MINIGAME_RESULTS, SCENE.WESTERN_LAND_DUEL, SCENE.PIRATE_LAND_DUEL,
                    SCENE.HORROR_LAND_DUEL, SCENE.SPACE_LAND_DUEL, SCENE.MYSTERY_LAND_DUEL, SCENE.BOWSER_LAND_DUEL}) do
  SCORE_SCENES[s] = true
end

-- The duel scene of each board
M.DUEL_SCENES = {[SCENE.WESTERN_LAND_DUEL] = 0, [SCENE.PIRATE_LAND_DUEL] = 1, [SCENE.HORROR_LAND_DUEL] = 2,
                 [SCENE.SPACE_LAND_DUEL] = 3, [SCENE.MYSTERY_LAND_DUEL] = 4, [SCENE.BOWSER_LAND_DUEL] = 5}

function M.is_board_scene(scene)
  return BOARD_SCENES[scene or M.data.currentScene] == true
end

function M.is_score_scene(scene)
  scene = scene or M.data.currentScene
  return SCORE_SCENES[scene] == true or M.is_board_scene(scene)
end

function M.is_minigame_scene(scene)
  scene = scene or M.data.currentScene
  return SCENE.BOWSER_SLOTS <= scene and scene <= SCENE.DEEP_SEA_SALVAGE
end

-- --- Minigames ---

-- The kinds of minigames
M.MINIGAME_TYPE = {ONE_V_THREE = 0, TWO_V_TWO = 1, FOUR_PLAYER = 2, BATTLE = 3, DUEL = 4, ITEM = 5, SPECIAL = 6}
M.MINIGAME_TYPE_NAMES = {[0] = "ONE_V_THREE", "TWO_V_TWO", "FOUR_PLAYER", "BATTLE", "DUEL", "ITEM", "SPECIAL"}

-- The minigames (by the numbers the roulette and the unlock flags use, in their order): {number, key, name, type}
local T = M.MINIGAME_TYPE
local O, W, F, B, D, I, X = T.ONE_V_THREE, T.TWO_V_TWO, T.FOUR_PLAYER, T.BATTLE, T.DUEL, T.ITEM, T.SPECIAL
M.MINIGAMES = {
  {1, "BOWSER_SLOTS", "Bowser Slots", I}, {2, "ROLL_OUT_THE_BARRELS", "Roll Out the Barrels", I},
  {3, "COFFIN_CONGESTION", "Coffin Congestion", I}, {4, "HAMMER_SLAMMER", "Hammer Slammer", I},
  {5, "GIVE_ME_A_BRAKE", "Give Me a Brake!", I}, {6, "MALLET_GO_ROUND", "Mallet-Go-Round", I},
  {7, "GRAB_BAG", "Grab Bag", B}, {8, "BUMPER_BALLOON_CARS", "Bumper Balloon Cars", B},
  {9, "RAKE_EM_IN", "Rakin' 'em In", B}, {11, "DAY_AT_THE_RACES", "Day at the Races", B},
  {12, "FACE_LIFT", "Face Lift", B}, {13, "CRAZY_CUTTERS", "Crazy Cutters", B}, {14, "HOT_BOB_OMB", "Hot Bob-omb", B},
  {15, "BOWL_OVER", "Bowl Over", O}, {16, "RAINBOW_RUN", "Rainbow Run", O}, {17, "CRANE_GAME", "Crane Game", O},
  {18, "MOVE_TO_THE_MUSIC", "Move to the Music", O}, {19, "BOB_OMB_BARRAGE", "Bob-omb Barrage", O},
  {20, "LOOK_AWAY", "Look Away", O}, {21, "SHOCK_DROP_OR_ROLL", "Shock, Drop or Roll", O},
  {22, "LIGHTS_OUT", "Lights Out", O}, {23, "FILET_RELAY", "Filet Relay", O}, {24, "ARCHER_IVAL", "Archer-ival", O},
  {26, "TOAD_BANDSTAND", "Toad Bandstand", W}, {27, "BOBSLED_RUN", "Bobsled Run", W},
  {28, "HANDCAR_HAVOC", "Handcar Havoc", W}, {30, "BALLOON_BURST", "Balloon Burst", W},
  {31, "SKY_PILOTS", "Sky Pilots", W}, {32, "SPEED_HOCKEY", "Speed Hockey", W}, {33, "CAKE_FACTORY", "Cake Factory", W},
  {35, "DUNGEON_DASH", "Dungeon Dash", W}, {36, "MAGNET_CARTA", "Magnet Carta", W},
  {37, "LAVA_TILE_ISLE", "Lava Tile Isle", F}, {38, "HOT_ROPE_JUMP", "Hot Rope Jump", F},
  {39, "SHELL_SHOCKED", "Shell Shocked", F}, {40, "TOAD_IN_THE_BOX", "Toad in the Box", F},
  {41, "MECHA_MARATHON", "Mecha-Marathon", F}, {42, "ROLL_CALL", "Roll Call", F},
  {43, "ABANDON_SHIP", "Abandon Ship", F}, {44, "PLATFORM_PERIL", "Platform Peril", F},
  {45, "TOTEM_POLE_POUND", "Totem Pole Pound", F}, {46, "BUMPER_BALLS", "Bumper Balls", F},
  {48, "BOMBS_AWAY", "Bombs Away", F}, {49, "TIPSY_TOURNEY", "Tipsy Tourney", F},
  {50, "HONEYCOMB_HAVOC", "Honeycomb Havoc", F}, {51, "HEXAGON_HEAT", "Hexagon Heat", F},
  {52, "SKATEBOARD_SCAMPER", "Skateboard Scamper", F}, {53, "SLOT_CAR_DERBY", "Slot Car Derby", F},
  {54, "SHY_GUY_SAYS", "Shy Guy Says", F}, {55, "SNEAK_N_SNORE", "Sneak 'n' Snore", F},
  {57, "DRIVERS_ED", "Driver's Ed", X}, {58, "CHANCE_TIME", "Chance Time", X},
  {59, "QUICK_DRAW_CORKS", "Quick Draw Corks", D}, {60, "SABER_SLASHES", "Saber Slashes", D},
  {61, "MUSHROOM_BREW", "Mushroom Brew", D}, {62, "TIME_BOMB", "Time Bomb", D},
  {63, "PSYCHIC_SAFARI", "Psychic Safari", D}, {64, "ROCK_PAPER_MARIO", "Rock, Paper, Mario", D},
  {65, "BOWSERS_BIG_BLAST", "Bowser's Big Blast", B}, {66, "LOONEY_LUMBERJACKS", "Looney Lumberjacks", W},
  {67, "TORPEDO_TARGETS", "Torpedo Targets", W}, {68, "DESTRUCTION_DUET", "Destruction Duet", W},
  {69, "DIZZY_DANCING", "Dizzy Dancing", F}, {70, "TILE_DRIVER", "Tile Driver", F},
  {71, "QUICKSAND_CACHE", "Quicksand Cache", O}, {72, "DEEP_SEA_SALVAGE", "Deep Sea Salvage", F},
}
M.MINIGAME = {}       -- key -> number
M.MINIGAME_KEYS = {}  -- number -> key
M.MINIGAME_NAMES = {} -- number -> name (the settings')
M.MINIGAME_NAMED = {} -- name (the settings') -> number
local TYPES = {}
for _, g in ipairs(M.MINIGAMES) do
  M.MINIGAME[g[2]] = g[1]
  M.MINIGAME_KEYS[g[1]] = g[2]
  M.MINIGAME_NAMES[g[1]] = g[3]
  M.MINIGAME_NAMED[g[3]] = g[1]
  TYPES[g[1]] = g[4]
end

-- A minigame's type (SPECIAL for a number that isn't one)
function M.minigame_type(game)
  return TYPES[game] or T.SPECIAL
end

-- The minigames of a type, in the game's order
function M.minigames_of(type)
  local games = {}
  for _, g in ipairs(M.MINIGAMES) do
    if g[4] == type then games[#games + 1] = g[1] end
  end
  return games
end

-- Each board's duel and Item Space minigames, by board (the game's tables at 0x800CCD54 and 0x800CCCFC)
local G = M.MINIGAME
M.DUEL_MINIGAMES = {[0] = G.QUICK_DRAW_CORKS, G.SABER_SLASHES, G.MUSHROOM_BREW, G.TIME_BOMB, G.PSYCHIC_SAFARI,
                     G.ROCK_PAPER_MARIO}
M.ITEM_MINIGAMES = {[0] = G.GIVE_ME_A_BRAKE, G.ROLL_OUT_THE_BARRELS, G.COFFIN_CONGESTION, G.HAMMER_SLAMMER,
                     G.MALLET_GO_ROUND, G.BOWSER_SLOTS}

-- --- Bonus stars ---

M.BONUS = {MINIGAME = 0, COIN = 1, HAPPENING = 2, RED = 3, BLUE = 4, CHANCE = 5, BOWSER = 6, BATTLE = 7, ITEM = 8,
           BANK = 9, LUCKY = 10}
M.BONUS_KEYS = {[0] = "MINIGAME", "COIN", "HAPPENING", "RED", "BLUE", "CHANCE", "BOWSER", "BATTLE", "ITEM", "BANK",
                "LUCKY"}

-- A player's Lucky Space count (lucky_spaces': 0 without it)
function M.lucky_space_count(i)
  local s = state_of("lucky_spaces")
  return s and s.counts[i + 1] or 0
end

-- A player's stat for a bonus star (the most of it wins)
function M.bonus_stat(i, type)
  local p = M.players[i]
  local BT = M.BONUS
  if type == BT.MINIGAME then return p.minigameCoins end
  if type == BT.COIN then return p.maxCoins end
  if type == BT.HAPPENING then return p.happeningSpaces end
  if type == BT.RED then return p.redSpaces end
  if type == BT.BLUE then return p.blueSpaces end
  if type == BT.CHANCE then return p.chanceSpaces end
  if type == BT.BOWSER then return p.bowserSpaces end
  if type == BT.BATTLE then return p.battleSpaces end
  if type == BT.ITEM then return p.itemSpaces end
  if type == BT.BANK then return p.bankSpaces end
  if type == BT.LUCKY then return M.lucky_space_count(i) end
  error("no bonus star type " .. tostring(type))
end

-- --- Items, for the bingo page ---

-- The items a player has: carry_three_items' (with it on), or the game's slot
function M.items_of(i)
  if config.carry_three_items and state_of("carry_three_items") then
    local items = {}
    for k, item in ipairs(state_of("carry_three_items").items[i + 1]) do items[k] = item end
    return items
  end
  return {M.players[i].item}
end

-- Whether a player can't get another item
function M.items_full(i)
  if i == nil then return true end
  if config.carry_three_items and state_of("carry_three_items") then
    return #state_of("carry_three_items").items[i + 1] >= (mp.is_cpu(i) and 1 or 3)
  end
  return M.players[i].item ~= M.ITEM.NONE
end

-- (for mp_lib's send_player_info) "items" (item names) and "itemSlots" (how many a player can have)
function M.add_player_items(i, message)
  local names = {}
  -- (as a correction's items: an empty slot isn't an item)
  for _, item in ipairs(M.items_of(i)) do
    if item ~= M.ITEM.NONE then names[#names + 1] = M.ITEM_KEYS[item] or tostring(item) end
  end
  message.items = names
  message.itemSlots = config.carry_three_items and 3 or 1
end

-- (for mp_lib's bingo corrections) sets a player's items from item names ("MUSHROOM"), or returns false (changing
-- nothing) if one isn't an item. With carry_three_items, they're the player's three (the game's own slot stays empty:
-- carry_three_items hands them out); without, a player has one at most.
function M.override_items(i, names)
  local items = {}
  for k, name in ipairs(names) do
    local item = M.ITEM[name]
    if item == nil or item == M.ITEM.NONE then return false end
    items[k] = item
  end
  if config.carry_three_items and state_of("carry_three_items") then
    state_of("carry_three_items").items[i + 1] = items
  else
    if #items > 1 then return false end
    M.players[i].item = items[1] or M.ITEM.NONE
  end
  return true
end

mp.register(M, ...)

return M
