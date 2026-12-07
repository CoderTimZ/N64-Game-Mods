-- The mini-game roulette from a queue for each mini-game type: it skips blocked
-- mini-games (unless all of a type are) and doesn't repeat one until the others came up. A game hooks its roulette and
-- calls fill.
--
--   install()  from the game's feature's setup: a new game starts the queues again
--   fill(f)  fills the roulette with f.count of the mini-games in f.games (all of the type f.type, in the
--       game's order), being chosen: the next one in the type's queue (the queue skips those in the set f.blocked),
--       and others, in a random order, into f.roulette (an array view; at most its length). The game picks the entry
--       the roulette lands on at f.land_on (in register f.register), so it lands on that next one. Draws from the
--       random stream of the module whose handler calls it.
--   saved_of("mp_mini_game_roulette").queues: each type's queue (rmg.random's stream), by the type's number as text
local mp = require "mario_party"
local rrandom = require "rmg.random"

local M = {}

local S = saved {
  queues = {},        -- type (as text) -> a shuffle stream
  landing = 0,        -- The roulette's entry the game lands on next
  land_register = "v0", -- ... and the register it's in
  land_hook = 0,      -- The landing's hook (on_exec_once), or 0
}

function M.install()
  on_write(mp.game().data, "currentScene", M.clear_queues)
end

function M.clear_queues(scene)
  if scene == mp.game().SCENE.START_BOARD then S.queues = {} end
end

function M.fill(f)
  local choices = {}
  for _, g in ipairs(f.games) do
    if not f.blocked[g] then choices[#choices + 1] = g end
  end
  if #choices == 0 then choices = f.games end -- Every mini-game of this type is blocked
  local key = tostring(f.type)
  if rrandom.stream_empty(S.queues[key]) then S.queues[key] = rrandom.stream(choices) end
  local game = rrandom.stream_next(S.queues[key])
  local others = {}
  for _, g in ipairs(f.games) do
    if g ~= game then others[#others + 1] = g end
  end
  rrandom.shuffle(others)
  local roulette = {game}
  -- (count - 1 others, at most as many as there are)
  for k = 1, math.min(f.count - 1, #others) do roulette[#roulette + 1] = others[k] end
  rrandom.shuffle(roulette)
  for k = 1, math.min(#roulette, #f.roulette) do f.roulette[k - 1] = roulette[k] end
  for k, g in ipairs(roulette) do
    if g == game then S.landing = k - 1; break end
  end
  S.land_register = f.register
  if S.land_hook ~= 0 then remove_hook(S.land_hook) end -- (one landing hook at most)
  S.land_hook = on_exec_once(f.land_on, M.land)
end

function M.land()
  gpr[S.land_register] = S.landing
  S.land_hook = 0
end

return M
