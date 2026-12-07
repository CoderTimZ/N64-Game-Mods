-- Some Blue Spaces become other kinds (mario_party's mp_custom_spaces, on Mario Party 1's board): the settings' ratios
local NAME = ...
local mp = require "mario_party"
local game = require "mario_party_1"
local shared = require "mp_custom_spaces"

local M = {}
local SP = game.SPACE

-- The ratios, in increasing order of space type
M.ratios = {}
for _, r in ipairs({{SP.RED, "red"}, {SP.MINI_GAME, "mini_game"}, {SP.HAPPENING, "happening"},
                    {SP.CHANCE, "chance"}, {SP.MUSHROOM, "mushroom"}, {SP.BOWSER, "bowser"}}) do
  local ratio = config[r[2] .. "_space_ratio"] or 0
  if ratio > 0 then M.ratios[#M.ratios + 1] = {r[1], ratio} end
end

M.options = {ratios = M.ratios, is_solid = game.is_solid, BLUE = SP.BLUE, keep = {[SP.STAR] = true},
             min_type = SP.INVISIBLE, max_type = SP.BOWSER}

-- The US version's code where the hooks are (see mario_party's known_code)
local WORDS = {{0x8004BA04, 0x27BDFF68}, {0x8004BA08, 0xAFBF008C}, {0x8004CA28, 0x52200030}, {0x8004CA2C, 0x00162400}}

function M.setup()
  if #M.ratios == 0 then return end -- (no ratio above 0: nothing to change)
  mp.check_code_at_boot(NAME, WORDS)
  shared.install()
  on_exec(0x8004BA04, M.render_spaces)
  on_exec(0x8004CA28, M.converted_chance_space)
end

-- RenderSpaces: draws every space with its type's texture, each frame
function M.render_spaces()
  if mp.is_board_scene() and mem.valid(game.data.spaces) and mp.known_code(NAME, WORDS) then
    shared.assign(M.options)
  end
end

local function short(v)
  v = v & 0xFFFF
  return v >= 0x8000 and v - 0x10000 or v
end

-- Chance Time comes from an event the board gives each of its ! Spaces, not from the space type, so converted
-- ! Spaces would do nothing. RunSpaceEvents (0x8004C968, a0 = space, a1 = activation) has the space in s0 and the
-- activation in s3 here: on landing (3) on a converted ! Space, do what the boards' own ! Space event does (like
-- 0x800F79BC on Peach's Birthday Cake)
function M.converted_chance_space()
  if short(gpr.s3) ~= 3 or not mp.known_code(NAME, WORDS) then return end
  local space = short(gpr.s0)
  local d = game.data
  if space < 0 or space >= d.spaceCount or space >= #saved_of("mp_custom_spaces").spaces then return end
  if shared.get(space) ~= SP.CHANCE or game.space(space).type ~= SP.CHANCE then return end

  -- The current player is on one side, everyone else on the other
  for i = 0, 3 do game.players[i].group = (i == d.currentPlayerIndex) and 0 or 1 end
  -- func_800587BC(1, 0, 5, 1): Chance Time (scene 1), back to the board after it
  d.boardRequestOverlay = game.SCENE.CHANCE_TIME
  d.boardRequestEntrance = 0
  d.boardRequest = 8
  d.boardRequestFade = 5
  d.boardRequestSound = 1
end

return M
