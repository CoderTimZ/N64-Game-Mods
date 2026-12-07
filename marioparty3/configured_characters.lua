-- Set characters: a player with a character set in the settings is always that character (see marioparty's
-- mp_configured_characters)
require "marioparty3"
local shared = require "mp_configured_characters"

local M = {}

function M.setup() shared.install() end

return M
