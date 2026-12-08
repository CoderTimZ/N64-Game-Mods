-- rmg.test: runs a package's tests (require "rmg.test") in RMG's test mode (RMG started with N64TEST set; RMG-Core's
-- GameMods.cpp has the environment variables, and tools\test.ps1 runs it). The tests are the modules in a package's
-- tests folder: each returns a table with `tests` (a list of tests) and/or `states` (a list of save state recipes).
--
-- A test is short: it loads a save state, does one thing, and checks what the feature did:
--
--   {name = "lucky_spaces.lands",          -- "<feature id>.<what>": the part before the dot is the feature it tests
--    config = {lucky_spaces = true},       -- the settings it needs (every other feature is off)
--    state = "mp3/chilly/p1_turn",         -- the state recipe it starts from (see below)
--    run = function() ... end,             -- the test; an error (t.check, t.fail, any error) fails it
--    frames = 1800, seconds = 10,          -- (optional) its limits: game frames, and real seconds
--    rom = "mp3_seasonal_woodland"}        -- (optional) the ROM it needs (tests.local.json's keys; see M.ROMS)
--
-- Every test runs in Lua state of its own: the driver starts the scripts over (test.restart) before each, with that
-- test's settings, so nothing carries over from one test to the next but the emulator. The scripts' random numbers
-- start from the same seed every time.
--
-- A state recipe makes a save state, with every feature off (a "vanilla" state: loading it, the features start over
-- from there), from another recipe's state (`from`) or from boot (no `from`):
--
--   {name = "mp3/chilly/p1_turn", from = "mp3/chilly/start", version = 1, make = function() ... end}
--
-- A state is made the first time a test needs it, and kept in the test RMG's TestStates folder under a name with a
-- hash of its recipe chain's names and versions: raising a recipe's version makes it (and the states made from it)
-- again. So whenever the save state format changes, or the states are deleted, the recipes make the same states again.
--
-- The driver's watchdogs fail a test that runs out of game frames or real seconds, whose game stops reading the
-- controller (it crashed or froze), or during which a script has an error (unless the test expects it:
-- M.expect_errors). The test log (N64TEST_LOG) has the lines the runner reads: QUEUE names, START name, PASS name
-- (N frames, S s), FAIL name: reason, NEEDROM key name, SCREENSHOT label: path, ERROR text (RMG's: a script's error),
-- ABORT reason (the run stopped), DONE.
--
-- Recipes and tests drive menus with steps (M.steps: buttons, the stick, waits on the game's conditions, like a scene
-- or a message), and see the game frame by frame with M.trace (variables logged when they change) rather than with
-- screenshots; M.snap and M.find_vars find a variable's address by comparing RAM between moments.
local M = {}

-- The controller's buttons, as test.input has them (mupen64plus's BUTTONS)
M.PAD = {RIGHT = 0x0001, LEFT = 0x0002, DOWN = 0x0004, UP = 0x0008, START = 0x0010, Z = 0x0020, B = 0x0040,
         A = 0x0080, C_RIGHT = 0x0100, C_LEFT = 0x0200, C_DOWN = 0x0400, C_UP = 0x0800, R = 0x1000, L = 0x2000}

-- The ROMs the tests know, by their key in tests.local.json: their MD5s (a test's rom; a package's tests need its
-- first one, unless they say otherwise)
M.ROMS = {
  mp1 = "8BC2712139FBF0C56C8EA835802C52DC",
  mp2 = "04840612A35ECE222AFDB2DFBF926409",
  mp3 = "76A8BBC81BC2060EC99C9645867237CC",
  mp3_seasonal_woodland = "AF408B9D99711C8D879CCF1E411DAC85",
  mg64 = "903E6929666531D72D05D1E4C522E305",
}
local PACKAGE_ROMS = {marioparty1 = "mp1", marioparty2 = "mp2", marioparty3 = "mp3", mariogolf64 = "mg64"}

local STATES = "TestStates/"
local DEFAULT_FRAMES = 60 * 60       -- A test's game frames (a minute of the game's time)
local DEFAULT_SECONDS = 10           -- ... and real seconds
local RECIPE_FRAMES = 60 * 60 * 10   -- A recipe's
local RECIPE_SECONDS = 120
local STALL_FRAMES = 240             -- Frames without a controller read: the game crashed or froze

-- (what the driver keeps: test.vars() is never frozen)
local function D() return test.vars()._driver end

-- A line for the log: "[frame] text"
function M.note(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
  test.log(string.format("[%6d] ", test.frame()) .. table.concat(parts))
end

function M.state() return test.state() end
function M.arg() return test.arg end

-- --- Tracing ---

-- Logs the values of vars every frame they change, one line a frame ("[frame] name=value name=value", every value on
-- the first): for seeing what the game does frame by frame without screenshots (when it reads an input, changes
-- scenes...). vars: a list of {name, read}, read a function or an address and a mem type ({"scene", 0x800CE200, "u32"});
-- nil stops tracing.
function M.trace(vars)
  if vars == nil then
    test.vars()._trace = nil
    return
  end
  local list = {}
  for i, v in ipairs(vars) do
    local read = v[2]
    if type(read) ~= "function" then
      local addr, kind = v[2], v[3] or "u32"
      if mem[kind] == nil then error("trace " .. v[1] .. ": no mem type " .. tostring(kind), 2) end
      read = function() return mem[kind](addr) end
    end
    list[i] = {name = v[1], read = read}
  end
  test.vars()._trace = {vars = list, last = {}}
  M.trace_frame()
end

local function show_value(v)
  if type(v) ~= "table" then return tostring(v) end
  local parts = {}
  for i, x in ipairs(v) do parts[i] = show_value(x) end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- (each frame: the changed values)
function M.trace_frame()
  local tr = test.vars()._trace
  if tr == nil then return end
  local parts = {}
  for _, v in ipairs(tr.vars) do
    local ok, value = pcall(v.read)
    local text = ok and show_value(value) or "?"
    if tr.last[v.name] ~= text then
      tr.last[v.name] = text
      parts[#parts + 1] = v.name .. "=" .. text
    end
  end
  if #parts > 0 then M.note(table.concat(parts, " ")) end
end

-- --- Finding variables (development) ---

-- RAM snapshots, by tag: snap("left") ... snap("center") ... snap("left"); then find_vars() lists the bytes that are
-- the same in each tag's snapshots and differ between tags (a menu cursor, say). Steps: "snap:<tag>". opts: max (lines,
-- 40), small (only values -16..16, as signed bytes: cursors and flags, not pictures), from and to (the addresses).
function M.snap(tag)
  local s = test.vars()._snaps or {}
  test.vars()._snaps = s
  s[#s + 1] = {tag = tag, ram = mem.bytes(0x80000000, 0x800000), frame = test.frame()}
end

function M.find_vars(opts)
  opts = opts or {}
  local max, low, high = opts.max or 40, (opts.from or 0x80000000) - 0x80000000, (opts.to or 0x80800000) - 0x80000000
  local function small(v) return v <= 16 or v >= 240 end
  local snaps = test.vars()._snaps or {}
  test.vars()._snaps = nil
  if #snaps < 2 then return {} end
  local tags, first = {}, {}
  for i, s in ipairs(snaps) do
    if first[s.tag] == nil then
      first[s.tag] = i
      tags[#tags + 1] = s.tag
    end
  end
  local found, CHUNK = {}, 256
  local base = snaps[1].ram
  for c = low - low % CHUNK + 1, math.min(#base, high), CHUNK do
    local piece = base:sub(c, c + CHUNK - 1)
    local differs = false
    for i = 2, #snaps do
      if snaps[i].ram:sub(c, c + CHUNK - 1) ~= piece then differs = true break end
    end
    if differs then
      for o = c, c + CHUNK - 1 do
        local by_tag, ok = {}, true
        for _, s in ipairs(snaps) do
          local v = s.ram:byte(o)
          if opts.small and not small(v) then ok = false break end
          if by_tag[s.tag] == nil then by_tag[s.tag] = v
          elseif by_tag[s.tag] ~= v then ok = false break end
        end
        if ok then
          local seen, distinct = {}, 0
          for _, tag in ipairs(tags) do
            if not seen[by_tag[tag]] then seen[by_tag[tag]] = true distinct = distinct + 1 end
          end
          if distinct == #tags then
            local values = {}
            for i, tag in ipairs(tags) do
              local v = by_tag[tag]
              values[i] = tag .. "=" .. (opts.small and v >= 128 and v - 256 or v)
            end
            found[#found + 1] = string.format("0x%08X %s", 0x80000000 + o - 1, table.concat(values, " "))
            if #found >= max then return found end
          end
        end
      end
    end
    if c % (CHUNK * 4096) == 1 then test.wait(1) end -- (each call's instruction limit)
  end
  return found
end

-- --- The watchdogs ---

local function watch()
  M.trace_frame()
  local d = D()
  if d == nil or d.limits == nil then return end
  local l = d.limits
  local errors = test.errors()
  if #errors > 0 and l.allowed then
    for _, e in ipairs(errors) do l.allowed[#l.allowed + 1] = e end
  elseif #errors > 0 then
    l.failed = true
    error("a script had an error: " .. errors[1], 0)
  end
  if test.frame() > l.frames then
    l.failed = true
    error("ran out of game time (" .. (test.frame() - l.start) .. " frames)", 0)
  end
  if test.clock() > l.seconds then
    l.failed = true
    error(string.format("ran out of real time (%.1f s)", test.clock() - l.clock), 0)
  end
  local polls = test.polls(0)
  if polls ~= l.polls then
    l.polls, l.polled = polls, test.frame()
  elseif test.frame() - l.polled > STALL_FRAMES then
    l.failed = true
    error("the game stopped reading the controller for " .. STALL_FRAMES .. " frames: it crashed or froze", 0)
  end
end

-- Runs fn with the scripts' errors expected: they don't fail the test, and are returned (the error texts, in order)
-- for the test to check. (Elsewhere, a script's error fails the test.)
function M.expect_errors(fn)
  local l = D().limits
  local outer = l.allowed
  l.allowed = {}
  local ok, e = pcall(fn)
  for _, x in ipairs(test.errors()) do l.allowed[#l.allowed + 1] = x end
  local got = l.allowed
  l.allowed = outer
  if not ok then error(e, 0) end
  return got
end

-- Waits n frames (1 by default)
function M.wait(n)
  n = n or 1
  -- (a frame at a time, so the watchdogs see each)
  for _ = 1, n do
    test.wait(1)
    watch()
  end
end

-- Waits until condition() holds (checked once a frame), failing after max frames (the test's limits otherwise)
function M.wait_until(condition, what, max)
  local start = test.frame()
  while not condition() do
    if max ~= nil and test.frame() - start > max then error("timed out waiting for " .. what, 2) end
    M.wait()
  end
  return test.frame() - start
end

-- Waits n frames, or until condition() holds; whether it did
function M.wait_for(condition, n)
  for _ = 1, n do
    if condition() then return true end
    M.wait()
  end
  return condition()
end

-- --- Checks ---

function M.check(condition, message)
  if not condition then error(message or "a check failed", 2) end
end

function M.fail(message)
  error(message, 2)
end

local function show(v)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) ~= "table" then return tostring(v) end
  local parts = {}
  for i, x in ipairs(v) do parts[i] = show(x) end
  return "{" .. table.concat(parts, ", ") .. "}"
end
M.show = show

local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  if #a ~= #b then return false end
  for i = 1, #a do
    if not same(a[i], b[i]) then return false end
  end
  return true
end

-- Checks that actual is expected (lists compare by their elements)
function M.eq(actual, expected, what)
  if not same(actual, expected) then
    error((what or "a value") .. " is " .. show(actual) .. ", not " .. show(expected), 2)
  end
end

-- --- The controllers ---

-- Holds buttons (M.PAD's) and the stick (-128..127) on a port (0..3) until release(); press: holds them for frames
-- (3 by default), then lets go for as long
-- The buttons as games have them in RAM (libultra's: OSContPad's button)
M.GAME_PAD = {A = 0x8000, B = 0x4000, Z = 0x2000, START = 0x1000, UP = 0x0800, DOWN = 0x0400, LEFT = 0x0200,
              RIGHT = 0x0100, L = 0x0020, R = 0x0010, C_UP = 0x0008, C_DOWN = 0x0004, C_LEFT = 0x0002, C_RIGHT = 0x0001}

-- Button names for buttons ("A+START"; "-" for none), M.PAD's or (layout) M.GAME_PAD's
function M.pad_names(buttons, layout)
  layout = layout or M.PAD
  local names = {}
  for _, name in ipairs({"A", "B", "Z", "START", "UP", "DOWN", "LEFT", "RIGHT", "L", "R", "C_UP", "C_DOWN", "C_LEFT",
                         "C_RIGHT"}) do
    if buttons & layout[name] ~= 0 then names[#names + 1] = name end
  end
  return #names == 0 and "-" or table.concat(names, "+")
end

function M.hold(port, buttons, x, y)
  if test.vars()._trace then
    M.note("input p", port + 1, "=", M.pad_names(buttons or 0), (x or y) and string.format(" stick %d,%d", x or 0, y or 0) or "")
  end
  test.input(port, (buttons or 0) | ((x or 0) & 0xFF) << 16 | ((y or 0) & 0xFF) << 24)
end

function M.release(port)
  test.input(port, nil)
end

function M.press(port, buttons, frames)
  frames = frames or 3
  M.hold(port, buttons)
  M.wait(frames)
  M.hold(port, 0)
  M.wait(frames)
end

-- Runs steps (words separated by spaces), for menus and recipes:
--   A, START, LEFT, A+B...  presses buttons on controller 1 (p2:A on controller 2), for 3 frames, then 3 without
--   w60                     waits 60 frames
--   until:<what>            waits until conditions[what]() (conditions: the game's, like "scene=TITLE_SCREEN"; one on
--                           events counts them from the start of the last input step or the end of the last until,
--                           test.vars().input_frame)
--   mash:A:<what>           presses A every 10 frames until conditions[what]()
--   shot                    takes a screenshot
--   snap:<tag>              snapshots RAM (see find_vars)
--   stick:-80,0[:10]        holds the stick (x, y: -128..127, up is +y) for 3 (or 10) frames, then lets go as long
-- conditions(what) returns the condition for a what.
function M.steps(text, conditions)
  local function buttons_of(word)
    local port, names = 0, word
    local p, rest = word:match("^p(%d):(.+)$")
    if p then port, names = tonumber(p) - 1, rest end
    local b = 0
    for name in names:gmatch("[^+]+") do
      if M.PAD[name] == nil then error("no button " .. name, 3) end
      b = b | M.PAD[name]
    end
    return port, b
  end
  for word in text:gmatch("%S+") do
    if test.vars().trace_steps then M.note("step ", word) end
    local n = word:match("^w(%d+)$")
    -- (the frame of the last input step: until: conditions on events, like a message, count from there)
    if not (n or word == "shot" or word:find("^until:") or word:find("^snap:")) then test.vars().input_frame = test.frame() end
    if n then
      M.wait(tonumber(n))
    elseif word == "shot" then
      M.screenshot(word)
    elseif word:sub(1, 5) == "snap:" then
      M.snap(word:sub(6))
    elseif word:find("^p?%d?:?stick:") then
      local p, x, y, frames = word:match("^p?(%d?):?stick:(%-?%d+),(%-?%d+):?(%d*)$")
      if x == nil then error("not a stick step: " .. word, 2) end
      local port = p ~= "" and tonumber(p) - 1 or 0
      frames = tonumber(frames) or 3
      M.hold(port, 0, tonumber(x), tonumber(y))
      M.wait(frames)
      M.hold(port, 0)
      M.wait(frames)
    elseif word:sub(1, 6) == "until:" then
      local what = word:sub(7)
      M.wait_until(conditions(what), what)
      test.vars().input_frame = test.frame()
    elseif word:sub(1, 5) == "mash:" then
      local button, what = word:match("^mash:([^:]+):(.+)$")
      local port, b = buttons_of(button)
      local condition = conditions(what)
      while not condition() do
        M.hold(port, b)
        M.wait(3)
        M.hold(port, 0)
        M.wait(7)
      end
    else
      local port, b = buttons_of(word)
      M.press(port, b)
    end
  end
  for port = 0, 3 do test.input(port, nil) end
end

-- --- Hooks ---

-- A hook for the next time the game gets to addr only (before it runs the instruction, or after: once_done)
function M.once(addr, fn)
  local id
  id = test.on_exec(addr, function()
    test.remove(id)
    fn()
  end)
  return id
end

function M.once_done(addr, fn)
  local id
  id = test.on_exec_done(addr, function()
    test.remove(id)
    fn()
  end)
  return id
end

-- --- Save states and screenshots ---

-- Loads a save state file (relative to RMG's folder), and waits until it has
function M.load_state(path)
  local before, start = test.loads(), test.frame()
  if not test.exists(path) then error("there's no " .. path, 2) end
  if not test.load_state(path) then error("couldn't load " .. path, 2) end
  while test.loads() == before do
    test.wait(1)
    if test.frame() - start > 600 then error("the state " .. path .. " didn't load", 2) end
  end
  test.wait(1)
  local d = D()
  if d.limits then d.limits.polled = test.frame() end
end

-- Takes a screenshot (in the emulator's screenshot folder), and logs its file
function M.screenshot(label)
  local before = test.newest_screenshot()
  test.screenshot()
  -- (the file is written a little later: up to a second)
  local until_clock = test.clock() + 1
  repeat test.wait(1) until test.newest_screenshot() ~= before or test.clock() > until_clock
  test.log("SCREENSHOT " .. (label or "") .. ": " .. (test.newest_screenshot() or "?"))
end

-- --- The recipes' states ---

-- (FNV-1a, 24 bits: a short tag for a recipe chain)
local function hash(text)
  local h = 0x811C9DC5
  for i = 1, #text do h = ((h ~ text:byte(i)) * 0x01000193) & 0xFFFFFFFF end
  return string.format("%06x", (h ~ (h >> 24)) & 0xFFFFFF)
end

local function chain_of(name)
  local d = D()
  local chain, seen = {}, {}
  while name ~= nil do
    local r = d.recipes[name]
    if r == nil then error("no state recipe " .. name, 0) end
    if seen[name] then error("the state recipes loop at " .. name, 0) end
    seen[name] = true
    table.insert(chain, 1, r)
    name = r.from
  end
  return chain
end

-- The file of a recipe's state
function M.state_file(name)
  local tags = {}
  for _, r in ipairs(chain_of(name)) do tags[#tags + 1] = r.name .. "@" .. (r.version or 1) end
  return STATES .. name:gsub("/", "-") .. "." .. hash(table.concat(tags, ";")) .. ".st"
end

-- Loads a recipe's state (a test does this before it runs)
function M.load(name)
  M.load_state(M.state_file(name))
end

-- Makes a recipe's state, and those it's made from that are missing
local function make_state(name)
  local chain = chain_of(name)
  local first = #chain
  while first >= 1 and not test.exists(M.state_file(chain[first].name)) do first = first - 1 end
  if first == #chain then return end -- (made already)
  -- (each recipe after the first starts from its state loaded: a load clears the recompiler's cache, which a reset
  -- doesn't, so a state is the same whatever the emulator ran before, and whether its chain was made in one go or not)
  if first >= 1 then
    M.load(chain[first].name)
  else
    M.note("Booting")
    test.reset()
    test.wait(2)
  end
  for i = first + 1, #chain do
    local r = chain[i]
    local d = D()
    d.limits = {start = test.frame(), frames = test.frame() + (r.frames or RECIPE_FRAMES), clock = test.clock(),
                seconds = test.clock() + (r.seconds or RECIPE_SECONDS), polls = test.polls(0), polled = test.frame()}
    M.note("Making the state ", r.name)
    r.make()
    for port = 0, 3 do test.input(port, nil) end
    local file = M.state_file(r.name)
    if not test.save_state(file, true) then error("couldn't save " .. file, 0) end
    test.wait(3)
    if not M.wait_for(function() return test.exists(file) end, 60) then error("couldn't save " .. file .. " (no file)", 0) end
    M.note("Saved ", file, " (", test.frame() - d.limits.start, " frames)")
    if i < #chain then
      test.wait(10) -- (the file is written on a thread of its own)
      M.load_state(file)
    end
  end
end

-- --- The driver ---

local function split(text)
  local items = {}
  for item in string.gmatch(text or "", "[^,%s]+") do items[#items + 1] = item end
  return items
end

-- A test's settings as N64TEST_CONFIG has them: sorted, so the same settings are the same text
local function config_text(config)
  local keys = {}
  for k in pairs(config or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for i, k in ipairs(keys) do
    local v = config[k]
    if type(v) == "table" then v = table.concat(v, "|") end
    parts[i] = k .. "=" .. tostring(v)
  end
  return table.concat(parts, ";")
end

-- The tests a name selects: itself, the tests it starts ("lucky_spaces" for "lucky_spaces.*"), or with * anywhere
local function select_tests(pattern, tests, order)
  if pattern:sub(1, 1) == "@" then return {pattern} end
  if tests[pattern] then return {pattern} end
  local found = {}
  local lua_pattern = "^" .. pattern:gsub("[%.%-%+%?%(%)%[%]%^%$%%]", "%%%0"):gsub("%*", ".*")
  for _, name in ipairs(order) do
    if name:find(lua_pattern) or name:sub(1, #pattern + 1) == pattern .. "." then found[#found + 1] = name end
  end
  return found
end

-- The settings and state of a queue's next item
local function next_config(item, tests)
  if item == nil or item:sub(1, 1) == "@" then return "" end
  local t = tests[item]
  return t and config_text(t.config) or ""
end

-- (M.run's work)
local function run_queue()
  local d = {}
  test.vars()._driver = d
  test.speed_limiter(false)

  local tests, order, recipes = {}, {}, {}
  local package_rom
  -- (a module that doesn't load, or a name that's taken, is an ERROR line, and the rest run: one test being written
  -- doesn't stop the others)
  for _, module in ipairs(test.modules) do
    local ok, m = pcall(require, module)
    if not ok then
      test.log("ERROR test module " .. module .. " doesn't load: " .. tostring(m))
      m = {}
    end
    for _, t in ipairs(m.tests or {}) do
      if tests[t.name] then
        test.log("ERROR two tests are named " .. t.name .. " (" .. module .. "'s is left out)")
      else
        tests[t.name] = t
        order[#order + 1] = t.name
      end
    end
    for _, r in ipairs(m.states or {}) do
      if recipes[r.name] then
        test.log("ERROR two state recipes are named " .. r.name .. " (" .. module .. "'s is left out)")
      else
        recipes[r.name] = r
      end
    end
  end
  d.recipes = recipes
  package_rom = PACKAGE_ROMS[rom.name] -- (rom.name is the header's; the package's own key below)
  for package, key in pairs(PACKAGE_ROMS) do
    if test.modules[1] and package_rom == nil then
      local ok = pcall(require, package)
      if ok then package_rom = key end
    end
  end

  -- The queue: what N64TEST names (patterns, the first time), or every test
  local queue = {}
  local given = split(test.names)
  if #given == 0 then
    queue = {table.unpack(order)}
  else
    for _, pattern in ipairs(given) do
      local found = select_tests(pattern, tests, order)
      if #found == 0 then test.log("FAIL " .. pattern .. ": no test is named that") end
      for _, name in ipairs(found) do queue[#queue + 1] = name end
    end
  end
  -- (the runner's list of the tests, once patterns are expanded into them)
  if table.concat(given, ",") ~= table.concat(queue, ",") then test.log("QUEUE " .. table.concat(queue, ",")) end

  local function go_on(rest)
    if #rest == 0 then
      test.log("DONE")
      test.stop()
      return
    end
    test.restart(table.concat(rest, ","), next_config(rest[1], tests))
  end

  local item = queue[1]
  if item == nil then
    test.log("DONE")
    test.stop()
    return
  end
  local rest = {table.unpack(queue, 2)}

  -- A state to make
  if item:sub(1, 7) == "@state:" then
    if test.config ~= "" then return test.restart(table.concat(queue, ","), "") end
    local ok, e = pcall(make_state, item:sub(8))
    if not ok then
      test.log("FAIL " .. (rest[1] or item) .. ": couldn't make the state " .. item:sub(8) .. ": " .. tostring(e))
      M.screenshot("the state's failure")
      -- (the test that needed it can't run)
      if rest[1] and rest[1]:sub(1, 1) ~= "@" then table.remove(rest, 1) end
    end
    for port = 0, 3 do test.input(port, nil) end
    return go_on(rest)
  end

  local t = tests[item]
  local want_rom = t.rom or package_rom
  if want_rom and M.ROMS[want_rom] and rom.md5:upper() ~= M.ROMS[want_rom] then
    test.log("NEEDROM " .. want_rom .. " " .. item)
    return go_on(rest)
  end
  local config = config_text(t.config)
  if config ~= test.config then return test.restart(table.concat(queue, ","), config) end
  if t.state and not test.exists(M.state_file(t.state)) then
    return test.restart("@state:" .. t.state .. "," .. table.concat(queue, ","), "")
  end

  test.log("START " .. item)
  d.limits = {start = test.frame(), frames = test.frame() + (t.frames or DEFAULT_FRAMES), clock = test.clock(),
              seconds = test.clock() + (t.seconds or DEFAULT_SECONDS), polls = test.polls(0), polled = test.frame()}
  test.errors()
  local ok, e = pcall(function()
    if t.state then M.load(t.state) end
    t.run()
    watch()
  end)
  local frames = test.frame() - d.limits.start
  local seconds = test.clock() - d.limits.clock
  d.limits = nil
  if ok then
    test.log(string.format("PASS %s (%d frames, %.2f s)", item, frames, seconds))
  else
    test.log("FAIL " .. item .. ": " .. tostring(e))
    M.screenshot("at the failure")
  end
  test.clear()
  for port = 0, 3 do test.input(port, nil) end
  go_on(rest)
end

-- Runs the tests (the host starts this on a coroutine of its own, and goes on with it each frame). An error outside a
-- test (a test module that doesn't load...) ends the run: ABORT, which the runner reads.
function M.run()
  local ok, e = pcall(run_queue)
  if not ok then
    test.log("ABORT the tests stopped: " .. tostring(e))
    test.stop()
  end
end

return M
