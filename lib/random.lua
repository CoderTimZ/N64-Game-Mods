-- rmg.random: weighted picks and shuffles on the module's own random stream (require "rmg.random").
local M = {}

-- (keys in their sorted order: numbers before strings, each in its own order)
local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta == "number" end
    return a < b
  end)
  return keys
end

-- One of the options' keys ({key = weight, ...}), picked with the odds of its weight. The keys are taken in their sorted
-- order (and their weights added up in it), so the same options always give the same pick for the same stream
-- (pairs' order can differ between machines).
function M.weighted(options)
  local keys = sortedKeys(options)
  assert(#keys > 0, "weighted: no options")
  local total = 0
  for _, k in ipairs(keys) do total = total + options[k] end
  local r = random.float() * total
  local weight = 0
  for _, k in ipairs(keys) do
    weight = weight + options[k]
    if weight > r then return k end
  end
  return keys[#keys]
end

-- Puts t[1..#t] in a random order, in place (every element swapped with one at or after it), and
-- returns t
function M.shuffle(t)
  local n = #t
  for i = 1, n - 1 do
    local j = random.int(i, n)
    t[i], t[j] = t[j], t[i]
  end
  return t
end

-- (distance_shuffle_fast's pass on a view of n elements: get(i) and set(i, v), 0-based)
local function fastPass(n, d, get, set)
  local w = math.min(d + 1, n)
  local cpy, src, dst = {}, {}, {}
  for k = 0, w - 1 do
    cpy[k] = get(k)
    src[k] = false
    dst[k] = false
  end
  for i = 0, n - 1 do
    local j
    if not src[i % w] then
      repeat j = i + random.int(0, math.min(n - i, w) - 1) until not dst[j % w]
      set(j, cpy[i % w])
      dst[j % w] = true
    end
    if not dst[i % w] then
      repeat j = i + random.int(1, math.min(n - i, w) - 1) until not src[j % w]
      set(i, cpy[j % w])
      src[j % w] = true
    end
    if i + w < n then
      local k = (i + w) % w
      cpy[k] = get(i + w)
      src[k] = false
      dst[k] = false
    end
  end
end

-- Every element moves at most d places (quick, but some such orders are likelier than others)
function M.distance_shuffle_fast(t, d)
  local n = #t
  if n <= 1 or d == 0 then return t end
  if d >= n - 1 then return M.shuffle(t) end
  if random.int(0, 1) == 1 then
    fastPass(n, d, function(i) return t[i + 1] end, function(i, v) t[i + 1] = v end)
  else
    fastPass(n, d, function(i) return t[n - i] end, function(i, v) t[n - i] = v end)
  end
  return t
end

-- Every element moves at most d places, each such order equally likely (it starts again at dead ends, so its time
-- grows quickly with the number of elements)
function M.distance_shuffle_uniform(t, d)
  local n = #t
  if n <= 1 or d == 0 then return t end
  if d >= n - 1 then return M.shuffle(t) end
  local p, q = {}, {} -- positions, and their inverse (0-based)
  for i = 0, n - 1 do
    p[i] = i
    q[i] = i
  end
  local function s(i, j)
    t[i + 1], t[j + 1] = t[j + 1], t[i + 1]
    p[i], p[j] = p[j], p[i]
    q[p[i]], q[p[j]] = q[p[j]], q[p[i]]
  end
  local i = 0
  while i < n - 1 do
    local j = random.int(i, math.min(i + d + 1, n) - 1)
    if i >= d and q[i - d] >= i and q[i - d] ~= j then -- a dead end: start over
      i = i - 1
      while i >= 0 do
        s(i, q[i])
        i = i - 1
      end
    else
      s(i, j)
    end
    i = i + 1
  end
  return t
end

-- Every element moves at most d places: the uniform shuffle for fewer than 50 elements, the fast one for more
function M.distance_shuffle(t, d)
  if #t < 50 then return M.distance_shuffle_uniform(t, d) end
  return M.distance_shuffle_fast(t, d)
end

-- A shuffle stream: an endless shuffled sequence of a set of elements, where next() can skip
-- elements without losing them. It behaves as an endless list of cycles, each a distance shuffle of the one before
-- (the first a full shuffle), and next(s, pred) takes the earliest element in it that isn't taken yet and satisfies
-- pred. The stream is plain data (keep it in a module's state): {cycles = {...}, taken = {...}}.
function M.stream(elements)
  local first = {}
  for i, e in ipairs(elements) do first[i] = e end
  M.shuffle(first)
  local taken = {}
  for i = 1, #first do taken[i] = false end
  return {cycles = {first}, taken = {taken}}
end

function M.stream_empty(s)
  return s == nil or s.cycles == nil or #s.cycles == 0 or #s.cycles[1] == 0
end

local function allTaken(list)
  for _, v in ipairs(list) do
    if not v then return false end
  end
  return true
end

function M.stream_next(s, pred)
  assert(not M.stream_empty(s), "stream_next: an empty stream")
  local cycles, taken = s.cycles, s.taken
  -- every cycle has the same elements: if none satisfies pred, none ever will
  if pred then
    local any = false
    for _, e in ipairs(cycles[#cycles]) do
      if pred(e) then
        any = true
        break
      end
    end
    if not any then pred = nil end
  end
  local c = 1
  while true do
    if c > #cycles then
      local cycle = {}
      for i, e in ipairs(cycles[#cycles]) do cycle[i] = e end
      M.distance_shuffle(cycle, (#cycle - 1) // 2)
      cycles[#cycles + 1] = cycle
      local t = {}
      for i = 1, #cycle do t[i] = false end
      taken[#taken + 1] = t
    end
    for i, e in ipairs(cycles[c]) do
      if not taken[c][i] and (not pred or pred(e)) then
        taken[c][i] = true
        -- forget fully taken cycles, except the latest (the next cycle is made from it)
        while #cycles > 1 and allTaken(taken[1]) do
          table.remove(cycles, 1)
          table.remove(taken, 1)
        end
        return e
      end
    end
    c = c + 1
  end
end

return M
