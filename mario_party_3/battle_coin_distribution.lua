-- How a battle's pot is shared by place: a fraction of the pot for each place,
-- none negative, adding up to at most 1 (if they add up to more, the game's own, with an error). Players tied for a
-- place share its coins, and a place nobody finished in gives its share to the place above it. What's left over goes
-- where the game puts a battle's leftover coins.
local mp = require "mario_party"
local game = require "mario_party_3"

local M = {}

local DEFAULT = {0.7, 0.3, 0.0, 0.0}
local CODE = game.code(0x80105BCC)

M.dist = {config.battle_coins_1st or DEFAULT[1], config.battle_coins_2nd or DEFAULT[2],
          config.battle_coins_3rd or DEFAULT[3], config.battle_coins_4th or DEFAULT[4]}
do
  local sum, negative = 0, false
  for _, e in ipairs(M.dist) do
    sum = sum + e
    if e < 0 then negative = true end
  end
  sum = mp.whole(sum)
  local problem = negative and "a negative fraction" or (sum > 1.0 and "fractions adding up to more than 1")
  if problem then
    log.error("Mario Party 3: the battle coin distribution has " .. problem .. ": using the game's own")
    M.dist = DEFAULT
  end
end

-- (the game's own: the game is left alone then)
local function is_default()
  for i = 1, 4 do
    if M.dist[i] ~= DEFAULT[i] then return false end
  end
  return true
end

function M.setup()
  if not is_default() then on_exec(0x80105BCC, M.distribute) end
end

function M.distribute()
  if game.scene() ~= game.SCENE.BATTLE_GAME_RESULTS or not mp.known_code("battle_coin_distribution", CODE) then
    return
  end
  local players, d = game.players, game.data
  local rankCounts = {[0] = 0, 0, 0, 0}
  for i = 0, 3 do
    local rank = players[i].gameCoinsMain -- (battleRank)
    if rank > 3 then return end -- (not one of the 4 places)
    rankCounts[rank] = rankCounts[rank] + 1
  end

  local rankDist = {[0] = 0.0, 0.0, 0.0, 0.0}
  local r = 0
  for i = 0, 3 do
    if rankCounts[i] > 0 then r = i end
    rankDist[r] = rankDist[r] + M.dist[i + 1]
  end
  for i = 0, 3 do
    if rankCounts[i] > 0 then rankDist[i] = rankDist[i] / rankCounts[i] end
  end

  local dist = {}
  for i = 0, 3 do dist[i + 1] = rankDist[players[i].gameCoinsMain] end
  local total = d.battleCoinTotal
  local coins = mp.apportion(total, dist)
  local sum = 0
  for i = 0, 3 do
    players[i].gameCoinsExtra = coins[i + 1] & 0xFFFF -- (battleCoins)
    sum = sum + coins[i + 1]
  end
  d.battlePityCoins = (total - (sum & 0xFFFF)) & 0xFFFFFFFF
end

return M
