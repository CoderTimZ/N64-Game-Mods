-- The board without its black bars (see mp_lib's mp_no_board_black_bars)
local NAME = ...
local mp = require "mp_lib"
require "marioparty1"
local shared = require "mp_lib.mp_no_board_black_bars"

local M = {}

-- The US version's code where the hook is: CameraScissorSet's "jr ra" and delay slot, and the board's rect (0x800C54C0)
-- where the board sets its scissor (see mp_lib's known_code)
local WORDS = {{0x8001D518, 0x03E00008}, {0x8001D51C, 0xE44000E4}, {0x80053088, 0x3C05800C}, {0x8005308C, 0x24A554C0}}

function M.setup()
  mp.check_code_at_boot(NAME, WORDS)
  shared.install(0x8001D518, 0xD8, 0x800C54C0, 320, NAME, WORDS)
end

return M
