-- Super Hard computers play some mini-games at a lower level, and computers teamed with a human play like a computer's
-- partner
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local SCENE, CPU = game.SCENE, game.CPU_DIFFICULTY
local LOG_JAM_CODE = game.code(0x8010896C, 0x80108BCC)
local SLOT_SYNCH_CODE = game.code(0x801071DC, 0x801073AC, 0x80107500, 0x8010746C, 0x801074D4)

-- The level a Super Hard computer plays each of these mini-games at
local LEVELS = {
  [SCENE.TOADSTOOL_TITAN] = CPU.NORMAL,
  [SCENE.BABY_BOWSER_BROADSIDE] = CPU.HARD, [SCENE.HYPER_HYDRANTS] = CPU.HARD, [SCENE.THE_BEAT_GOES_ON] = CPU.HARD,
  [SCENE.CHEEP_CHEEP_CHASE] = CPU.HARD, [SCENE.POPGUN_PICK_OFF] = CPU.HARD, [SCENE.BOWSER_TOSS] = CPU.HARD,
  [SCENE.SILLY_SCREWS] = CPU.HARD,
}

function M.setup()
  for i = 0, 3 do on_read(game.players[i], "cpuDifficulty", M.difficulty_read) end
  on_exec_done(0x8010896C, M.log_jam_partner)
  on_exec_done(0x80108BCC, M.log_jam_partner)
  on_exec_done(0x801071DC, M.slot_synch_round)
  on_exec_done(0x801073AC, M.slot_synch_team_symbol)
  on_exec_done(0x80107500, M.slot_synch_no_copy)
  on_exec(0x8010746C, M.slot_synch_aim)
  on_exec(0x801074D4, M.slot_synch_miss)
end

function M.difficulty_read(difficulty)
  if difficulty ~= CPU.SUPER_HARD then return end
  return LEVELS[game.scene()]
end

-- In Log Jam, a computer only presses a wrong button if its teammate is a computer too: its two press decisions check
-- the teammate's computer flag (0x1E in the teammate's Log Jam data), so a human's partner never makes a mistake. The
-- check reads as a computer, so it plays like a computer's partner.
function M.log_jam_partner()
  if game.scene() == SCENE.LOG_JAM and mp.known_code(NAME, LOG_JAM_CODE) then gpr.v0 = 1 end
end

-- In Slot Synch, a computer teamed with a human ignores its level: it never misses, and stops on whatever symbol the
-- human stopped on, even -1. It plays like a computer's partner instead (its level sets how long it waits and its
-- chance to miss), aiming for +3, or for the human's symbol once the human has stopped, unless that's -1 (then it stays
-- off -1, so the round scores nothing instead of -1).
-- Each player's Slot Synch data (s1, and the teammate's in s2): 0x00 reel, 0x22 computer flag, 0x2C the symbol it aims
-- for (0: +3, 1: +1, 2: +2, 3: -1).
local function human_partner()
  return game.scene() == SCENE.SLOT_SYNCH and mp.known_code(NAME, SLOT_SYNCH_CODE) and
         mem.s16(gpr.s2 + 0x22) == 0
end

-- The symbol the teammate's reel stopped on, or -1 while it's spinning
local function partner_symbol()
  local reel = mem.u32(0x8010DF7C) + mem.s16(gpr.s2) * 0x3C
  if mem.s16(reel + 0x0C) ~= 0 then return -1 end
  local angle = mem.f32(reel + 0x30) + 45
  if angle > 360 then angle = angle - 360 elseif angle < 0 then angle = angle + 360 end
  local quarter = math.tointeger(angle // 90) or 0
  return mem.u8(0x8010D854 + mem.u8(reel + 0x03) * 4 + quarter)
end

-- Round setup: the computer-partner path
function M.slot_synch_round() if human_partner() then gpr.v0 = 1 end end
-- The symbol it picks for the team: +3
function M.slot_synch_team_symbol() if human_partner() then gpr.v0 = 0 end end
-- Don't wait to copy the human
function M.slot_synch_no_copy() if human_partner() then gpr.v0 = 1 end end

-- Before deciding whether to stop: aim for the human's symbol, unless it's -1
function M.slot_synch_aim()
  if not human_partner() then return end
  local symbol = partner_symbol()
  if symbol >= 0 then mem.set_u16(gpr.s1 + 0x2C, symbol == 3 and 0 or symbol) end
end

-- A miss stops on a symbol other than the one it aims for: not on the human's -1 either
function M.slot_synch_miss()
  if human_partner() and gpr.v0 == 3 and partner_symbol() == 3 then gpr.v1 = 3 end
end

return M
