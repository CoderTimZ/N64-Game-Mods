-- Chance Time's "all coins" and "all stars" swap the two players' coins or stars
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}
local CHANCE_TIME, PRIZE = game.SCENE.CHANCE_TIME, game.CHANCE_PRIZE
local CODE = game.code(0x8010D5FC, 0x8010FA4C, 0x8010FA80, 0x8010E650, 0x8010E684)

-- In Chance Time, with its US code
local function active() return game.scene() == CHANCE_TIME and mp.known_code(NAME, CODE) end

function M.setup()
  on_exec_done(0x8010D5FC, M.outcome)
  on_exec_done(0x8010FA4C, M.coins_transfer)
  on_exec_done(0x8010FA80, M.stars_transfer)
  on_exec_done(0x8010E650, M.coins_amount)
  on_exec_done(0x8010E684, M.stars_amount)
  game.on_message_text(NAME, M.change_message)
end

-- The first player with a character (none: nil)
local function chance_player(c)
  for i = 0, 3 do
    if game.players[i].character == c then return game.players[i] end
  end
end

-- Written the outcome: the player with more of what's swapped gives first (so the game counts it as a transfer)
function M.outcome()
  if not active() then return end
  local d = game.data
  if d.chanceCharacter1 == -1 or d.chanceCharacter2 == -1 or d.chancePrize == -1 then return end
  local p1, p2 = chance_player(d.chanceCharacter1), chance_player(d.chanceCharacter2)
  if p1 == nil or p2 == nil then return end
  if (d.chancePrize == PRIZE.COINS_ALL and p1.coins < p2.coins) or
     (d.chancePrize == PRIZE.STARS_ALL and p1.stars < p2.stars) then
    local c1, c2 = p1.character, p2.character
    d.chanceCharacter1 = c2
    d.chanceCharacter2 = c1
  end
end

-- Whether coins or stars will move: the difference
function M.coins_transfer()
  local d = game.data
  if not active() or d.chancePrize ~= PRIZE.COINS_ALL then return end
  local p1, p2 = chance_player(d.chanceCharacter1), chance_player(d.chanceCharacter2)
  if p1 and p2 then gpr.v0 = p1.coins - p2.coins end
end

function M.stars_transfer()
  local d = game.data
  if not active() or d.chancePrize ~= PRIZE.STARS_ALL then return end
  local p1, p2 = chance_player(d.chanceCharacter1), chance_player(d.chanceCharacter2)
  if p1 and p2 then gpr.v0 = p1.stars - p2.stars end
end

-- How many move: the difference (by the players Chance Time picked)
function M.coins_amount()
  local d = game.data
  if not active() or d.chancePrize ~= PRIZE.COINS_ALL then return end
  if d.chancePlayer1 >= 4 or d.chancePlayer2 >= 4 then return end -- (not players)
  gpr.v0 = game.players[d.chancePlayer1].coins - game.players[d.chancePlayer2].coins
end

function M.stars_amount()
  local d = game.data
  if not active() or d.chancePrize ~= PRIZE.STARS_ALL then return end
  if d.chancePlayer1 >= 4 or d.chancePlayer2 >= 4 then return end
  gpr.v0 = game.players[d.chancePlayer1].stars - game.players[d.chancePlayer2].stars
end

local SAME = "Both players have the\n<YELLOW><OUTLINE>same number<NO_OUTLINE><RESET> of "
local MESSAGES = {
  [0x1B0C] = "The results are in!<RESET><END><CLEAR>Wow! <GREEN><1><RESET> swaps\n" ..
             "<YELLOW><OUTLINE>coins<NO_OUTLINE><RESET> with <GREEN><2><RESET>!",
  [0x1B0E] = "The results are in!<RESET><END><CLEAR>Wow! <GREEN><1><RESET> swaps\n" ..
             "<YELLOW><OUTLINE>stars<NO_OUTLINE><RESET> with <GREEN><2><RESET>!" ..
             "<RESET><END><CLEAR>This is amazing!\nA complete turnaround!\n",
  [0x1B0B] = "...Whoa! Bad news!<RESET><END><CLEAR>" .. SAME .. "stars.\nWhat a pity.",
  [0x1B0D] = "...Oh my goodness!<RESET><END><CLEAR>" .. SAME .. "coins.\nUnbelievable!",
  [0x1B0F] = "...Whoa! Bad news!<RESET><END><CLEAR>" .. SAME .. "stars.\nHow disappointing.",
}

-- Chance Time: swaps instead of "all coins/stars" transfers
function M.change_message(id, text)
  local prize = game.data.chancePrize
  if (prize ~= PRIZE.COINS_ALL and prize ~= PRIZE.STARS_ALL) or not active() then return text end
  local message = MESSAGES[id]
  return message and game.window_text(message) or text
end

return M
