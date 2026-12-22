-- Mario Party (US). Its features' hooks run in this order where two hook the same instruction: team scores before the player panels, which come last.
--
-- It matches any ROM named MarioParty: custom boards made with PartyPlanner64 are the US ROM with a board replaced,
-- with an MD5 and usually a header CRC of their own. The features that hook the
-- game's code check that it's the US version's where they hook (mp_lib's known_code), and are off with a warning
-- where it isn't; the ones that only use the game's data stay on.

-- Each character's team, for the Teams group
local function team(id, name)
  return {id = "team_" .. id, name = name, type = "choice", options = {"No Team", "Blue Team", "Red Team"},
          default = "No Team",
          description = "The team " .. name .. " is on (Red Team: red panels in team minigames, " ..
                        "Blue Team: blue)."}
end
local teamSettings = {team("mario", "Mario"), team("luigi", "Luigi"), team("peach", "Peach"), team("yoshi", "Yoshi"),
                     team("wario", "Wario"), team("dk", "DK")}

local function character(n)
  return {id = "character_" .. n, name = "Player " .. n, type = "choice", default = "Any",
          options = {"Any", "Mario", "Luigi", "Peach", "Yoshi", "Wario", "DK"},
          description = "The character player " .. n .. " always plays as (Any: the one chosen in the game)."}
end

local function blockWeight(id, name, default)
  return {id = "block_weight_" .. id, name = name, type = "number", min = 0, max = 1000, step = 1, default = default,
          description = "How often a roll uses the " .. name .. ": its weight, out of all the blocks' weights " ..
                        "(0: never)."}
end

local function bonusName(id, label, who, default)
  return {id = "bonus_" .. id, name = label, type = "text", default = default,
          description = "The name of the bonus star for the player who " .. who .. ", shown as \"the <name> " ..
                        "Star\" (keep it short: letters, digits and spaces). Empty: never picked."}
end

local function spaceRatio(id, name)
  return {id = id .. "_space_ratio", name = name, type = "number", min = 0, max = 100, percent = true,
          step = 1, default = 0,
          description = "How much of the board's spaces (all a player can land on, the board's own " .. name ..
                        " included) should be " .. name .. ": Blue Spaces become them, up to this."}
end

-- The minigames the roulettes and the Minigame Spaces pick from, by kind, each kind's alphabetically
local minigames = {
  {name = "4-Player", options = {"Balloon Burst", "Bombs Away", "Box Mountain Mayhem", "Bumper Balls",
    "Buried Treasure", "Cast Aways", "Coin Block Blitz", "Crazy Cutter", "Face Lift", "Grab Bag", "Hammer Drop",
    "Hot Bob-omb", "Hot Rope Jump", "Key-pa-Way", "Mario Bandstand", "Mushroom Mix-Up", "Musical Mushroom",
    "Platform Peril", "Running of the Bulb", "Shy Guy Says", "Skateboard Scamper", "Slot Car Derby", "Tipsy Tourney",
    "Treasure Divers"}},
  {name = "1 vs 3", options = {"Bash 'n' Cash", "Bowl Over", "Coin Block Bash", "Coin Shower Flower", "Crane Game",
    "Paddle Battle", "Pipe Maze", "Piranha's Pursuit", "Tightrope Treachery", "Tug o' War"}},
  {name = "2 vs 2", options = {"Bobsled Run", "Bombsketball", "Deep Sea Divers", "Desert Dash", "Handcar Havoc"}},
  {name = "1-Player", options = {"Ghost Guess", "Ground Pound", "Knock Block Tower", "Limbo Dance", "Memory Match",
    "Pedal Power", "Shell Game", "Slot Machine", "Teetering Towers", "Whack-a-Plant"}},
}

return {
  name = "Mario Party",
  api = 9,
  version = 1, -- (what other packages can rely on: see init.lua's header)
  games = {
    {md5 = "8BC2712139FBF0C56C8EA835802C52DC"}, -- Mario Party (U)
    {name = "MarioParty"},                      -- ROM hacks of it, as custom boards
  },
  requires = {"mp_lib"},
  server = "bingo_url",
  features = {
    {id = "configured_characters", name = "Set Characters",
     description = "Players with a character set here always play as that character: the game can't change it. " ..
                   "Player 1 to 4 are the board's player panels, in turn order. The other players always play " ..
                   "other characters. Two settings can name the same character.",
     settings = {character(1), character(2), character(3), character(4)}},
    {id = "team_scores", name = "Team Scores",
     description = "Teammates share their coins and stars: whenever a player gains or loses some, their teammates " ..
                   "get the same total, on the board, in events, Chance Time, Bowser, Boo, minigame results and the " ..
                   "bonus stars. Chance Time between teammates changes nothing; Boo can't steal from teammates (a " ..
                   "computer steals from the opponent with the most instead); each player gets their whole team's " ..
                   "bonus stars."},
    {id = "team_minigames", name = "Team Minigames",
     description = "2 vs 2 minigames are team against team: when a round's panels would split every team, " ..
                   "they're recolored (with everyone on one team, a 4-player minigame)."},
    {id = "team_control", name = "Team Control",
     description = "A player whose teammate is human and on a lower-numbered controller is played with that " ..
                   "controller, everywhere but the game setup and the final results. A team of two humans " ..
                   "doesn't work: the higher-numbered controller's player is taken over too."},
    {id = "block_weights", on = true, name = "Dice Block Weights",
     description = "How often each kind of dice block is used when a player rolls: a block's chance is its weight " ..
                   "divided by all the weights. With every weight 0, it's always the normal block.",
     settings = {blockWeight("plus", "Plus Block", 1), blockWeight("minus", "Minus Block", 1),
                 blockWeight("speed", "Speed Block", 1), blockWeight("slow", "Slow Block", 1),
                 blockWeight("warp", "Warp Block", 1), blockWeight("normal", "Normal Dice Block", 27)}},
    {id = "prevent_repeat_minigames", name = "No Repeated Minigames",
     description = "Every minigame of a kind (4-player, 1 vs 3, 2 vs 2, and the 1-player games of Minigame " ..
                   "Spaces) is played before any of them is played again, in a random order (one played recently " ..
                   "doesn't come up soon after the order starts again either). The roulette still shows several, " ..
                   "but always stops on the next one. The game's own rules for picking are skipped, among them the " ..
                   "one that avoids minigames needing more coins than players have.",
     settings = {
       {id = "blocked_minigames", name = "Blocked Minigames", type = "choices", options = minigames, default = {},
        description = "Minigames that are never played: one can still appear on the roulette, but it never stops " ..
                      "on it. If every minigame of a kind is blocked, all of that kind are played."}}},
    {id = "random_bonus", name = "Random Bonus Stars",
     description = "Replaces the end-of-game bonus stars (the Game, Coin and Happening Stars) with 3 picked at " ..
                   "random from those named here, from the ones at least one player has a count above zero for (if " ..
                   "fewer than 3 do, from all of them). With fewer than 3 named, the game's own are used.",
     settings = {bonusName("minigame", "Minigame Coins", "collected the most coins in minigames", "Game"),
                 bonusName("coin", "Most Coins", "held the most coins at one time", "Coin"),
                 bonusName("happening", "? Spaces", "landed on the most ? Spaces", "Happening"),
                 bonusName("red", "Red Spaces", "landed on the most Red Spaces", "Unlucky"),
                 bonusName("blue", "Blue Spaces", "landed on the most Blue Spaces", "Blue"),
                 bonusName("minigame_space", "Minigame Spaces", "landed on the most Minigame Spaces", "Game Space"),
                 bonusName("chance", "! Spaces", "landed on the most ! Spaces", "Chance"),
                 bonusName("mushroom", "Mushroom Spaces", "landed on the most Mushroom Spaces", "Mushroom"),
                 bonusName("bowser", "Bowser Spaces", "landed on the most Bowser Spaces", "Bowser")}},
    {id = "extra_spaces", name = "Extra Spaces",
     description = "Turns some of a board's Blue Spaces into other kinds, chosen when a game starts on a board and " ..
                   "kept for the whole game (through save states). They work like the board's own: they count for " ..
                   "that type's bonus star and color the player's panel; a changed ! Space starts Chance Time; a " ..
                   "changed ? Space has no board happening. Star Spaces are never changed.",
     settings = {spaceRatio("red", "Red Spaces"), spaceRatio("minigame", "Minigame Spaces"),
                 spaceRatio("happening", "? Spaces"), spaceRatio("chance", "! Spaces"),
                 spaceRatio("mushroom", "Mushroom Spaces"), spaceRatio("bowser", "Bowser Spaces")}},
    {id = "map_scroll_speed", name = "Map Scroll Speed",
     description = "How fast the board map (B at the dice block or at a junction) scrolls.",
     settings = {
       {id = "map_scroll_speed_multiplier", name = "Multiplier", type = "number", min = 0.1, max = 10, step = 0.1,
        default = 1, description = "The scroll speed as a multiple of the normal one: 2 scrolls twice as fast."}}},
    {id = "no_board_black_bars", name = "No Black Bars on the Board",
     description = "The board fills the screen: the game crops its view of the board with a black border (16 " ..
                   "pixels at the sides, 12 at the top and bottom), which this removes. The wipes that close and " ..
                   "open the board's view work as before."},
    {id = "rank_players_by_bingo_score", name = "Rank by Bingo Score",
     description = "Ranks the players on the board and at the end of the game by their bingo cards instead of " ..
                   "by stars and coins: " ..
                   "most bingos, then most squares, then most stars, then most coins. A player's card is the one " ..
                   "for their character. Without the cards (when not connected to the bingo site), every player " ..
                   "has 0 bingos and 0 squares, so the ranking is by stars and coins as usual. Needs Connect to " ..
                   "Bingo."},
    {id = "chance_time_fix", on = true, name = "Chance Time with the Same Characters",
     description = "Chance Time picks two different players when two players are the same character (it picks by " ..
                   "character, so it could pick the wrong one, or the same player twice)."},
    {id = "connect_to_bingo", name = "Connect to Bingo",
     children = {"player_info", "rank_players_by_bingo_score"},
     description = "Connects to a game on Mario Party Bingo (mp.bingo). While connected, the game sends each " ..
                   "player's character, coins, stars, panel color (blue or red, for the minigame teams), " ..
                   "whether they're a computer, and the current turn, so the bingo page can show them. If it " ..
                   "can't connect, or the connection drops, it tries again every 5 seconds. It also receives " ..
                   "the bingo cards, which some features use, and corrections from the bingo game's admins, " ..
                   "who can set a player's character, coins and stars. In netplay, the host's address is used, " ..
                   "and only the host connects, for everyone: what the site sends reaches every player's game " ..
                   "at the same point.",
     settings = {
       {id = "bingo_url", name = "Address", type = "text", default = "",
        description = "The bingo game's address, as the site shows it."}}},
    {id = "player_info", on = true, name = "Players on the Bingo Page",
     description = "Shows the players on the bingo site's page, next to the cards, and keeps them up to date: each " ..
                   "player's character, coins, stars, panel color and whether they're a computer. Changes " ..
                   "nothing in the game. Needs Connect to Bingo."},
  },
  settings = {
    {id = "save_state_before_each_player_turn", name = "Save State Every Turn", type = "toggle", default = false,
     description = "A save state at the start of every player's turn: player 1's in slot 1, player 2's in slot 2, " ..
                   "and so on (the selected slot changes with each turn too). In netplay, only the host saves."},
    {id = "teams", name = "Teams", type = "group",
     description = "Which characters play together, for the team features. Characters on the same team are " ..
                   "teammates; one on No Team plays alone.",
     settings = teamSettings},
  },
  sections = {
    {name = "Players",
     items = {"configured_characters", "team_scores", "team_minigames", "team_control", "teams"}},
    {name = "Rules",
     items = {"block_weights", "extra_spaces", "prevent_repeat_minigames", "random_bonus",
              "chance_time_fix"}},
    {name = "Quality of Life", items = {"map_scroll_speed", "no_board_black_bars",
                                         "save_state_before_each_player_turn"}},
    {name = "Bingo", items = {"connect_to_bingo"}},
  },
}
