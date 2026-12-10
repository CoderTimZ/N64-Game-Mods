-- Set Characters: a player with a character set in the settings is always that character (see mp_lib's
-- mp_configured_characters)
require "marioparty2"
local shared = require "mp_lib.mp_configured_characters"

local M = {}

function M.setup() shared.install() end

return M
