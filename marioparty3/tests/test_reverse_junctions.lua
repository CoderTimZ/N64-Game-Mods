-- reverse_junctions: a player who uses a Reverse Mushroom on a space where paths join is asked which way to go back
-- (the space's junction event runs at the start of the move), unless they walked onto it forward ("Double Reverse")
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data, game, players = h.data, h.game, h.players
local SP = game.SPACE

local POS_SET = 0x800ECB14 -- MBPlayerPosMasuSet(player, space): the player's model onto a space
local valid = h.valid

-- Whether an event's code checks for a Reverse Mushroom (lbu from +0x17, andi 0x80) before its return (as the
-- feature finds junction events)
local function checks_reverse_mushroom(f)
  if not valid(f) then return false end
  local flags = false
  for k = 0, 47 do
    local w = mem.u32(f + k * 4)
    if w >> 26 == 0x24 and w & 0xFFFF == 0x17 then flags = true end
    if flags and w >> 26 == 0x0C and w & 0xFFFF == 0x80 then return true end
    if w == 0x03E00008 then return false end
  end
  return false
end

-- A space's junction events (activation 1, run directly, checking for a Reverse Mushroom)
local function junction_events(space)
  local found = {}
  local e = mem.u32(mem.u32(h.SPACES) + space * game.SPACE_SIZE + 0x20)
  while valid(e) and mem.s16(e) ~= 0 and #found < 4 do
    local f = mem.u32(e + 4)
    if mem.s16(e) == 1 and mem.s16(e + 2) == 1 and checks_reverse_mushroom(f) then found[#found + 1] = f end
    e = e + 8
  end
  return found
end

-- The first Blue Space where paths join, with a space before and after it in its chain: {space, chain, index, events}
-- (Chilly Waters: space 83, chain 11 position 4; the board's events are set up once the turn starts)
local function junction()
  for c = 0, h.chain_count() - 1 do
    for k = 1, h.chain_length(c) - 2 do
      local s = h.chain_space(c, k)
      if h.space_type(s) == SP.BLUE then
        local events = junction_events(s)
        if #events > 0 then return {space = s, chain = c, index = k, events = events} end
      end
    end
  end
  t.fail("no Blue Space where paths join")
end

-- Puts P1 on the junction as if they'd come from the space before it, heading for the one after it
local function put_p1(j)
  local p = players[0]
  p.chain, p.chainIndex = j.chain, j.index
  p.prevChain, p.prevChainIndex = j.chain, j.index - 1
  p.nextChain, p.nextChainIndex = j.chain, j.index + 1
  p.directionFlags = 0
  data.currentSpaceIndex = j.space
  h.game_call(POS_SET, {0, j.space}, "P1's model to move")
end

-- P1's next move is a reverse one of 1 step (the Reverse Mushroom's flag, set as the roll is)
local function reverse_roll()
  local id
  id = test.on_write(h.STEPS_LEFT, "s32", function(steps)
    if steps <= 0 or steps == mem.s32(h.STEPS_LEFT) - 1 then return end
    test.remove(id)
    players[0].directionFlags = players[0].directionFlags | 0x80
    return 1
  end)
end

-- P1 on the junction at the start of their turn (put there, not walked onto; prepare(j) can change that), moving back
-- 1 with a Reverse Mushroom. Returns whether the junction's event asked (ran with P1 on it, steps left and the Reverse
-- Mushroom's flag, at the move's start), the junction, and the chain position P1 stepped to.
-- opts.human: P1 plays on controller 1 (A hits the dice block and takes the way the arrows show), with a screenshot
-- while the arrows are up
local function reverse_from_junction(prepare, opts)
  opts = opts or {}
  h.all_cpu()
  if opts.human then h.set_cpu(0, false) end
  h.steps("until:msg=0x3002")
  local j = junction()
  put_p1(j)
  if prepare then prepare(j) end
  reverse_roll()
  local asked = false
  for _, f in ipairs(j.events) do
    test.on_exec(f, function()
      local p = players[0]
      if data.currentPlayerIndex == 0 and p.chain == j.chain and p.chainIndex == j.index and h.steps_left() > 0
         and p.directionFlags & 0x80 ~= 0 then asked = true end
    end)
  end
  local stepped
  test.on_exec(h.STEP, function()
    if gpr.s2 & 0xFFFFFFFF == addr_of(players[0]) and not stepped then
      stepped = {players[0].nextChain, players[0].nextChainIndex}
    end
  end)
  if opts.human then
    local start = test.frame()
    t.wait_until(function()
      t.hold(0, (test.frame() - start) % 60 < 4 and t.PAD.A or 0)
      return asked
    end, "the junction's question", 600)
    t.release(0)
    t.wait(45)
    t.screenshot("the way back")
    t.steps("A")
  end
  t.wait_until(function() return stepped ~= nil end, "P1's step", 900)
  t.note("Junction: space ", j.space, " (chain ", j.chain, ", ", j.index, "); asked: ", asked, "; stepped to ",
         stepped[1], ", ", stepped[2])
  return asked, j, stepped
end

-- The feature's memory of the step that walked P1 onto the junction, as a forward step onto it leaves it
local function walked_onto(j)
  state_of("reverse_junctions").walked_onto[1] = {j.chain, j.index - 1, j.chain, j.index}
end

-- Not asked: P1 goes back the way they came (the space before the junction in its chain)
local function went_back_the_way_they_came(asked, j, stepped)
  t.check(not asked, "P1 was asked")
  t.eq(stepped[1] .. "," .. stepped[2], j.chain .. "," .. (j.index - 1), "P1's step")
end

M.tests = {
  -- Put on the junction (by an event, say), the way back isn't clear: asked (P1 human: the arrows wait)
  {name = "reverse_junctions.asked", config = {reverse_junctions = true}, state = "mp3/chilly/turn1",
   seconds = 20, run = function()
    local asked = reverse_from_junction(nil, {human = true})
    t.check(asked, "P1 wasn't asked which way to go back")
  end},
  -- Off: the game's way (back the way they came, not asked)
  {name = "reverse_junctions.off", state = "mp3/chilly/turn1", seconds = 20, run = function()
    went_back_the_way_they_came(reverse_from_junction())
  end},
  -- Walked onto the junction forward: the way back is clear (not asked)
  {name = "reverse_junctions.walked_forward", config = {reverse_junctions = true}, state = "mp3/chilly/turn1",
   seconds = 20, run = function()
    went_back_the_way_they_came(reverse_from_junction(walked_onto))
  end},
  -- Always: asked even after walking onto it forward
  {name = "reverse_junctions.always", config = {reverse_junctions = true, reverse_junctions_mode = "Always"},
   state = "mp3/chilly/turn1", seconds = 20, run = function()
    local asked = reverse_from_junction(walked_onto)
    t.check(asked, "P1 wasn't asked which way to go back")
  end},
  -- Already walking backward (turned around at a gate): the Reverse Mushroom turns them forward, not asked
  {name = "reverse_junctions.backward", config = {reverse_junctions = true}, state = "mp3/chilly/turn1",
   seconds = 20, run = function()
    local asked = reverse_from_junction(function() players[0].directionFlags = 1 end)
    t.check(not asked, "P1 was asked")
  end},
}

return M
