-- Mario Party 3 (US). Its features' hooks run in this order where two hook the same instruction: the item shops' after the final turn's, the player panels last.
-- Custom boards made with PartyPlanner64 are US ROMs with the board's overlay and files replaced (each with its own
-- MD5), so any ROM named MarioParty3 is matched: the features check that the main code is the US version's (off, with a
-- warning, on other versions: widescreen by its CRC-32, the others by the words they rely on), and the maps check the
-- board code's words.

-- Each character's team, for the Teams group
local function team(id, name)
  return {id = "team_" .. id, name = name, type = "choice", options = {"No Team", "Blue Team", "Red Team"},
          default = "No Team",
          description = "The team " .. name .. " is on (Red Team: red panels in team minigames, " ..
                        "Blue Team: blue)."}
end
local teamSettings = {team("mario", "Mario"), team("luigi", "Luigi"), team("peach", "Peach"), team("yoshi", "Yoshi"),
                     team("wario", "Wario"), team("dk", "DK"), team("waluigi", "Waluigi"), team("daisy", "Daisy")}

local function character(n)
  return {id = "character_" .. n, name = "Player " .. n, type = "choice", default = "Any",
          options = {"Any", "Mario", "Luigi", "Peach", "Yoshi", "Wario", "DK", "Waluigi", "Daisy"},
          description = "The character player " .. n .. " always plays as (Any: the one chosen in the game)."}
end

local function bonusName(id, label, who, default)
  return {id = "bonus_" .. id, name = label, type = "text", default = default,
          description = "The name of the bonus star for the player who " .. who .. ", shown as \"the <name> " ..
                        "Star\" (keep it short: the message windows are small). Empty: never picked."}
end

local function spaceRatio(id, name)
  return {id = id .. "_space_ratio", name = name, type = "number", min = 0, max = 100, percent = true,
          step = 1, default = 0,
          description = "How much of the board's spaces (all a player can land on, the board's own " .. name ..
                        " included) should be " .. name .. ": Blue Spaces become them, up to this."}
end

local PRIZES = {{"coins_all", "All Coins"}, {"coins_30", "30 Coins"}, {"coins_20", "20 Coins"},
                {"coins_10", "10 Coins"}, {"coins_1", "1 Coin"}, {"stars_all", "All Stars"}, {"stars_3", "3 Stars"},
                {"stars_2", "2 Stars"}, {"stars_1", "1 Star"}}
local prizeNames = {}
for k = 1, #PRIZES do prizeNames[k] = PRIZES[k][2] end

local function prize(p)
  return {id = "chance_prize_" .. p[1], name = p[2], type = "choice", options = prizeNames, default = p[2],
          description = "What Chance Time's \"" .. p[2] .. "\" outcome becomes."}
end
local prizeSettings = {}
for k = 1, #PRIZES do prizeSettings[k] = prize(PRIZES[k]) end

local function battleShare(id, place, default)
  return {id = "battle_coins_" .. id, name = place, type = "number", min = 0, max = 100, percent = true, step = 1,
          default = default, description = "The share of the pot for " .. place .. " place."}
end

-- The minigames the roulettes pick from, by kind, each kind's alphabetically
local minigames = {
  {name = "4-Player", options = {"Aces High", "Awful Tower", "Bounce 'n' Trounce", "Cheep Cheep Chase",
    "Chip Shot Challenge", "Curtain Call", "Frigid Bridges", "Ice Rink Risk", "M.P.I.Q.", "Mario's Puzzle Party",
    "Messy Memory", "Parasol Plummet", "Picture Imperfect", "Pipe Cleaners", "Rockin' Raceway", "Snowball Summit",
    "The Beat Goes On", "Toadstool Titan", "Treadmill Grill", "Water Whirled"}},
  {name = "1 vs 3", options = {"Boulder Ball", "Coconut Conk", "Crazy Cogs", "Hand, Line and Sinker", "Hide and Sneak",
    "Ridiculous Relay", "River Raiders", "Spotlight Swim", "Thwomp Pull", "Tidal Toss"}},
  {name = "2 vs 2", options = {"Baby Bowser Broadside", "Cosmic Coaster", "Eatsa Pizza", "Etch 'n' Catch",
    "Hyper Hydrants", "Log Jam", "Picking Panic", "Puddle Paddle", "Pump, Pump and Away", "Slot Synch"}},
  {name = "Battle", options = {"All Fired Up", "Eye Sore", "Locked Out", "Merry-Go-Chomp", "Slap Down", "Stacked Deck",
    "Storm Chasers", "Three Door Monty"}},
  {name = "Duel", options = {"Baby Bowser Bonkers", "Bowser Toss", "Crowd Cover", "End of the Line", "Fowl Play",
    "Motor Rooter", "Popgun Pick-Off", "Silly Screws", "Tick Tock Hop", "Vine With Me"}},
}

-- The Mario Party Superstars minigames (superstars_minigames), by kind, each kind's alphabetically
local superstarsMinigames = {
  {name = "4-Player", options = {"Bill Blasters", "Bombs Away", "Booksquirm", "Bounce 'n' Trounce",
    "Bowser's Big Blast", "Bumper Balloon Cars", "Bumper Balls", "Cast Aways", "Catch You Letter", "Cheep Cheep Chase",
    "Chip-Shot Challenge", "Coney Island", "Crazy Cutters", "Dark 'n' Crispy", "Dinger Derby", "Dizzy Dancing",
    "Face-Lift", "Flash Forward", "Goomba Spotting", "Hammer Drop", "Honeycomb Havoc", "Hot Rope Jump", "Ice-Rink Risk",
    "Later Skater", "Leaf Leap", "Manor of Escape", "Mecha Marathon", "Messy Memory", "Monty's Revenge", "Mush Pit",
    "Mushroom Mix-Up", "Night-Light Fright", "Parasol Plummet", "Paths of Peril", "Pit Boss", "Pokey Pummel",
    "Pushy Penguins", "Rapid River Race", "Rockin' Raceway", "Roll Call", "Shy Guy Says", "Slot-Car Derby",
    "Sneak 'n' Snore", "Snow Whirled", "Snowball Summit", "Storm Chasers", "The Final Countdown", "Tipsy Tourney",
    "Trace Race", "Trap Ease Artist", "Tread Carefully", "What Goes Up...", "X-Ray Payday"}},
  {name = "1 vs 3", options = {"Archer-ival", "Boulder Ball", "Coconut Conk", "GOOOOOOOAL!!", "Hide-and-Sneak",
    "Look Away", "Money Belts", "Piranha's Pursuit", "Pogo-a-Go-Go", "Quicksand Cache", "River Raiders",
    "Skewer Scurry", "Spotlight Swim", "Squared Away", "Tackle Takedown", "Tidal Toss", "Tube It or Lose It",
    "Tug o' War"}},
  {name = "2 vs 2", options = {"Balloon Burst", "Bobsled Run", "Burnstile", "Cake Factory", "Cashapult", "Dungeon Dash",
    "Dungeon Duos", "Eatsa Pizza", "Etch 'n' Catch", "Handcar Havoc", "Paint Misbehavin'", "Picking Panic",
    "Puddle Paddle", "Revers-a-Bomb", "Rocky Road", "Sky Pilots", "Speed Hockey", "Winner or Dinner"}},
  {name = "Duel", options = {"Mass Meteor", "Motor Rooter", "Spin Doctor", "Ticktock Hop", "Vine with Me"}},
}

-- Use the same fields for global settings and optional character overrides.
local services = {"ChatGPT", "OpenAI", "Anthropic"}
local function aiSettings(id, override)
  local provider = id .. "_provider"
  return {
    {id = provider, name = "Service", type = "choice",
     options = override and {"Global", "ChatGPT", "OpenAI", "Anthropic", "CPU"} or {"ChatGPT", "OpenAI", "Anthropic", "CPU"},
     labels = override and {"Use Global Settings", "ChatGPT Account", "OpenAI API", "Anthropic API", "Built-In CPU"}
                       or {"ChatGPT Account", "OpenAI API", "Anthropic API", "Built-In CPU"},
     default = override and "Global" or "ChatGPT",
     description = "ChatGPT Account uses the server's signed-in account for personal play. API services use paid API keys. Built-In CPU lets the game decide."},
    {id = id .. "_cap", name = "Model", type = "choice", show_if = provider, show_values = services,
     options = {"Large", "Medium", "Small"}, default = "Large",
     labels = {"GPT-6.3 Astra", "GPT-6.2 Sol", "GPT-6 Luna"}, labels_by = provider,
     variants = {{value = "Anthropic", labels = {"Claude Opus 5.5", "Claude Sonnet 5.5", "Claude Haiku 5.5"}}},
     description = "Timed decisions and minigame levels may use smaller models."},
    {id = id .. "_effort", name = "Effort", type = "choice", show_if = provider, show_values = services,
     options = {"Extra high", "High", "Medium", "Low"}, default = "Medium",
     labels = {"Extra High", "High", "Medium (Default)", "Low"},
     description = "Timed decisions and minigame reviews never exceed this reasoning effort."},
  }
end

local players = aiSettings("ai", false)
players[#players+1] = {id = "ai_customize", name = "Customize by Character", type = "toggle", default = false,
  description = "Override the global settings for individual CPU characters. Turning this off preserves your overrides."}
local function aiCharacter(id, name)
  players[#players+1] = {name = name, type = "group", show_if = "ai_customize", settings = aiSettings("ai_" .. id, true)}
end
aiCharacter("mario", "Mario")
aiCharacter("luigi", "Luigi")
aiCharacter("peach", "Peach")
aiCharacter("yoshi", "Yoshi")
aiCharacter("wario", "Wario")
aiCharacter("dk", "DK")
aiCharacter("waluigi", "Waluigi")
aiCharacter("daisy", "Daisy")

return {
  name = "Mario Party 3",
  api = 9,
  version = 4, -- (what other packages can rely on: see init.lua's header)
  games = {
    {md5 = "76A8BBC81BC2060EC99C9645867237CC"}, -- Mario Party 3 (U)
    {md5 = "F45CA74E738C2261D7A7303463120DCF"}, -- Mario Party 3 - Shiver Blossom Shore Fix (a PartyPlanner64 board)
    {name = "MarioParty3"},                     -- (custom boards; other versions have their features off)
  },
  requires = {{"mp_lib", version = 2}},
  server = "bingo_url",
  servers = {log = "event_log/match_server", decide = "ai_decide/match_server"},
  features = {
    {id = "configured_characters", name = "Set Characters",
     description = "Players with a character set here always play as that character: the game can't change it. " ..
                   "Player 1 to 4 are the board's player panels, in turn order. The other players always play " ..
                   "other characters. Two settings can name the same character.",
     settings = {character(1), character(2), character(3), character(4)}},
    {id = "team_scores", name = "Team Scores",
     description = "Teammates share their coins and stars: whenever a player gains or loses some, their teammates " ..
                   "get the same total, on the board, in Chance Time, Bowser's events, the Last Five Turns event, " ..
                   "the results of minigames, Battles and Game Guy minigames, and the bonus stars. Teams also " ..
                   "share the Coin Star's record (most coins held at once). Duels can't be against a teammate; " ..
                   "each team pays into a Battle's pot once; Chance Time between teammates changes nothing; Boo " ..
                   "can't steal from teammates; Bowser's Coin Potluck and Bowser Revolution work as usual."},
    {id = "team_minigames", name = "Team Minigames",
     description = "2 vs 2 minigames are team against team: when a round's panels would split every team, " ..
                   "they're recolored (with everyone on one team, a 4-player minigame)."},
    {id = "last_place_double_roll", name = "Last Place Rolls Twice",
     description = "From turn 2, a player in last place (fewest stars, then fewest coins; players tied for last " ..
                   "all get it) hits two dice blocks instead of one. A Golden Mushroom still gives three."},
    {id = "team_control", name = "Team Control",
     description = "A player whose teammate is human and on a lower-numbered controller is played with that " ..
                   "controller (their turns, menus and minigames), everywhere but the game setup and the final " ..
                   "results. A team of two humans doesn't work: the higher-numbered controller's player is taken " ..
                   "over too."},
    {id = "widescreen", name = "Widescreen",
     description = "Plays the game in 16:9: it draws a 424x240 picture instead of 320x240, showing more to the " ..
                   "sides, with the HUD moved to fit. Set the video plugin to stretch the picture to 16:9. It needs " ..
                   "the Expansion Pak, and works with custom boards made with PartyPlanner64. Restart the game " ..
                   "after changing it, and don't load save states made with it set the other way. An adaptation " ..
                   "of gamemasterplc's widescreen patch (CC BY 3.0)."},
    {id = "sharper_custom_board_maps", name = "Sharper Board Maps",
     description = "Uses the current board background at 640x480 for the full map (Z) on original and " ..
                   "PartyPlanner64 boards. Replaces the original boards' hand-drawn maps. Needs the Expansion Pak " ..
                   "and looks sharper when the emulator renders above the N64's resolution."},
    {id = "map_player_faces", name = "Player Faces on the Full Map",
     description = "Shows each player's face near their space on the full map (Z), with a red background for the " ..
                   "selected player and blue for the others. A line points to the center of each player's space. " ..
                   "Tries to keep spaces, icons and other faces clear."},
    {id = "reverse_junctions", name = "Reverse Mushroom Choice at Junctions",
     description = "A player who uses a Reverse Mushroom on a space where paths join chooses which way to go back " ..
                   "(the game only asks a player walking backward through the space). Only spaces where paths " ..
                   "join ask; a player already walking backward (turned around at a closed gate) isn't asked. " ..
                   "Computers choose as the board has them choose. Works on the original boards and on boards made " ..
                   "with PartyPlanner64.",
     settings = {
       {id = "reverse_junctions_mode", name = "When", type = "choice", options = {"Double Reverse", "Always"},
        default = "Double Reverse",
        description = "Double Reverse: the player chooses whenever the way they came isn't clear, that is, unless " ..
                      "they walked forward onto the space themselves and haven't moved since (as PartyPlanner64's " ..
                      "newer boards ask by themselves). Always: even if they got there walking forward."}}},
    {id = "turn_counter", on = true, name = "Turn Counter",
     description = "Shows the turn number (current / total) at the top of the board, between the top players' " ..
                   "panels (hidden while the pause menu is open)."},
    {id = "always_duel", name = "Duels on Any Turn",
     description = "Lets duels happen on any turn. The game's other conditions for a duel, such as having coins to " ..
                   "wager, still apply."},
    {id = "random_bonus", name = "Random Bonus Stars",
     description = "Replaces the end-of-game bonus stars (the Minigame, Coin and Happening Stars) with 3 picked at " ..
                   "random from those named here, from the ones at least one player has done anything towards (if " ..
                   "fewer than 3 qualify, from all of them). The announcements name each star and what it was for. " ..
                   "With fewer than 3 named, the game's own are used. It only matters in games played with bonus " ..
                   "stars on.",
     settings = {bonusName("minigame", "Minigame Coins", "collected the most coins in minigames", "Mini-Game"),
                 bonusName("coin", "Most Coins", "held the most coins at one time", "Coin"),
                 bonusName("happening", "? Spaces", "landed on the most ? Spaces", "Happening"),
                 bonusName("red", "Red Spaces", "landed on the most Red Spaces", "Unlucky"),
                 bonusName("blue", "Blue Spaces", "landed on the most Blue Spaces", "Blue"),
                 bonusName("chance", "! Spaces", "landed on the most ! Spaces", "Chance"),
                 bonusName("bowser", "Bowser Spaces", "landed on the most Bowser Spaces", "Bowser"),
                 bonusName("battle", "Battle Spaces", "landed on the most Battle Spaces", "Battle"),
                 bonusName("item", "Item Spaces", "landed on the most Item Spaces", "Item"),
                 bonusName("bank", "Bank Spaces", "landed on the most Bank Spaces", "Banking"),
                 bonusName("game_guy", "Game Guy Spaces", "landed on the most Game Guy Spaces", "Gambling"),
                 bonusName("lucky", "Lucky Spaces", "landed on the most Lucky Spaces (with Lucky Spaces on)",
                           "Lucky")}},
    {id = "prevent_repeat_minigames", name = "No Repeated Minigames",
     description = "Each kind of minigame a roulette picks (4-player, 1 vs 3, 2 vs 2, Battle and duel) goes " ..
                   "through all of its minigames in a random order before starting again (one played recently " ..
                   "doesn't come up soon after the order starts again either). The roulette still shows several, " ..
                   "but always stops on the next one. Minigames not unlocked yet are included. On the Party mode " ..
                   "boards, not in Duel mode.",
     settings = {
       {id = "blocked_minigames", name = "Blocked Minigames", type = "choices", options = minigames, default = {},
        description = "Minigames that are never played: one can still appear on a roulette, but it never stops " ..
                      "on it. If every minigame of a kind is blocked, all of that kind are played."}}},
    {id = "enhanced_taunts", name = "Enhanced Taunts",
     description = "During a game, a human player pressing one of these buttons on its own plays their character " ..
                   "saying: L a taunt, D-pad Right being chosen, D-pad Left getting an item, D-pad Down winning a " ..
                   "star, D-pad Up winning a minigame, C-Right and C-Left despair, C-Down and C-Up losing a " ..
                   "minigame."},
    {id = "random_chance_order", name = "Random Chance Time Order",
     description = "Chance Time's three blocks stop in a random order with every order equally likely (the game " ..
                   "favors some orders)."},
    {id = "items_on_final_turn", name = "Items on the Final Turn",
     description = "On the final turn, Item Spaces, the Item Shops and Toad's shop work as they do on the turns " ..
                   "before it."},
    {id = "extra_spaces", name = "Extra Spaces",
     description = "Turns some of a board's Blue Spaces into other kinds, chosen when a game starts on a board and " ..
                   "kept for the whole game (through save states). Each fraction is how much of the board should " ..
                   "be that type, counting every space a player can land on, the board's own of that type " ..
                   "included. Star Spaces are never changed. It also moves the hidden blocks (Item, Coin and Star) " ..
                   "to random Blue Spaces.",
     settings = {spaceRatio("red", "Red Spaces"), spaceRatio("happening", "? Spaces"),
                 spaceRatio("chance", "! Spaces"), spaceRatio("item", "Item Spaces"),
                 spaceRatio("bank", "Bank Spaces"), spaceRatio("battle", "Battle Spaces"),
                 spaceRatio("bowser", "Bowser Spaces"), spaceRatio("game_guy", "Game Guy Spaces")}},
    {id = "lucky_spaces", name = "Lucky Spaces",
     description = "Turns some of a board's Blue Spaces into Lucky Spaces, with their own picture on the board and " ..
                   "the map. Landing on one works as an Item Space (Toad's or Baby Bowser's, equally likely), or " ..
                   "gives 7, 10, 12, 15 or 20 coins (12, 15 or 20 when a Blue Space gives 6). They count for the " ..
                   "Lucky Star instead of the Blue Star, and the detailed final results (Start) have a Lucky Spaces " ..
                   "column. They're chosen with the extra spaces, from the Blue Spaces left, and the hidden blocks " ..
                   "are never on one.",
     settings = {
       {id = "lucky_space_ratio", name = "Lucky Spaces", type = "number", min = 0, max = 100, percent = true, step = 1,
        default = 25, description = "The fraction of the board's Blue Spaces that become Lucky Spaces."},
       {id = "lucky_space_item_chance", name = "Item Chance", type = "number", min = 0, max = 100, percent = true,
        step = 0.1, default = 33.3,
        description = "The chance that a Lucky Space works as an Item Space instead of giving coins (0%: always " ..
                      "coins, 100%: always an item)."}}},
    {id = "reveal_hidden_blocks", name = "Reveal Hidden Blocks",
     description = "Near the end of the game, the spaces with the hidden Item, Coin and Star blocks are shown in " ..
                   "gold. The blocks still work as usual. It also moves the hidden blocks to random Blue Spaces " ..
                   "(never Lucky Spaces).",
     settings = {
       {id = "reveal_hidden_blocks_on_remaining_turns", name = "Turns", type = "number", integer = true, min = 1,
        max = 50, default = 1,
        description = "When this many turns or fewer remain, counting the current one, the blocks are shown: 1 on " ..
                      "the final turn only, 5 in the last 5 turns."}}},
    {id = "double_coin_minigames", name = "Double-Coin Minigames",
     description = "On turns 5, 10, 15 and so on, a message announces a bonus minigame, and the end-of-round " ..
                   "minigame's coins are doubled. Battle, duel and Game Guy results aren't."},
    {id = "mpiq_permadeath", name = "M.P.I.Q. Permadeath",
     description = "In M.P.I.Q., a player who answers wrong stays out for the rest of the minigame. If all four " ..
                   "are out, they're all let back in."},
    {id = "final_results_do_not_proceed", name = "Final Results Stay",
     description = "Keeps the final results on screen until a player presses A and Z together."},
    {id = "improve_last_five_turns_bonus", name = "Better Last Five Turns Present",
     description = "The Last Five Turns event's present for the predicted winner is always coins: 10, 20 or 30 " ..
                   "(20 is the most likely), never Baby Bowser or Whomp."},
    {id = "single_use_battle_spaces", name = "Single-Use Battle Spaces",
     description = "A Battle Space becomes a Blue Space once a battle has been played on it, for the rest of the " ..
                   "game (other changed spaces, like Lucky Spaces, never take it). A battle the roulette makes " ..
                   "worth 0 coins is cancelled, and leaves the Battle Space as it is."},
    {id = "unlock_everything", name = "Unlock Everything",
     description = "Unlocks the minigames, the Super Hard computer level and Waluigi's Island. The save file " ..
                   "isn't changed: turning it off locks them again."},
    {id = "map_scroll_speed", name = "Map Scroll Speed",
     description = "How fast the board map scrolls.",
     settings = {
       {id = "map_scroll_speed_multiplier", name = "Multiplier", type = "number", min = 0.1, max = 10, step = 0.1,
        default = 1, description = "The scroll speed as a multiple of the normal one: 2 scrolls twice as fast."}}},
    {id = "no_board_black_bars", name = "No Black Bars on the Board",
     description = "The board fills the screen: the game crops its view of the board with a black border (16 " ..
                   "pixels at the sides, 12 at the top and bottom), which this removes. The wipes that close and " ..
                   "open the board's view work as before."},
    {id = "increase_item_game_variety", name = "Item Minigame Variety",
     description = "The item minigames offer 5 different random common items (never the Koopa Kard, Barter Box, " ..
                   "Lucky Charm or Wacky Watch)."},
    {id = "toad_shop_chance", name = "Toad's Shop Chance",
     description = "How likely a shop is to be Toad's rather than Baby Bowser's.",
     settings = {
       {id = "toad_chance", name = "Chance", type = "number", min = 0, max = 100, percent = true, step = 1,
        default = 50, description = "0% makes every shop Baby Bowser's, 100% every shop Toad's."}}},
    {id = "replace_wacky_watch", name = "No Early Wacky Watch",
     description = "A Wacky Watch a player gets while more than some turns remain, counting the current one, " ..
                   "becomes a Koopa Kard, Barter Box or Lucky Charm instead.",
     settings = {
       {id = "replace_wacky_watch_before_remaining_turns", name = "Turns", type = "number", integer = true, min = 0,
        max = 50, default = 5,
        description = "Wacky Watches are allowed only when this many turns or fewer remain: 5 allows them in the " ..
                      "last 5 turns."}}},
    {id = "auto_start_next_board", name = "Start the Next Board",
     description = "After the final results, the next board starts instead of the castle grounds, in this order: " ..
                   "Chilly Waters, Deep Bloober Sea, Spiny Desert, Woody Woods, Creepy Cavern, Waluigi's Island, " ..
                   "then Chilly Waters again. It starts like any new game, with the same players and settings: " ..
                   "everyone has the usual starting coins and no stars or items, and the features start over too " ..
                   "(such as Lucky Spaces and the minigame order)."},
    {id = "balance_super_hard_cpu", name = "Balance Super Hard Computers",
     description = "Super Hard computers play a lower level in the minigames where they're hardest to beat: Normal " ..
                   "in Toadstool Titan; Hard in Baby Bowser Broadside, Hyper Hydrants, The Beat Goes On, Cheep " ..
                   "Cheep Chase, Popgun Pick-Off, Bowser Toss and Silly Screws. A computer teamed with a human makes " ..
                   "mistakes in Log Jam, and plays at its level in Slot Synch (aiming for +3, or the human's symbol " ..
                   "unless that's -1), like one teamed with a computer."},
    {id = "chance_swap_instead_of_transfer", name = "Chance Time Swaps",
     description = "Chance Time's \"all coins\" and \"all stars\" outcomes swap the two players' totals instead of " ..
                   "one giving all of theirs to the other. The messages say so. It applies to the outcome after " ..
                   "the Chance Time Outcomes' replacements."},
    {id = "chance_prize_replace", name = "Chance Time Outcomes",
     description = "Replaces Chance Time outcomes with others: each outcome becomes the one set here.",
     settings = prizeSettings},
    {id = "rank_players_by_bingo_score", name = "Rank by Bingo Score",
     description = "Ranks the players on the board and at the end of the game by their bingo cards instead of " ..
                   "by stars and coins: " ..
                   "most bingos, then most squares, then most stars, then most coins. A player's card is the one " ..
                   "for their character. Without the cards (when not connected to the bingo site), every player " ..
                   "has 0 bingos and 0 squares, so the ranking is by stars and coins as usual. Needs Connect to " ..
                   "Bingo."},
    {id = "random_item_shop_rank_and_phase", name = "Random Item Shop Stock",
     description = "What an Item Shop sells, and what an Item Bag bought there holds, are for a random place (1st " ..
                   "to 4th, all equally likely) and the stage of a random turn of the game, so each stage is as " ..
                   "likely as the share of turns it covers, instead of the player's place and how far into the game " ..
                   "it is."},
    {id = "uniform_random_targets", name = "Fair Randomness",
     description = "The game's random choices of a player are equally likely for every player, instead of favoring " ..
                   "the leader: the Warp Block, the other items that pick a random player, and the computers' " ..
                   "choices that use the same pick. Boo's \"random\" option picks equally among the opponents who " ..
                   "have something to steal (the game's own always took coins from the lowest-placed opponent with " ..
                   "coins). A Golden Mushroom's first two dice match no more often than any two dice do (the game " ..
                   "makes them match 1 time in 10)."},
    {id = "battle_coin_distribution", name = "Battle Coin Distribution",
     description = "How a Battle minigame's pot is shared out by place. Players tied for a place share its " ..
                   "coins, a place nobody finished in gives its share to the place above it, and what's left over " ..
                   "goes where the game puts a battle's leftover coins. Fractions adding up to more than 1 are an " ..
                   "error: then the game's own (0.7 and 0.3) are used.",
     settings = {battleShare("1st", "1st", 70), battleShare("2nd", "2nd", 30), battleShare("3rd", "3rd", 0),
                 battleShare("4th", "4th", 0)}},
    {id = "chance_time_fix", on = true, name = "Chance Time with the Same Characters",
     description = "Chance Time picks two different players when two players are the same character (it picks by " ..
                   "character, so it could pick the wrong one, or the same player twice)."},
    {id = "bingo_player_names", name = "Bingo Names in the Game",
     description = "In the game itself, calls each player by their bingo card's name instead of their character's " ..
                   "name: wherever the game names a character (in messages, menus, the duel opponent list and the " ..
                   "minigame help), it shows the name of that character's bingo card, in the character's color. A " ..
                   "card named \"CPU\" shows the character's name. A name the game grays out (like a player who " ..
                   "can't be chosen in a menu) stays gray. Changes nothing on the bingo page. Needs Connect to Bingo."},
    {id = "superstars_minigames", name = "Mario Party Superstars Minigames",
     description = "Plays the minigames in Mario Party Superstars instead. The 4-player, 1 vs 3, 2 vs 2, Battle " ..
                   "and duel roulettes show Mario Party Superstars minigames, going through all of each kind " ..
                   "before repeating, as \"No Repeated Minigames\" does (Battles use the 4-player ones but the " ..
                   "coin minigames, in the same order as the 4-player roulette). A roulette shows at most one coin " ..
                   "minigame (in yellow) and one Bowser minigame (in red). Duels between humans show 3 choices. " ..
                   "Duels involving a CPU, Item, Game Guy and special minigames stay Mario Party 3's. " ..
                   "When the Superstars roulette stops, the game tells the " ..
                   "players which minigame to play in Mario Party Superstars, and who's on which side, then " ..
                   "waits. Enter the results on the bingo page, and the game carries on with them: each player's " ..
                   "coins (4-player, 1 vs 3 and 2 vs 2, shown on the usual results screen), each player's place " ..
                   "(Battle: the pot is shared out as usual, or by the battle coin distribution), or the winner or " ..
                   "a tie (duel). Needs Connect to Bingo.",
     settings = {
       {id = "blocked_superstars_minigames", name = "Blocked Minigames", type = "choices",
        options = superstarsMinigames, default = {},
        description = "Mario Party Superstars minigames that are never played: one can still appear on the " ..
                      "roulette, but it never stops on it. If every minigame of a kind is blocked, all of that " ..
                      "kind are played."}}},
    {id = "connect_to_bingo", name = "Connect to Bingo",
     children = {"player_info", "bingo_player_names", "rank_players_by_bingo_score", "superstars_minigames"},
     description = "Connects to a game on Mario Party Bingo (mp.bingo). While connected, the game sends each " ..
                   "player's character, coins, stars, panel color (blue or red, for the minigame teams), " ..
                   "whether they're a computer, and the current turn, so the bingo page can show them. If it " ..
                   "can't connect, or the connection drops, it tries again every 5 seconds. It also receives " ..
                   "the bingo cards, which some features use, and corrections from the bingo game's admins, " ..
                   "who can set a player's character, coins and stars. In netplay, the host's address is used, " ..
                   "and only the host connects, for everyone: what the site sends reaches every player's game " ..
                   "at the same point.",
     settings = {
       {id = "bingo_url", name = "Bingo Game URL", type = "text", default = "",
        description = "The bingo game's address, as the site shows it."}}},
    {id = "player_info", on = true, name = "Players on the Bingo Page",
     description = "Shows the players on the bingo site's page, next to the cards, and keeps them up to date: each " ..
                   "player's character, coins, stars, items, panel color and whether they're a computer. Changes " ..
                   "nothing in the game. Needs Connect to Bingo."},
    {id = "connect_to_ai_server", name = "Connect to Mario Party AI Server",
     description = "Connects to the server for the features selected below. Only the host connects in netplay.",
     children = {"event_log", "ai_decide"},
     settings = {
       {id = "match_server", name = "Server Address", type = "text", default = "ws://127.0.0.1:8770",
        description = "Enter the host and port without /log or /decide. Use only a server you trust."}}},
    {id = "event_log", name = "Automatic Marking", on = false,
     description = "Sends the game's events (coins, stars, items, spaces, dice...) to the Mario Party AI server, which marks squares when Connect to Bingo is enabled. Otherwise it only records the game."},
    {id = "ai_decide", name = "AI Players", on = false,
     description = "Use the Mario Party AI server for CPU decisions. Humans always play their own turns. Enable this with Connect to Bingo for human foe requests.",
     settings = {
       {id = "ai_defaults", name = "All CPUs", type = "group", settings = players},
       {id = "ai_keys", name = "API Keys", type = "group",
        description = "Only the host connects in netplay. Keys stay out of the shared settings and go to the " ..
                      "Mario Party AI server, which keeps them in memory. Leave blank to use the server's own credentials.",
        settings = {
          {id = "openai_key", name = "OpenAI API", type = "text", default = "", host = false, sensitive = true,
           description = "An OpenAI API key (platform.openai.com), for OpenAI API players only."},
          {id = "anthropic_key", name = "Anthropic API", type = "text", default = "", host = false, sensitive = true,
           description = "An Anthropic API key (console.anthropic.com), for the characters on Anthropic."},
        }},
     }}, -- Keep API Keys last.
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
     items = {"last_place_double_roll", "always_duel", "random_bonus",
              "improve_last_five_turns_bonus", "uniform_random_targets"}},
    {name = "Board",
     items = {"extra_spaces", "lucky_spaces", "reveal_hidden_blocks", "single_use_battle_spaces", "reverse_junctions"}},
    {name = "Minigames",
     items = {"prevent_repeat_minigames", "double_coin_minigames", "battle_coin_distribution", "mpiq_permadeath",
              "balance_super_hard_cpu"}},
    {name = "Items",
     items = {"items_on_final_turn", "increase_item_game_variety", "random_item_shop_rank_and_phase",
              "toad_shop_chance", "replace_wacky_watch"}},
    {name = "Chance Time",
     items = {"chance_time_fix", "random_chance_order", "chance_swap_instead_of_transfer", "chance_prize_replace"}},
    {name = "Quality of Life",
     items = {"widescreen", "sharper_custom_board_maps", "map_player_faces", "turn_counter", "map_scroll_speed",
              "no_board_black_bars", "enhanced_taunts",
              "final_results_do_not_proceed", "auto_start_next_board", "unlock_everything",
              "save_state_before_each_player_turn"}},
    {name = "Bingo",
     items = {"connect_to_bingo", "connect_to_ai_server"}},
  },
}
