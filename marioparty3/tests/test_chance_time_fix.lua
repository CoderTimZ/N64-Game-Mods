-- chance_time_fix: Chance Time picks two different players when two are the same character
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players = h.data, h.players

-- P2 is made P4's character, and the blocks stop on that character twice
local function same_characters()
  local c = players[3].character
  players[1].character = c
  for _, field in ipairs({"chanceCharacter1", "chanceCharacter2"}) do
    test.on_write(addr_of(data, field), "s8", function(v) if v >= 0 then return c end end)
  end
  return c
end

M.tests = {
  -- Two players of the character the blocks stopped on: Chance Time picks each of them once
  {name = "chance_time_fix.different_players", config = {chance_time_fix = true}, state = "mp3/chance_time/blocks",
   seconds = 30, run = function()
    local c = same_characters()
    local p1, p2 = h.chance_players()
    t.note("Chance Time picked P", p1 + 1, " and P", p2 + 1)
    t.check(p1 ~= p2, "Chance Time picked P" .. (p1 + 1) .. " twice")
    t.check(players[p1].character == c and players[p2].character == c, "a player picked isn't that character")
  end},

  -- (the control: without it, the game picks the first of them twice)
  {name = "chance_time_fix.off", state = "mp3/chance_time/blocks", seconds = 30, run = function()
    same_characters()
    local p1, p2 = h.chance_players()
    t.note("Chance Time picked P", p1 + 1, " and P", p2 + 1)
    t.check(p1 == p2, "the game picked two players by itself")
  end},
}

return M
