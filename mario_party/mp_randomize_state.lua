-- The game's own random numbers come from the scripts': each time the game stores its
-- random number generator's state, it's a new random number instead (which every netplay machine has the same).
--
--   install(address)  the game's random state (a u32), from the game's feature's setup
local mp = require "mario_party"

local M = {}

function M.install(address)
  on_write(address, "u32", M.randomize)
end

function M.randomize(value)
  if mp.is_known_version() then return random.int(0, 0xFFFFFFFF) end
end

return M
