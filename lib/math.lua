-- rmg.math: small math helpers (require "rmg.math")
local M = {}

-- Rounds half away from zero, to an integer
function M.round(x)
  if x >= 0 then return math.floor(x + 0.5) else return -math.floor(-x + 0.5) end
end

-- x kept between lo and hi
function M.clamp(x, lo, hi)
  return x < lo and lo or x > hi and hi or x
end

return M
