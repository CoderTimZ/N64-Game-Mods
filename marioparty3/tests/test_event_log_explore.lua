-- event_log exploration (not a check): where each die of a multi-dice roll is in memory. P1 hits 3 dice blocks (the
-- game's read of the number is made 3, as a Golden Mushroom would), and each frame's changes around the dice blocks
-- are noted.
--   tools\test.ps1 mp3 event_log_explore.dice -Notes
local t = require "rmg.test"
local json = require "rmg.json"
local game = require "marioparty3"

local M = {}
local data = game.data
local STEPS_LEFT = 0x800D41C0 -- (s32: steps left in the move)
local function steps_left() return mem.s32(STEPS_LEFT) end

local FROM, TO = 0x800CDB00, 0x800CDD40

local function snapshot()
  local s = {}
  for a = FROM, TO - 1 do s[a] = mem.u8(a) end
  return s
end

-- 1v3 probes: the round's minigame forced to mg (1v3, P1 alone, CPUs playing); at each candidate address, the frame,
-- registers and the first bytes of the object in s0 are noted; at the end, the winners
--   tools\test.ps1 mp3 event_log_explore.probe_<game> -Notes
local function probe(mg, addrs, solo, diff, shots, idle, setup)
  solo = solo or 0
  return function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 0)
    for i = 0, 3 do
      game.players[i].color = i == solo and 1 or 2
      game.panels[i].color = i == solo and 1 or 2
    end
    local chars = {}
    for i = 0, 3 do chars[#chars + 1] = mem.u8(0x800D1108 + i * 0x38 + 1) end
    t.note("solo P", solo + 1, ", chars ", t.show(chars))
    local landed
    test.on_exec_done(0x800DF120, function() game.data.minigameRoulette[gpr.v0] = mg; landed = mg end)
    t.wait_until(function() return landed ~= nil end, "the roulette to land", 3000)
    local start = test.frame()
    t.wait_until(function()
      local f = test.frame() - start
      t.hold(0, game.data.currentScene == game.SCENE.MINIGAME_RULES and f % 10 < 3 and t.PAD.START or 0)
      return game.data.currentScene == mg
    end, "the minigame", 2400)
    t.release(0)
    if idle then
      for _, i in ipairs(type(idle) == "table" and idle or {solo}) do game.players[i].flags = game.players[i].flags & 0xFE end
    end
    local begin = test.frame()
    local function word(a) if a >= 0x80000000 and a < 0x80400000 then return mem.u32(a) end end
    local tick = setup and setup(begin)
    local hits = {}
    for _, a in ipairs(addrs) do
      test.on_exec(a, function()
        if game.data.currentScene ~= mg then return end
        hits[a] = (hits[a] or 0) + 1
        if hits[a] > 8 then return end
        local r = {}
        for _, n in ipairs({"a0", "a1", "a2", "a3", "v0", "v1", "s0", "s1", "s2", "s3", "s4", "s5", "s6", "s7"}) do
          r[#r + 1] = string.format("%s=%X", n, gpr[n] & 0xFFFFFFFF)
        end
        local obj = {}
        local s0 = gpr.s0 & 0xFFFFFFFF
        if word(s0) then for k = 0, 0x5C, 4 do obj[#obj + 1] = string.format("%X", mem.u32(s0 + k)) end end
        local p5c = word(s0) and word(s0 + 0x5C)
        if p5c and word(p5c) then
          obj[#obj + 1] = "| [s0+5C]:"
          for k = 0, 0x5C, 4 do obj[#obj + 1] = string.format("%X", mem.u32(p5c + k)) end
        end
        t.note(string.format("HIT %X at +%d: ", a, test.frame() - begin), table.concat(r, " "), " | s0: ", table.concat(obj, " "))
      end)
    end
    local won = {}
    local last = {}
    local shot = 0
    t.wait_until(function()
      if tick then tick() end
      if shots and game.data.currentScene == mg and (test.frame() - begin) // shots > shot then
        shot = (test.frame() - begin) // shots
        t.screenshot(string.format("mg%d-%04d", mg, test.frame() - begin))
      end
      if diff and game.data.currentScene == mg then
        local ch = {}
        for a = diff[1], diff[2] - 1 do
          local v = mem.u8(a)
          if last[a] ~= nil and last[a] ~= v then ch[#ch + 1] = string.format("%X=%d", a, v) end
          last[a] = v
        end
        if #ch > 0 and #ch <= 60 then t.note("+", test.frame() - begin, " ", table.concat(ch, " ")) end
      end
      if game.data.currentScene ~= mg then
        for i = 0, 3 do
          local c = game.players[i].gameCoinsMain
          if c > 0 and c < 60000 then won[i + 1] = true end
        end
      end
      return game.is_board_scene(game.scene())
    end, "back on the board", 60 * 60 * 6)
    local w = {}
    for p = 1, 4 do if won[p] then w[#w + 1] = p end end
    t.note("won: ", t.show(w), " after ", test.frame() - begin)
  end
end

M.tests = {
  {name = "event_log_explore.probe_hls", config = {}, state = "mp3/chilly/round_end", frames = 60 * 60 * 8, seconds = 600,
   run = probe(1, {0x801085C8, 0x80106768}, 2)},
  {name = "event_log_explore.probe_coconut", config = {}, state = "mp3/chilly/round_end", frames = 60 * 60 * 8, seconds = 600,
   run = probe(2, {0x801096D0}, 0, {0x8010B1C0, 0x8010B200}, 150)},
  {name = "event_log_explore.probe_coconut_idle", config = {}, state = "mp3/chilly/round_end", frames = 60 * 60 * 8, seconds = 600,
   run = probe(2, {0x801096D0}, 0, {0x8010B1C0, 0x8010B200}, 150, true)},
  {name = "event_log_explore.probe_conk", config = {}, state = "mp3/chilly/round_end", frames = 60 * 60 * 8, seconds = 600,
   run = probe(2, {}, 2, nil, nil, true, function(begin)
     local trees = {}
     for k = 0, 5 do trees[#trees + 1] = string.format("%X", mem.u32(0x8010AFB8 + 4 * k)) end
     t.note("trees ", table.concat(trees, " "))
     test.on_exec(0x801097AC, function()
       local s0 = gpr.s0 & 0xFFFFFFFF
       local w = {}
       for k = 0x4C, 0x58, 4 do w[#w + 1] = string.format("%X", mem.u32(s0 + k)) end
       t.note(string.format("SHAKE +%d tree %d obj %X x %X work ", test.frame() - begin, gpr.a1 & 0xFFFF, s0, mem.u32(s0 + 0x18)),
         table.concat(w, " "))
     end)
     test.on_exec(0x80107CBC, function()
       local e = gpr.s0 & 0xFFFFFFFF
       local o = mem.u32(e)
       local w = {}
       for k = 0, 0x80, 4 do w[#w + 1] = string.format("%X", mem.u32(e + k)) end
       t.note(string.format("CONK +%d slot %d entry %X obj %X x %X | ", test.frame() - begin, gpr.s3, e, o, mem.u32(o + 0x18)),
         table.concat(w, " "))
     end)
   end)},
  {name = "event_log_explore.probe_boulder", config = {}, state = "mp3/chilly/round_end", frames = 60 * 60 * 8, seconds = 600,
   run = probe(4, {}, 0, {0x80109700, 0x801098B0}, 150)},
  {name = "event_log_explore.probe_tidal", config = {}, state = "mp3/chilly/round_end", frames = 60 * 60 * 8, seconds = 600,
   run = probe(10, {}, 0, nil, nil, {1, 2}, function(begin)
     local objs, last = {}, {}
     test.on_exec(0x80108EC0, function()
       if test.frame() - begin < 60 then objs[#objs + 1] = gpr.s2 & 0xFFFFFFFF end
     end)
     local watched = false
     return function()
       if game.data.currentScene ~= 10 then return end
       if not watched and test.frame() - begin >= 60 then
         watched = true
         for n, o in ipairs(objs) do
           local w = mem.u32(o + 0x5C)
           t.note(string.format("obj %d %X w %X: %08X", n, o, w, mem.u32(w)))
           for k = 0, 3 do
             test.on_write(w + k, "u8", function(v)
               t.note(string.format("WRITE w%d+%d = %X at pc %X ra %X s0 %X s1 %X a0 %X +%d", n, k, v, emu.pc() or 0,
                 gpr.ra & 0xFFFFFFFF, gpr.s0 & 0xFFFFFFFF, gpr.s1 & 0xFFFFFFFF, gpr.a0 & 0xFFFFFFFF, test.frame() - begin))
             end)
           end
         end
       end
       if true then return end
       local ch = {}
       for n, o in ipairs(objs) do
         local w = mem.u32(o + 0x5C)
         local words = {}
         for k = 0x4C, 0x58, 4 do words[#words + 1] = {"o" .. n .. "+" .. string.format("%X", k), mem.u32(o + k)} end
         if w >= 0x80000000 and w < 0x80400000 then
           for k = 0, 0x7C, 4 do words[#words + 1] = {"w" .. n .. "+" .. string.format("%X", k), mem.u32(w + k)} end
         end
         for _, kv in ipairs(words) do
           if last[kv[1]] ~= nil and last[kv[1]] ~= kv[2] then ch[#ch + 1] = string.format("%s=%X", kv[1], kv[2]) end
           last[kv[1]] = kv[2]
         end
       end
       if #ch > 0 and #ch < 12 then t.note("+", test.frame() - begin, " ", table.concat(ch, " ")) end
     end
   end)},
  {name = "event_log_explore.dice", config = {}, state = "mp3/chilly/turn1", frames = 60 * 60, run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    test.on_read(addr_of(data, "numberOfRolls"), "u8", function(v) if v >= 1 then return 3 end end)
    local last = snapshot()
    local start = test.frame()
    while steps_left() <= 0 and test.frame() - start < 3000 do
      t.wait(1)
      local now = snapshot()
      local diff = {}
      for a = FROM, TO - 1 do
        if now[a] ~= last[a] then diff[#diff + 1] = string.format("%X=%d", a, now[a]) end
      end
      if #diff > 0 and #diff < 40 then t.note(test.frame() - start, " rolls=", data.numberOfRolls, ": ", table.concat(diff, " ")) end
      if #diff >= 40 then t.note(test.frame() - start, " (", #diff, " bytes changed)") end
      last = now
    end
    t.note("steps left: ", steps_left())
  end},

  -- P1 rolls four in Reverse. The previous node is the invisible link
  -- immediately below the top, before the first counted space.
  {name = "event_log_explore.reverse_slope", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60,
   run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    -- Natural top,previous pairs are 72,117 / 91,116 / 121,118.
    local arg = t.arg()
    local top, path = ((arg == nil or arg == "") and "72,117" or arg):match("(%d+),(%d+)")
    top, path = tonumber(top), tonumber(path)
    local chains, count = mem.u32(0x80105218), mem.u16(0x80105212)
    local function find(space)
      for c = 0, count - 1 do
        local n, sp = mem.u16(chains + c * 8), mem.u32(chains + c * 8 + 4)
        for k = 0, n - 1 do
          if mem.s16(sp + k * 2) == space then return {c, k} end
        end
      end
    end
    local found, below = find(top), find(path)
    t.check(found ~= nil and below ~= nil, "the spaces are on chains")
    t.note("top ", top, " at ", found[1], "/", found[2], ", path ", path, " at ", below[1], "/", below[2])
    local p = game.players[0]
    p.chain, p.chainIndex, p.nextChain, p.nextChainIndex = found[1], found[2], found[1], found[2]
    p.prevChain, p.prevChainIndex = below[1], below[2]
    p.directionFlags = 0x80
    local id
    id = test.on_write(STEPS_LEFT, "s32", function(steps)
      if steps <= 0 or steps == steps_left() - 1 then return end
      test.remove(id)
      return 4
    end)
    local start, moved = test.frame(), false
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        local c = line.c or {}
        if line.m then t.note(line.f, " msg ", line.m, " ", line.text or "")
        elseif c["p1.space"] or c.walk or c["p1.dir"] or c.slip then
          t.note(line.f, " space ", tostring(c["p1.space"]), " walk ", tostring(c.walk), " dir ", tostring(c["p1.dir"]),
                 " slip ", tostring(c.slip), " cur ", tostring(c.cur))
        end
        if (c.walk or 0) > 0 and test.frame() - start > 30 then moved = true end
        if moved and c.walk == 0 then return true end
      end
      return false
    end, "the walk to end", 3000)
    t.wait(120)
    for _, text in ipairs(test.sent("log")) do
      local line = json.decode(text)
      if line.m then t.note(line.f, " msg ", line.m, " ", line.text or "") end
    end
  end},

  -- The snowball (DH3QWY, the user's slot-3 save, turn 19, Daisy's turn; ai_decide's snowball test's state): Daisy
  -- rolls 8, passes the Snowman and pays. Noted: each MB1Ev_SnowmanPathGet(path) call, each jump decision (the player,
  -- the path s5, v0), everyone's space before and after, and the paths' space lists (D_8011E63C: s16* per path)
  {name = "event_log_explore.snowball", config = {event_log = true}, frames = 60 * 60 * 4, seconds = 300, run = function()
    t.load_state("TestStates/user-slot3.st")
    local roll = tonumber(t.arg()) or 8
    local function chain_space(chain, index)
      if chain < 0 or index < 0 or chain >= mem.u16(0x80105212) then return -1 end
      local link = mem.u32(0x80105218) + chain * 8
      if index >= mem.s16(link) then return -1 end
      return mem.s16(mem.u32(link + 4) + index * 2)
    end
    local function spaces()
      local out = {}
      for i = 0, 3 do out[#out + 1] = chain_space(game.players[i].chain, game.players[i].chainIndex) end
      return table.concat(out, ",")
    end
    local id
    id = test.on_write(STEPS_LEFT, "s32", function(steps)
      if steps <= 0 or steps == steps_left() - 1 then return end
      test.remove(id)
      return roll
    end)
    test.on_exec(0x8010A2C0, function() -- (the Snowman's "pay?": 0 = pay)
      if gpr.ra & 0xFFFFFFFF == 0x8011BA8C then gpr.s2 = 0; t.note(test.frame(), " pays the Snowman") end
    end)
    test.on_exec(0x8011A964, function() t.note(test.frame(), " snowball start; spaces ", spaces()) end)
    test.on_exec(0x80119924, function() t.note(test.frame(), " path get ", gpr.a0, "; spaces ", spaces()) end)
    test.on_exec(0x801192B0, function()
      local who = mem.s16(gpr.s2 + 2)
      if who == 3 then gpr.v0 = 0 end -- (P4 doesn't jump)
      t.note(test.frame(), " jump? P", who + 1, " path s5=", gpr.s5, " v0=", gpr.v0, "; spaces ", spaces())
    end)
    t.note("start: cur P", game.data.currentPlayerIndex + 1, "; spaces ", spaces())
    local listed = false
    t.wait_until(function()
      if not listed and mem.u32(0x8011E63C) >= 0x80000000 and mem.u32(0x8011E63C) < 0x80800000 then
        listed = true
        for path = 0, 3 do
          local list, out = mem.u32(0x8011E63C + path * 4), {}
          for k = 0, 30 do
            local v = mem.s16(list + k * 2)
            if v == -1 then break end
            out[#out + 1] = v
          end
          t.note("path ", path, ": ", table.concat(out, ","))
          for _, sp in ipairs({out[1], out[#out]}) do
            local base = mem.u32(0x80105214) + sp * 0x24
            t.note("  space ", sp, " floats @4..16: ", string.format("%.0f %.0f %.0f %.0f", mem.f32(base + 4),
                   mem.f32(base + 8), mem.f32(base + 12), mem.f32(base + 16)))
          end
        end
      end
      for _, text in ipairs(test.sent("log")) do t.note("LOG ", text) end
      return game.data.currentPlayerIndex ~= 2
    end, "Daisy's turn to end", 60 * 60 * 3)
    t.note("end: spaces ", spaces())
  end},

  -- Menu choices: an all-CPU game for some turns (the argument, 5 by default); every choice line, and the messages
  -- and item changes around it, are noted
  {name = "event_log_explore.choices", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 40,
   seconds = 1200, run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    mem.set_u8(0x800CD06E, 1)
    mem.set_u8(0x800CD06B, 0)
    local arg = t.arg()
    mem.set_u8(0x800CD05A, (arg ~= nil and arg ~= "") and tonumber(arg) or 5)
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.choice or (line.m and line.m >= 14000 and line.m < 16000) or (line.m and line.m >= 23000) then
          t.note("LOG ", text)
        elseif line.c then
          for k, v in pairs(line.c) do if k:match("items$") or k:match("dir$") then t.note("LOG ", line.f, " ", k, "=", v) end end
        end
      end
      return game.scene() == game.SCENE.FINAL_RESULTS
    end, "the final results", 60 * 60 * 38)
  end},

  -- An item or Lucky space's event: P1 walks the argument's steps ("walk" or "walk:delay", default 8: the Lucky Space
  -- at 77), the CPUs on; the choice lines and messages until P2's turn are noted. The delay (frames waited first)
  -- moves the random stream, for another event.
  {name = "event_log_explore.item_pick", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 60 * 60 * 3,
   run = function()
    for i = 0, 3 do game.players[i].flags = game.players[i].flags | 1 end
    local arg = t.arg()
    local walk, delay = 8, 0
    if arg ~= nil and arg ~= "" then walk, delay = arg:match("^(%d+)"), nil end
    walk, delay = tonumber(walk), tonumber(delay or 0)
    t.note("arg [", tostring(arg), "] walk ", walk)
    local id
    id = test.on_write(STEPS_LEFT, "s32", function(steps)
      if steps <= 0 or steps == mem.s32(STEPS_LEFT) - 1 then return end
      test.remove(id)
      return walk
    end)
    -- ":toad" or ":bb" forces the item space's event (MBRand(5) at the landing: 0 Toad, 1 Baby Bowser)
    local host = arg and arg:match(":(%a+)")
    if host then
      local forced = false -- (P1 lands on 57 at frame ~1019)
      test.on_exec(0x800EEF80, function()
        if not forced and test.frame() > 1010 and game.data.currentPlayerIndex == 0 and math.abs(fpr.f12 - 5.0) < 0.01 then
          forced = true
          t.once(gpr.ra & 0xFFFFFFFF, function() gpr.v0 = host == "toad" and 0 or 1 end)
        end
      end)
    end
    t.wait_until(function()
      for _, text in ipairs(test.sent("log")) do
        local line = json.decode(text)
        if line.choice or line.m then t.note("LOG ", text) end
        if line.c then for k, v in pairs(line.c) do if k:match("items$") or k:match("p1%.space") or k:match("p1%.item$") or k == "cur" then t.note("LOG ", line.f, " ", k, "=", v) end end end
      end
      return game.data.currentPlayerIndex == 1
    end, "P2's turn", 60 * 60 * 3)
    t.steps("shot")
  end},

  -- Where HuWinChoiceGet (func_8005E1D8_main) returns: its jr ra's
  {name = "event_log_explore.choice_ret", config = {event_log = true}, state = "mp3/chilly/turn1", frames = 10,
   run = function()
    for a = 0x8005E1D8, 0x8005E1D8 + 0x400, 4 do
      local w = mem.u32(a)
      if w == 0x03E00008 then t.note(string.format("jr ra at %08X", a)) end
      if (w >> 26) == 0x0F and (w & 0xFFFF) == 0x27BD then end
    end
    -- the call sites (return addresses) of Chilly Waters' menu wrappers, in its overlay
    for _, target in ipairs({0x8010A134, 0x80113364}) do
      local jal = 0x0C000000 | ((target >> 2) & 0x3FFFFFF)
      for a = 0x80105000, 0x80120000, 4 do
        if mem.u32(a) == jal then t.note(string.format("jal %08X at %08X: ra %08X", target, a, a + 8)) end
      end
    end
    for _, e in ipairs({0x800F7240, 0x8010A134, 0x80113364, 0x800FA104}) do
      for a = e, e + 0x600, 4 do
        if mem.u32(a) == 0x03E00008 then t.note(string.format("%08X: first jr ra at %08X", e, a)); break end
      end
    end
  end},
}

return M
