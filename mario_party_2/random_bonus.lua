-- Random bonus stars (mario_party's mp_random_bonus), with Mario Party 2's stats and bonus star messages
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_2"
local shared = require "mp_random_bonus"

local M = {}
local SCENE, B = game.SCENE, game.BONUS

-- The bonus stars that can be picked, and their names: the settings' (an empty name: never picked)
M.names = {}
for b = 0, 10 do
  local name = config["bonus_" .. game.BONUS_KEYS[b]:lower()]
  if name ~= nil and name ~= "" then M.names[b] = name end
end

local S = saved {
  message_id = 0,     -- The message being loaded
  replacement = nil,  -- ... and the bonus star text (game bytes) loaded instead
}

-- The US version's words where it hooks (see mp.known_code): the message loader's, and the bonus scene's (its
-- overlay's) loads of the stats. The bonus stars stay the game's where either isn't.
local MESSAGE_CODE = {{0x80068CD4, 0x27BDFFE0}, {0x80068CE8, 0x97A40014}, {0x80068D10, 0x02001021}}
local CODE = {{0x80103F04, 0x8463D2E8}, {0x80103F50, 0x8422D2E8}, {0x80104314, 0x8463D2EA}, {0x80104360, 0x8422D2EA},
              {0x80104724, 0x8063D2EC}, {0x80104770, 0x8022D2EC}, table.unpack(MESSAGE_CODE)}

function M.setup()
  -- Where the game loads a player's stat (by its index in s1) for each of its 3 bonus stars, into v1 and then v0
  local loads = {}
  for slot, pair in ipairs({{0x80103F04, 0x80103F50}, {0x80104314, 0x80104360}, {0x80104724, 0x80104770}}) do
    loads[#loads + 1] = {pair[1], SCENE.FINISH_BOARD, slot - 1, true}
    loads[#loads + 1] = {pair[2], SCENE.FINISH_BOARD, slot - 1, false}
  end
  shared.install({bonuses = M.bonuses, stat = M.stat}, loads, true, "s1", game.BONUS_KEYS, NAME, {[SCENE.FINISH_BOARD] = CODE})
  mp.check_code_at_boot(NAME, MESSAGE_CODE)
  on_exec(0x80068CD4, M.message_loading)
  on_exec(0x80068CE8, M.message_length)
  on_exec(0x80068D10, M.message_text)
end

-- (for mp_random_bonus)
function M.bonuses()
  local list = {}
  for b = 0, 10 do
    if M.names[b] then list[#list + 1] = b end
  end
  return list
end

function M.stat(i, type)
  return game.bonus_stat(i, type)
end

local function bonus()
  return saved_of("mp_random_bonus").bonus
end

-- Every message is loaded by ID through func_80068CD4(id), which reads it from ROM into a newly allocated buffer of
-- its length. Loading a different length and writing the bonus star text into that buffer replaces the message with
-- nothing else to manage: the game frees the buffer itself.
function M.message_loading()
  S.message_id = gpr.a0 & 0xFFFF
end

-- 16(sp) = ROM address, 20(sp) = length; next, it allocates and reads that many bytes
function M.message_length()
  if game.data.currentScene ~= SCENE.FINISH_BOARD or #bonus() < 3 or not mp.known_code(NAME, CODE) then return end
  local text = M.message(S.message_id)
  S.replacement = text
  if text == nil then return end
  if #text % 2 == 1 then
    text = text .. "\0"
    S.replacement = text
  end
  mem.set_u16(gpr.sp + 20, #text)
end

-- s0 = the buffer
function M.message_text()
  if S.replacement == nil then return end
  mem.write_bytes(gpr.s0, S.replacement)
  S.replacement = nil
end

local COLORS = {[B.MINI_GAME] = "CYAN", [B.COIN] = "YELLOW", [B.HAPPENING] = "GREEN", [B.RED] = "RED",
                [B.BLUE] = "BLUE", [B.CHANCE] = "GREEN", [B.BOWSER] = "RED", [B.BATTLE] = "GREEN",
                [B.ITEM] = "GREEN", [B.BANK] = "YELLOW", [B.LUCKY] = "BLUE"}

-- What the winner did, after "the player who "
local DESCRIPTIONS = {
  [B.MINI_GAME] = "collected the\nmost <YELLOW>Coins<RESET> in Mini-Games",
  [B.COIN] = "held the\nmost <YELLOW>Coins<RESET> at one time",
  [B.HAPPENING] = "landed on\nthe most <GREEN>? Spaces<RESET>",
  [B.RED] = "landed on\nthe most <RED>Red Spaces<RESET>",
  [B.BLUE] = "landed on\nthe most <BLUE>Blue Spaces<RESET>",
  [B.CHANCE] = "landed on\nthe most <GREEN>! Spaces<RESET>",
  [B.BOWSER] = "landed on\nthe most <RED>Bowser Spaces<RESET>",
  [B.BATTLE] = "landed on\nthe most <GREEN>Battle Spaces<RESET>",
  [B.ITEM] = "landed on\nthe most <GREEN>Item Spaces<RESET>",
  [B.BANK] = "landed on\nthe most <GREEN>Bank Spaces<RESET>",
  [B.LUCKY] = "landed on\nthe most <BLUE>Lucky Spaces<RESET>",
}

-- Text (game bytes) for the bonus star messages, or nil for other messages. Each bonus star has 5 messages (0x5F8,
-- 0x5FD, 0x602): the award, then the winner, or a 2-, 3- or 4-way tie.
function M.message(id)
  if id < 0x5F8 or id > 0x606 then return nil end
  local i = (id - 0x5F8) // 5
  local b = bonus()[i + 1]
  local star = "<" .. COLORS[b] .. "><OUTLINE>" .. M.names[b] .. " Star"
  local case = (id - 0x5F8) % 5
  local text
  if case == 0 then
    text = ({"First, the ", "Next, the ", "Finally, the "})[i + 1] .. star ..
           "<NO_OUTLINE><RESET>\naward! This award goes to\nthe player who " .. DESCRIPTIONS[b] .. "."
  elseif case == 1 then
    text = "The " .. star .. "<NO_OUTLINE><RESET>\ngoes to <1>!"
  elseif case == 2 then
    text = "It's a tie! <YELLOW>Stars<RESET> go\nto two players...\n<1> and <2>!"
  elseif case == 3 then
    text = "It's a three-way tie!\n<YELLOW>Stars<RESET> go to three\nplayers...<1>,\n<2> and <3>!"
  else
    text = "It's a four-way tie!!!\nAll four players are\n" .. star ..
           "s<NO_OUTLINE><RESET>, so no\n<YELLOW>Stars<RESET> will be awarded."
  end
  return mp.format_text("<CLEAR>" .. text .. "<END><NUL>")
end

return M
