-- Mario Golf: where a build of the ROM keeps what the features use (by the decomp's names), the game's data, and when
-- the features start. While any feature is on, the game's rand() returns the scripts' random numbers.
--
-- The original US ROM's addresses are known from the start, so its features' hooks are set up with the scripts
-- (static). A build of the decomp (github.com/monde-lointain/mariogolf64) has them in its plugin layout table, which is
-- in RDRAM only once the game is about to start: its features start at the entry point then (or on the first frame,
-- or once a save state is loaded, if the entry point already ran), and their hooks are part of the state (dynamic).
--
-- A feature's module calls game.on_layout_known(NAME, M.start) in its setup: M.start() sets up its hooks once the
-- layout is known. Its handlers get the layout with game.layout().

-- Its interface, what other packages (yours or someone else's) can rely on, is listed here: it only grows, and each
-- time it does, the manifest's version goes up (a package that needs the addition requires
-- {"mariogolf64", version = N}). Everything else in it is the package's own, and can change.
--   The game: layout(), clubs, players, shot, current_player(...), is_raining(...), time(...), PUTTER
--   When things happen: on_layout_known(name, start), on_frame(...), on_state_loaded(...)

local NAME = ...
local M = {}

M.PUTTER = 0xD

-- The original US ROM
local ORIGINAL_US = {
  name = "Mario Golf (U)",
  AllocMemory = 0x8004E2DC, FreeMemory = 0x8004E47C, InitHeapRegions = 0x8004E1E0, ReadControllers = 0x8002A310,
  g_Clubs = 0x800BB258, g_Players = 0x801B71D0, g_FrameCount = 0x800B67F0, g_CurrentShot = 0x800FBE48,
  g_GameState = 0x801B6088, g_HoleSetup = 0x800BA9D8, f_ChosenPowerFill = 0x80224B24,
  f_ChoiceBoxes = 0x80224928, f_ChoiceBoxSelection = 0x80224A9C,
  lieText = 0x8008B908, lieTextDone = 0x8008B910, lieTextDraw = 0x8008B934, shotDistance = {0x8008B9BC, 0x8008B9E4},
  impact = 0x8020AB78, impactInstruction = 0x8C42BE88 --[[ lw v0, gaugeFrame ]], impactRegister = 2,
  randReturn = 0x800B324C,
}
local ORIGINAL_US_MD5 = "903E6929666531D72D05D1E4C522E305"
local isOriginalUS = rom.md5:upper() == ORIGINAL_US_MD5

local ENTRY_POINT = 0x80025C00

-- The end of the game's rand() (libkmc's: the computer golfers, the rain...), which a build of the decomp has too:
-- addiu v0, v0, 12346; sra v0, v0, 16; jr ra; andi v0, v0, 0x7FFF (the delay slot keeps v0 15 bits)
local RAND_END = {0x2442303A, 0x00021403, 0x03E00008, 0x30427FFF}

-- The decomp's plugin layout table (its include/system/plugin_layout.h): words, after the mark "MG64PLUGINLAYOUT" and
-- its version and size, in the layout's order (shotDistance's count, then 4 of them), then the build's settings as text
local LAYOUT_MARK = {0x4D473634, 0x504C5547, 0x494E4C41, 0x594F5554}
local LAYOUT_VERSION, LAYOUT_WORDS, LAYOUT_SHOT_DISTANCES, LAYOUT_TEXT = 1, 62, 4, 30
local LAYOUT_FIELDS = {"AllocMemory", "FreeMemory", "InitHeapRegions", "ReadControllers", "g_Clubs", "g_Players",
  "g_FrameCount", "g_CurrentShot", "g_GameState", "g_HoleSetup", "f_ChosenPowerFill", "f_ChoiceBoxes",
  "f_ChoiceBoxSelection", "lieText", "lieTextDone", "lieTextDraw", "impact", "impactInstruction", "impactRegister"}

-- The layout in a decomp build's table in RDRAM, or nil
local function findLayout()
  local a = mem.find(table.unpack(LAYOUT_MARK))[1]
  if not a then return nil end
  local function word(i) return mem.u32(a + i * 4) end
  if word(4) ~= LAYOUT_VERSION or word(5) ~= LAYOUT_WORDS then
    log.warn(string.format("Mario Golf: the ROM's plugin layout (at %08X) is version %d with %d words, and these " ..
      "scripts read version %d: its features are off", a, word(4), word(5), LAYOUT_VERSION))
    return nil
  end
  local layout, i = {}, 6
  for _, field in ipairs(LAYOUT_FIELDS) do layout[field] = word(i); i = i + 1 end
  local count = math.min(word(i), LAYOUT_SHOT_DISTANCES)
  layout.shotDistance = {}
  for j = 1, count do layout.shotDistance[j] = word(i + j) end
  local text, ended = {}, false
  for j = LAYOUT_TEXT, LAYOUT_WORDS - 1 do
    for _, shift in ipairs({24, 16, 8, 0}) do
      local c = (word(j) >> shift) & 0xFF
      if c == 0 then ended = true; break end
      text[#text + 1] = string.char(c)
    end
    if ended then break end
  end
  layout.name = "Mario Golf, built from the decomp (" .. table.concat(text) .. ")"
  local rand = mem.find(table.unpack(RAND_END))[1]
  layout.randReturn = rand and rand + 8
  return layout
end

-- The game's data. (The scripts' Club starts at the decomp Club's distance, 0xC into it, and its Player 0x1C into
-- Player.)
local Club = struct {
  distance    = {0x00, "u16"},
  meetArea    = {0x08, "u16"},
  powerSpeed  = {0x0C, "u32"},
  normalSpeed = {0x10, "u32"},
  size = 0x34,
}
local Score = struct { strokes = {0x00, "u8"}, putts = {0x01, "u8"}, size = 0x02 }
local Player = struct {
  cpu           = {0x02, "u8"},
  controller    = {0x0B, "u8"},
  scores        = {0x10, Score, 18},
  mulligansUsed = {0x31, "u8"},
  clubs         = {0x36, "u16", 14},
  size = 0xB8,
}
-- The shot being played (g_CurrentShot)
local Shot = struct {
  impactGaugeFrame = {0x08, "u32"},
  clubType         = {0x10, "u32"}, -- clubSlot
  terrainType      = {0x28, "u32"}, -- surface
  playerId         = {0x2F, "u8"},  -- playerIndex (its low byte)
  powerCursor      = {0x40, "u32"}, -- gaugeFrame
  size = 0x44,
}

local S = state {
  layout = nil,     -- A decomp build's layout, once found (the original US ROM's is known: nil)
  searched = false, -- Whether RDRAM was searched for it
  started = {},     -- The features started with it (name -> true)
}

-- The layout of this ROM's addresses, or nil if it isn't known (yet)
function M.layout()
  if isOriginalUS then return ORIGINAL_US end
  return S.layout
end

function M.clubs() return array(Club, 192, M.layout().g_Clubs + 0xC) end
function M.players() return array(Player, 4, M.layout().g_Players + 0x1C) end
function M.shot() return at(Shot, M.layout().g_CurrentShot) end
function M.shot_power() return mem.u32(M.layout().f_ChosenPowerFill) end
function M.is_raining() return mem.u32(M.layout().g_HoleSetup + 0x20) ~= 0 end
function M.time() return mem.u32(M.layout().g_FrameCount) end

function M.current_player()
  return M.players()[M.shot().playerId]
end

-- Whether the impact hook runs in the round's overlay (others run at the same address)
function M.at_impact()
  local layout = M.layout()
  return mem.u32(layout.impact) == layout.impactInstruction
end

-- Sets the swing gauge's frame as the impact is set: where the game reads it (the memory, or a register in a rebuilt
-- ROM), and the impactGaugeFrame it's copied to
function M.set_impact_frame(frame)
  local shot = M.shot()
  shot.powerCursor = frame
  shot.impactGaugeFrame = frame
  gpr[M.layout().impactRegister] = frame
end

-- The features, {name, start}, in the order they were set up (their hooks run in this order where two hook the same
-- instruction)
local features = {}

-- on_layout_known(name, start): from a feature's setup (name: its module's), start() runs now if the layout is known,
-- or once it is
function M.on_layout_known(name, start)
  features[#features + 1] = {name = name, start = start}
  if isOriginalUS then start() end
end

-- Starts the features that haven't started with the layout found
local function startFeatures()
  for _, feature in ipairs(features) do
    if not S.started[feature.name] then
      S.started[feature.name] = true
      feature.start()
    end
  end
end

local function search()
  S.searched = true
  local layout = findLayout()
  if not layout then
    log.warn("Mario Golf: this ROM (" .. rom.md5 .. ") isn't the original US one, and has no plugin layout table " ..
      "(a build of the decomp would): its features are off")
    return
  end
  S.layout = layout
  log.info("Mario Golf: " .. layout.name)
  startFeatures()
end

-- The game starts: its layout table is in RDRAM now (searched again if it wasn't found, as after a reset)
function M.at_entry_point()
  if S.layout then return end
  search()
end

function M.on_frame()
  if not S.searched then search() end
end

-- (the entry point already ran in the save state; or it had fewer features on)
function M.on_state_loaded(restored)
  if isOriginalUS then return end
  if not S.layout then
    search()
  else
    startFeatures()
  end
end

-- The game's random numbers are the scripts': as its rand() returns, what it returns is a new random number instead
-- (which every netplay machine has the same)
function M.start_random()
  local at = M.layout().randReturn
  if at then
    on_exec(at, M.random_number)
  else
    log.warn("Mario Golf: this build's rand() isn't the original's: its random numbers stay the game's own")
  end
end

function M.random_number()
  gpr.v0 = random.int(0, 0x7FFF)
end

function M.setup()
  M.on_layout_known(NAME, M.start_random)
  if isOriginalUS then
    log.info("Mario Golf: " .. ORIGINAL_US.name)
  else
    on_exec(ENTRY_POINT, M.at_entry_point)
    on_frame(M.on_frame)
  end
end

return M
