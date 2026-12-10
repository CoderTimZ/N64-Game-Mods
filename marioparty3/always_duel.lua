-- A duel can happen on any turn (see mp_lib's mp_always_duel)
local NAME = ...
local game = require "marioparty3"
local shared = require "mp_lib.mp_always_duel"

local M = {}

function M.setup() shared.install(0x800FA854, NAME, game.code(0x800FA854)) end

return M
