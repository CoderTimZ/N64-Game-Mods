-- Extra Spaces: Blue Spaces turned into other kinds, kept for the board for the whole
-- game. Several features use them (Mario Party 2 and 3's lucky spaces too).
--
--   install()  once, from the setup of the game's first feature that uses them (again: nothing). A new game has none
--       yet: when the game starts a board, they're cleared.
--   assign(o)  picks the extra spaces the board doesn't have yet and sets the board's spaces to them. Call it
--       from the game's space render function. o: ratios (a list of {type, ratio}, in increasing order of type: how
--       much of the board's solid spaces should be each type), blue_ratios (ordered {type, ratio}
--       pairs applied to remaining Blue Spaces, v2), lucky_ratio and LUCKY (the share of the Blue Spaces
--       that are lucky, and the custom value for them; or nil), is_solid(type), BLUE, keep (a set of types the board's
--       spaces keep, like STAR), min_type and max_type (the space types the board can have).
--   get(i): space i's custom value (EXTRA_SPACE.DEFAULT if none), board(): the board they're for (-1:
--   none yet). state_of("mp_extra_spaces").spaces[i + 1] is space i's.
local mp = require "mp_lib"
local rrandom = require "rmg.random"

local M = {}

local DEFAULT, LOCKED = mp.EXTRA_SPACE.DEFAULT, mp.EXTRA_SPACE.LOCKED

local S = state {
  spaces = {}, -- Each space's custom value (space i at i + 1)
  board = -1,  -- The board (data.currentBoard) spaces are for (-1: none yet)
}

M.installed = false

function M.install()
  if M.installed then return end
  M.installed = true
  on_write(mp.game().data, "currentScene", M.clear_at_start)
end

function M.get(i)
  return S.spaces[i + 1] or DEFAULT
end

function M.board()
  return S.board
end

function M.clear_at_start(scene)
  if scene ~= mp.game().SCENE.START_BOARD then return end
  S.spaces = {}
  S.board = -1
end

-- (half away from zero)
local function round(x)
  if x >= 0 then return math.floor(x + 0.5) end
  return -math.floor(-x + 0.5)
end

function M.assign(o)
  local g = mp.game()
  local data = g.data

  -- The spaces may be another board's: start over
  local board = data.currentBoard
  if S.board ~= board then
    S.spaces = {}
    S.board = board
  end
  local count = data.spaceCount
  local spaces = S.spaces
  for i = #spaces + 1, count do spaces[i] = DEFAULT end
  for i = #spaces, count + 1, -1 do spaces[i] = nil end

  local types, solidCount = {}, 0
  for i = 0, count - 1 do
    types[i] = g.space(i).type
    if o.is_solid(types[i]) then solidCount = solidCount + 1 end
  end
  local blueSpaces = {}
  for i = 0, count - 1 do
    if types[i] == o.BLUE then blueSpaces[#blueSpaces + 1] = i end
  end

  local function convert(n, type)
    if n <= 0 then return end
    local free = {}
    for _, i in ipairs(blueSpaces) do
      if spaces[i + 1] == DEFAULT then free[#free + 1] = i end
    end
    rrandom.shuffle(free)
    for k = 1, math.min(n, #free) do spaces[free[k] + 1] = type end
  end

  for _, r in ipairs(o.ratios) do
    local type, ratio = r[1], r[2]
    local already = 0
    for i = 0, count - 1 do
      if types[i] == type or spaces[i + 1] == type then already = already + 1 end
    end
    convert(round(solidCount * math.min(ratio, 1.0)) - already, type)
  end
  local function convert_blue(t, ratio)
    local assigned = 0
    for i = 1, count do
      if spaces[i] == t then assigned = assigned + 1 end
    end
    convert(round(#blueSpaces * math.min(ratio, 1.0)) - assigned, t)
  end
  if o.lucky_ratio then convert_blue(o.LUCKY, o.lucky_ratio) end
  if o.blue_ratios then
    for _, r in ipairs(o.blue_ratios) do convert_blue(r[1], r[2]) end
  end
  for _, i in ipairs(blueSpaces) do
    if spaces[i + 1] == DEFAULT then spaces[i + 1] = LOCKED end
  end

  for i = 0, count - 1 do
    local c = spaces[i + 1]
    if c >= o.min_type and c <= o.max_type and not o.keep[types[i]] then
      g.space(i).type = c
    end
  end
end

return M
