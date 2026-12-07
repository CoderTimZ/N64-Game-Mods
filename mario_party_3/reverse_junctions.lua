-- A player who uses a Reverse Mushroom on a space where paths join chooses the way back.
--
-- The board code's walk (func_800FCA7C) steps from the player's current space (+0x0F, +0x10: chain and index) to the
-- next one (+0x11, +0x12), keeps the one they came from (+0x15, +0x16), and sets the next one to the index + 1 (- 1
-- walking backward: +0x17 & 0x01). On a Reverse Mushroom (+0x17 & 0x80), the walk starts by turning around: the next
-- space is the previous one. When the move ends, the two are swapped back and 0x81 is cleared.
-- Where paths join, the space has an event that asks which way to go back, but it runs only while 0x80 is set and
-- steps are left: a player who passes the space walking backward chooses, but one who uses a Reverse Mushroom on it
-- goes back the way they came (or, where their reverse move ended there, a way the board picked).
-- Here, a reverse move from such a space runs its event first, as if the player had just come to it from the space
-- after it, so both ways back are offered:
-- - "Double reverse": unless the player walked onto the space forward (not with a Reverse Mushroom) and hasn't moved
--   since, so the way they came is the way back. A reverse move that ended there, or an event that moved them there,
--   leaves the way back unclear, whatever previous space the game or the board's events have set. So the step that
--   walked each player onto their space is remembered here (across turns and mini-games), and forgotten when they're
--   found somewhere else without walking there. A Warp Block's swap (MBPlayerMasuSwap) trades the two players' spaces,
--   previous spaces and direction, and their remembered steps with them: a player swapped onto a space the other
--   player walked onto goes back the way that player came.
--   This is what boards made with PartyPlanner64 (since it asks at joins whenever the way back isn't clear) do by
--   themselves, so there it does nothing.
-- - "Always": every time. On those PartyPlanner64 boards, the space's event asks at the start of the move by itself
--   (activation type 8, before the player steps off) unless the previous space leads into the space, so the previous
--   space is set to the space after it instead.
-- Either way, a player who already walks backward without a Reverse Mushroom (turned around at a closed gate or a dead
-- end) is turned forward by it, away from the ways back: they aren't asked.
-- Computers choose the way the event has them choose.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

local REVERSE_START = 0x800FD1A0  -- The walk on a Reverse Mushroom: next = previous (s2 = the player)
local REVERSE_TURNED = 0x800FD1BC -- ... and turned around
local STEP = 0x800FD20C           -- The walk, about to step to the next space (s2 = the player)
local SWAP = 0x800ECD00           -- MBPlayerMasuSwap(player, player): -1 = the current player
local PLAYERS, CHAIN_COUNT, SPACES, CHAINS = game.PLAYERS, 0x80105212, 0x80105214, 0x80105218

local s8, s16 = game.s8, game.s16
local CODE = game.code(REVERSE_START, REVERSE_TURNED, STEP, SWAP)

-- On a board, with its US code
local function active() return game.is_board_scene() and mp.known_code(NAME, CODE) end

M.always = config.reverse_junctions_mode == "Always"

local function none() return {-1, -1, -1, -1} end

local S = saved {
  -- Each player's step that walked them onto their space (player i at i + 1): the chain positions it was from and
  -- to, {chain, index, chain, index} (all -1: none)
  walked_onto = {none(), none(), none(), none()},
  resolving = false, -- Running the junction's events at the start of a reverse move
  player = 0,        -- ... for the player at this address
  junction = {},     -- ... the events left to run
  before = {},       -- ... and the player's bytes before (+0x11, +0x12, +0x15, +0x16, +0x17)
}

function M.setup()
  on_write(game.data, "currentScene", M.starting)
  on_exec(STEP, M.stepping)
  on_exec(SWAP, M.swapping)
  on_frame(M.frame)
  on_exec(REVERSE_START, M.reverse_starting)
end

-- The space at a chain position, or -1 if there's no such position
local function space_at(chain, index)
  if chain < 0 or chain >= mem.u16(CHAIN_COUNT) or index < 0 or not mem.valid(mem.u32(CHAINS)) then return -1 end
  local c = mem.u32(CHAINS) + chain * 8
  if index >= mem.s16(c) or not mem.valid(mem.u32(c + 4)) then return -1 end
  return mem.s16(mem.u32(c + 4) + index * 2)
end

local function position_space(player, offset)
  return space_at(mem.s8(player + offset), mem.s8(player + offset + 1))
end

local function player_index(p)
  if p >= PLAYERS and p < PLAYERS + 4 * 0x38 and (p - PLAYERS) % 0x38 == 0 then return (p - PLAYERS) // 0x38 end
  return -1
end

-- Whether an event's code checks for a Reverse Mushroom (lbu from +0x17, andi 0x80) before its return
local function checks_reverse_mushroom(f)
  if not mem.valid(f) then return false end
  local flags = false
  for i = 0, 47 do
    local w = mem.u32(f + i * 4)
    if w >> 26 == 0x24 and w & 0xFFFF == 0x17 then flags = true end
    if flags and w >> 26 == 0x0C and w & 0xFFFF == 0x80 then return true end
    if w == 0x03E00008 then return false end -- jr ra
  end
  return false
end

-- Whether an event is a PartyPlanner64 join's that asks by itself: it checks the player walks backward (lbu from
-- +0x17, andi 1), then the previous space (lb from +0x16), before its return
local function asks_by_itself(f)
  if not mem.valid(f) then return false end
  local seen = 0
  for i = 0, 47 do
    local w = mem.u32(f + i * 4)
    if seen == 0 and w >> 26 == 0x24 and w & 0xFFFF == 0x17 then seen = 1
    elseif seen == 1 and w >> 26 == 0x0C and w & 0xFFFF == 1 then seen = 2
    elseif seen == 2 and w >> 26 == 0x20 and w & 0xFFFF == 0x16 then return true end
    if w == 0x03E00008 then return false end -- jr ra
  end
  return false
end

-- A space's events of an activation type that run directly (execution type 1) and whose code is of a kind (up to 4)
local function events(space, activation, kind)
  local found = {}
  if space < 0 or not mem.valid(mem.u32(SPACES)) then return found end
  local e = mem.u32(mem.u32(SPACES) + space * game.SPACE_SIZE + 0x20)
  while mem.valid(e) and mem.s16(e) ~= 0 and #found < 4 do
    local f = mem.u32(e + 4)
    if mem.s16(e) == activation and mem.s16(e + 2) == 1 and kind(f) then found[#found + 1] = f end
    e = e + 8
  end
  return found
end

-- A new game: nobody has walked anywhere yet
function M.starting(scene)
  if scene == game.SCENE.START_BOARD then S.walked_onto = {none(), none(), none(), none()} end
end

-- Each step: one forward (not on a Reverse Mushroom, nor turned around) walks the player onto the next space
function M.stepping()
  if not active() then return end
  local p = gpr.s2
  local i = player_index(p)
  if i < 0 then return end
  local w = S.walked_onto
  if mem.u8(p + 0x17) & 0x81 ~= 0 then
    w[i + 1] = none()
  else
    w[i + 1] = {mem.s8(p + 0x0F), mem.s8(p + 0x10), mem.s8(p + 0x11), mem.s8(p + 0x12)}
  end
end

-- A swap (a Warp Block's) trades the players' spaces, previous spaces and directions, and so their steps here
function M.swapping()
  if not active() then return end
  local function player(r)
    local n = s16(r)
    return n < 0 and game.data.currentPlayerIndex or n
  end
  local a, b = player(gpr.a0), player(gpr.a1)
  if a < 0 or a >= 4 or b < 0 or b >= 4 or a == b then return end
  local w = S.walked_onto
  w[a + 1], w[b + 1] = w[b + 1], w[a + 1]
end

-- A player found neither where the step was from (it's under way) nor where it went was moved without walking
function M.frame()
  if not game.is_board_scene() then return end
  local walked = S.walked_onto
  for i = 0, 3 do
    local w = walked[i + 1]
    if w[3] >= 0 then
      local p = PLAYERS + i * 0x38
      local chain, index = mem.s8(p + 0x0F), mem.s8(p + 0x10)
      if not (chain == w[1] and index == w[2]) and not (chain == w[3] and index == w[4]) then
        walked[i + 1] = none()
      end
    end
  end
end

-- Whether the player walked onto their space, and hasn't moved since
local function walked_here(i, chain, index)
  local w = S.walked_onto[i + 1]
  return w[3] == chain and w[4] == index
end

-- A reverse move from a space where paths join: its junction event picks the way back
function M.reverse_starting()
  if S.resolving or not active() then return end
  local p = gpr.s2
  local i = player_index(p)
  if i < 0 then return end
  -- Already walking backward: the Reverse Mushroom turns them forward
  if mem.u8(p + 0x17) & 1 ~= 0 then return end
  local chain, index = mem.s8(p + 0x0F), mem.s8(p + 0x10)
  -- Paths join here, with a space after it (where the path forks forward, at a chain's end, there's one way back)
  local space = space_at(chain, index)
  if space < 0 or space_at(chain, index + 1) < 0 then return end
  if #events(space, 8, asks_by_itself) > 0 then
    if not M.always then return end
    -- From the space after it: the space's event asks before the first step
    mem.set_u8(p + 0x15, chain & 0xFF)
    mem.set_u8(p + 0x16, (index + 1) & 0xFF)
    log.info("Reverse Mushroom on a junction (space " .. space .. "): its event asks P" .. (i + 1) ..
             " which way to go back")
    return
  end
  if not M.always and walked_here(i, chain, index) then return end
  local junction = events(space, 1, checks_reverse_mushroom)
  if #junction == 0 then return end
  S.before = {mem.u8(p + 0x11), mem.u8(p + 0x12), mem.u8(p + 0x15), mem.u8(p + 0x16), mem.u8(p + 0x17)}
  mem.set_u8(p + 0x15, chain & 0xFF)
  mem.set_u8(p + 0x16, (index + 1) & 0xFF)
  mem.set_u8(p + 0x12, 0xFF) -- Until the event picks
  S.resolving = true
  S.player = p
  S.junction = junction
  log.info("Reverse Mushroom on a junction (space " .. space .. "): asking P" .. (i + 1) .. " which way to go back")
  M.resolve(0)
end

-- (each event waits for the game: a game call)
function M.resolve(result)
  if #S.junction > 0 then
    local f = table.remove(S.junction, 1)
    start_call(f, {}, M.resolve)
    return
  end
  S.resolving = false
  local p = S.player
  -- It picked one of the ways back (not the space after it, where the start's event sends a player back), and turned
  -- them around
  local next = position_space(p, 0x11)
  if next >= 0 and next ~= position_space(p, 0x15) then
    emu.jump(REVERSE_TURNED)
    return
  end
  -- Otherwise, as it was
  for k, o in ipairs({0x11, 0x12, 0x15, 0x16, 0x17}) do mem.set_u8(p + o, S.before[k]) end
  log.info("No way back picked on the junction: P" .. (player_index(p) + 1) .. " goes back the way they came")
end

return M
