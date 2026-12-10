-- Mario Party (US): where the game keeps what the features use, the game's data, and its scenes. It registers the game with the
-- shared mp_lib package (see its init.lua), whose mp_* modules have the features every Mario Party game has.
--
-- Its interface, what other packages (yours or someone else's) can rely on, is listed here: it only grows, and each
-- time it does, the manifest's version goes up (a package that needs the addition requires
-- {"marioparty1", version = N}). Everything else in it is the package's own, and can change.
--   The game, as mp_lib has it (see mp_lib's init.lua): data, players, panels, SCENE, SCENE_NAMES, is_board_scene,
--   is_score_scene, is_minigame_scene, last_character, temp_heap, RANDOM_BYTE_RETURN, name
--   Spaces: SPACE, SPACE_NAMES, space(i), is_solid(type)
--   Minigames: MINIGAME_TYPE, MINIGAME_TYPE_NAMES, MINIGAMES, MINIGAME, MINIGAME_KEYS, MINIGAME_NAMED,
--   minigames_of(type)
--   Bonus stars: BONUS, BONUS_KEYS, bonus_stat(...)
local mp = require "mp_lib"

local M = {}

-- --- The game's data ---

M.SPACE = {INVISIBLE = 0, BLUE = 1, RED = 2, MINIGAME = 3, HAPPENING = 4, STAR = 5, CHANCE = 6, START = 7,
           MUSHROOM = 8, BOWSER = 9}
M.SPACE_NAMES = {[0] = "INVISIBLE", "BLUE", "RED", "MINIGAME", "HAPPENING", "STAR", "CHANCE", "START", "MUSHROOM",
                 "BOWSER"}

local Space = struct {
  type = {0x01, "s8"},
  size = 0x20,
}

function M.is_solid(type)
  local SPACE = M.SPACE
  return type == SPACE.BLUE or type == SPACE.RED or type == SPACE.MINIGAME or type == SPACE.HAPPENING or
         type == SPACE.CHANCE or type == SPACE.MUSHROOM or type == SPACE.BOWSER
end

local PlayerData = struct {
  group              = {0x00, "u8"},  -- Which side of a minigame or Chance Time the player is on
  cpuDifficulty1     = {0x01, "u8"},
  cpuDifficulty2     = {0x02, "u8"},
  controller         = {0x03, "u8"},
  character          = {0x04, "s8"},
  flags              = {0x07, "u8"},
  coins              = {0x08, "u16"},
  minigameCoinsToAdd = {0x0A, "s16"}, -- After the minigame
  stars              = {0x0C, "u16"},
  currentChainIndex  = {0x0E, "u16"},
  currentSpaceIndex  = {0x10, "u16"},
  nextChainIndex     = {0x12, "u16"},
  nextSpaceIndex     = {0x14, "u16"},
  poisoned           = {0x16, "u8"},
  color              = {0x17, "u8"},  -- (PANEL_COLOR)
  minigameCoins      = {0x24, "s16"}, -- Won (or lost) in minigames, for the Game Star
  maxCoins           = {0x26, "u16"},
  happeningSpaces    = {0x28, "u8"},
  redSpaces          = {0x29, "u8"},
  blueSpaces         = {0x2A, "u8"},
  minigameSpaces     = {0x2B, "u8"},
  chanceSpaces       = {0x2C, "u8"},
  mushroomSpaces     = {0x2D, "u8"},
  bowserSpaces       = {0x2E, "u8"},
  size = 0x30,
}

local PlayerPanel = struct {
  color = {0x03, "u8"}, -- (PANEL_COLOR)
  size = 0x40,
}

M.PLAYER_SIZE, M.PANEL_SIZE = PlayerData.size, PlayerPanel.size

-- The game's random byte routine's return (its jr ra; the delay slot's andi v0, v0, 0xFF keeps v0 a byte)
M.RANDOM_BYTE_RETURN = 0x800175B8

M.data = globals {
  determineTeams        = {0x80054FE4, "u32"}, -- Counts blue/red panels: the minigame type, or -1
  randomState           = {0x800C2FF4, "u32"},
  minigameRouletteSizes = {0x800C4D3C, "u8", 4}, -- By MINIGAME_TYPE
  minigameRoulette      = {0x800D6454, "u8", 5},
  spaceCount            = {0x800D8100, "u16"},
  spaces                = {0x800D8108, "u32"}, -- (Space*)
  -- What the board does once the current space's events are done (func_800587BC(overlay, entrance, fade, sound) asks
  -- for an overlay call): flags (8: call boardRequestOverlay), the fade, whether to play a sound, and the overlay
  boardRequest          = {0x800D86EC, "s16"},
  boardRequestFade      = {0x800D86EE, "s16"},
  boardRequestSound     = {0x800D86F0, "s16"},
  boardRequestOverlay   = {0x800D86F4, "s32"},
  boardRequestEntrance  = {0x800D86F8, "s16"},
  -- Each player's bonus stars, once the board's end has given them: the final results add them to the players'
  -- stars (at 0x800FB0F0), and put the stars back (as they saved them) when the game goes back to the title screen
  bonusStars            = {0x800ED168, "u16", 4},
  currentBoard          = {0x800ED5C2, "s16"}, -- GwSystem.curBoardIndex
  totalTurns            = {0x800ED5C7, "u8"},
  currentTurn           = {0x800ED5C9, "u8"},
  currentPlayerIndex    = {0x800ED5DC, "u16"},
  currentScene          = {0x800F09F4, "u32"},
  booPlayer             = {0x800F9601, "u8"},  -- Boo scene: the player using Boo
  booCpuChoice          = {0x800F9630, "s32"}, -- Boo scene, CPU: 0 coins, 1 stars, 2 nothing (the first menu)
  booCpuVictim          = {0x800F9634, "s32"}, -- Boo scene, CPU: the player to steal from
  chancePlayer1         = {0x801012E0, "u8"},
  chancePlayer2         = {0x801012E1, "u8"},
  chanceOutcome         = {0x801012E2, "u8"},
}

M.players = array(PlayerData, 4, 0x800F32B0)
M.panels = array(PlayerPanel, 4, 0x800D83A8)

-- (the temporary heap: MallocTemp, FreeTemp; Mario Party 1's features don't use it)
M.temp_heap = {alloc = 0x8003B774, free = 0x8003B798}

M.last_character = mp.CHARACTER.DK
M.name = "Mario Party" -- (for mp_lib's warnings)

-- A board space's view (the board's spaces, while one is loaded)
function M.space(i)
  return at(Space, M.data.spaces + i * Space.size)
end

-- --- Scenes ---

M.SCENE = {
  MEMORY_MATCH = 0, -- Also the scene number before the game sets one, at boot
  CHANCE_TIME = 1, SLOT_MACHINE = 2, BURIED_TREASURE = 3, TREASURE_DIVERS = 4, SHELL_GAME = 5, UNUSED_MINIGAME_0 = 6,
  HOT_BOB_OMB = 7, UNUSED_MINIGAME_1 = 8, PIPE_MAZE = 9, GHOST_GUESS = 10, MUSICAL_MUSHROOM = 11, PEDAL_POWER = 12,
  CRAZY_CUTTER = 13, FACE_LIFT = 14, WHACK_A_PLANT = 15, BASH_N_CASH = 16, BOWL_OVER = 17, GROUND_POUND = 18,
  BALLOON_BURST = 19, COIN_BLOCK_BLITZ = 20, COIN_BLOCK_BASH = 21, SKATEBOARD_SCAMPER = 22, BOX_MOUNTAIN_MAYHEM = 23,
  PLATFORM_PERIL = 24, TEETERING_TOWERS = 25, MUSHROOM_MIX_UP = 26, HAMMER_DROP = 27, GRAB_BAG = 28, BOBSLED_RUN = 29,
  BUMPER_BALLS = 30, TIGHTROPE_TREACHERY = 31, KNOCK_BLOCK_TOWER = 32, TIPSY_TOURNEY = 33, BOMBS_AWAY = 34,
  CRANE_GAME = 35, COIN_SHOWER_FLOWER = 36, SLOT_CAR_DERBY = 37, MARIO_BANDSTAND = 38, DESERT_DASH = 39,
  SHY_GUY_SAYS = 40, LIMBO_DANCE = 41, BOMBSKETBALL = 42, CAST_AWAYS = 43, KEY_PA_WAY = 44, RUNNING_OF_THE_BULB = 45,
  HOT_ROPE_JUMP = 46, HANDCAR_HAVOC = 47, DEEP_SEA_DIVERS = 48, PIRANHAS_PURSUIT = 49, TUG_O_WAR = 50,
  PADDLE_BATTLE = 51, BUMPER_BALL_MAZE = 52,
  DKS_JUNGLE_ADVENTURE = 54, PEACHS_BIRTHDAY_CAKE = 55, YOSHIS_TROPICAL_ISLAND = 56, WARIOS_BATTLE_CANYON = 57,
  LUIGIS_ENGINE_ROOM = 58, MARIOS_RAINBOW_CASTLE = 59, BOWSERS_MAGMA_MOUNTAIN = 60, ETERNAL_STAR = 61,
  LAST_FIVE_TURNS = 63, FINAL_RESULTS_2 = 64, BOARD_WINNER = 65, FINISH_BOARD = 66,
  FINISH_BOARD_NO_STARS = 67, -- Instead of FINISH_BOARD when nobody has a Star
  TOAD = 68,
  CALLED_BOWSER = 69, -- "You called, so I have come": Bowser takes 20 Coins
  BOWSER = 70,
  PATH_TOLL = 71, -- 10 Coins to go down a path
  BOWSER_VISIT_DK = 72, BOWSER_VISIT_PEACH = 73, GOOMBA_PEACH = 74, FLOWER_LOTTERY_PEACH = 75,
  PIRANHA_PLANT_PEACH = 76, THWOMP_TOLL_YOSHI = 77,
  TOAD_BOWSER_SWAP_YOSHI = 78, -- Bowser and Toad swap places
  BOWSER_VISIT_YOSHI = 79,
  LOAD_CANNON_WARIO = 80, -- Loading the cannon
  BOB_OMB = 81, SHY_GUY = 82, BOWSER_VISIT_WARIO = 83, BOWSER_VISIT_LUIGI = 84, DOORS_LUIGI = 85,
  TOAD_BOWSER_SWAP_MARIO = 86, -- Bowser and Toad swap places
  BOWSER_VISIT_MARIO = 87,
  BOWSER_VISIT_MAGMA_MOUNTAIN_2 = 89, -- The decomp names this one Bowser's visit too
  SHORTCUT_MAGMA_MOUNTAIN = 90, BOWSER_VISIT_MAGMA_MOUNTAIN = 91, HAPPENING_ETERNAL_STAR = 92,
  BOWSER_VISIT_ETERNAL_STAR = 93, STAR_ETERNAL_STAR = 94, KOOPA = 95,
  SPECIAL_BONUS = 96, -- "You get a special bonus": 20 Coins
  OPENING = 97, START_BOARD = 98, STAFF_CREDITS = 99, FINAL_RESULTS = 100, BOO = 101, LOGOS = 102, LOGOS_2 = 103,
  SAVE_DATA_CORRUPTED = 104, MUSHROOM_VILLAGE = 105, GAME_SETUP = 106, MINIGAME_HOUSE = 107, MUSHROOM_SHOP = 108,
  MUSHROOM_BANK = 109, OPTIONS_HOUSE = 110, MINIGAME_RULES = 111, TESTING_ROOM = 112, MINIGAME_ISLAND = 113,
  MINIGAME_ISLAND_2 = 114, MINIGAME_ISLAND_FINISH = 119, MINIGAME_ISLAND_START = 120, DEBUG_RANDOM_PLAY = 122,
  MINIGAME_STADIUM_GAME_RESULTS = 123, MINIGAME_RESULTS = 124,
  MINIGAME_ISLAND_MISS = 125, -- Losing a Minigame Island game
  DEBUG_SEQUENTIAL_PLAY = 126, MINIGAME_STADIUM_START = 127, MINIGAME_STADIUM_RESULTS = 128, TITLE_SCREEN = 129,
  MINIGAME_STADIUM_START_2 = 130, DEBUG_MINIGAME_MENU = 131,
}
M.SCENE_NAMES = {}
for name, value in pairs(M.SCENE) do M.SCENE_NAMES[value] = name end

local SCENE = M.SCENE

local BOARD_SCENES = {}
for _, s in ipairs({SCENE.DKS_JUNGLE_ADVENTURE, SCENE.PEACHS_BIRTHDAY_CAKE, SCENE.YOSHIS_TROPICAL_ISLAND,
                    SCENE.WARIOS_BATTLE_CANYON, SCENE.LUIGIS_ENGINE_ROOM, SCENE.MARIOS_RAINBOW_CASTLE,
                    SCENE.BOWSERS_MAGMA_MOUNTAIN, SCENE.ETERNAL_STAR}) do
  BOARD_SCENES[s] = true
end

-- Board events that change the current player's coins or stars (and only theirs; the Piranha Plant moves a Star to
-- the player who planted it), and the scenes around the board that do
local SCORE_SCENES = {}
for _, s in ipairs({SCENE.FINISH_BOARD, SCENE.FINISH_BOARD_NO_STARS, SCENE.CALLED_BOWSER, SCENE.PATH_TOLL,
                    SCENE.BOWSER_VISIT_DK, SCENE.BOWSER_VISIT_PEACH, SCENE.GOOMBA_PEACH, SCENE.FLOWER_LOTTERY_PEACH,
                    SCENE.PIRANHA_PLANT_PEACH, SCENE.THWOMP_TOLL_YOSHI, SCENE.BOWSER_VISIT_YOSHI,
                    SCENE.BOWSER_VISIT_WARIO, SCENE.BOWSER_VISIT_LUIGI, SCENE.DOORS_LUIGI, SCENE.BOWSER_VISIT_MARIO,
                    SCENE.SHORTCUT_MAGMA_MOUNTAIN, SCENE.BOWSER_VISIT_MAGMA_MOUNTAIN, SCENE.BOWSER_VISIT_ETERNAL_STAR,
                    SCENE.STAR_ETERNAL_STAR, SCENE.SPECIAL_BONUS, SCENE.TOAD, SCENE.BOWSER, SCENE.BOB_OMB,
                    SCENE.SHY_GUY, SCENE.KOOPA, SCENE.BOO, SCENE.START_BOARD, SCENE.CHANCE_TIME,
                    SCENE.MINIGAME_RESULTS}) do
  SCORE_SCENES[s] = true
end

function M.is_board_scene(scene)
  return BOARD_SCENES[scene or M.data.currentScene] == true
end

function M.is_score_scene(scene)
  scene = scene or M.data.currentScene
  return SCORE_SCENES[scene] == true or M.is_board_scene(scene)
end

function M.is_minigame_scene(scene)
  scene = scene or M.data.currentScene
  return scene == SCENE.MEMORY_MATCH or (SCENE.SLOT_MACHINE <= scene and scene <= SCENE.BUMPER_BALL_MAZE)
end

-- The bonus stars are given in scene FINISH_BOARD, or FINISH_BOARD_NO_STARS when nobody has a Star yet (a copy of it,
-- at other addresses)
function M.is_bonus_scene()
  local scene = M.data.currentScene
  return scene == SCENE.FINISH_BOARD or scene == SCENE.FINISH_BOARD_NO_STARS
end

-- --- Minigames ---

-- The game's minigame types (its roulette's categories, in its own order)
M.MINIGAME_TYPE = {FOUR_PLAYER = 0, ONE_V_THREE = 1, TWO_V_TWO = 2, ONE_PLAYER = 3} -- (ONE_PLAYER: Minigame Spaces)
M.MINIGAME_TYPE_NAMES = {[0] = "FOUR_PLAYER", "ONE_V_THREE", "TWO_V_TWO", "ONE_PLAYER"}

-- The minigames the board roulettes can show (their lists are at 0x800CAD38), by the roulette's numbers, in their
-- order. These aren't the scene numbers. A minigame's name is message 804 + its number. {number, key, name, type}
local F, O, T, P = 0, 1, 2, 3
M.MINIGAMES = {
  {1, "MEMORY_MATCH", "Memory Match", P}, {3, "SLOT_MACHINE", "Slot Machine", P},
  {4, "BURIED_TREASURE", "Buried Treasure", F}, {5, "TREASURE_DIVERS", "Treasure Divers", F},
  {6, "SHELL_GAME", "Shell Game", P}, {8, "HOT_BOB_OMB", "Hot Bob-omb", F}, {10, "PIPE_MAZE", "Pipe Maze", O},
  {11, "GHOST_GUESS", "Ghost Guess", P}, {12, "MUSICAL_MUSHROOM", "Musical Mushroom", F},
  {13, "PEDAL_POWER", "Pedal Power", P}, {14, "CRAZY_CUTTER", "Crazy Cutter", F}, {15, "FACE_LIFT", "Face Lift", F},
  {16, "WHACK_A_PLANT", "Whack-a-Plant", P}, {17, "BASH_N_CASH", "Bash 'n' Cash", O},
  {18, "BOWL_OVER", "Bowl Over", O}, {19, "GROUND_POUND", "Ground Pound", P},
  {20, "BALLOON_BURST", "Balloon Burst", F}, {21, "COIN_BLOCK_BLITZ", "Coin Block Blitz", F},
  {22, "COIN_BLOCK_BASH", "Coin Block Bash", O}, {23, "SKATEBOARD_SCAMPER", "Skateboard Scamper", F},
  {24, "BOX_MOUNTAIN_MAYHEM", "Box Mountain Mayhem", F}, {25, "PLATFORM_PERIL", "Platform Peril", F},
  {26, "TEETERING_TOWERS", "Teetering Towers", P}, {27, "MUSHROOM_MIX_UP", "Mushroom Mix-Up", F},
  {29, "GRAB_BAG", "Grab Bag", F}, {30, "BOBSLED_RUN", "Bobsled Run", T}, {31, "BUMPER_BALLS", "Bumper Balls", F},
  {32, "TIGHTROPE_TREACHERY", "Tightrope Treachery", O}, {33, "KNOCK_BLOCK_TOWER", "Knock Block Tower", P},
  {34, "TIPSY_TOURNEY", "Tipsy Tourney", F}, {35, "BOMBS_AWAY", "Bombs Away", F}, {36, "CRANE_GAME", "Crane Game", O},
  {38, "SLOT_CAR_DERBY", "Slot Car Derby", F}, {39, "MARIO_BANDSTAND", "Mario Bandstand", F},
  {40, "DESERT_DASH", "Desert Dash", T}, {41, "SHY_GUY_SAYS", "Shy Guy Says", F}, {42, "LIMBO_DANCE", "Limbo Dance", P},
  {43, "BOMBSKETBALL", "Bombsketball", T}, {44, "CAST_AWAYS", "Cast Aways", F}, {45, "KEY_PA_WAY", "Key-pa-Way", F},
  {46, "RUNNING_OF_THE_BULB", "Running of the Bulb", F}, {47, "HOT_ROPE_JUMP", "Hot Rope Jump", F},
  {48, "HANDCAR_HAVOC", "Handcar Havoc", T}, {50, "DEEP_SEA_DIVERS", "Deep Sea Divers", T},
  {51, "PIRANHAS_PURSUIT", "Piranha's Pursuit", O}, {52, "TUG_O_WAR", "Tug o' War", O},
  {53, "PADDLE_BATTLE", "Paddle Battle", O}, {55, "COIN_SHOWER_FLOWER", "Coin Shower Flower", O},
  {56, "HAMMER_DROP", "Hammer Drop", F},
}
M.MINIGAME = {}       -- key -> number
M.MINIGAME_KEYS = {}  -- number -> key
M.MINIGAME_TYPES = {} -- number -> type
M.MINIGAME_NAMED = {} -- name (the settings') -> number
for _, g in ipairs(M.MINIGAMES) do
  M.MINIGAME[g[2]] = g[1]
  M.MINIGAME_KEYS[g[1]] = g[2]
  M.MINIGAME_TYPES[g[1]] = g[4]
  M.MINIGAME_NAMED[g[3]] = g[1]
end

-- The minigames of a type, in the game's order
function M.minigames_of(type)
  local games = {}
  for _, g in ipairs(M.MINIGAMES) do
    if g[4] == type then games[#games + 1] = g[1] end
  end
  return games
end

-- --- Bonus stars ---

M.BONUS = {MINIGAME = 0, COIN = 1, HAPPENING = 2, RED = 3, BLUE = 4, MINIGAME_SPACE = 5, CHANCE = 6, MUSHROOM = 7,
           BOWSER = 8}
M.BONUS_KEYS = {[0] = "MINIGAME", "COIN", "HAPPENING", "RED", "BLUE", "MINIGAME_SPACE", "CHANCE", "MUSHROOM",
                "BOWSER"}

-- A player's stat for a bonus star (the most of it wins). The Game Star's is the minigame coins, signed as the game
-- compares them, as a 32-bit number (a negative total is a big number here, and "above
-- zero" when the random bonus stars are picked).
function M.bonus_stat(i, type)
  local p = M.players[i]
  local B = M.BONUS
  if type == B.MINIGAME then return p.minigameCoins & 0xFFFFFFFF end
  if type == B.COIN then return p.maxCoins end
  if type == B.HAPPENING then return p.happeningSpaces end
  if type == B.RED then return p.redSpaces end
  if type == B.BLUE then return p.blueSpaces end
  if type == B.MINIGAME_SPACE then return p.minigameSpaces end
  if type == B.CHANCE then return p.chanceSpaces end
  if type == B.MUSHROOM then return p.mushroomSpaces end
  if type == B.BOWSER then return p.bowserSpaces end
  error("no bonus star type " .. tostring(type))
end

-- --- Blocks ---

M.BLOCK = {PLUS = 0x00, MINUS = 0x01, SPEED = 0x02, SLOW = 0x03, WARP = 0x04, NORMAL = 0xFF}

mp.register(M, ...)

return M
