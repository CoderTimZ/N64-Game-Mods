-- rmg.test: runs a package's tests (require "rmg.test"), when RMG starts with N64TEST set (RMG-Core's GameMods.cpp
-- has the environment variables). A package's tests are the modules in its tests folder, which load after its
-- features; each returns its table with a list of tests, in the order they run:
--
--   local t = require "rmg.test"
--   local M = {}
--   M.tests = {
--     {name = "smoke", run = function() t.load_state("TestStates/x.st") ... end, timeout = 3600},
--   }
--   return M
--
-- A test runs while the game runs: it waits for the game between its steps (t.wait, t.wait_until), reads and writes
-- the game's memory, hooks the game with closures (test.on_exec, test.on_exec_done, test.on_read, test.on_write, and
-- t.once: they're never saved, they stay when a state loads, and they're gone after the test), holds buttons (t.hold,
-- t.press), loads and saves state files and takes screenshots. A check that fails (t.check, t.fail, or any error)
-- fails the test, and so does running out of time (its timeout, in frames: 10 minutes of game time by default).
--
-- The log (N64TEST_LOG) has the lines the runners read: START name, PASS name (N frames), FAIL name: reason,
-- SCREENSHOT label: path, DONE n passed, m failed. The tests run with the speed limiter off, and the emulator stops
-- at the end (RMG's --quit-after-emulation then quits).
--
-- What a test changes, it keeps in its own locals or in test.vars(): as in every module, a test module's own
-- variables are frozen once the game starts. `state` is the game's: a state that loads replaces it (t.state() is the
-- one now).
local M = {}

-- The controller's buttons, as on_input and test.input have them (mupen64plus's BUTTONS)
M.PAD = {RIGHT = 0x0001, LEFT = 0x0002, DOWN = 0x0004, UP = 0x0008, START = 0x0010, Z = 0x0020, B = 0x0040,
         A = 0x0080, C_RIGHT = 0x0100, C_LEFT = 0x0200, C_DOWN = 0x0400, C_UP = 0x0800, R = 0x1000, L = 0x2000}

-- A line for the log: "[frame] text"
function M.note(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
  test.log(string.format("[%6d] ", test.frame()) .. table.concat(parts))
end

-- `state` as it is now, and N64TEST_ARG
function M.state() return test.state() end
function M.arg() return test.arg end

-- Waits n frames (1 by default)
function M.wait(n)
  test.wait(n or 1)
  local d = test.vars()._driver
  if d ~= nil and d.deadline ~= nil and test.frame() > d.deadline then
    d.deadline = nil
    error("timed out after " .. (test.frame() - d.start) .. " frames", 2)
  end
end

-- Waits until condition() holds (it's checked once a frame), failing after max frames (5 minutes by default)
function M.wait_until(condition, what, max)
  local start = test.frame()
  max = max or 60 * 60 * 5
  local said = false
  while not condition() do
    if test.frame() - start > max then error("timed out waiting for " .. what, 2) end
    -- (once, after a minute of the game's time: what a test that seems stuck waits for)
    if not said and test.frame() - start >= 60 * 60 then
      M.note("Still waiting for ", what)
      said = true
    end
    M.wait()
  end
end

function M.check(condition, message)
  if not condition then error(message or "a check failed", 2) end
end

function M.fail(message)
  error(message, 2)
end

-- Holds buttons (M.PAD's) and the stick (-128..127) on a port (0..3) until release(), or presses them for a few frames
function M.hold(port, buttons, x, y)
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
  M.release(port)
end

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

-- Loads a save state file (relative to RMG's folder), and waits until it has
function M.load_state(path)
  local before = test.loads()
  if not test.load_state(path) then error("couldn't load " .. path, 2) end
  M.wait_until(function() return test.loads() > before end, "the state " .. path .. " to load", 600)
  M.wait(4)
  M.note("Loaded ", path)
end

-- Saves a save state file (mupen64plus's format)
function M.save_state(path)
  if not test.save_state(path) then error("couldn't save " .. path, 2) end
  M.wait(5)
  M.note("Saved ", path)
end

-- Takes a screenshot (in the emulator's screenshot folder), and logs its file
function M.screenshot(label)
  test.screenshot()
  M.wait(3)
  M.note("SCREENSHOT ", label, ": ", test.newest_screenshot() or "?")
end

-- Runs the tests (the host starts this on a coroutine of its own, and goes on with it each frame)
function M.run()
  local d = {}
  test.vars()._driver = d
  local wanted = {}
  for name in string.gmatch(test.names, "[^,%s]+") do wanted[name] = true end
  local tests = {}
  for _, module in ipairs(test.modules) do
    for _, t in ipairs(require(module).tests or {}) do
      if test.names == "" or wanted[t.name] then tests[#tests + 1] = t end
    end
  end
  test.speed_limiter(false)
  local names = {}
  for i, t in ipairs(tests) do names[i] = t.name end
  M.note("Tests: ", table.concat(names, ", "))
  if #tests == 0 then M.note("No tests match N64TEST=", test.names) end

  local passed, failed, failures = 0, 0, {}
  local clock = test.clock()
  for _, t in ipairs(tests) do
    M.note("START ", t.name)
    d.start = test.frame()
    d.deadline = d.start + (t.timeout or 60 * 60 * 10)
    local started = test.clock()
    local ok, e = pcall(t.run)
    local frames = test.frame() - d.start
    d.deadline = nil
    if ok then
      M.note("PASS ", t.name, " (", frames, " frames)")
      passed = passed + 1
    else
      local reason = tostring(e)
      M.note("FAIL ", t.name, ": ", reason)
      test.screenshot()
      M.note("SCREENSHOT at the failure")
      failures[#failures + 1] = t.name .. ": " .. reason
      failed = failed + 1
    end
    test.clear()
    for port = 0, 3 do test.input(port, nil) end
    M.note(string.format("  %.0f frames per second", frames / math.max(test.clock() - started, 0.001)))
  end
  M.note("DONE ", passed, " passed, ", failed, " failed, in ", math.floor(test.clock() - clock), " s")
  for _, f in ipairs(failures) do M.note("  FAILED ", f) end
  test.stop()
end

return M
