-- Mario Party Superstars minigames instead of Mario Party 3's: the 4-player, 1 vs 3,
-- 2 vs 2, Battle and human-only duel roulettes show Mario Party Superstars minigames. Players enter results
-- on the bingo page. It needs Connect to Bingo.
--
-- A roulette (prevent_repeat_minigames' populate, which this calls first) gets Superstars minigames, from a queue for
-- each kind as prevent_repeat_minigames' (blocked_superstars_minigames are skipped), with MP3 minigames of the type
-- as placeholders whose names are replaced. When the roulette lands, the bingo page gets a "superstars" message, and
-- when it closes the game tells the players which minigame to play and who's on which side, and waits (as if a human
-- played, even when only computers do: nobody can close the message) until the results come ("superstars-results"
-- from the bingo site, on every netplay machine at the same frame). Then the rules screen and the minigame are
-- skipped: the results screen (or, for a duel, the board) gets the entered results.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"
local json = require "rmg.json"
local rrandom = require "rmg.random"
local roulette = require "prevent_repeat_minigames"

local M = {}

local SCENE, T = game.SCENE, game.MINIGAME_TYPE

-- The Mario Party Superstars minigames, by number: key, name, and whether it's a coin
-- minigame or played against Bowser. 1-53 are 4-player (the Battle roulette's too), 54-71 1 vs 3, 72-89 2 vs 2,
-- 90-94 duels.
M.GAMES = {
  {"MUSHROOM_MIX_UP", "Mushroom Mix-Up"}, {"BOMBS_AWAY", "Bombs Away"}, {"SHY_GUY_SAYS", "Shy Guy Says"},
  {"CRAZY_CUTTERS", "Crazy Cutters"}, {"TIPSY_TOURNEY", "Tipsy Tourney"}, {"FACE_LIFT", "Face-Lift", bowser = true},
  {"HAMMER_DROP", "Hammer Drop", coin = true}, {"CAST_AWAYS", "Cast Aways", coin = true},
  {"DIZZY_DANCING", "Dizzy Dancing"}, {"BUMPER_BALLS", "Bumper Balls"}, {"HOT_ROPE_JUMP", "Hot Rope Jump"},
  {"TREAD_CAREFULLY", "Tread Carefully"}, {"BUMPER_BALLOON_CARS", "Bumper Balloon Cars"},
  {"SNEAK_N_SNORE", "Sneak 'n' Snore"}, {"MECHA_MARATHON", "Mecha Marathon"}, {"SLOT_CAR_DERBY", "Slot-Car Derby"},
  {"BOWSER_S_BIG_BLAST", "Bowser's Big Blast"}, {"ROLL_CALL", "Roll Call"}, {"HONEYCOMB_HAVOC", "Honeycomb Havoc"},
  {"SNOWBALL_SUMMIT", "Snowball Summit"}, {"ICE_RINK_RISK", "Ice-Rink Risk"},
  {"BOUNCE_N_TROUNCE", "Bounce 'n' Trounce"}, {"STORM_CHASERS", "Storm Chasers"}, {"MUSH_PIT", "Mush Pit"},
  {"CHEEP_CHEEP_CHASE", "Cheep Cheep Chase"}, {"CHIP_SHOT_CHALLENGE", "Chip-Shot Challenge"},
  {"ROCKIN_RACEWAY", "Rockin' Raceway"}, {"MESSY_MEMORY", "Messy Memory"},
  {"PARASOL_PLUMMET", "Parasol Plummet", coin = true}, {"TRACE_RACE", "Trace Race"}, {"BOOKSQUIRM", "Booksquirm"},
  {"PATHS_OF_PERIL", "Paths of Peril"}, {"DINGER_DERBY", "Dinger Derby"}, {"LEAF_LEAP", "Leaf Leap"},
  {"PUSHY_PENGUINS", "Pushy Penguins"}, {"CONEY_ISLAND", "Coney Island"}, {"BILL_BLASTERS", "Bill Blasters"},
  {"NIGHT_LIGHT_FRIGHT", "Night-Light Fright"}, {"LATER_SKATER", "Later Skater"},
  {"CATCH_YOU_LETTER", "Catch You Letter"}, {"TRAP_EASE_ARTIST", "Trap Ease Artist"},
  {"WHAT_GOES_UP", "What Goes Up..."}, {"SNOW_WHIRLED", "Snow Whirled"},
  {"DARK_N_CRISPY", "Dark 'n' Crispy", bowser = true}, {"PIT_BOSS", "Pit Boss", bowser = true},
  {"X_RAY_PAYDAY", "X-Ray Payday", coin = true}, {"MONTY_S_REVENGE", "Monty's Revenge"},
  {"THE_FINAL_COUNTDOWN", "The Final Countdown"}, {"POKEY_PUMMEL", "Pokey Pummel"},
  {"MANOR_OF_ESCAPE", "Manor of Escape"}, {"GOOMBA_SPOTTING", "Goomba Spotting"}, {"FLASH_FORWARD", "Flash Forward"},
  {"RAPID_RIVER_RACE", "Rapid River Race"}, {"PIRANHA_S_PURSUIT", "Piranha's Pursuit"}, {"TUG_O_WAR", "Tug o' War"},
  {"ARCHER_IVAL", "Archer-ival"}, {"LOOK_AWAY", "Look Away"}, {"QUICKSAND_CACHE", "Quicksand Cache", coin = true},
  {"TIDAL_TOSS", "Tidal Toss"}, {"BOULDER_BALL", "Boulder Ball"}, {"COCONUT_CONK", "Coconut Conk"},
  {"SPOTLIGHT_SWIM", "Spotlight Swim"}, {"HIDE_AND_SNEAK", "Hide-and-Sneak"},
  {"RIVER_RAIDERS", "River Raiders", coin = true}, {"GOOOOOOOAL", "GOOOOOOOAL!!"},
  {"MONEY_BELTS", "Money Belts", coin = true}, {"SQUARED_AWAY", "Squared Away"},
  {"TUBE_IT_OR_LOSE_IT", "Tube It or Lose It"}, {"POGO_A_GO_GO", "Pogo-a-Go-Go"},
  {"TACKLE_TAKEDOWN", "Tackle Takedown"}, {"SKEWER_SCURRY", "Skewer Scurry"}, {"BOBSLED_RUN", "Bobsled Run"},
  {"HANDCAR_HAVOC", "Handcar Havoc"}, {"DUNGEON_DASH", "Dungeon Dash"}, {"SPEED_HOCKEY", "Speed Hockey"},
  {"BALLOON_BURST", "Balloon Burst"}, {"CAKE_FACTORY", "Cake Factory"}, {"SKY_PILOTS", "Sky Pilots"},
  {"ETCH_N_CATCH", "Etch 'n' Catch"}, {"PICKING_PANIC", "Picking Panic"}, {"EATSA_PIZZA", "Eatsa Pizza"},
  {"PUDDLE_PADDLE", "Puddle Paddle", coin = true}, {"DUNGEON_DUOS", "Dungeon Duos"}, {"REVERS_A_BOMB", "Revers-a-Bomb"},
  {"BURNSTILE", "Burnstile"}, {"ROCKY_ROAD", "Rocky Road"}, {"CASHAPULT", "Cashapult", coin = true},
  {"PAINT_MISBEHAVIN", "Paint Misbehavin'"}, {"WINNER_OR_DINNER", "Winner or Dinner", coin = true},
  {"TICKTOCK_HOP", "Ticktock Hop"}, {"VINE_WITH_ME", "Vine with Me"}, {"MOTOR_ROOTER", "Motor Rooter"},
  {"MASS_METEOR", "Mass Meteor"}, {"SPIN_DOCTOR", "Spin Doctor"},
}

M.NAMED = {} -- The setting's names -> number
for n, g in ipairs(M.GAMES) do M.NAMED[g[2]] = n end

-- A Superstars minigame's type: Superstars puts the battle minigames in its 4-player list
local function type_of(g)
  if g >= 1 and g <= 53 then return T.FOUR_PLAYER end
  if g >= 54 and g <= 71 then return T.ONE_V_THREE end
  if g >= 72 and g <= 89 then return T.TWO_V_TWO end
  return T.DUEL
end

-- The list (and queue) for a roulette's type: the Battle roulette's is the 4-player one
local function queue_key(type) return type == T.BATTLE and T.FOUR_PLAYER or type end

-- The Superstars minigames for a roulette's type, in number order (none for item, Game Guy and special minigames)
local function games_for(type)
  local games = {}
  for n = 1, #M.GAMES do
    if type_of(n) == queue_key(type) then games[#games + 1] = n end
  end
  return games
end

local function is_coin(g) return M.GAMES[g].coin == true end
local function is_bowser(g) return M.GAMES[g].bowser == true end
local function name_of(g) return M.GAMES[g] and M.GAMES[g][2] or "" end

-- Coin minigames make no sense as battles, so battles skip the 4-player coin minigames
local function allowed(g, type) return type ~= T.BATTLE or not is_coin(g) end

-- The blocked ones, from the setting
M.blocked = {}
for _, name in ipairs(config.blocked_superstars_minigames or {}) do
  if M.NAMED[name] then M.blocked[M.NAMED[name]] = true end
end

local NAME_SLOT_SIZE = 64 -- Each roulette entry's name, in the buffer

local PHASE = {NONE = 0, SELECTED = 1, WAITING = 2, READY = 3}

-- The US version's code where the hooks are and that they call (see mp_lib's known_code): the main code's
-- (checked as the game boots), and the boards' shared code's (overlay 128, with the global message's: after the board
-- scene checks)
local MAIN_CODE = game.code(0x80035BD8, 0x8005B43C, 0x80035AA8, 0x80048128, 0x8004A994, 0x800039A4, 0x8004A950)
local BOARD_CODE = game.code_of(game.code(0x800DFBA8, 0x800E11C0, 0x800F5644, 0x800EE2DC), game.GLOBAL_MESSAGE_CODE)

-- Whether the feature is on: superstars_minigames with Connect to Bingo (prevent_repeat_minigames asks)
function M.enabled()
  return config.superstars_minigames == true and mp.bingo_on()
end

local S = state {
  phase = PHASE.NONE,
  roulette = {},   -- The placeholder MP3 minigame -> the Superstars minigame shown in its roulette entry
  game = 0,        -- The Superstars minigame selected (0: none)
  type = T.ONE_V_THREE, -- The MP3 roulette's type it was selected on
  duelists = {},   -- The players (0..3) in a duel
  name_buffer = 0, -- The board's temporary heap buffer with the roulette's names (0: none)
  queues = {},     -- By type (as text): a shuffle stream (rmg.random's)
  landing = 0,     -- The roulette's entry the game lands on next (see populate_roulette)
  -- The results entered on the bingo page (if has_results), for the minigame selected. The site sends them once:
  -- loading a save state from before they came has none (on_state_loaded tells the page, so they can be entered again)
  results = {game = "", coins = {}, ranks = {}, winner = -1},
  has_results = false,
}

function M.setup()
  if not M.enabled() then
    log.warn("Mario Party 3: Superstars minigames need Connect to Bingo, with its address; they're off")
    return
  end
  mp.check_code_at_boot(NAME, MAIN_CODE)
  -- (prevent_repeat_minigames' roulette fills the roulettes: this feature turns it on too)
  if not config.prevent_repeat_minigames then roulette.install() end
  on_write(game.data, "currentScene", M.new_game)
  on_write(game.data, "currentScene", M.scene_changed)
  on_exec_done(0x800DFBA8, M.roulette_made)
  on_exec(0x80035BD8, M.unlock_checking)
  on_exec(0x8005B43C, M.name_shown)
  on_exec(0x800E11C0, M.duel_roulette)
  on_exec(0x80035AA8, M.landed)
  on_exec_done(0x800F5644, M.roulette_closed)
  on_exec(0x80048128, M.overlay_called)
  on_message(M.server_message)
  on_input(M.input)
end

local function main_code() return mp.known_code(NAME, MAIN_CODE) end
local function on_party_board()
  return game.is_party_board_scene() and mp.known_code(NAME, MAIN_CODE) and
         mp.known_code(NAME, BOARD_CODE)
end

local function have_results()
  return S.has_results and S.phase ~= PHASE.NONE and S.results.game == name_of(S.game)
end

-- --- The bingo page ---

-- The "superstars" message: the minigame being played (or none), its category (the roulette's type), whether it's a
-- coin or Bowser minigame, the players (with whether they play in it) and whether the results came
function M.send_info()
  local message = {type = "superstars", game = "", category = game.MINIGAME_TYPE_NAMES[T.ONE_V_THREE], coin = false,
                   bowser = false, players = {}, submitted = false}
  if S.phase ~= PHASE.NONE then
    message.game = name_of(S.game)
    message.category = game.MINIGAME_TYPE_NAMES[S.type]
    message.coin = is_coin(S.game)
    message.bowser = is_bowser(S.game)
    message.submitted = have_results()
    for i = 0, 3 do
      local participant = S.type ~= T.DUEL
      for _, d in ipairs(S.duelists) do
        if d == i then participant = true end
      end
      message.players[i + 1] = {player = i + 1, chr = mp.CHARACTER_KEYS[game.players[i].character] or "UNDEFINED",
                                color = mp.PANEL_COLOR_NAMES[game.panels[i].color] or "NONE", cpu = mp.is_cpu(i),
                                participant = participant}
    end
  end
  mp.send_message(message)
end

-- Only the results dialog needs to see CPU flags as human input.
local function watch_flags()
  local active = S.phase == PHASE.WAITING and M.enabled()
  if active and not S.flag_hooks then
    S.flag_hooks = {}
    for i = 0, 3 do S.flag_hooks[i+1] = on_read(game.players[i], "flags", M.flags_read, i) end
  elseif not active and S.flag_hooks then
    for _, id in ipairs(S.flag_hooks) do remove_hook(id) end
    S.flag_hooks = nil
  end
end

function M.reset()
  local was_active = S.phase ~= PHASE.NONE
  S.phase = PHASE.NONE
  watch_flags()
  S.roulette = {}
  S.game = 0
  S.has_results = false
  S.duelists = {}
  if was_active then M.send_info() end
end

-- After a save state is loaded: the bingo page gets the loaded minigame and whether it has results
function M.on_state_loaded()
  watch_flags()
  if M.enabled() then M.send_info() end
end

-- (the results' fields: an error for one of another type)
local function integers(message, key)
  local v = message[key]
  if v == nil then return {} end
  if type(v) ~= "table" or v == json.null then error(key .. ": not a list", 0) end
  local list = {}
  for i, e in ipairs(v) do
    if type(e) ~= "number" or e ~= e or e == math.huge or e == -math.huge then error(key .. ": not numbers", 0) end
    list[i] = math.tointeger(e < 0 and math.ceil(e) or math.floor(e))
  end
  return list
end

-- Whether the results fit the minigame's type
local function valid_results(r, type, duelists)
  if type == T.BATTLE then
    if #r.ranks ~= 4 then return false end
    for _, rank in ipairs(r.ranks) do
      if rank < 1 or rank > 4 then return false end
    end
    return true
  elseif type == T.DUEL then
    if r.winner == 0 then return true end
    for _, d in ipairs(duelists) do
      if d == r.winner - 1 then return true end
    end
    return #duelists == 0 and r.winner >= 1 and r.winner <= 4
  elseif type == T.ONE_V_THREE or type == T.TWO_V_TWO or type == T.FOUR_PLAYER then
    if #r.coins ~= 4 then return false end
    for _, c in ipairs(r.coins) do
      if c < 0 or c > 999 then return false end
    end
    return true
  end
  return false
end

-- What the bingo site sends: the cards (sent when the scripts connect again: the bingo page gets the minigame being
-- played again) and the results ({"type": "superstars-results", "game": its name, "coins": [4 players' coins] for
-- 4-player, 1 vs 3 and 2 vs 2, "ranks": [4 players' places, 1-4] for Battles, "winner": the player 1-4 or 0 for a tie,
-- for duels})
function M.server_message(text)
  local message = json.decode(text)
  if type(message) ~= "table" or message == json.null then return end -- (mp_lib logs it)
  if message.type == "cards" then
    if S.phase ~= PHASE.NONE then M.send_info() end
  elseif message.type == "superstars-results" then
    local ok, r = pcall(function()
      local g, w = message.game, message.winner
      if g ~= nil and type(g) ~= "string" then error("game: not text", 0) end
      if w ~= nil and (type(w) ~= "number" or w ~= w or w == math.huge or w == -math.huge) then
        error("winner: not a number", 0)
      end
      return {game = g or "", coins = integers(message, "coins"), ranks = integers(message, "ranks"),
              winner = w and math.tointeger(w < 0 and math.ceil(w) or math.floor(w)) or -1}
    end)
    if not ok then return log.error("Mario Party 3: the server's superstars-results message isn't valid: " .. r) end
    if S.phase == PHASE.NONE or r.game ~= name_of(S.game) then
      return log.warn("Ignoring Superstars results for " .. r.game .. " (current minigame: " .. name_of(S.game) .. ")")
    end
    if not valid_results(r, S.type, S.duelists) then
      return log.warn("Ignoring invalid Superstars results: " .. text)
    end
    S.results = r
    S.has_results = true
    log.info("Received Superstars results for " .. name_of(S.game))
    M.send_info()
  end
end

-- --- The roulette ---

-- A new game starts the queues over
function M.new_game(scene)
  if scene == SCENE.START_BOARD then S.queues = {} end
end

function M.scene_changed(scene)
  if scene == game.data.currentScene then return end
  if scene == SCENE.START_BOARD or scene == SCENE.CASTLE_GROUNDS or scene == SCENE.TITLE_SCREEN then M.reset() end
end

-- Only the two duelists need to be human to play a duel in Superstars.
local function human_duel()
  return #S.duelists == 2 and not mp.is_cpu(S.duelists[1]) and not mp.is_cpu(S.duelists[2])
end

-- MBMgCallListCreate: a buffer on the board's temporary heap for this roulette's names. (One for each roulette,
-- instead of when the board loads, also works right after a save state loads.)
function M.roulette_made()
  if not on_party_board() then return end
  local duel = gpr.a0 == 2
  if duel and not human_duel() then return end
  S.name_buffer = mp.malloc_temp(NAME_SLOT_SIZE * 5)
  if not duel then return end
  -- The duel roulette (5) 3 long, laid out like the other 3-long roulettes (1). These tables are the board
  -- overlay's data, which is loaded again with the board.
  mem.set_u8(0x80100E1D, 3)                         -- Number of entries
  mem.set_u8(0x80100E89, mem.u8(0x80100E85))        -- Window Y
  mem.set_u8(0x80100E91, mem.u8(0x80100E8D))        -- Cursor Y
  mem.set_u32(0x801020C4, mem.u32(0x801020B4))      -- Entry rectangles
end

-- Fills the roulette with count Superstars minigames for its type (prevent_repeat_minigames' populate calls it, from
-- the game's roulette: draws from this module's random numbers), with MP3 minigames of the type as placeholders.
-- Returns false if the roulette should be filled as usual instead.
function M.populate_roulette(type, count)
  S.roulette = {}
  if type == T.DUEL and not human_duel() then return false end
  local all = games_for(type)
  if #all == 0 or count == 0 or count > 5 then return false end

  local placeholders = {}
  for _, g in ipairs(game.minigames_of(type)) do
    if #placeholders < count then placeholders[#placeholders + 1] = g end
  end
  if #placeholders < count then return false end

  local choices = {}
  for _, g in ipairs(all) do
    if not M.blocked[g] then choices[#choices + 1] = g end
  end
  if #choices == 0 then choices = all end
  local chosen = {}
  for _, g in ipairs(choices) do chosen[g] = true end

  -- The queue has every (unblocked) minigame of the list. Battles skip its coin minigames, which stay in the queue
  -- for the 4-player roulettes.
  local key = tostring(queue_key(type))
  if rrandom.stream_empty(S.queues[key]) then S.queues[key] = rrandom.stream(choices) end
  local pick = rrandom.stream_next(S.queues[key], function(g) return allowed(g, type) end)
  local others, rest = {}, {}
  for _, g in ipairs(choices) do
    if g ~= pick and allowed(g, type) then others[#others + 1] = g end
  end
  for _, g in ipairs(all) do
    if g ~= pick and not chosen[g] and allowed(g, type) then rest[#rest + 1] = g end
  end
  rrandom.shuffle(others)
  rrandom.shuffle(rest)
  for _, g in ipairs(rest) do others[#others + 1] = g end

  -- At most one coin minigame and one Bowser minigame in a roulette
  local names = {pick}
  local function fits(g)
    for _, o in ipairs(names) do
      if (is_coin(g) and is_coin(o)) or (is_bowser(g) and is_bowser(o)) then return false end
    end
    return true
  end
  for _, g in ipairs(others) do
    if #names == count then break end
    if fits(g) then names[#names + 1] = g end
  end
  local i = 1
  while #names < count do
    names[#names + 1] = names[i]
    i = i + 1
  end
  rrandom.shuffle(names)

  for k, g in ipairs(names) do
    game.data.minigameRoulette[k - 1] = placeholders[k]
    S.roulette[placeholders[k]] = g
  end

  if S.name_buffer ~= 0 then
    for k, g in ipairs(names) do
      -- A plain label: no <END>, which would make the window show a "press A" arrow. Coin minigames are yellow,
      -- Bowser minigames red.
      local label = is_coin(g) and "<YELLOW>" .. name_of(g) .. "<RESET>" or
                    is_bowser(g) and "<RED>" .. name_of(g) .. "<RESET>" or name_of(g)
      local text = mp.format_text(label .. "<NUL><NUL>")
      if #text > NAME_SLOT_SIZE then text = text:sub(1, NAME_SLOT_SIZE - 2) .. "\0\0" end
      mem.write_bytes(S.name_buffer + (k - 1) * NAME_SLOT_SIZE, text)
    end
  else
    log.warn("No buffer for Superstars minigame names; the roulette will show MP3 minigame names")
  end

  for k, g in ipairs(names) do
    if g == pick then
      S.landing = k - 1
      break
    end
  end
  on_exec_once(0x800DF120, M.land)

  S.type = type
  if type ~= T.DUEL then S.duelists = {} end
  return true
end

function M.land()
  gpr.v0 = S.landing
end

-- GWMgUnlockCheck: every roulette entry is shown, even if its placeholder MP3 minigame is still locked
function M.unlock_checking()
  if empty(S.roulette) or not on_party_board() then return end
  on_exec_once(gpr.ra, M.unlocked)
end

function M.unlocked() gpr.v0 = 1 end

-- func_8005B43C (set window message): the MP3 minigame's name becomes the Superstars minigame's
function M.name_shown()
  if empty(S.roulette) or S.name_buffer == 0 or not on_party_board() then return end
  local id = gpr.a1
  if id < 0x4700 or id >= 0x4748 then return end -- (the minigames' names)
  local g = id - 0x4700 + 1
  if S.roulette[g] == nil then return end
  for i = 0, 4 do
    if game.data.minigameRoulette[i] == g then
      gpr.a1 = S.name_buffer + i * NAME_SLOT_SIZE
      return
    end
  end
end

-- func_800E11C0 (the duel roulette): who duels
function M.duel_roulette()
  if not on_party_board() then return end
  S.duelists = {gpr.a0, gpr.a1}
end

-- GWMgNoSet: the roulette has landed on a minigame
function M.landed()
  if empty(S.roulette) or not on_party_board() then return end
  local selected = S.roulette[game.s8(gpr.a0)]
  if selected then
    S.game = selected
    S.has_results = false
    S.phase = PHASE.SELECTED
    watch_flags()
    log.info("Superstars minigame: " .. name_of(S.game) .. " (" .. game.MINIGAME_TYPE_NAMES[S.type] .. ")")
    M.send_info()
  end
  S.roulette = {}
  S.name_buffer = 0 -- (only this roulette's)
end

-- --- The message, and waiting for the results ---

-- MBVsSprKill: the roulette process (regular, battle and duel) calls it after the roulette closes. The "play it in
-- Superstars" message is shown from that process, which keeps the board waiting on it. (It can't wait for the wipe to
-- the minigame instead: the wipe is drawn over the message.)
function M.roulette_closed()
  if S.phase ~= PHASE.SELECTED or not on_party_board() then return end
  M.show_message()
end

-- The music fades out as the board does before a minigame (func_800F93A4), so it doesn't play during the Superstars
-- minigame. Battles and duels play their music on a second track (D_800C9930).
local function fade_out_board_music()
  local FRAMES = 60
  call_game(0x8004A994, {FRAMES}) -- HuAudSeqFadeOut: fades the main track
  local track = mem.s16(0x800C9930)
  if track ~= -1 then
    mem.set_u16(0x800C9930, 0xFFFF)
    call_game(0x800039A4, {track, FRAMES}) -- Fades the battle or duel track
    call_game(0x8004A950, {})             -- Stops the main track
  end
  if mem.s16(0x800CE206) ~= 0 then
    mem.set_u16(0x800CE206, 0)
    call_game(0x8004A950, {})
  end
end

-- The players of the Superstars minigame, laid out by team for the message window, each line centered:
--   4-player and Battle: two pairs   2 vs 2: team / vs. / team   1 vs 3: solo / vs. / two of the team / the third
--   duel: A / vs. / B
-- Widths come from the game's font table; the padding is 4- and 10-pixel spaces, so it's within 1-2 pixels.
local function team_lines(text_width)
  local GAP = 16 -- Between the two names of a pair
  local function name(i)
    local c = game.players[i].character
    return game.bingo_name(c) or mp.CHARACTER_NAMES[c] or "UNDEFINED_CHARACTER"
  end
  local function pair(a, b) return name(a) .. game.message_space(GAP) .. name(b) end
  local blue, red = {}, {}
  for i = 0, 3 do
    local color = game.panels[i].color
    if color == mp.PANEL_COLOR.BLUE then
      blue[#blue + 1] = i
    elseif color == mp.PANEL_COLOR.RED then
      red[#red + 1] = i
    end
  end
  local split = #blue + #red == 4

  local lines
  local d = S.duelists
  if S.type == T.DUEL and #d == 2 and d[1] < 4 and d[2] < 4 then
    lines = {name(d[1]), "vs.", name(d[2])}
  elseif S.type == T.TWO_V_TWO and split and #blue == 2 then
    local first, second = blue, red
    if red[1] < blue[1] then first, second = red, blue end
    lines = {pair(first[1], first[2]), "vs.", pair(second[1], second[2])}
  elseif S.type == T.ONE_V_THREE and split and (#blue == 1 or #red == 1) then
    local solo, team = blue, red
    if #red == 1 then solo, team = red, blue end
    lines = {name(solo[1]), "vs.", pair(team[1], team[2]), name(team[3])}
  else
    lines = {pair(0, 1), pair(2, 3)}
  end

  local width = text_width
  for _, l in ipairs(lines) do width = math.max(width, game.message_text_width(l)) end
  for k, l in ipairs(lines) do lines[k] = game.message_space((width - game.message_text_width(l)) // 2) .. l end
  return lines
end

function M.show_message()
  S.phase = PHASE.WAITING
  watch_flags()
  fade_out_board_music()
  -- Coin minigames are yellow and Bowser minigames red, as on the roulette
  local color = is_coin(S.game) and "<YELLOW>" or is_bowser(S.game) and "<RED>" or "<CYAN>"
  local intro = {"Let's play <OUTLINE>" .. color .. name_of(S.game) .. "<NO_OUTLINE><RESET>",
                 "in <OUTLINE><YELLOW>Mario Party Superstars<NO_OUTLINE><RESET>!"}
  local outro = {"When you're done, enter the", "results on the Bingo page."}
  local width = 0
  for _, l in ipairs(intro) do width = math.max(width, game.message_text_width(l)) end
  for _, l in ipairs(outro) do width = math.max(width, game.message_text_width(l)) end
  local teams = team_lines(width)
  local message = table.concat(intro, "\n") .. "\n\n" .. (#teams == 0 and "" or table.concat(teams, "\n") .. "\n\n") ..
                  table.concat(outro, "\n")
  game.show_global_message(message, -1, true, NAME, "message_closed")
end

function M.message_closed()
  if S.phase ~= PHASE.WAITING then return end
  if have_results() then
    S.phase = PHASE.READY
    watch_flags()
  else
    -- (input is blocked until the results come, so this shouldn't happen)
    log.warn("The Superstars message closed without results; playing the MP3 minigame instead")
    M.reset()
  end
end

-- func_800EE2DC (a message waits for any player): if every player is a computer, the message goes on by itself. While
-- it waits for the results, the players are humans to this function, so it waits for A instead.
function M.flags_read(flags, i)
  if S.phase ~= PHASE.WAITING then return nil end
  local pc = emu.pc()
  if pc < 0x800EE2DC or pc >= 0x800EE614 or not game.is_party_board_scene() then return nil end
  for j = 0, 3 do
    if not mp.is_cpu(j) then return nil end
  end
  return flags & 0xFE
end

-- Nobody can close the message until the results come, then A closes it
function M.input(port, buttons)
  if S.phase ~= PHASE.WAITING then return nil end
  if have_results() and (emu.frame() // 4) % 2 == 0 then return 0x0080 end -- A
  return 0
end

-- --- The results ---

-- Writes the entered results where the minigame would have, and returns the overlay to go to next (the results
-- screen, or the board for duels), or nil
local function apply_results()
  local r = S.results
  log.info("Superstars results for " .. name_of(S.game) .. ": coins=[" .. table.concat(r.coins, ", ") ..
           "] ranks=[" .. table.concat(r.ranks, ", ") .. "] winner=" .. r.winner)
  local players = game.players
  if S.type == T.BATTLE then
    for i = 0, 3 do
      players[i].gameCoinsExtra = 0                                         -- (battleCoins)
      players[i].gameCoinsMain = math.max(0, math.min(3, r.ranks[i + 1] - 1)) -- (battleRank)
    end
    return SCENE.BATTLE_GAME_RESULTS
  elseif S.type == T.DUEL then
    for i = 0, 3 do
      players[i].gameCoinsExtra = 0
      players[i].gameCoinsMain = r.winner == i + 1 and 10 or 0 -- (any coins win)
    end
    return SCENE.CHILLY_WATERS_BOARD + game.data.currentBoard
  elseif S.type == T.ONE_V_THREE or S.type == T.TWO_V_TWO or S.type == T.FOUR_PLAYER then
    for i = 0, 3 do
      players[i].gameCoinsExtra = 0
      players[i].gameCoinsMain = math.max(0, math.min(999, r.coins[i + 1]))
    end
    return SCENE.MINIGAME_RESULTS
  end
  return nil -- (Superstars minigames are never for the other types)
end

-- omOvlCallEx: the rules screen and the minigame are skipped, going straight to the results
function M.overlay_called()
  if gpr.a0 ~= SCENE.MINIGAME_RULES or S.phase == PHASE.NONE or not main_code() then return end
  if S.phase == PHASE.READY and have_results() then
    local next = apply_results()
    if next then
      gpr.a0 = next
      if game.is_board_scene(next) then
        -- Duels have no results screen: the board pays the winner itself (MBKettouResultExec). Back to the board, as
        -- MBOvlCallExec does once a minigame returns.
        gpr.a1 = 2
        gpr.a2 = 0x192
        mem.set_u16(0x800D4196, 0) -- D_800D4190_main.stat
      end
    end
  else
    log.warn("No Superstars results were entered for " .. name_of(S.game) .. "; playing the MP3 minigame instead")
  end
  M.reset()
end

return M
