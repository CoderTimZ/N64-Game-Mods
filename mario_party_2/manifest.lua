-- Mario Party 2 (US). Its features' hooks run in this order where two hook the same instruction: random bonus stars before the Lucky Spaces' results column (both replace
-- messages as they're loaded), team scores before the player panels, which come last.
-- Custom boards made with PartyPlanner64 are US ROMs with boards' overlays replaced (each with its own MD5), so any ROM
-- named MarioParty2 is matched: the features that hook or patch the game's code check its words where they do (off,
-- with a warning, where it isn't the US version's: see mario_party's known_code); those that only use the game's data
-- stay on.
local function character(n)
  return {id = "character_" .. n, name = "Player " .. n, type = "choice", default = "Any",
          options = {"Any", "Mario", "Luigi", "Peach", "Yoshi", "Wario", "DK"},
          description = "The character player " .. n .. " always plays as (Any: the one chosen in the game)."}
end

local function team(id, name, default)
  return {id = "team_" .. id, name = name, type = "number", integer = true, min = 0, max = 9, default = default,
          description = "Players whose characters have the same team number are teammates."}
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

-- The mini-games the roulettes pick (4-player, 1 vs 3, 2 vs 2, Battle), and the duel and Item Space ones
local rouletteMiniGames = {"Lava Tile Isle", "Hot Rope Jump", "Shell Shocked", "Toad in the Box", "Mecha-Marathon",
  "Roll Call", "Abandon Ship", "Platform Peril", "Totem Pole Pound", "Bumper Balls", "Bombs Away", "Tipsy Tourney",
  "Honeycomb Havoc", "Hexagon Heat", "Skateboard Scamper", "Slot Car Derby", "Shy Guy Says", "Sneak 'n' Snore",
  "Dizzy Dancing", "Tile Driver", "Deep Sea Salvage",
  "Bowl Over", "Rainbow Run", "Crane Game", "Move to the Music", "Bob-omb Barrage", "Look Away",
  "Shock, Drop or Roll", "Lights Out", "Filet Relay", "Archer-ival", "Quicksand Cache",
  "Toad Bandstand", "Bobsled Run", "Handcar Havoc", "Balloon Burst", "Sky Pilots", "Speed Hockey", "Cake Factory",
  "Dungeon Dash", "Magnet Carta", "Looney Lumberjacks", "Torpedo Targets", "Destruction Duet",
  "Grab Bag", "Bumper Balloon Cars", "Rakin' 'em In", "Day at the Races", "Hot Bob-omb", "Face Lift", "Crazy Cutters",
  "Bowser's Big Blast"}
local itemAndDuelMiniGames = {"Quick Draw Corks", "Saber Slashes", "Mushroom Brew", "Time Bomb", "Psychic Safari",
  "Rock, Paper, Mario", "Bowser Slots", "Roll Out the Barrels", "Coffin Congestion", "Hammer Slammer",
  "Give Me a Brake!", "Mallet-Go-Round"}

return {
  name = "Mario Party 2",
  api = 1,
  games = {
    {md5 = "04840612A35ECE222AFDB2DFBF926409"}, -- Mario Party 2 (U)
    {name = "MarioParty2"},                     -- (custom boards and other hacks: see above)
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
                   "get the same total, on the board, in Chance Time, Bowser, duels, mini-game and Battle results, " ..
                   "and the bonus stars. Each team also shares the Coin Star record (most coins held at once). " ..
                   "Duels can't be against a teammate, and Boo can't steal from the player's teammates. Battle " ..
                   "Spaces have no team handling: a team pays into the pot once for each of its players."},
    {id = "team_mini_games", name = "Team mini-games",
     description = "2 vs 2 mini-games are team against team: when a round's panels would split every team, " ..
                   "they're recolored (with everyone on one team, a 4-player mini-game)."},
    {id = "last_place_double_roll", name = "Last place rolls twice",
     description = "From turn 2, a player in last place (fewest stars, then fewest coins; players tied for last all " ..
                   "get it) hits two dice blocks instead of one. It doesn't reduce a Golden Mushroom's three. " ..
                   "Computer players get it too."},
    {id = "team_control", name = "Team control",
     description = "A player whose teammate is human and on a lower-numbered controller is played with that " ..
                   "controller, everywhere but the game setup and the final results. A team of two humans " ..
                   "doesn't work: the higher-numbered controller's player is taken over too."},
    {id = "prevent_repeat_mini_games", name = "No repeated mini-games",
     description = "Every mini-game of a kind the roulette picks (4-player, 1 vs 3, 2 vs 2, Battle) is played " ..
                   "before any of them is played again, in a random order (one played recently doesn't come up " ..
                   "soon after the order starts again either). The roulette still shows several, but always stops " ..
                   "on the next one.",
     settings = {
       {id = "blocked_mini_games", name = "Blocked mini-games", type = "choices", options = rouletteMiniGames,
        default = {},
        description = "Mini-games that are never played: one can still appear on the roulette, but it never stops " ..
                      "on it. If every mini-game of a kind is blocked, all of that kind are played."}}},
    {id = "always_duel", name = "Duels on any turn",
     description = "Duels can happen on any turn, not only in the last 5. A duel still needs the usual things: " ..
                   "landing on a space with another player, and coins to wager."},
    {id = "carry_three_items", name = "Carry three items",
     description = "Human players carry up to three items instead of one (computers still one). Items from shops, " ..
                   "Item Spaces and anywhere else are added until they have three. The item menu shows one item " ..
                   "at a time: each time it's opened, it shows the next one. A Plunder Chest takes a random one of " ..
                   "the other player's items; Skeleton Keys work wherever they are among the items; Bowser Bombs " ..
                   "count as held if they're among a player's items, and are all removed as usual."},
    {id = "cheaper_and_better_items", name = "Cheaper and better items",
     description = "Every item in the Item Shops costs 5 coins less, and players with 5 coins can shop (instead of " ..
                   "10). The Item Shops and Item Spaces offer the items they normally only have near the end of " ..
                   "the game, from turn 1."},
    {id = "random_item_and_duel_mini_games", name = "Random item and duel mini-games",
     description = "Item Space mini-games and duel mini-games are a random board's, instead of each board's own: " ..
                   "every board's is played before any is played again.",
     settings = {
       {id = "blocked_item_and_duel_mini_games", name = "Blocked mini-games", type = "choices",
        options = itemAndDuelMiniGames, default = {},
        description = "Duel and Item Space mini-games that are never played (if all of a kind are blocked, all of " ..
                      "that kind are played)."}}},
    {id = "random_bonus", name = "Random bonus stars",
     description = "Replaces the end-of-game bonus stars (the Mini-Game, Coin and Happening Stars) with 3 picked " ..
                   "at random from those named here, from the ones at least one player has a count above zero for " ..
                   "(if fewer than 3 do, from all of them). The announcements name each star and what it was for. " ..
                   "With fewer than 3 named, the game's own are used. It only matters in games played with bonus " ..
                   "stars on.",
     settings = {bonusName("mini_game", "Mini-game coins", "collected the most coins in mini-games", "Mini-Game"),
                 bonusName("coin", "Most coins", "held the most coins at one time", "Coin"),
                 bonusName("happening", "? Spaces", "landed on the most ? Spaces", "Happening"),
                 bonusName("red", "Red Spaces", "landed on the most Red Spaces", "Unlucky"),
                 bonusName("blue", "Blue Spaces", "landed on the most Blue Spaces", "Blue"),
                 bonusName("chance", "! Spaces", "landed on the most ! Spaces", "Chance"),
                 bonusName("bowser", "Bowser Spaces", "landed on the most Bowser Spaces", "Bowser"),
                 bonusName("battle", "Battle Spaces", "landed on the most Battle Spaces", "Battle"),
                 bonusName("item", "Item Spaces", "landed on the most Item Spaces", "Item"),
                 bonusName("bank", "Bank Spaces", "landed on the most Bank Spaces", "Banking"),
                 bonusName("lucky", "Lucky Spaces", "landed on the most Lucky Spaces (with Lucky Spaces on)",
                           "Lucky")}},
    {id = "custom_spaces", name = "Custom spaces",
     description = "Turns some of a board's Blue Spaces into other kinds, chosen when a game starts on a board and " ..
                   "kept for the whole game (through save states). They count as that type (a changed ? Space " ..
                   "probably has no happening, since each board's happenings belong to particular spaces). Star " ..
                   "Spaces are never changed.",
     settings = {spaceRatio("red", "Red Spaces"), spaceRatio("happening", "? Spaces"),
                 spaceRatio("chance", "! Spaces"), spaceRatio("item", "Item Spaces"),
                 spaceRatio("bank", "Bank Spaces"), spaceRatio("battle", "Battle Spaces"),
                 spaceRatio("bowser", "Bowser Spaces")}},
    {id = "lucky_spaces", name = "Lucky Spaces",
     description = "Turns some of a board's Blue Spaces into Lucky Spaces, with a picture of their own (on the " ..
                   "board and the map). Landing on one gives a free item (if the player has room for one; which " ..
                   "items are likely changes in each third of the game) or coins: 7, 10, 12, 15 or 20, or 12, 15 " ..
                   "or 20 in the last 5 turns. It doesn't count as a Blue Space for the Blue bonus star, and counts " ..
                   "for the Lucky one instead. The detailed results (Start, at the final results) get a Lucky " ..
                   "Spaces column. They're chosen with the custom spaces, from the Blue Spaces those leave, and stay " ..
                   "for the whole game. The hidden blocks are kept off them.",
     settings = {
       {id = "lucky_space_ratio", name = "Lucky Spaces", type = "number", min = 0, max = 1, step = 0.01,
        default = 0.25, description = "How many of the board's Blue Spaces become Lucky Spaces: 0.25 is a quarter."},
       {id = "lucky_space_item_chance", name = "Item chance", type = "number", min = 0, max = 1, step = 0.01,
        default = 0.5,
        description = "The chance that a Lucky Space gives an item instead of coins: 0 always gives coins, 1 " ..
                      "always an item (when the player has room for one)."}}},
    {id = "reveal_hidden_blocks", name = "Reveal hidden blocks",
     description = "Near the end of the game, the spaces with the hidden Coin and Star blocks are shown in gold. " ..
                   "The blocks still work as usual. It only matters when the game's own Hidden Blocks setting is " ..
                   "on. It also keeps the hidden blocks off Lucky Spaces.",
     settings = {
       {id = "reveal_hidden_blocks_on_remaining_turns", name = "Remaining turns", type = "number", integer = true,
        min = 0, max = 50, default = 1,
        description = "When this many turns or fewer remain, counting the current one, the blocks are shown: 1 on " ..
                      "the final turn only, 5 in the last 5 turns (0: never)."}}},
    {id = "map_scroll_speed", name = "Map scroll speed",
     description = "How fast the board map scrolls.",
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
     description = "Keeps the bingo page's player panels up to date: each player's character, coins, stars, items, " ..
                   "panel color and whether they're a computer. Needs the bingo address."},
  },
  settings = {
    {id = "save_state_before_each_player_turn", name = "Save a state before each player's turn", type = "toggle",
     default = false, host = false,
     description = "A save state at the start of every player's turn: player 1's in slot 1, player 2's in slot 2, " ..
                   "and so on (the selected slot changes with each turn too). In netplay, only the host saves."},
    {id = "bingo_url", name = "Bingo address", type = "text", default = "",
     description = "The address of a game on Mario Party Bingo (mp.bingo) to connect to (empty: not connected). " ..
                   "While connected, the game sends each player's character, coins, stars, items, panel color (blue " ..
                   "or red, for the mini-game teams), whether they're a computer, and the current turn, so the " ..
                   "bingo page can show them. If it can't connect, or the connection drops, it tries again every 5 " ..
                   "seconds. It also receives the bingo cards, which some features use, and corrections from the " ..
                   "bingo game's admins, who can set a player's character, coins, stars and items. In netplay, the " ..
                   "host's address is used, and only the host connects, for everyone: what the site sends reaches " ..
                   "every player's game at the same point."},
    {name = "Teams", type = "group",
     description = "Which characters play together, for the team features. Players whose characters have the " ..
                   "same number are teammates. The default is Mario and Luigi against everyone else.",
     settings = {team("mario", "Mario", 2), team("luigi", "Luigi", 2), team("peach", "Peach", 1),
                 team("yoshi", "Yoshi", 1), team("wario", "Wario", 1), team("dk", "DK", 1)}},
  },
}
