-- Mario Party 3 (US): where the game keeps what the features use, the game's data, its scenes, and what its features
-- share (the board's messages, global message windows, the text helpers). It registers the game with the shared mp_lib package (see
-- its init.lua), whose mp_* modules have the features every Mario Party game has.
--
-- The package matches any ROM named MarioParty3 (custom boards made with PartyPlanner64 are US ROMs with a board
-- replaced), so the features check that the main code is the US version's (M.is_us()): on other versions the scene
-- tests are all false (M.scene() is -1), which keeps every feature's hooks from doing anything, and a warning says so
-- when the game boots. (widescreen checks its own CRC-32 of the main code.)
--
-- Its interface, what other packages (yours or someone else's) can rely on, is listed here: it only grows, and each
-- time it does, the manifest's version goes up (a package that needs the addition requires
-- {"marioparty3", version = N}). Everything else in it is the package's own, and can change.
--   The game, as mp_lib has it (see mp_lib's init.lua): data, players, panels, SCENE, SCENE_NAMES, is_board_scene,
--   is_score_scene, is_minigame_scene, is_known_version, last_character, temp_heap, RANDOM_BYTE_RETURN,
--   add_player_items, override_items
--   The version and the board: is_us(), scene(), is_party_board_scene(...), custom_board(...), remaining_turns()
--   Spaces: SPACE, space(i), is_solid(type)
--   v4: Automatic Marking (event_log) and AI Players (ai_decide) are part of this package.
--   v2: marioparty3.mp3_extra_spaces.register_type(def) and type_id(name). See docs/mario-party-3.md.
--   Items: ITEM, ITEM_KEYS, is_rare(item), is_common(item)
--   Minigames: MINIGAME_TYPE, MINIGAME_TYPE_NAMES, MINIGAMES, MINIGAME, MINIGAME_KEYS, MINIGAME_NAMED,
--   minigame_type(...), minigames_of(type)
--   Bonus stars: BONUS, BONUS_KEYS, bonus_stat(...)
local mp = require "mp_lib"

local M = {}

local S = state {
  lucky_counts = {0, 0, 0, 0}, -- Each player's Lucky Space count (player i at i + 1; see lucky_spaces)
  message_id = 0,              -- The message being loaded
  message_replacement = nil,   -- ... and the text (game bytes) it's loaded with instead, or nil
  warned = false,              -- Whether the version warning was given
}

-- --- The screen (widescreen.lua, sharper_custom_board_maps.lua, turn_counter.lua) ---

-- 320x240, or 424x240 with widescreen
M.SCREEN_WIDTH     = 424
M.SCREEN_HEIGHT    = 240
M.OLD_SCREEN_WIDTH = 320

-- --- The game's functions ---

M.TEMP_ALLOC = 0x80035934 -- HuMemMemoryAllocTemp(size): memory from the temporary heap (0 if there's no room)
M.TEMP_FREE  = 0x80035958 -- HuMemMemoryFreeTemp(address)
M.COPY_ROM   = 0x8004DB14 -- func_8004DB14(rom, address, size): copies from the ROM, and returns once it's copied
M.PLAY_SFX   = 0x8004ACE0 -- PlaySFX(sound, player)

M.temp_heap = {alloc = M.TEMP_ALLOC, free = M.TEMP_FREE}

-- A 16-bit or 32-bit value as a signed one (gpr reads are unsigned)
function M.s16(v) return ((v & 0xFFFF) ~ 0x8000) - 0x8000 end
function M.s32(v) return ((v & 0xFFFFFFFF) ~ 0x80000000) - 0x80000000 end
function M.s8(v) return ((v & 0xFF) ~ 0x80) - 0x80 end

-- --- The version ---

-- Words of the US version's main code (custom boards have them too) that the features' hooks rely on: the message
-- loader's, HuPrcVSleep's neighbor's, and the button reading's. Widescreen doesn't change them.
local US_CODE = {{0x800364DC, 0x27BDFFB8}, {0x80036574, 0x0220A021}, {0x800365BC, 0x0C00D622},
                 {0x80009A1C, 0xA4E20000}}

-- Whether the main code in memory is the US version's (false before the game boots)
M.MAIN_CODE = US_CODE
local us_code = mem.word_check and mem.word_check(US_CODE)
function M.is_us()
  if us_code then return us_code() end
  for _, w in ipairs(US_CODE) do
    if mem.u32(w[1]) ~= w[2] then return false end
  end
  return true
end

-- (for mp_lib: the shared features do nothing on other versions)
M.is_known_version = M.is_us

-- The US version's instruction words where the features hook its code, call it or jump to it: the main code's, and
-- the overlays' (by the scene each is for; 128 is the boards' shared code). The manifest matches any ROM named
-- MarioParty3: PartyPlanner64 boards replace the boards' own overlays (none of these: the features find what they
-- hook there by its code), and other ROMs can change any code. So each feature's hooks check the words where they
-- act, with mp.known_code (after their scene checks: other overlays load at the same addresses), and do nothing where
-- they aren't these. Where widescreen changes a hooked word's immediate (FINAL_RESULTS' 0x80108208 and 0x8010941C),
-- the word after it is checked.
local US_CODE = {
  -- Main code
  [0x80009A1C] = 0xA4E20000, [0x8003592C] = 0x03E00008, [0x80035934] = 0x27BDFFE8, [0x80035958] = 0x27BDFFE8,
  [0x80035C00] = 0x9084C0DE, [0x800364A0] = 0x8E220000, [0x800364DC] = 0x27BDFFB8, [0x80036574] = 0x0220A021,
  [0x800365BC] = 0x0C00D622, [0x80048228] = 0x27BDFFE0, [0x8004ACE0] = 0x27BDFFE8, [0x8004F074] = 0x27BDFFE8,
  [0x80055024] = 0x27BDFFE8, [0x80055294] = 0x00042400, [0x800553A8] = 0x00042400, [0x80055810] = 0x27BDFBB8,
  [0x8005A968] = 0x27BDFFB8, [0x8005A9AC] = 0x3C04800D, [0x8005B43C] = 0x27BDFFD8, [0x8005B63C] = 0x00042400,
  [0x8005BDFC] = 0x00042400, [0x8005BEE0] = 0x27BDFFE0, [0x8005F364] = 0x27BDFFD8, [0x80060394] = 0xAFA50004,
  [0x800039A4] = 0x27BDFFE0, [0x80035AA8] = 0x3C01800D, [0x80035BD8] = 0x27BDFFE0, [0x80048128] = 0x27BDFFE0,
  [0x8004A950] = 0x27BDFFE8, [0x8004A994] = 0x27BDFFE8, [0x8005AF8C] = 0x00008021, [0x8005B6BC] = 0x27BDFFD8,
  [0x8005C060] = 0x27BDFFD0, [0x8006022C] = 0x27BDFFE8,
  -- 128: the boards' shared code
  [0x800D7A9C] = 0x0C015241, [0x800D7AF0] = 0x0C0361E4, [0x800D7B30] = 0x0C015476, [0x800D7F5C] = 0x27BDFF90,
  [0x800D8108] = 0x00141840, [0x800D8238] = 0x0C015241,
  [0x800D8324] = 0x0C035EDB, [0x800D8410] = 0x0C015241, [0x800D8494] = 0x0C0154EA, [0x800D84D4] = 0x0C012A77,
  [0x800E9940] = 0x27BDFFD8,
  [0x800DF120] = 0xAE420054, [0x800DF3C0] = 0x3042000F, [0x800DFE90] = 0xA0222C08, [0x800DFED4] = 0x1490FFD4,
  [0x800DFF40] = 0x1464FFB9, [0x800DFF64] = 0x1062FFB0, [0x800DFF78] = 0x1062FFAB, [0x800EA4F0] = 0x27BDFFD8,
  [0x800EA6F4] = 0x27BDFF38, [0x800EA838] = 0x8C420000, [0x800EA8AC] = 0x8C420000, [0x800EA970] = 0x8C420000,
  [0x800EA830] = 0x00131080, [0x800EA834] = 0x00571021, [0x800EAC60] = 0x8C4212C4, [0x800EAC64] = 0x001319C0,
  [0x800EADB4] = 0x2A620010, [0x800EADBC] = 0x00131080, [0x800EADC0] = 0x97A8007E,
  [0x800EAA3C] = 0x8C420000, [0x800EAC70] = 0x90640000, [0x800EADB8] = 0x1440FE9E, [0x800EC6C8] = 0x27BDFFE8,
  [0x800EC6EC] = 0x27BDFFE8, [0x800EC92C] = 0x27BDFFD8, [0x800ECA38] = 0x27BDFFE8, [0x800ECB14] = 0x27BDFFE8,
  [0x800ECD00] = 0x27BDFFE0, [0x800ECEDC] = 0x03E00008, [0x800EEA50] = 0x03E00008, [0x800EEA78] = 0x14400005,
  [0x800EF0D8] = 0x27BDFFC8, [0x800EF1E0] = 0x8FBF0034, [0x800EF1F8] = 0x03E00008, [0x800F1EC8] = 0x27BDFFD8,
  [0x800F52C4] = 0x27BDFFF0, [0x800FA854] = 0x14400003, [0x800FAB98] = 0x27BDFF38, [0x800FB624] = 0x27BDFF40,
  [0x800FC3C8] = 0x03E00008, [0x800FD1A0] = 0x92420015, [0x800FD1BC] = 0x0C03AF32, [0x800FD20C] = 0x9242000F,
  [0x800FD774] = 0xA242002E, [0x800FE258] = 0x2443FFFF, [0x800FE29C] = 0x0C0387D2, [0x800FE420] = 0x82830003, [0x800FE478] = 0x10400005,
  [0x800FEF1C] = 0x0C03AEB2, [0x80100350] = 0x0C03A6B2, [0x8010067C] = 0x27BDFFE0,
  [0x800DFBA8] = 0x27BDFF68, [0x800E11C0] = 0x27BDFFE0, [0x800EE2DC] = 0x27BDFFC8, [0x800EE9C0] = 0x27BDFFD0,
  [0x800F5644] = 0x27BDFFE8, [0x800DC234] = 0x14400013,
  -- LOG_JAM (19), SLOT_SYNCH (20), MPIQ (33)
  [0x8010896C] = 0x8602001E, [0x80108BCC] = 0x8642001E,
  [0x801071DC] = 0x86420022, [0x801073AC] = 0x9422D91C, [0x80107500] = 0x86420022, [0x8010746C] = 0x8623000A,
  [0x801074D4] = 0x1043002D,
  [0x8010B5B4] = 0xAC620000,
  -- FINISH_BOARD (79), LAST_FIVE_TURNS (81)
  [0x80108470] = 0x0083102A, [0x801084B4] = 0x14440004, [0x80108898] = 0x0083102A, [0x801088DC] = 0x14440004,
  [0x80108CC0] = 0x0083102A, [0x80108D04] = 0x14440004, [0x8010A4C4] = 0x5440FFED, [0x8010A4CC] = 0x0000A821,
  [0x80106A80] = 0x14400003, [0x80106ED4] = 0x00003021, [0x80106EF4] = 0x2405000A, [0x80107260] = 0x14400005,
  -- FINAL_RESULTS (85)
  [0x80107534] = 0x2A62000D, [0x80107568] = 0x0C0154CB, [0x801075A0] = 0x0C015241, [0x80107668] = 0x0040F021,
  [0x8010766C] = 0x2E62000D, [0x8010772C] = 0x3C058011, [0x80108148] = 0x0C03D14A, [0x80108194] = 0x0C00279B,
  [0x8010820C] = 0x0C03D14A, [0x80108910] = 0x1462000A, [0x801089E4] = 0x0C016D0F, [0x80109348] = 0x14400099,
  [0x80109420] = 0x14400021, [0x80109428] = 0x3C018011, [0x80109554] = 0x1462000C,
  -- CHANCE_TIME (106), MINIGAME_RULES (112), BATTLE_GAME_RESULTS (116)
  [0x80105B58] = 0x0C011C58, [0x8010D190] = 0x90420000, [0x8010D5FC] = 0xA02300DD, [0x8010E308] = 0xACC40000,
  [0x8010E568] = 0xACC40010, [0x8010E650] = 0x84421112, [0x8010E684] = 0x90221116, [0x8010F9DC] = 0xACE40000,
  [0x8010FA4C] = 0x84421112, [0x8010FA80] = 0x90221116,
  [0x80106CE8] = 0x3C028011, [0x80106E90] = 0x8FBF0038,
  [0x80105BCC] = 0x3C048011,
}

-- The words (for mp.known_code) at these addresses: {{address, word}, ...}
function M.code(...)
  local words = {}
  for i = 1, select("#", ...) do
    local a = select(i, ...)
    local w = US_CODE[a]
    if w == nil then error(string.format("no US code known at %08X", a), 2) end
    words[i] = {a, w}
  end
  return words
end

-- The words of several lists, as one list
function M.code_of(...)
  local words = {}
  for i = 1, select("#", ...) do
    for _, w in ipairs((select(i, ...))) do words[#words + 1] = w end
  end
  return words
end

-- The words the global message's calls need (see show_global_message)
M.GLOBAL_MESSAGE_CODE = M.code(0x800EC92C, 0x800ECA38, 0x800EC6C8, 0x800EC6EC, 0x80035934, 0x80035958)

-- --- Spaces ---

M.SPACE = {START = 0x00, BLUE = 0x01, RED = 0x02, INVISIBLE = 0x03, HAPPENING = 0x04, CHANCE = 0x05, ITEM = 0x06,
           BANK = 0x07, INVIS_2 = 0x08, BATTLE = 0x09, UNKNOWN_1 = 0x0A, UNKNOWN_2 = 0x0B, BOWSER = 0x0C,
           ARROW = 0x0D, STAR = 0x0E, GAME_GUY = 0x0F}

-- The extra spaces' own types (after the game's): a Lucky Space, and a revealed hidden block (drawn gold)
M.LUCKY = 0x10
M.HIDDEN = 0x11

local Space = struct {
  type = {0x01, "s8"},
  events = {0x20, "u32"}, -- Its events: 8 bytes each (activation, execution type, function), up to one of 0
  size = 0x24,
}
M.SPACE_SIZE = Space.size

function M.is_solid(type)
  local SPACE = M.SPACE
  return type == SPACE.BLUE or type == SPACE.RED or type == SPACE.HAPPENING or type == SPACE.CHANCE or
         type == SPACE.ITEM or type == SPACE.BANK or type == SPACE.BATTLE or type == SPACE.BOWSER or
         type == SPACE.GAME_GUY
end

-- --- Players ---

local PlayerData = struct {
  minigameGroup   = {0x00, "u8"}, -- GwPlayer.group (Game Guy plays with the first member of group 0)
  cpuDifficulty   = {0x01, "u8"},  -- (CPU_DIFFICULTY)
  controller      = {0x02, "u8"},
  character       = {0x03, "s8"},
  flags           = {0x04, "u8"},  -- Bit 0: a computer
  gameCoinsExtra  = {0x06, "u16"}, -- A minigame's coins (also battleCoins: a battle's share of the pot)
  gameCoinsMain   = {0x08, "u16"}, -- (also battleRank: the place in a battle, 0..3)
  coins           = {0x0A, "u16"},
  stars           = {0x0E, "u8"},
  chain           = {0x0F, "s8"},  -- The space they're on (chain, index), the next one, and the previous one
  chainIndex      = {0x10, "s8"},
  nextChain       = {0x11, "s8"},
  nextChainIndex  = {0x12, "s8"},
  prevChain       = {0x15, "s8"},
  prevChainIndex  = {0x16, "s8"},
  directionFlags  = {0x17, "u8"},  -- 0x01: walking backward, 0x80: on a Reverse Mushroom
  items           = {0x18, "s8", 3}, -- (ITEM; NONE = -1, the others packed first)
  color           = {0x1C, "u8"},  -- (PANEL_COLOR)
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
  gameGuySpaces   = {0x34, "u8"},
  size = 0x38,
}

local PlayerPanel = struct {
  color = {0x04, "u8"}, -- (PANEL_COLOR)
  size = 0x6C,
}

M.PLAYER_SIZE, M.PANEL_SIZE = PlayerData.size, PlayerPanel.size
M.PLAYERS = 0x800D1108
M.players = array(PlayerData, 4, M.PLAYERS)
M.panels = array(PlayerPanel, 4, 0x801057E0)

-- All four Game Guy overlays scan GwPlayer.group for the first zero in
-- seat order (US ROM 2FC6FC, 301384, 30D1A8, 30FC20). The turn owner
-- stays the Charm user. Groups are assigned before the rules screen.
function M.game_guy_player()
  for i = 0, 3 do
    if M.players[i].minigameGroup == 0 then return i end
  end
end

M.last_character = mp.CHARACTER.DAISY

-- The game's random byte routine's return (its jr ra; the delay slot's andi v0, v0, 0xFF keeps v0 a byte)
M.RANDOM_BYTE_RETURN = 0x8000B198

M.data = globals {
  randomState                = {0x80097650, "u32"},
  controllerPresent          = {0x800ABF8A, "u8", 4},
  finalPlayerRankOrder       = {0x800CC378, "s16", 4}, -- The players from 1st place
  itemHiddenBlock            = {0x800CC4E4, "u16"},
  battleCoinTotal            = {0x800CC698, "u16"},
  currentBoard               = {0x800CD059, "u8"},
  totalTurns                 = {0x800CD05A, "u8"},
  currentTurn                = {0x800CD05B, "u8"},
  currentPlayerIndex         = {0x800CD067, "u8"},
  currentSpaceIndex          = {0x800CD069, "u8"},
  messageSpeed               = {0x800CD06C, "u8"},
  buttons                    = {0x800CDA7C, "u16", 4}, -- Each controller's buttons pressed this frame
  coinHiddenBlock            = {0x800CE1C4, "u16"},
  currentScene               = {0x800CE200, "u32"},
  starHiddenBlock            = {0x800D124E, "u16"},
  chancePlayer1              = {0x80101780, "u32"},
  chancePlayer2              = {0x80101784, "u32"},
  gamePhaseTable             = {0x80101DE8, "u8", 27}, -- The turns each game phase ends, by the game's length
  minigameRoulette           = {0x80102C08, "u8", 5},
  booRoutinePtr              = {0x80102C58, "u32"},
  spaceCount                 = {0x80105210, "u16"},
  spaces                     = {0x80105214, "u32"}, -- (Space*)
  numberOfRolls              = {0x8010570E, "u8"},
  battlePityCoins            = {0x80108F70, "u32"}, -- A battle's leftover coins
  bowserPlayer               = {0x800CD0B2, "s16"}, -- GwSystem.playerIndexVisitingBowser, only in Bowser's scene
  bowserEventType            = {0x80109568, "s32"},
  mpiqNoJump                 = {0x8010C9E8, "u32", 4},
  itemMinigameItems          = {0x800A11D0, "s16", 5},
  itemMinigameHelpScreenItems = {0x8010D40C, "s8", 5},
  chanceOrder                = {0x8010FE64, "u8", 3},
  chanceCharacter1           = {0x801100DD, "s8"},
  chanceCharacter2           = {0x801100DE, "s8"},
  chancePrize                = {0x801100DF, "s8"},
}

-- A board space's view (the board's spaces, while one is loaded)
function M.space(i)
  return at(Space, M.data.spaces + i * Space.size)
end

-- --- Scenes ---

M.SCENE = {
  BOOT = 0,
  HAND_LINE_AND_SINKER = 1, COCONUT_CONK = 2, SPOTLIGHT_SWIM = 3, BOULDER_BALL = 4, CRAZY_COGS = 5,
  HIDE_AND_SNEAK = 6, RIDICULOUS_RELAY = 7, THWOMP_PULL = 8, RIVER_RAIDERS = 9, TIDAL_TOSS = 10, EATSA_PIZZA = 11,
  BABY_BOWSER_BROADSIDE = 12, PUMP_PUMP_AND_AWAY = 13, HYPER_HYDRANTS = 14, PICKING_PANIC = 15, COSMIC_COASTER = 16,
  PUDDLE_PADDLE = 17, ETCH_N_CATCH = 18, LOG_JAM = 19, SLOT_SYNCH = 20, TREADMILL_GRILL = 21, TOADSTOOL_TITAN = 22,
  ACES_HIGH = 23, BOUNCE_N_TROUNCE = 24, ICE_RINK_RISK = 25, LOCKED_OUT = 26, CHIP_SHOT_CHALLENGE = 27,
  PARASOL_PLUMMET = 28, MESSY_MEMORY = 29, PICTURE_IMPERFECT = 30, MARIOS_PUZZLE_PARTY = 31, THE_BEAT_GOES_ON = 32,
  MPIQ = 33, CURTAIN_CALL = 34, WATER_WHIRLED = 35, FRIGID_BRIDGES = 36, AWFUL_TOWER = 37, CHEEP_CHEEP_CHASE = 38,
  PIPE_CLEANERS = 39, SNOWBALL_SUMMIT = 40, ALL_FIRED_UP = 41, STACKED_DECK = 42, THREE_DOOR_MONTY = 43,
  ROCKIN_RACEWAY = 44, MERRY_GO_CHOMP = 45, SLAP_DOWN = 46, STORM_CHASERS = 47, EYE_SORE = 48, VINE_WITH_ME = 49,
  POPGUN_PICK_OFF = 50, END_OF_THE_LINE = 51, BOWSER_TOSS = 52, BABY_BOWSER_BONKERS = 53, MOTOR_ROOTER = 54,
  SILLY_SCREWS = 55, CROWD_COVER = 56, TICK_TOCK_HOP = 57, FOWL_PLAY = 58, WINNERS_WHEEL = 59,
  HEY_BATTER_BATTER = 60, BOBBING_BOW_LOONS = 61, DORRIE_DIP = 62, SWINGING_WITH_SHARKS = 63, SWING_N_SWIPE = 64,
  STARDUST_BATTLE = 65, GAME_GUYS_ROULETTE = 66, GAME_GUYS_LUCKY_7 = 67, GAME_GUYS_MAGIC_BOXES = 68,
  GAME_GUYS_SWEET_SURPRISE = 69, DIZZY_DINGHIES = 70, TRANSITION = 71,
  CHILLY_WATERS_BOARD = 72, DEEP_BLOOBER_SEA_BOARD = 73, SPINY_DESERT_BOARD = 74, WOODY_WOODS_BOARD = 75,
  CREEPY_CAVERN_BOARD = 76, WALUIGIS_ISLAND_BOARD = 77,
  FINISH_BOARD = 79, BOWSER_EVENT = 80, LAST_FIVE_TURNS = 81, GENIE = 82, START_BOARD = 83,
  START_BOARD_TUTORIAL = 84, -- START_BOARD's tutorial version
  FINAL_RESULTS = 85, OPENING_CREDITS = 88,
  DUEL_TRANSITION = 90, -- Duel mode's TRANSITION
  GATE_GUY_BOARD = 91, ARROWHEAD_BOARD = 92, PIPESQUEAK_BOARD = 93, BLOWHARD_BOARD = 94, MR_MOVER_BOARD = 95,
  BACKTRACK_BOARD = 96,
  DUEL_FINISH_BOARD = 98, DUEL_FINAL_RESULTS = 99, START_DUEL_BOARD = 100, START_DUEL_BOARD_TUTORIAL = 101,
  STORY_DEBUG = 102, MINIGAME_ROOM_RETRY = 104, MINIGAME_ROOM = 105, CHANCE_TIME = 106, MINIGAME_RULES = 112,
  MINIGAME_RESULTS = 113, GAMBLE_GAME_RESULTS = 114, DUEL_GAME_RESULTS = 115, BATTLE_GAME_RESULTS = 116,
  STORY_TRANSITION = 117, -- Story mode's TRANSITION
  MESSAGE_CHECK = 118, -- (debug)
  CASTLE_GROUNDS = 119, GAME_SETUP = 120, FILE_SELECTION = 121, TITLE_SCREEN = 122, PEACHS_CASTLE = 123,
  STAFF_CREDITS = 124,
  STORY_RESULTS = 125, -- Story mode's results
}
M.SCENE_NAMES = {}
for name, value in pairs(M.SCENE) do M.SCENE_NAMES[value] = name end

local SCENE = M.SCENE

-- The current scene, or -1 if the game isn't the US version (so no feature does anything there)
function M.scene()
  if not M.is_us() then return -1 end
  return M.data.currentScene
end

-- Party mode boards (they run the shared board code at 0x800D6B70 and up: the roulette, messages...)
function M.is_party_board_scene(scene)
  scene = scene or M.scene()
  return scene >= SCENE.CHILLY_WATERS_BOARD and scene <= SCENE.WALUIGIS_ISLAND_BOARD and M.is_us()
end

-- Party and Duel mode boards
function M.is_board_scene(scene)
  scene = scene or M.scene()
  return ((scene >= SCENE.CHILLY_WATERS_BOARD and scene <= SCENE.WALUIGIS_ISLAND_BOARD) or
          (scene >= SCENE.GATE_GUY_BOARD and scene <= SCENE.BACKTRACK_BOARD)) and M.is_us()
end

local SCORE_SCENES = {}
for _, s in ipairs({SCENE.FINISH_BOARD, SCENE.BOWSER_EVENT, SCENE.LAST_FIVE_TURNS, SCENE.START_BOARD, SCENE.CHANCE_TIME,
                    SCENE.MINIGAME_RESULTS, SCENE.GAMBLE_GAME_RESULTS, SCENE.BATTLE_GAME_RESULTS}) do
  SCORE_SCENES[s] = true
end

function M.is_score_scene(scene)
  scene = scene or M.scene()
  return (SCORE_SCENES[scene] == true and M.is_us()) or M.is_board_scene(scene)
end

function M.is_minigame_scene(scene)
  scene = scene or M.scene()
  return scene >= SCENE.HAND_LINE_AND_SINKER and scene <= SCENE.SWING_N_SWIPE and M.is_us()
end

-- On a board made with PartyPlanner64: the board code (overlay 128) is loaded, and the board's own code and data
-- (file 19/618) are at 0x807B0000, starting "PP64"
function M.custom_board()
  return M.is_board_scene() and mem.u32(0x800E6E58) == 0x0C01A63A and mem.u32(0x807B0000) == 0x50503634
end

function M.remaining_turns() return mp.remaining_turns() end

-- --- Minigames ---

M.MINIGAME_TYPE = {ONE_V_THREE = 0, TWO_V_TWO = 1, FOUR_PLAYER = 2, BATTLE = 3, DUEL = 4, ITEM = 5, GAMBLE = 6,
                    SPECIAL = 7}
M.MINIGAME_TYPE_NAMES = {[0] = "ONE_V_THREE", "TWO_V_TWO", "FOUR_PLAYER", "BATTLE", "DUEL", "ITEM", "GAMBLE",
                          "SPECIAL"}

-- The minigames by their number (the roulette's, and for 1-64 also their scene's): key and name
M.MINIGAMES = {
  {"HAND_LINE_AND_SINKER", "Hand, Line and Sinker"}, {"COCONUT_CONK", "Coconut Conk"},
  {"SPOTLIGHT_SWIM", "Spotlight Swim"}, {"BOULDER_BALL", "Boulder Ball"}, {"CRAZY_COGS", "Crazy Cogs"},
  {"HIDE_AND_SNEAK", "Hide and Sneak"}, {"RIDICULOUS_RELAY", "Ridiculous Relay"}, {"THWOMP_PULL", "Thwomp Pull"},
  {"RIVER_RAIDERS", "River Raiders"}, {"TIDAL_TOSS", "Tidal Toss"}, {"EATSA_PIZZA", "Eatsa Pizza"},
  {"BABY_BOWSER_BROADSIDE", "Baby Bowser Broadside"}, {"PUMP_PUMP_AND_AWAY", "Pump, Pump and Away"},
  {"HYPER_HYDRANTS", "Hyper Hydrants"}, {"PICKING_PANIC", "Picking Panic"}, {"COSMIC_COASTER", "Cosmic Coaster"},
  {"PUDDLE_PADDLE", "Puddle Paddle"}, {"ETCH_N_CATCH", "Etch 'n' Catch"}, {"LOG_JAM", "Log Jam"},
  {"SLOT_SYNCH", "Slot Synch"}, {"TREADMILL_GRILL", "Treadmill Grill"}, {"TOADSTOOL_TITAN", "Toadstool Titan"},
  {"ACES_HIGH", "Aces High"}, {"BOUNCE_N_TROUNCE", "Bounce 'n' Trounce"}, {"ICE_RINK_RISK", "Ice Rink Risk"},
  {"LOCKED_OUT", "Locked Out"}, {"CHIP_SHOT_CHALLENGE", "Chip Shot Challenge"},
  {"PARASOL_PLUMMET", "Parasol Plummet"}, {"MESSY_MEMORY", "Messy Memory"},
  {"PICTURE_IMPERFECT", "Picture Imperfect"}, {"MARIOS_PUZZLE_PARTY", "Mario's Puzzle Party"},
  {"THE_BEAT_GOES_ON", "The Beat Goes On"}, {"MPIQ", "M.P.I.Q."}, {"CURTAIN_CALL", "Curtain Call"},
  {"WATER_WHIRLED", "Water Whirled"}, {"FRIGID_BRIDGES", "Frigid Bridges"}, {"AWFUL_TOWER", "Awful Tower"},
  {"CHEEP_CHEEP_CHASE", "Cheep Cheep Chase"}, {"PIPE_CLEANERS", "Pipe Cleaners"},
  {"SNOWBALL_SUMMIT", "Snowball Summit"}, {"ALL_FIRED_UP", "All Fired Up"}, {"STACKED_DECK", "Stacked Deck"},
  {"THREE_DOOR_MONTY", "Three Door Monty"}, {"ROCKIN_RACEWAY", "Rockin' Raceway"},
  {"MERRY_GO_CHOMP", "Merry-Go-Chomp"}, {"SLAP_DOWN", "Slap Down"}, {"STORM_CHASERS", "Storm Chasers"},
  {"EYE_SORE", "Eye Sore"}, {"VINE_WITH_ME", "Vine With Me"}, {"POPGUN_PICK_OFF", "Popgun Pick-Off"},
  {"END_OF_THE_LINE", "End of the Line"}, {"BOWSER_TOSS", "Bowser Toss"},
  {"BABY_BOWSER_BONKERS", "Baby Bowser Bonkers"}, {"MOTOR_ROOTER", "Motor Rooter"},
  {"SILLY_SCREWS", "Silly Screws"}, {"CROWD_COVER", "Crowd Cover"}, {"TICK_TOCK_HOP", "Tick Tock Hop"},
  {"FOWL_PLAY", "Fowl Play"}, {"WINNERS_WHEEL", "Winner's Wheel"}, {"HEY_BATTER_BATTER", "Hey, Batter, Batter!"},
  {"BOBBING_BOW_LOONS", "Bobbing Bow-loons"}, {"DORRIE_DIP", "Dorrie Dip"},
  {"SWINGING_WITH_SHARKS", "Swinging with Sharks"}, {"SWING_N_SWIPE", "Swing 'n' Swipe"},
  {"CHANCE_TIME", "Chance Time"}, {"STARDUST_BATTLE", "Stardust Battle"},
  {"GAME_GUYS_ROULETTE", "Game Guy's Roulette"}, {"GAME_GUYS_LUCKY_7", "Game Guy's Lucky 7"},
  {"GAME_GUYS_MAGIC_BOXES", "Game Guy's Magic Boxes"}, {"GAME_GUYS_SWEET_SURPRISE", "Game Guy's Sweet Surprise"},
  {"DIZZY_DINGHIES", "Dizzy Dinghies"}, {"MARIOS_PUZZLE_PARTY_PRO", "Mario's Puzzle Party Pro"},
}
M.MINIGAME = {}       -- key -> number
M.MINIGAME_KEYS = {}  -- number -> key
M.MINIGAME_NAMED = {} -- name (the settings') -> number
for n, g in ipairs(M.MINIGAMES) do
  M.MINIGAME[g[1]] = n
  M.MINIGAME_KEYS[n] = g[1]
  M.MINIGAME_NAMED[g[2]] = n
end

-- A minigame's type
function M.minigame_type(game)
  local T = M.MINIGAME_TYPE
  if game == 26 then return T.BATTLE end
  if game == 44 then return T.FOUR_PLAYER end
  if game >= 1 and game <= 10 then return T.ONE_V_THREE end
  if game >= 11 and game <= 20 then return T.TWO_V_TWO end
  if game >= 21 and game <= 40 then return T.FOUR_PLAYER end
  if game >= 41 and game <= 48 then return T.BATTLE end
  if game >= 49 and game <= 58 then return T.DUEL end
  if game >= 59 and game <= 64 then return T.ITEM end
  if game >= 67 and game <= 70 then return T.GAMBLE end
  return T.SPECIAL
end

-- The minigames of a type, in number order
function M.minigames_of(type)
  local games = {}
  for n = 1, #M.MINIGAMES do
    if M.minigame_type(n) == type then games[#games + 1] = n end
  end
  return games
end

-- --- Items ---

M.ITEM = {NONE = -1, MUSHROOM = 0x00, SKELETON_KEY = 0x01, POISON_MUSHROOM = 0x02, REVERSE_MUSHROOM = 0x03,
          CELLULAR_SHOPPER = 0x04, WARP_BLOCK = 0x05, PLUNDER_CHEST = 0x06, BOWSER_PHONE = 0x07, DUELING_GLOVE = 0x08,
          LUCKY_LAMP = 0x09, GOLDEN_MUSHROOM = 0x0A, BOO_BELL = 0x0B, BOO_REPELLANT = 0x0C, BOWSER_SUIT = 0x0D,
          MAGIC_LAMP = 0x0E, KOOPA_KARD = 0x0F, BARTER_BOX = 0x10, LUCKY_CHARM = 0x11, WACKY_WATCH = 0x12}
M.ITEM_KEYS = {}
for name, value in pairs(M.ITEM) do M.ITEM_KEYS[value] = name end

-- The rare items (Koopa Kard to Wacky Watch), and the common ones (the other valid ones)
function M.is_rare(item) return item >= M.ITEM.KOOPA_KARD and item <= M.ITEM.WACKY_WATCH end
function M.is_common(item) return item >= M.ITEM.MUSHROOM and item < M.ITEM.KOOPA_KARD end

-- (for mp_lib's send_player_info) "items" (item names, the game keeps them packed) and "itemSlots"
function M.add_player_items(i, message)
  local names = {}
  for k = 0, 2 do
    local item = M.players[i].items[k]
    if item ~= M.ITEM.NONE then names[#names + 1] = M.ITEM_KEYS[item] or tostring(item) end
  end
  message.items = names
  message.itemSlots = 3
end

-- (for mp_lib's bingo corrections) sets a player's items from item names ("MUSHROOM"), in slot order, or returns
-- false (changing nothing) if one isn't an item. The game keeps them packed: the slots after them are emptied.
function M.override_items(i, names)
  local items = {}
  for k, name in ipairs(names) do
    local item = M.ITEM[name]
    if item == nil or item == M.ITEM.NONE then return false end
    items[k] = item
  end
  for k = 0, 2 do M.players[i].items[k] = items[k + 1] or M.ITEM.NONE end
  return true
end

-- --- Other enums ---

M.CPU_DIFFICULTY = {EASY = 0, NORMAL = 1, HARD = 2, SUPER_HARD = 3}

M.CHANCE_PRIZE = {UNDEFINED = -1, COINS_ALL = 0, COINS_30 = 1, COINS_20 = 2, COINS_10 = 3, COINS_1 = 4,
                  STARS_ALL = 5, STARS_3 = 6, STARS_2 = 7, STARS_1 = 8}
M.CHANCE_PRIZE_KEYS = {[0] = "COINS_ALL", "COINS_30", "COINS_20", "COINS_10", "COINS_1", "STARS_ALL", "STARS_3",
                       "STARS_2", "STARS_1"}
-- (the chance_prize_replace settings' choices)
M.CHANCE_PRIZE_NAMES = {[0] = "All Coins", "30 Coins", "20 Coins", "10 Coins", "1 Coin", "All Stars", "3 Stars",
                        "2 Stars", "1 Star"}

M.BOWSER_EVENT = {UNKNOWN = -1, COINS_FOR_BOWSER = 0, COIN_POTLUCK = 1, SUIT_GIVEAWAY = 2, PHONE_GIVEAWAY = 3,
                  CURSE = 4, REVERSE_CURSE = 5, SHUFFLE = 6, REVOLUTION = 7, BOWSER_RAN_AWAY_1 = 8,
                  BOWSER_RAN_AWAY_2 = 9}

-- Character voices
M.SFX = {WINNING_A_STAR = 0x0262, LOSING_A_MINIGAME = 0x026B, GETTING_AN_ITEM = 0x0274,
         WINNING_A_BOARD_GAME = 0x027D, DESPAIR_1 = 0x0286, WINNING_A_MINIGAME = 0x028F, DESPAIR_2 = 0x02AB,
         BEING_CHOSEN = 0x02B4, TAUNT = 0x02BD, SUPERSTAR = 0x02C6}

M.GAME_PHASE = {EARLY = 0, MID = 1, END = 2}

-- The game's buttons (data.buttons; the controller's 16-bit word)
M.BUTTON = {C_R = 0x0001, C_L = 0x0002, C_D = 0x0004, C_U = 0x0008, R = 0x0010, L = 0x0020, D_R = 0x0100,
            D_L = 0x0200, D_D = 0x0400, D_U = 0x0800, S = 0x1000, Z = 0x2000, B = 0x4000, A = 0x8000}

-- --- Bonus stars ---

M.BONUS = {MINIGAME = 0, COIN = 1, HAPPENING = 2, RED = 3, BLUE = 4, CHANCE = 5, BOWSER = 6, BATTLE = 7, ITEM = 8,
           BANK = 9, GAME_GUY = 10, LUCKY = 11}
M.BONUS_KEYS = {[0] = "MINIGAME", "COIN", "HAPPENING", "RED", "BLUE", "CHANCE", "BOWSER", "BATTLE", "ITEM", "BANK",
                "GAME_GUY", "LUCKY"}

-- A player's Lucky Space count (lucky_spaces counts them)
function M.lucky_space_count(i)
  return S.lucky_counts[i + 1]
end

-- A player's stat for a bonus star (the most of it wins)
function M.bonus_stat(i, type)
  local p = M.players[i]
  local B = M.BONUS
  if type == B.MINIGAME then return p.minigameCoins end
  if type == B.COIN then return p.maxCoins end
  if type == B.HAPPENING then return p.happeningSpaces end
  if type == B.RED then return p.redSpaces end
  if type == B.BLUE then return p.blueSpaces end
  if type == B.CHANCE then return p.chanceSpaces end
  if type == B.BOWSER then return p.bowserSpaces end
  if type == B.BATTLE then return p.battleSpaces end
  if type == B.ITEM then return p.itemSpaces end
  if type == B.BANK then return p.bankSpaces end
  if type == B.GAME_GUY then return p.gameGuySpaces end
  if type == B.LUCKY then return M.lucky_space_count(i) end
  error("no bonus star type " .. tostring(type))
end

-- --- Text ---

-- Game text (bytes) for a board window: the text, then the default color, the end (waiting for A) and the terminator
function M.window_text(text)
  return mp.format_text("<CLEAR>" .. text .. "<RESET><END><NUL>")
end

-- The width in pixels of one line of window text (markup), the way the game sizes its windows (func_800605A4): each
-- character's advance from the font's width table at 0x800A2194, except <WIDE_SPACE> (0x1A), 10 pixels. (<SKIP_NEXT>
-- counts its own width, and skips the next byte's.)
function M.message_text_width(text)
  local t = mp.format_text(text)
  local width, i = 0, 1
  while i <= #t do
    local b = t:byte(i)
    if b == 0x18 then i = i + 1 end
    width = width + (b == 0x1A and 10 or mem.u8(0x800A2194 + b))
    i = i + 1
  end
  return width
end

-- (the parts of s between each sep, empty ones too)
local function split(s, sep)
  local parts, from = {}, 1
  while true do
    local i = s:find(sep, from, true)
    if not i then
      parts[#parts + 1] = s:sub(from)
      return parts
    end
    parts[#parts + 1] = s:sub(from, i - 1)
    from = i + #sep
  end
end

-- Breaks lines at spaces so none is wider than max_width pixels (when possible); line breaks already there are kept.
-- Outlined phrases (like "<OUTLINE>Game Guy Spaces<NO_OUTLINE>") stay on one line, as in the game's own text.
function M.wrap_message(text, max_width)
  local kept, outlined = {}, false
  for i = 1, #text do
    if text:sub(i, i + 8) == "<OUTLINE>" then outlined = true end
    if text:sub(i, i + 11) == "<NO_OUTLINE>" then outlined = false end
    local c = text:sub(i, i)
    kept[#kept + 1] = (outlined and c == " ") and "<SPACE>" or c -- <SPACE> looks the same, but isn't split
  end
  text = table.concat(kept)

  local lines = {}
  for _, paragraph in ipairs(split(text, "\n")) do
    local line = ""
    for _, word in ipairs(split(paragraph, " ")) do
      local longer = line == "" and word or line .. " " .. word
      if line ~= "" and M.message_text_width(longer) > max_width then
        lines[#lines + 1] = line
        line = word
      else
        line = longer
      end
    end
    lines[#lines + 1] = line
  end
  return table.concat(lines, "\n")
end

-- Blank space of (about) the width, of 4-pixel spaces and 10-pixel <WIDE_SPACE>s
function M.message_space(pixels)
  if pixels < 2 then return "" end
  pixels = (pixels + 1) // 2 * 2 -- (every combination of the two is even)
  for wide = pixels // 10, 0, -1 do
    local rest = pixels - wide * 10
    if rest % 4 == 0 then return string.rep("<WIDE_SPACE>", wide) .. string.rep(" ", rest // 4) end
  end
  return string.rep(" ", (pixels + 2) // 4) -- 2 or 6: the closest is 4 or 8
end

-- --- Players' names on their bingo cards (bingo_player_names, superstars_minigames) ---

local function rgba5551(r, g, b) return (r >> 3) << 11 | (g >> 3) << 6 | (b >> 3) << 1 | 1 end

-- The characters' colors, for their names (RGBA5551, by character)
M.TEXT_COLORS = {[0] = rgba5551(255, 66, 66), -- Mario: red
                 rgba5551(24, 160, 40),       -- Luigi: dark green
                 rgba5551(255, 0, 255),       -- Peach: magenta
                 rgba5551(0, 255, 0),         -- Yoshi: green
                 rgba5551(255, 255, 0),       -- Wario: yellow
                 rgba5551(176, 96, 32),       -- DK: brown
                 rgba5551(160, 64, 232),      -- Waluigi: purple
                 rgba5551(255, 144, 0)}       -- Daisy: orange

-- Markup that colors what follows in one of TEXT_COLORS: <SKIP_NEXT> and the color's digit, which the window skips.
-- Setting a window's message turns it into a color code for that window; in an argument, the whole argument is shown
-- in that color instead (see bingo_player_names).
function M.text_color(n) return "<SKIP_NEXT>" .. string.char(48 + n) end

-- The name (markup) of a character's player's bingo card, or nil (none, or bingo_player_names is off). A card named
-- "CPU" goes by the character's name.
function M.bingo_plain_name(c)
  if not config.bingo_player_names then return nil end
  local name = mp.bingo_card_name(c)
  if name == nil then return nil end
  if name:upper() == "CPU" then return mp.CHARACTER_NAMES[c] end
  return name
end

-- bingo_plain_name() in the character's color, then back to the default color unless reset is false
function M.bingo_name(c, reset)
  local name = M.bingo_plain_name(c)
  if name == nil then return nil end
  return M.text_color(c) .. name .. (reset == false and "" or "<RESET>")
end

-- --- Windows ---

-- The windows (func_8005A968 makes them): WINDOW_SIZE bytes each, from the address at 0x800CC69C
M.WINDOW_SIZE = 0x27C
function M.window_address(w) return mem.u32(0x800CC69C) + w * M.WINDOW_SIZE end
function M.window_group(w) return mem.s16(M.window_address(w) + 108) end

-- --- Messages ---
--
-- Every message is loaded by ID through func_800364DC(id), id = (directory << 8) | index. Window message arguments
-- (<1>-<5>) can be message IDs too, which it also loads. It copies the message into a newly allocated buffer, so
-- replacing text there needs no memory management: the game allocates the new length and frees the buffer itself.
-- on_message_text(name, f): from a feature's setup (name: its module's), f(id, text) returns what message id should
-- say (text, game bytes, is what it says: the game's, or what the features before it made it). They change a message
-- in the manifest's order.

M.message_changers = {} -- {name, f}, in order

function M.on_message_text(name, f)
  if #M.message_changers == 0 then
    on_exec(0x800364DC, M.message_loading)
    on_exec(0x80036574, M.message_loaded)
    on_exec(0x800365BC, M.message_copied)
  end
  M.message_changers[#M.message_changers + 1] = {name = name, f = f}
end

function M.message_loading()
  if not M.is_us() then return end
  S.message_id = gpr.a0 & 0xFFFF
end

-- s0 = the message (its length, then its text), s1 = its length; next, it allocates s1 bytes
function M.message_loaded()
  if not M.is_us() then return end
  local length = M.s16(gpr.s1)
  local text = length > 0 and mem.bytes(gpr.s0 + 2, length) or ""
  local changed = text
  for _, changer in ipairs(M.message_changers) do
    changed = changer.f(S.message_id, changed)
  end
  if changed == text then
    S.message_replacement = nil
  else
    S.message_replacement = changed
    gpr.s1 = #changed
  end
end

-- s2 = the copy (0 if it couldn't be allocated)
function M.message_copied()
  if S.message_replacement == nil then return end
  if gpr.s2 ~= 0 then mem.write_bytes(gpr.s2, S.message_replacement) end
  S.message_replacement = nil
end

-- Shows a message (markup) to everyone in a window (as the speaker `character`, -1 for none), waits for any player to
-- press A if wait, closes it, then runs call(next_module, next_name) if given. The text is on the temporary heap while
-- it's shown. Each step waits for the game (start_call), so from an exec hook.
function M.show_global_message(message, character, wait, next_module, next_name)
  local bytes = mp.format_text(message .. "<END><NUL>")
  local text = mp.malloc_temp(#bytes)
  if not mem.valid(text) then
    log.warn("Mario Party 3: no room for a message on the temporary heap")
    return
  end
  mem.write_bytes(text, bytes)
  start_call(0x800EC92C, {character or -1, text, 0, 0, 0, 0, 0}, M.global_message_shown, text, wait == true,
             next_module, next_name)
end

function M.global_message_shown(result, text, wait, next_module, next_name)
  if wait then
    start_call(0x800ECA38, {}, M.global_message_read, text, next_module, next_name) -- Waits for any player to press A
  else
    M.global_message_read(0, text, next_module, next_name)
  end
end

function M.global_message_read(result, text, next_module, next_name)
  start_call(0x800EC6C8, {}, M.global_message_closed, text, next_module, next_name) -- MBDlgWinClose
end

function M.global_message_closed(result, text, next_module, next_name)
  call_game(0x800EC6EC, {}) -- MBDlgWinKill
  mp.free_temp(text)
  if next_module then call(next_module, next_name) end
end

-- --- The game's state ---

function M.setup()
  on_exec(0x80000400, M.booting)
  on_write(M.data, "currentScene", M.new_game)
end

-- Other versions: the features stay off
function M.booting()
  if M.is_us() or S.warned then return end
  S.warned = true
  log.warn("Mario Party 3: this ROM's code isn't Mario Party 3 (US)'s: its Game Mods features are off")
end

-- A new game: its first turn is a new turn (for mp_lib's turn_frame), and nobody has landed on a Lucky Space yet
function M.new_game(scene)
  if scene ~= SCENE.START_BOARD or not M.is_us() then return end
  state_of("mp_lib").current_player_turn = 0
  S.lucky_counts = {0, 0, 0, 0}
end

mp.register(M, ...)

return M
