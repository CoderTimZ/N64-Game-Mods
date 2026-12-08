-- team_mini_games: when the round's panel colors split every team (h.teams: Mario and Luigi the Red Team, Peach and
-- Daisy the Blue Team), they're recolored team against team (the Blue Team's blue, the Red Team's red), and the round's
-- mini-game is 2 vs 2 with the teams together
local t = require "rmg.test"
local h = require "mp3_test"

local M = {}

local game, panels = h.game, h.game.panels
local mp = h.mp
local BLUE, RED = mp.PANEL_COLOR.BLUE, mp.PANEL_COLOR.RED
-- Colors that split both teams (each team's first player blue, the second red)
local function split_colors()
  local colors, seen = {}, {}
  for i = 0, 3 do
    local team = mp.team(i)
    colors[i + 1] = seen[team] and RED or BLUE
    seen[team] = true
  end
  return colors
end

local function colors_now()
  local colors = {}
  for i = 0, 3 do colors[i + 1] = panels[i].color end
  return colors
end

-- At the round's end, the panels split both teams; the colors and mini-game once the roulette landed
local function round_with_split_teams()
  local split = split_colors()
  h.set_colors(split)
  h.watch_landing()
  local landed = h.wait_landing()
  return split, colors_now(), landed.game
end

M.tests = {
  {name = "team_mini_games.recolors", config = h.teams{team_mini_games = true}, state = "mp3/chilly/round_end",
   run = function()
    local split, colors, g = round_with_split_teams()
    local expected = {}
    for i = 0, 3 do expected[i + 1] = mp.team(i) == mp.BLUE_TEAM and BLUE or RED end
    t.note("split ", t.show(split), ", now ", t.show(colors), "; ", game.MINI_GAME_KEYS[g])
    t.eq(colors, expected, "the panel colors")
    t.eq(game.mini_game_type(g), game.MINI_GAME_TYPE.TWO_V_TWO, "the mini-game's type")
    t.screenshot("roulette")
  end},

  -- (the control: without the feature, the teams stay split)
  {name = "team_mini_games.off", config = h.teams(), state = "mp3/chilly/round_end", run = function()
    local split, colors, g = round_with_split_teams()
    t.eq(colors, split, "the panel colors")
    t.eq(game.mini_game_type(g), game.MINI_GAME_TYPE.TWO_V_TWO, "the mini-game's type")
  end},
}

return M
