-- Mario Party (US). Its features' hooks run in this order where two hook the same instruction: team scores before the player panels, which come last.
--
-- It matches any ROM named MarioParty: custom boards made with PartyPlanner64 are the US ROM with a board replaced,
-- with an MD5 and usually a header CRC of their own. The features that hook the
-- game's code check that it's the US version's where they hook (mario_party's known_code), and are off with a warning
-- where it isn't; the ones that only use the game's data stay on.
local function character(n)
  return {id = "character_" .. n, name = "Player " .. n, type = "choice", default = "Any",
          options = {"Any", "Mario", "Luigi", "Peach", "Yoshi", "Wario", "DK"},
          description = "The character player " .. n .. " always plays as (Any: the one chosen in the game)."}
end

local function team(id, name, default)
  return {id = "team_" .. id, name = name, type = "number", integer = true, min = 0, max = 9, default = default,
          description = "Players whose characters have the same team number are teammates."}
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
  return {id = id .. "_space_ratio", name = name, type = "number", min = 0, max = 1, step = 0.01, default = 0,
          description = "How much of the board's spaces (all a player can land on, the board's own " .. name ..
                        " included) should be " .. name .. ": Blue Spaces become them, up to this."}
end

local miniGames = {"Memory Match", "Slot Machine", "Buried Treasure", "Treasure Divers", "Shell Game", "Hot Bob-omb",
  "Pipe Maze", "Ghost Guess", "Musical Mushroom", "Pedal Power", "Crazy Cutter", "Face Lift", "Whack-a-Plant",
  "Bash 'n' Cash", "Bowl Over", "Ground Pound", "Balloon Burst", "Coin Block Blitz", "Coin Block Bash",
  "Skateboard Scamper", "Box Mountain Mayhem", "Platform Peril", "Teetering Towers", "Mushroom Mix-Up", "Grab Bag",
  "Bobsled Run", "Bumper Balls", "Tightrope Treachery", "Knock Block Tower", "Tipsy Tourney", "Bombs Away",
  "Crane Game", "Slot Car Derby", "Mario Bandstand", "Desert Dash", "Shy Guy Says", "Limbo Dance", "Bombsketball",
  "Cast Aways", "Key-pa-Way", "Running of the Bulb", "Hot Rope Jump", "Handcar Havoc", "Deep Sea Divers",
  "Piranha's Pursuit", "Tug o' War", "Paddle Battle", "Coin Shower Flower", "Hammer Drop"}

return {
  name = "Mario Party",
  api = 1,
  games = {
    {md5 = "8BC2712139FBF0C56C8EA835802C52DC"}, -- Mario Party (U)
    {name = "MarioParty"},                      -- ROM hacks of it, as custom boards
  },
  requires = {"mario_party"},
  server = "bingo_url",
  features = {
    {id = "configured_characters", name = "Set characters",
     description = "Players with a character set here always play as that character: the game can't change it. " ..
                   "Two players can be the same character.",
     settings = {character(1), character(2), character(3), character(4)}},
    {id = "randomize_state", on = true, name = "Random game randomness",
     description = "The game's own random numbers (dice, events, computer players) come from Game Mods' random " ..
                   "numbers, which every netplay player has the same, instead of the game's predictable sequence."},
    {id = "team_scores", name = "Team scores",
     description = "Teammates share their coins and stars: whenever a player gains or loses some, their teammates " ..
                   "get the same total, on the board, in events, Chance Time, Bowser, Boo, mini-game results and the " ..
                   "bonus stars. Chance Time between teammates changes nothing; Boo can't steal from teammates (a " ..
                   "computer steals from the opponent with the most instead); each player gets their whole team's " ..
                   "bonus stars."},
    {id = "team_mini_games", name = "Team mini-games",
     description = "2 vs 2 mini-games are team against team: when a round's panels would split every team, " ..
                   "they're recolored (with everyone on one team, a 4-player mini-game)."},
    {id = "team_control", name = "Team control",
     description = "A player whose teammate is human and on a lower-numbered controller is played with that " ..
                   "controller, everywhere but the game setup and the final results. A team of two humans " ..
                   "doesn't work: the higher-numbered controller's player is taken over too."},
    {id = "block_weights", on = true, name = "Dice block weights",
     description = "How often each kind of dice block is used when a player rolls: a block's chance is its weight " ..
                   "divided by all the weights. With every weight 0, it's always the normal block.",
     settings = {blockWeight("plus", "Plus Block", 1), blockWeight("minus", "Minus Block", 1),
                 blockWeight("speed", "Speed Block", 1), blockWeight("slow", "Slow Block", 1),
                 blockWeight("warp", "Warp Block", 1), blockWeight("normal", "normal dice block", 27)}},
    {id = "prevent_repeat_mini_games", name = "No repeated mini-games",
     description = "Every mini-game of a kind (4-player, 1 vs 3, 2 vs 2, and the 1-player games of Mini-Game " ..
                   "Spaces) is played before any of them is played again, in a random order (one played recently " ..
                   "doesn't come up soon after the order starts again either). The roulette still shows several, " ..
                   "but always stops on the next one. The game's own rules for picking are skipped, among them the " ..
                   "one that avoids mini-games needing more coins than players have.",
     settings = {
       {id = "blocked_mini_games", name = "Blocked mini-games", type = "choices", options = miniGames, default = {},
        description = "Mini-games that are never played: one can still appear on the roulette, but it never stops " ..
                      "on it. If every mini-game of a kind is blocked, all of that kind are played."}}},
    {id = "random_bonus", name = "Random bonus stars",
     description = "Replaces the end-of-game bonus stars (the Game, Coin and Happening Stars) with 3 picked at " ..
                   "random from those named here, from the ones at least one player has a count above zero for (if " ..
                   "fewer than 3 do, from all of them). With fewer than 3 named, the game's own are used.",
     settings = {bonusName("mini_game", "Mini-game coins", "collected the most coins in mini-games", "Game"),
                 bonusName("coin", "Most coins", "held the most coins at one time", "Coin"),
                 bonusName("happening", "? Spaces", "landed on the most ? Spaces", "Happening"),
                 bonusName("red", "Red Spaces", "landed on the most Red Spaces", "Unlucky"),
                 bonusName("blue", "Blue Spaces", "landed on the most Blue Spaces", "Blue"),
                 bonusName("mini_game_space", "Mini-Game Spaces", "landed on the most Mini-Game Spaces", "Game Space"),
                 bonusName("chance", "! Spaces", "landed on the most ! Spaces", "Chance"),
                 bonusName("mushroom", "Mushroom Spaces", "landed on the most Mushroom Spaces", "Mushroom"),
                 bonusName("bowser", "Bowser Spaces", "landed on the most Bowser Spaces", "Bowser")}},
    {id = "custom_spaces", name = "Custom spaces",
     description = "Turns some of a board's Blue Spaces into other kinds, chosen when a game starts on a board and " ..
                   "kept for the whole game (through save states). They work like the board's own: they count for " ..
                   "that type's bonus star and color the player's panel; a changed ! Space starts Chance Time; a " ..
                   "changed ? Space has no board happening. Star Spaces are never changed.",
     settings = {spaceRatio("red", "Red Spaces"), spaceRatio("mini_game", "Mini-Game Spaces"),
                 spaceRatio("happening", "? Spaces"), spaceRatio("chance", "! Spaces"),
                 spaceRatio("mushroom", "Mushroom Spaces"), spaceRatio("bowser", "Bowser Spaces")}},
    {id = "map_scroll_speed", name = "Map scroll speed",
     description = "How fast the board map (B at the dice block or at a junction) scrolls.",
     settings = {
       {id = "map_scroll_speed_multiplier", name = "Multiplier", type = "number", min = 0.1, max = 10, step = 0.1,
        default = 1, description = "The scroll speed as a multiple of the normal one: 2 scrolls twice as fast."}}},
    {id = "rank_players_by_bingo_score", name = "Rank by bingo score",
     description = "Ranks the players in the final results by their bingo cards instead of by stars and coins: " ..
                   "most bingos, then most squares, then most stars, then most coins. A player's card is the one " ..
                   "for their character. Without the cards (when not connected to the bingo site), every player " ..
                   "has 0 bingos and 0 squares, so the ranking is by stars and coins as usual. Needs the bingo " ..
                   "address."},
    {id = "chance_time_fix", on = true, name = "Chance Time with the same characters",
     description = "Chance Time picks two different players when two players are the same character (it picks by " ..
                   "character, so it could pick the wrong one, or the same player twice)."},
    {id = "player_info", on = true, name = "Bingo player panels",
     description = "Keeps the bingo page's player panels up to date: each player's character, coins, stars, panel " ..
                   "color and whether they're a computer. Needs the bingo address."},
  },
  settings = {
    {id = "save_state_before_each_player_turn", name = "Save a state before each player's turn", type = "toggle",
     default = false, host = false,
     description = "A save state at the start of every player's turn: player 1's in slot 1, player 2's in slot 2, " ..
                   "and so on (the selected slot changes with each turn too). In netplay, only the host saves."},
    {id = "bingo_url", name = "Bingo address", type = "text", default = "",
     description = "The address of a game on Mario Party Bingo (mp.bingo) to connect to (empty: not connected). " ..
                   "While connected, the game sends each player's character, coins, stars, panel color (blue or " ..
                   "red, for the mini-game teams), whether they're a computer, and the current turn, so the bingo " ..
                   "page can show them. If it can't connect, or the connection drops, it tries again every 5 " ..
                   "seconds. It also receives the bingo cards, which some features use, and corrections from the " ..
                   "bingo game's admins, who can set a player's character, coins and stars. In netplay, the host's " ..
                   "address is used, and only the host connects, for everyone: what the site sends reaches every " ..
                   "player's game at the same point."},
    {name = "Teams", type = "group",
     description = "Which characters play together, for the team features. Players whose characters have the " ..
                   "same number are teammates. The default is Mario and Luigi against everyone else.",
     settings = {team("mario", "Mario", 2), team("luigi", "Luigi", 2), team("peach", "Peach", 1),
                 team("yoshi", "Yoshi", 1), team("wario", "Wario", 1), team("dk", "DK", 1)}},
  },
}
