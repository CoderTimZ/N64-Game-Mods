-- Deep Bloober Sea's Blowfish (landing on ? spaces 80-85): who mashes, how presses decide who is pulled in, the arrow
-- and where it sends them. The first mover lands on 82 with two others on 81 and 84: one a human who presses nothing,
-- one a CPU left alone, and the lander a CPU whose press count is set to 25 just before it's checked.
--   tools\test.ps1 mp3 blowfish.event -Notes
local t = require "rmg.test"
local game = require "marioparty3"
local h = require "marioparty3.mp3_test"

local M = {}

local EVENT = 0x80119DB0      -- the Blowfish's event
local ARROW = 0x80119ED0      -- just after MBRand(7) picks the arrow (v0: 0 -> space 4, 1-3 -> 68, 4-6 -> Start)
local MASH_START = 0x8011A4E0 -- the 120-frame mash loop starts
local MASH_END = 0x8011A798   -- and ends
local CHECK = 0x8011A7F8      -- each taking part: its presses (s0 + 192) checked against 25 (s2 = the player)
local GW_STAR = 0x800CD05D    -- GwSystem.current_star_spawn (then star_spawn_indices[8] at +1)

local function run(star86)
    h.all_cpu()
    if star86 then mem.set_u8(GW_STAR + 1 + mem.s8(GW_STAR), 7) end -- (the Star's spot made the 8th, space 86)
    mem.set_u8(0x800CD06E, 0)
    mem.set_u8(0x800CD06B, 1) -- (no minigame explanations)
    local first = mem.s8(0x800CD067)
    if first < 0 or first > 3 then first = 0 end
    local others = {}
    for i = 0, 3 do if i ~= first then others[#others + 1] = i end end
    local human, cpu, away = others[1], others[2], others[3]
    h.put(human, 10, 2) -- (chain 10: 79 80 81 82 83 84 85 86 87)
    h.put(cpu, 10, 5)
    h.set_cpu(human, false, 1)
    h.land_on(first, 82)
    t.note("first mover ", first, ", human on 81 ", human, ", CPU on 84 ", cpu, ", away ", away, " on ", h.space_of(away))

    local v = {counts = {}, started = nil}
    test.on_exec(EVENT, function() v.event = test.frame() end)
    test.on_exec(ARROW, function() v.arrow = gpr.v0 end)
    test.on_exec(MASH_START, function() v.mash = test.frame() end)
    test.on_exec(MASH_END, function() v.mash_end = test.frame() end)
    test.on_exec(CHECK, function()
      local i = gpr.s2
      local at = (gpr.s0 & 0xFFFFFFFF) + 192
      v.counts[i] = mem.u32(at)
      if i == first and not star86 then mem.set_u32(at, 25) end
    end)
    t.wait_until(function() return v.event ~= nil end, "the Blowfish", 60 * 60 * 4)
    local star = mem.s8(GW_STAR)
    t.note("star spawn index ", star, ", star spot index ", mem.s8(GW_STAR + 1 + star))
    t.wait_until(function() return v.mash ~= nil end, "the mashing", 60 * 60 * 2)
    t.wait(30)
    t.screenshot("mashing")
    t.wait_until(function() return v.mash_end ~= nil end, "the mashing's end", 60 * 60 * 2)
    t.note("arrow raw ", v.arrow, "; event to mash start ", v.mash - v.event, " frames; mash ", v.mash_end - v.mash,
      " emulator frames")
    for i = 0, 3 do t.note("player ", i, " presses ", tostring(v.counts[i])) end
    t.screenshot("mash end")
    t.wait(60 * 12)
    t.screenshot("after")
    for i = 0, 3 do t.note("player ", i, " now on ", h.space_of(i)) end
end

-- The Sushi (from 10): three of the four buttons already pressed and the torpedo under the last, so the pick hits. The
-- first mover walks 9 -> 10 -> the Sushi with 4 to roll: where the blast puts them and whether they keep walking.
local SUSHI_PICKED = 0x80118608 -- the button picker (func_80117E70) has returned (v0: the button)
local BUTTONS = 0x800CD096      -- u16: the pressed buttons (bits 0-3); the torpedo's button at +2
local function sushi()
  h.all_cpu()
  mem.set_u8(0x800CD06E, 0)
  mem.set_u8(0x800CD06B, 1)
  local first = mem.s8(0x800CD067)
  if first < 0 or first > 3 then first = 0 end
  t.note("at the game's start: turn ", mem.u8(0x800CD05B), ", buttons pressed ", mem.u16(BUTTONS), ", torpedo ",
    mem.u16(BUTTONS + 2))
  mem.set_u16(BUTTONS, 7)
  mem.set_u16(BUTTONS + 2, 3)
  h.put(first, 2, 13, 14) -- (chain 2 ends 8 9 10: on 9, heading for 10)
  h.force_roll(4)
  local v = {}
  test.on_exec(SUSHI_PICKED, function() v.button = gpr.v0; v.steps = h.steps_left(); v.at = test.frame() end)
  t.wait_until(function() return v.at ~= nil end, "the Sushi's button", 60 * 60 * 4)
  t.note("button ", v.button, ", torpedo ", mem.u16(BUTTONS + 2), ", steps left ", v.steps)
  t.wait_until(function() return mem.u16(BUTTONS) ~= 7 end, "the buttons to change", 60 * 30)
  t.note("buttons now ", mem.u16(BUTTONS), ", new torpedo ", mem.u16(BUTTONS + 2))
  t.wait_until(function() return h.steps_left() == 0 end, "the move to end", 60 * 60)
  t.wait(60)
  t.note("player ", first, " ended on ", h.space_of(first))
  t.screenshot("after the torpedo")
end

-- A Blooper ride (? space 15 carries the lander to 46, a Blue space): the lander's coins, landing tallies (GwPlayer
-- +0x2C..0x34: ? red blue chance bowser battle item bank gameguy) and space before and after. With duel = true it's
-- the last 5 turns and another player stands on 46: is a duel started there (MBKettouExec)?
local function blooper(duel)
  h.all_cpu()
  mem.set_u8(0x800CD06E, 0)
  mem.set_u8(0x800CD06B, 1)
  local first = mem.s8(0x800CD067)
  if first < 0 or first > 3 then first = 0 end
  local other = (first + 1) % 4
  if duel then
    mem.set_u8(0x800CD05B, mem.u8(0x800CD05A) - 2) -- (turn total - 2: the last 5 turns)
    h.put(other, 6, 3) -- (chain 6: 42 43 45 46 ...: on 46)
  end
  local p = game.players[first]
  local base = 0x800D1108 + first * 0x38
  local function tallies()
    local s = {}
    for k = 0, 8 do s[#s + 1] = mem.s8(base + 0x2C + k) end
    return table.concat(s, " ")
  end
  h.land_on(first, 15)
  local v = {}
  test.on_exec(0x800FAB98, function() v.duel = (v.duel or 0) + 1 end)
  t.wait_until(function() return h.steps_left() > 0 end, "the move", 60 * 60 * 4)
  local coins, before = mem.s16(base + 0x0A), tallies()
  t.note("before: coins ", coins, ", tallies ", before, ", other on ", h.space_of(other))
  t.wait_until(function() return h.space_of(first) == 46 end, "the ride to 46", 60 * 60)
  t.wait(60 * 20)
  t.note("after: on ", h.space_of(first), ", coins ", mem.s16(base + 0x0A), ", tallies ", tallies(), ", duel calls ",
    tostring(v.duel), ", current player ", mem.s8(0x800CD067))
  t.screenshot("after the ride")
end

M.tests = {
  {name = "blowfish.event", config = {}, state = "mp3/boards/dbs", frames = 60 * 60 * 10, seconds = 600,
   run = function() run(false) end},
  -- The same with the Star's spot index made 7 (the board's 8th spot, 86): the CPUs press every frame
  {name = "blowfish.star86", config = {}, state = "mp3/boards/dbs", frames = 60 * 60 * 10, seconds = 600,
   run = function() run(true) end},
  {name = "blowfish.sushi", config = {}, state = "mp3/boards/dbs", frames = 60 * 60 * 10, seconds = 600, run = sushi},
  {name = "blowfish.blooper", config = {}, state = "mp3/boards/dbs", frames = 60 * 60 * 10, seconds = 600,
   run = function() blooper(false) end},
  {name = "blowfish.blooper_duel", config = {}, state = "mp3/boards/dbs", frames = 60 * 60 * 10, seconds = 600,
   run = function() blooper(true) end},
}

return M
