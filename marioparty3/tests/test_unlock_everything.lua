-- unlock_everything: Super Hard computers and Waluigi's Island can be picked in a new file's party setup, though the
-- save's flags (0x800CC158 bit 0x20, 0x800CC159 bit 0x02) stay clear
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, players, game, steps = h.data, h.players, h.game, h.steps

-- The rest of the setup (A: the defaults), then the game's start
local function start_game()
  steps("mash:A:msg=0x152D mash:A:msg=0x152F mash:A:scene=START_BOARD")
end

local function check_save_flags()
  t.eq(mem.u8(0x800CC158) & 0x20, 0, "Super Hard's flag in memory")
  t.eq(mem.u8(0x800CC159) & 0x02, 0, "Waluigi's Island's flag in memory")
end

-- The computers' skill: all equal (0x1514), then 3 to the right of Easy (0x1517: the levels)
local function pick_skill(level_name)
  steps("mash:A:msg=0x1514 w30 mash:A:msg=0x1517 w60 stick:80,0:6 w30 stick:80,0:6 w30 stick:80,0:6 w30")
  t.screenshot(level_name)
  start_game()
  for i = 0, 3 do
    if players[i].flags & 1 ~= 0 then
      t.eq(players[i].cpuDifficulty, game.CPU_DIFFICULTY[level_name], "P" .. (i + 1) .. "'s skill")
    end
  end
end

-- The board: left of Chilly Waters (0x151E: the boards)
local function pick_board(board, name)
  steps("mash:A:msg=0x151E w60 stick:-80,0:6 w40")
  t.screenshot(name)
  start_game()
  t.eq(data.currentBoard, board, "the board")
end

M.tests = {
  {name = "unlock_everything.super_hard", config = {unlock_everything = true}, state = "mp3/characters", frames = 2400,
   seconds = 20, run = function()
    pick_skill("SUPER_HARD")
    check_save_flags()
  end},

  -- (off: the levels end at Hard)
  {name = "unlock_everything.super_hard_off", state = "mp3/characters", frames = 2400, seconds = 20, run = function()
    pick_skill("HARD")
  end},

  {name = "unlock_everything.waluigis_island", config = {unlock_everything = true}, state = "mp3/characters",
   frames = 2400, seconds = 20, run = function()
    pick_board(5, "Waluigi's Island")
    check_save_flags()
  end},

  -- (off: the boards end at Creepy Cavern)
  {name = "unlock_everything.waluigis_island_off", state = "mp3/characters", frames = 2400, seconds = 20,
   run = function()
    pick_board(4, "Creepy Cavern")
  end},
}

return M
