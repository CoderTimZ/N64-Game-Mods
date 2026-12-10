-- The board without its black bars (see mp_lib's mp_no_board_black_bars). The board's rect is in the boards' shared
-- code (0x80101770); widescreen moves its right edge to 408, the screen's width less 16.
local NAME = ...
local mp = require "mp_lib"
local game = require "marioparty3"
local shared = require "mp_lib.mp_no_board_black_bars"

local M = {}

-- CameraScissorSet's "jr ra" and delay slot (see mp_lib's known_code)
local WORDS = {{0x80012500, 0x03E00008}, {0x80012504, 0xE440009C}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  local width = config.widescreen and game.SCREEN_WIDTH or game.OLD_SCREEN_WIDTH
  shared.install(0x80012500, 0x90, 0x80101770, width, NAME, WORDS)
end

return M
