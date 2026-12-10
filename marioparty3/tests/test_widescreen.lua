-- widescreen: the game draws a 424x240 picture: the main code's changes (widescreen_tables' PATCH_FOR[MAIN]) are made
-- as the game boots, and each overlay's as it loads. It takes effect at boot, so its tests boot (a vanilla state's
-- main code is unchanged).
local t = require "rmg.test"
local h = require "mp3_test"
local T = require "widescreen_tables"

local M = {}

local SCENE, data = h.SCENE, h.data

local OVERLAY_TABLE = 0x800962F4

-- Of a patch's changed words (widescreen_tables' changes: code it rewrote), how many are as it has them, and how many
-- it has
local function changes_made(patch)
  local made = 0
  for _, c in ipairs(patch.changes) do
    if (mem.u32(c.address) & c.mask) == c.to then made = made + 1 end
  end
  return made, #patch.changes
end

-- Boots to the title screen
local function boot()
  test.reset()
  -- (after the reset, memory still has the last game's scene a moment)
  t.wait_until(function() return data.currentScene == SCENE.BOOT or data.currentScene == SCENE.OPENING_CREDITS end,
               "the boot")
  t.wait_until(function() return data.currentScene == SCENE.TITLE_SCREEN end, "the title screen", 60 * 60)
  t.wait(120)
end

-- The words a patch changes (moves' and changes'; a double's two), sorted
local function patched_addresses(patch)
  local set = {}
  for _, m in ipairs(patch.moves) do
    for _, a in ipairs(m.at) do
      set[a & ~3] = true
      if m.kind == T.DOUBLE then set[(a & ~3) + 4] = true end
    end
  end
  for _, c in ipairs(patch.changes) do set[c.address] = true end
  local list = {}
  for a in pairs(set) do list[#list + 1] = a end
  table.sort(list)
  return list
end

-- An overlay's code, and its data's patched words, as loaded: {address = word} (its other data changes as it runs)
local function overlay_words(n, patched)
  local e = OVERLAY_TABLE + n * 0x24
  local address, code_end = mem.u32(e + 8), mem.u32(e + 16)
  local words = {}
  for a = address, code_end - 4, 4 do words[a] = mem.u32(a) end
  for a in pairs(patched) do words[a] = mem.u32(a) end
  return words
end

-- The overlays loaded with their changes made, as the feature has them ({address = overlay}), and checks each has its
-- changed words as the patch has them
local function check_overlays()
  local s = state_of("widescreen")
  local checked = {}
  for address, n in pairs(s.changed_overlays) do
    if n >= 0 then
      t.eq(mem.u32(OVERLAY_TABLE + n * 0x24 + 8), address, "overlay " .. n .. "'s address")
      local made, total = changes_made(T.PATCH_FOR[n])
      t.note(string.format("Overlay %d at %08X: %d of %d changes made", n, address, made, total))
      t.eq(made, total, "overlay " .. n .. "'s changes made")
      checked[#checked + 1] = n
    end
  end
  table.sort(checked)
  return checked
end

M.tests = {
  -- At the title screen: the main code is recognized and changed, and the title's overlay too
  {name = "widescreen.boot", config = {widescreen = true}, frames = 60 * 60 * 2, seconds = 60, run = function()
    boot()
    local s = state_of("widescreen")
    t.check(s.main_changed, "the main code wasn't recognized as the US ROM's")
    local made, total = changes_made(T.PATCH_FOR[T.MAIN])
    t.note("Main code: ", made, " of ", total, " changes made")
    t.eq(made, total, "the main code's changes made")
    t.check(#check_overlays() >= 1, "no overlay was changed")
    t.screenshot("title (widescreen)")
  end},

  -- Off: the main code is the game's
  {name = "widescreen.off", frames = 60 * 60 * 2, seconds = 60, run = function()
    boot()
    local made, total = changes_made(T.PATCH_FOR[T.MAIN])
    t.note("Main code: ", made, " of ", total, " changes made")
    t.check(made < total // 2, "the main code's changes were made")
  end},

  -- From boot to Chilly Waters' opening, as the board first loads (the shared recipes' steps, with widescreen on): the
  -- board's overlays (its own and the board code's) are changed, and the board is drawn wide
  {name = "widescreen.board", config = {widescreen = true}, frames = 60 * 60 * 20, seconds = 240, run = function()
    test.reset()
    require("mp3_states").make({"mp3/castle", "mp3/setup", "mp3/characters", "mp3/settings_ok", "mp3/chilly/opening"})
    h.steps("mash:A:board w30")
    t.check(state_of("widescreen").main_changed, "the main code wasn't changed")
    local checked = check_overlays()
    t.note("Overlays changed: ", table.concat(checked, " "))
    local board_code = false
    for _, n in ipairs(checked) do if n >= 128 and n <= 130 then board_code = true end end
    t.check(board_code, "the board code (overlays 128 to 130) wasn't changed")
    t.check(#checked >= 2, "the board's own overlay wasn't changed")
    t.screenshot("Chilly Waters (widescreen)")
    -- Against the same overlays in a vanilla state of the same board (its first turn): the patched words differ
    -- (nearly all: a move can come out the same), the others are the same
    local wide, patched = {}, {}
    for _, n in ipairs(checked) do
      patched[n] = {}
      for _, a in ipairs(patched_addresses(T.PATCH_FOR[n])) do patched[n][a] = true end
      wide[n] = overlay_words(n, patched[n])
    end
    t.load("mp3/chilly/turn1")
    for _, n in ipairs(checked) do
      local same, differ, others = 0, 0, {}
      for a, w in pairs(wide[n]) do
        if patched[n][a] then
          if w == mem.u32(a) then same = same + 1 else differ = differ + 1 end
        elseif w ~= mem.u32(a) and #others < 8 then
          others[#others + 1] = string.format("%08X %08X/%08X", a, w, mem.u32(a))
        end
      end
      t.note("Overlay ", n, ": patched words ", differ, " changed, ", same, " the same; others changed: ",
             table.concat(others, ", "))
      t.check(differ > 0 and same <= differ // 20, "overlay " .. n .. "'s patched words aren't changed")
      t.eq(#others, 0, "overlay " .. n .. "'s other words changed")
    end
  end},
}

return M
