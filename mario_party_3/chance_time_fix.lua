-- Chance Time picks two different players when two are the same character .
-- Chance Time picks its two players by character, so with two players of the same character it could
-- pick the wrong one, or the same player twice. It finds each player by the character (v0) at 0x8010E308 (a1: which
-- one): this picks a player with that character who isn't the other one instead, and the game uses those players after
-- it.
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local CHANCE_TIME = game.SCENE.CHANCE_TIME
local CODE = game.code(0x8010E308, 0x8010F9DC, 0x8010E568)

local function active() return game.scene() == CHANCE_TIME and mp.known_code(NAME, CODE) end

function M.setup()
  on_exec(0x8010E308, M.pick)
  on_exec(0x8010F9DC, M.player)
  on_exec(0x8010E568, M.player_too)
end

-- A random player with the character who isn't player `other` (none: nil)
local function pick(character, other)
  local choices = {}
  for i = 0, 3 do
    if game.players[i].character == character and i ~= other then choices[#choices + 1] = i end
  end
  if #choices > 0 then return choices[random.int(#choices)] end
end

function M.pick()
  if not active() then return end
  local d = game.data
  local character = game.s32(gpr.v0)
  if gpr.a1 == 0 then
    local p = pick(character, d.chancePlayer2)
    if p == nil then return end
    d.chancePlayer1 = p
  else
    local p = pick(character, d.chancePlayer1)
    if p == nil then return end
    d.chancePlayer2 = p
  end
  gpr.a0 = gpr.a1 == 0 and d.chancePlayer1 or d.chancePlayer2
end

function M.player()
  if active() then gpr.a0 = gpr.a2 == 0 and game.data.chancePlayer1 or game.data.chancePlayer2 end
end

function M.player_too()
  if active() then gpr.a0 = gpr.s2 == 0 and game.data.chancePlayer1 or game.data.chancePlayer2 end
end

return M
