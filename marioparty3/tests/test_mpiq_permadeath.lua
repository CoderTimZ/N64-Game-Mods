-- mpiq_permadeath: in M.P.I.Q., a player who answers wrong can't answer again (unless all four are out)
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local data = h.data

M.states = {
  -- M.P.I.Q.'s first question, as its answers show (message 0x533C, about 1250 frames in; the first answer comes about
  -- 290 frames later): the round's roulette landed on it
  {name = "mp3/mpiq/question", from = "mp3/chilly/round_end", version = 3, make = function()
    h.force_mini_game(h.SCENE.MPIQ)
    h.start_mini_game(h.SCENE.MPIQ)
    t.wait_until(h.condition("msg=0x533C"), "the first question's answers", 1800)
  end},
}

-- M.P.I.Q.'s code (overlay 33): after a player answers, the answer check (0x8010B374: bne v0, v1, v0 the answer
-- given, v1 the right one) goes to the wrong-answer path, which sets the player's flag in mpiqNoJump and their
-- lockout count (a u32 for each player at s5) to 2. As each question ends (0x8010B578), every locked-out player's
-- count goes down by 1 (the store at 0x8010B5B4, the feature's hook; s3 is the question, 0-9: after the 10th, every
-- count is 0); a later loop clears the flag of those at 0. So the game keeps a player out for one question.
local ANSWER_CHECK = 0x8010B374
local QUESTION_END = 0x8010B578
local ANSWERER = 0x8010C9BC -- (u32: the player answering)

-- Makes the first answer wrong (then fn(answerer, s5) if given, at the answer check); counts the questions' ends
local function first_answer_wrong(fn)
  local v = test.vars()
  v.ends = 0
  test.on_exec(ANSWER_CHECK, function()
    if v.answerer then return end
    v.answerer = mem.u32(ANSWERER)
    gpr.v0 = gpr.v1 + 1
    t.note("P", v.answerer + 1, " answers wrong")
    if fn then fn(v.answerer, gpr.s5) end
  end)
  test.on_exec(QUESTION_END, function() if v.answerer then v.ends = v.ends + 1 end end)
end

-- Waits until 80 frames after the given question's end (counting from the one the wrong answer ended): the flags of
-- those whose lockout ran out are cleared by then
local function after_question(n)
  local v = test.vars()
  t.wait_until(function() return v.ends >= n end, "question " .. n .. "'s end", 2400)
  t.wait(80)
end

local function flags()
  local n = data.mpiqNoJump
  return {n[0], n[1], n[2], n[3]}
end

M.tests = {
  -- A player who answered wrong is still out after the next question (when the game would let them back in)
  {name = "mpiq_permadeath.stays_out", config = {mpiq_permadeath = true}, state = "mp3/mpiq/question", seconds = 40,
   run = function()
    first_answer_wrong()
    after_question(2)
    local p = test.vars().answerer
    t.note("lockout flags ", t.show(flags()))
    t.check(data.mpiqNoJump[p] ~= 0, "P" .. (p + 1) .. " is back in")
    t.screenshot("the next question")
  end},

  -- Without the feature, they're back in after the next question
  {name = "mpiq_permadeath.off", config = {}, state = "mp3/mpiq/question", seconds = 40, run = function()
    first_answer_wrong()
    after_question(2)
    local p = test.vars().answerer
    t.note("lockout flags ", t.show(flags()))
    t.eq(data.mpiqNoJump[p], 0, "P" .. (p + 1) .. "'s lockout flag")
  end},

  -- When the last player still in answers wrong, all four are let back in
  {name = "mpiq_permadeath.all_out", config = {mpiq_permadeath = true}, state = "mp3/mpiq/question", seconds = 30,
   run = function()
    -- (the others are out from earlier questions: flag set, count held at 1)
    first_answer_wrong(function(answerer, counts)
      for i = 0, 3 do
        if i ~= answerer then
          data.mpiqNoJump[i] = 1
          mem.set_u32(counts + 4 * i, 1)
        end
      end
    end)
    after_question(1)
    t.eq(flags(), {0, 0, 0, 0}, "the lockout flags")
  end},
}

return M
