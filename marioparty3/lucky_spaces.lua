-- Lucky Spaces: landing on one gives more coins than a Blue Space, or works as an Item
-- Space (lucky_space_item_chance), and counts for the Lucky Star instead of the Blue Star. mp3_custom_spaces makes
-- them, draws them and gives what they give; the detailed results' Lucky Spaces column is lucky_results_column's.
local spaces = require "mp3_custom_spaces"
local column = require "lucky_results_column"

local M = {}

function M.setup()
  if spaces.lucky_ratio > 0 then column.install() end
end

return M
