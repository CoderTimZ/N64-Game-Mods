-- The board without its black bars (see mp_lib's mp_no_board_black_bars)
local NAME = ...
local mp = require "mp_lib"
require "marioparty2"
local shared = require "mp_lib.mp_no_board_black_bars"

local M = {}

-- The US version's code where the hook is: CameraScissorSet's "jr ra" and delay slot, and the board's rect (0x800CC980)
-- where the board sets its scissor (see mp_lib's known_code)
local WORDS = {{0x80020370, 0x03E00008}, {0x80020374, 0xE44000A4}, {0x8005E318, 0x3C05800D}, {0x8005E31C, 0x24A5C980}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(0x80020370, 0x98, 0x800CC980, 320, NAME, WORDS)
end

return M
