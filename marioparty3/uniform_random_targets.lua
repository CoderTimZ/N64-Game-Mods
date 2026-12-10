-- The game's random player picks don't depend on rank. The Warp Block, the items
-- that pick a random player, and the computers' choices that use the same pick (func_800EF0D8, which favors the leader)
-- pick each player equally. Boo's "random" option, which humans can choose, picks equally among the opponents with
-- something to steal: the game favors the leader for stars, and for coins always picks the lowest-ranked opponent with
-- coins. A Golden Mushroom's first two dice are as likely to match as any two dice: the game makes them match 1 time
-- in 10 (1 in 6 after someone has rolled three 7s).
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"

local M = {}

-- Where each board's Boo event reads the "random" target from its list of opponents (rankedPlayers[i], with v0 =
-- i * 4), after the code before it picked i. It's the same on every board.
local BOO_TARGET_CODE = {0x50400005, 0x2610FFFF, 0x82E2000F, 0x14620004, 0x00101080, 0x2610FFFF, 0x0601FFF1,
                         0x00101080, 0x03A21021, 0x9452007A, 0x24110001}
local BOO_TARGET_OFFSET = 8 * 4  -- The addu v0,sp,v0 in BOO_TARGET_CODE
local BOO_OPPONENTS = 32 + 88    -- The opponents (player indexes, best rank first) on the stack, one per word
local BOO_MENU = 174             -- The steal chosen: 0 for coins, otherwise a star
local CODE = game.code(0x800EF1E0, 0x800EF1F8)
local DOUBLES_CODE = game.code(0x800DC234)

local S = state {boo_hooks = {}} -- The Boo events' hooks (dynamic: a save state has the ones for its board's
                                  -- code): their ids

function M.setup()
  on_exec(0x800EF1E0, M.random_player_picked)
  on_exec(0x800DC234, M.golden_mushroom_doubles)
  on_write(game.data, "booRoutinePtr", M.boo_routine_written)
  on_write(game.data, "currentScene", M.scene_changed)
end

-- func_800EF0D8: the pick in v0, s4 set if not the current player
function M.random_player_picked()
  if not game.is_board_scene() or not mp.known_code(NAME, CODE) then return end
  local choices = {}
  for i = 0, 3 do
    if gpr.s4 == 0 or i ~= game.data.currentPlayerIndex then choices[#choices + 1] = i end
  end
  gpr.v0 = choices[random.int(#choices)]
end

-- func_800DC128, as the first of a Golden Mushroom's three dice blocks appears: the game's MBRand (1 in 10, or 1 in 6)
-- returned v0, and 0 makes the first two dice the same number (predecidedRollValue). Never 0: both are random.
function M.golden_mushroom_doubles()
  if not game.is_board_scene() or not mp.known_code(NAME, DOUBLES_CODE) then return end
  gpr.v0 = 1
end

local function unhook_boo_targets()
  for _, id in ipairs(S.boo_hooks) do remove_hook(id) end
  S.boo_hooks = {}
end

local function find_boo_targets()
  unhook_boo_targets()
  local hooks = S.boo_hooks
  for _, a in ipairs(mem.find(table.unpack(BOO_TARGET_CODE))) do
    hooks[#hooks + 1] = on_exec(a + BOO_TARGET_OFFSET, M.boo_target_picked, a + BOO_TARGET_OFFSET)
  end
end

-- A save state without this module's state (so without its hooks) on a board: the board's code is found again
function M.on_state_loaded(restored)
  if not restored and game.is_board_scene() then find_boo_targets() end
end

-- (the board's code is loaded by now)
function M.boo_routine_written(routine)
  if routine ~= 0 and game.is_board_scene() then find_boo_targets() end
end

function M.scene_changed(scene)
  if not game.is_board_scene(scene) then unhook_boo_targets() end
end

function M.boo_target_picked(pc)
  if not game.is_board_scene() then return end
  local code = pc - BOO_TARGET_OFFSET
  for i, w in ipairs(BOO_TARGET_CODE) do
    if mem.u32(code + 4 * (i - 1)) ~= w then return end
  end
  local stars = mem.u16(gpr.sp + BOO_MENU) ~= 0
  local choices = {}
  for i = 0, 2 do
    local p = mem.u32(gpr.sp + BOO_OPPONENTS + 4 * i)
    if p < 4 and p ~= game.data.currentPlayerIndex then
      local player = game.players[p]
      if (stars and player.stars > 0) or (not stars and player.coins > 0) then choices[#choices + 1] = i end
    end
  end
  if #choices > 0 then gpr.v0 = choices[random.int(#choices)] * 4 end
end

return M
