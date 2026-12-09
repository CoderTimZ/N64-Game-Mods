# Mario Party 2

The features of the `marioparty2` package (Game Mods - Mario Party 2), for the US version of Mario Party 2. Turn them
on in RMG's Game Mods dialog (right-click the game, then "Edit Mod Settings"), and set their settings there. The ids are the
ones in the package's section of `mupen64plus.cfg`.

The package also works with custom boards made with PartyPlanner64 (any ROM named `MarioParty2`). A feature that
changes the game's code checks that it's the US version's code, and stays off, with a warning in the log, where it
isn't.

| Feature | Id | Default |
|---------|----|---------|
| [Set Characters](#set-characters) | `configured_characters` | off |
| [Team Scores](#team-scores) | `team_scores` | off |
| [Team Minigames](#team-minigames) | `team_minigames` | off |
| [Last Place Rolls Twice](#last-place-rolls-twice) | `last_place_double_roll` | off |
| [Team Control](#team-control) | `team_control` | off |
| [No Repeated Minigames](#no-repeated-minigames) | `prevent_repeat_minigames` | off |
| [Duels on Any Turn](#duels-on-any-turn) | `always_duel` | off |
| [Carry Three Items](#carry-three-items) | `carry_three_items` | off |
| [Cheaper and Better Items](#cheaper-and-better-items) | `cheaper_and_better_items` | off |
| [Random Item and Duel Minigames](#random-item-and-duel-minigames) | `random_item_and_duel_minigames` | off |
| [Random Bonus Stars](#random-bonus-stars) | `random_bonus` | off |
| [Extra Spaces](#extra-spaces) | `extra_spaces` | off |
| [Lucky Spaces](#lucky-spaces) | `lucky_spaces` | off |
| [Reveal Hidden Blocks](#reveal-hidden-blocks) | `reveal_hidden_blocks` | off |
| [Map Scroll Speed](#map-scroll-speed) | `map_scroll_speed` | off |
| [No Black Bars on the Board](#no-black-bars-on-the-board) | `no_board_black_bars` | off |
| [Rank by Bingo Score](#rank-by-bingo-score) | `rank_players_by_bingo_score` | off |
| [Chance Time with the Same Characters](#chance-time-with-the-same-characters) | `chance_time_fix` | on |
| [Connect to Bingo](#connect-to-bingo) | `connect_to_bingo` | off |
| [Players on the Bingo Page](#players-on-the-bingo-page) | `player_info` | on |

The package's own settings, which aren't a feature's: [Save State Every
Turn](#save-state-every-turn) and [Teams](#teams).

What the features remember during a game (like which spaces they changed, or which minigames have been played) is
saved and loaded with the emulator's save states (and netplay's rollback). It isn't kept anywhere else: a game continued
from the game's own save file, rather than a save state, starts with nothing remembered.

While any of the package's features is on, the game's own random numbers (dice, events, computer players) come
from Game Mods' random numbers, which every netplay player has the same, instead of the game's predictable
sequence. This can't be turned off.

## Package settings

### Save State Every Turn

Id: `save_state_before_each_player_turn`, on or off (default off).

Makes an emulator save state at the start of every player's turn. Player 1's turns are saved in save state slot 1,
player 2's in slot 2, and so on, so each slot holds the start of that player's latest turn. They're overwritten every
round, so don't keep your own save states in slots 1 to 4. The selected slot changes with each turn too, so a save
state you make yourself goes in the current player's slot unless you choose another.

In netplay, the host's setting is used, and only the host saves states.

### Teams

Which characters play together, for the team features. Characters on the same team are teammates, and one on
No Team plays alone; teams go by character, not by player number. In team minigames, the Red Team's panels are
red and the Blue Team's blue.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Mario | `team_mario` | choice: No Team, Blue Team, Red Team | No Team |
| Luigi | `team_luigi` | choice, as Mario | No Team |
| Peach | `team_peach` | choice, as Mario | No Team |
| Yoshi | `team_yoshi` | choice, as Mario | No Team |
| Wario | `team_wario` | choice, as Mario | No Team |
| DK | `team_dk` | choice, as Mario | No Team |

With the default, everyone plays alone, so the team features change nothing until characters are put on teams.

## Players

### Set Characters

Id: `configured_characters`, off by default.

Players with a character set here always play as that character: the game can't change it, and neither can a bingo
admin. Player 1 to 4 are the board's player panels, in turn order. The other players always play other characters, so
a set character is only on its own panel (a player who picked it in the game's setup gets another). Two settings can
name the same character; Chance Time still picks two different players then (see [Chance Time with the Same
Characters](#chance-time-with-the-same-characters)).

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Player 1 | `character_1` | choice: Any, Mario, Luigi, Peach, Yoshi, Wario, DK | Any |
| Player 2 | `character_2` | choice, as Player 1 | Any |
| Player 3 | `character_3` | choice, as Player 1 | Any |
| Player 4 | `character_4` | choice, as Player 1 | Any |

Any leaves the player's character to the game.

### Chance Time with the Same Characters

Id: `chance_time_fix`, on by default.

Chance Time picks two different players when two players are the same character. The game picks by character, so it
could pick the wrong one, or the same player twice.

## Team play

These use the [Teams](#teams) setting.

### Team Scores

Id: `team_scores`, off by default.

Teammates share their coins and stars. Whenever a player gains or loses coins or stars, their teammates get the same
total, so each team has one shared wallet. This covers the board, Chance Time, Bowser, duels, minigame and Battle
results, and the bonus stars. Each team also shares the Coin Star record (most coins held at once); the other bonus
star records stay per player.

- **Duels** can't be against a teammate. Coins wagered and won are shared within each team, like any other coins.
- **Boo** can't steal from the player's teammates.
- **Bonus stars** go to teams: a team gets each bonus star once when any of its players wins it (teammates tied for
  one get it once), and teammates finish with the same number of stars.
- **Bingo corrections** to a player's coins or stars apply to their teammates too.

Battle Spaces don't have special team handling: each player pays into the pot from the shared wallet, so a team pays
once for each of its players.

### Team Minigames

Id: `team_minigames`, off by default.

Makes the 2 vs 2 minigames team against team. The panels (the colored boxes next to each player, which decide the
minigame's teams) are recolored at the end of a round when they would split every team up: a 2 vs 2 that splits both
teams becomes team against team, and if every player is on one team, a 1 vs 3 or 2 vs 2 becomes a 4-player minigame.
Otherwise the panels are left alone, and the feature does nothing unless every player has a teammate.

### Team Control

Id: `team_control`, off by default.

Lets a human play their computer teammates' turns with their own controller. A player whose teammate is human and on a
lower-numbered controller is controlled by that teammate's controller, everywhere but the game setup and the final
results: their turns, menus and minigames. So in a game of one human and one computer per team, each human plays for
both of their team's characters. A team of two humans doesn't work: the higher-numbered controller's player is taken
over too.

## Board

### Duels on Any Turn

Id: `always_duel`, off by default.

Lets duels happen on any turn, not only in the last 5. A duel still needs the usual things: landing on a space with
another player, and coins to wager.

### Last Place Rolls Twice

Id: `last_place_double_roll`, off by default.

From turn 2, a player in last place (fewest stars, then fewest coins; players tied for last all get it) hits two dice
blocks instead of one. It doesn't reduce a Golden Mushroom's three. Computer players get it too.

### Map Scroll Speed

Id: `map_scroll_speed`, off by default.

How fast the board map scrolls.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Multiplier | `map_scroll_speed_multiplier` | number, 0.1 to 10 | 1 |

The multiplier is the scroll speed as a multiple of the normal one: 2 scrolls twice as fast.

### No Black Bars on the Board

Id: `no_board_black_bars`, off by default.

The board fills the screen. The game crops its view of the board with a black border, 16 pixels wide at the sides and
12 high at the top and bottom; this removes it. The wipes that close and open the board's view still work, reaching
the screen's edges.

## Items

### Carry Three Items

Id: `carry_three_items`, off by default.

Lets human players carry up to three items instead of one. Computer players still carry one. Items from shops, Item
Spaces and anywhere else are added to the player's items until they have three. The item menu shows one item at a time:
each time it's opened, it shows the next one.

- **Plunder Chest** takes a random one of the other player's items.
- **Skeleton Keys** are used at locked gates as usual, wherever they are among the player's items.
- **Bowser Bombs** count as held if they're among a player's items, and are all removed as usual.
- **Bingo:** the bingo page shows all three item slots, and bingo admins can set up to three items.

### Cheaper and Better Items

Id: `cheaper_and_better_items`, off by default.

Makes items cheaper, and makes every item available from the start of the game:

- Every item in the Item Shops costs 5 coins less, and players with 5 coins can shop (instead of 10).
- The Item Shops and Item Spaces offer the items they normally only have near the end of the game, from turn 1.

## Bonus stars

### Random Bonus Stars

Id: `random_bonus`, off by default.

Replaces the end-of-game bonus stars (the Minigame, Coin and Happening Stars) with 3 chosen at random. The stars are
picked when the bonus stars are given out, from those with a name here that at least one player has a count above zero
for (if fewer than 3 qualify, from all of them). The announcements name each star and what it was for, and ties work as
usual. If fewer than 3 stars have a name, the game's own bonus stars are used. It only matters in games played with
bonus stars on.

Each setting is the name of a bonus star, shown in the game as "the *name* Star". Leave a name empty to stop that star
being picked. Keep names short (the message windows are small), and stick to letters, digits and spaces: characters
outside plain ASCII are shown as `?`, and some punctuation doesn't show as typed.

| Setting | Id | Awarded to the player who | Default |
|---------|----|---------------------------|---------|
| Minigame Coins | `bonus_minigame` | collected the most coins in minigames | Mini-Game |
| Most Coins | `bonus_coin` | held the most coins at one time | Coin |
| ? Spaces | `bonus_happening` | landed on the most ? Spaces | Happening |
| Red Spaces | `bonus_red` | landed on the most Red Spaces | Unlucky |
| Blue Spaces | `bonus_blue` | landed on the most Blue Spaces | Blue |
| ! Spaces | `bonus_chance` | landed on the most ! Spaces | Chance |
| Bowser Spaces | `bonus_bowser` | landed on the most Bowser Spaces | Bowser |
| Battle Spaces | `bonus_battle` | landed on the most Battle Spaces | Battle |
| Item Spaces | `bonus_item` | landed on the most Item Spaces | Item |
| Bank Spaces | `bonus_bank` | landed on the most Bank Spaces | Banking |
| Lucky Spaces | `bonus_lucky` | landed on the most Lucky Spaces (with [Lucky Spaces](#lucky-spaces) on) | Lucky |

All of them are text.

## Spaces

### Extra Spaces

Id: `extra_spaces`, off by default.

Turns some of a board's Blue Spaces into other kinds of space. Each setting is how much of the board should be that
type, counting every space a player can land on, including the board's own spaces of that type. For example, 0.1 Item
Spaces on a board with 80 such spaces makes 8 of them Item Spaces: if the board already has 5, 3 Blue Spaces become
Item Spaces. Only Blue Spaces are changed, and only up to the fraction (a board that already has more of a type keeps
them). Star Spaces are never changed.

The spaces are chosen when a game starts on a board and stay for the whole game, through save states. A new game picks
new ones. A changed ? Space counts as a ? Space, but probably has no happening, since each board's happenings belong to
particular spaces.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Red Spaces | `red_space_ratio` | percentage, 0% to 100% | 0% |
| ? Spaces | `happening_space_ratio` | percentage, 0% to 100% | 0% |
| ! Spaces | `chance_space_ratio` | percentage, 0% to 100% | 0% |
| Item Spaces | `item_space_ratio` | percentage, 0% to 100% | 0% |
| Bank Spaces | `bank_space_ratio` | percentage, 0% to 100% | 0% |
| Battle Spaces | `battle_space_ratio` | percentage, 0% to 100% | 0% |
| Bowser Spaces | `bowser_space_ratio` | percentage, 0% to 100% | 0% |

### Lucky Spaces

Id: `lucky_spaces`, off by default.

Turns some of a board's Blue Spaces into Lucky Spaces. Lucky Spaces look different (they have their own picture, on the
board and the map), and landing on one gives either a free item or more coins than a Blue Space:

- **An item**, with the Item chance, if the player has room for one. Which items are likely changes in each third of
  the game.
- **Coins** otherwise: 7, 10, 12, 15 or 20 at random, or 12, 15 or 20 in the last 5 turns (a Blue Space gives 3, or 6
  in the last 5 turns).

Landing on a Lucky Space doesn't count as a Blue Space for the Blue bonus star, and counts for the Lucky bonus star
instead. At the end of the game, the detailed results (Start, at the final results) have a Lucky Spaces column after
Blue Spaces, with how many Lucky Spaces each player landed on.

Lucky Spaces are chosen with the [extra spaces](#extra-spaces), from the Blue Spaces those leave, and stay for the
whole game in the same way. The hidden blocks are kept off them.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Lucky Spaces | `lucky_space_ratio` | percentage, 0% to 100% | 25% |
| Item Chance | `lucky_space_item_chance` | percentage, 0% to 100% | 50% |

Lucky Spaces is the fraction of the board's Blue Spaces that become Lucky Spaces: 0.25 is a quarter. Item chance is
the chance that a Lucky Space gives an item instead of coins: 0 always gives coins, 1 always an item (when the player
has room for one).

### Reveal Hidden Blocks

Id: `reveal_hidden_blocks`, off by default.

Shows where the hidden blocks are near the end of the game: the spaces with the hidden Coin and Star blocks are shown in
gold. The blocks still work as usual. It only matters when the game's own Hidden Blocks setting is on. It also keeps
the hidden blocks off Lucky Spaces.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Remaining Turns | `reveal_hidden_blocks_on_remaining_turns` | whole number, 0 to 50 | 1 |

When this many turns or fewer remain, counting the current one, the blocks are shown: 1 on the final turn only, 5 in
the last 5 turns, 0 never.

## Minigames

### No Repeated Minigames

Id: `prevent_repeat_minigames`, off by default.

Plays every minigame of a kind before any of them is played again. Each kind of minigame chosen by a roulette
(4-player, 1 vs 3, 2 vs 2, and Battle) goes through all of its minigames in a random order before starting again. A
minigame played recently doesn't come up again soon after the order starts again either. The roulette still shows
several minigames, but always stops on the next one.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Blocked Minigames | `blocked_minigames` | choices: any of the minigames below | none |

A blocked minigame is never played: it can still appear on the roulette, but the roulette never stops on it. If every
minigame of a kind is blocked, all of that kind are played. The blocked minigames only matter while this feature is
on.

| Kind | Minigames |
|------|------------|
| 4-Player | Lava Tile Isle, Hot Rope Jump, Shell Shocked, Toad in the Box, Mecha-Marathon, Roll Call, Abandon Ship, Platform Peril, Totem Pole Pound, Bumper Balls, Bombs Away, Tipsy Tourney, Honeycomb Havoc, Hexagon Heat, Skateboard Scamper, Slot Car Derby, Shy Guy Says, Sneak 'n' Snore, Dizzy Dancing, Tile Driver, Deep Sea Salvage |
| 1 vs 3 | Bowl Over, Rainbow Run, Crane Game, Move to the Music, Bob-omb Barrage, Look Away, Shock, Drop or Roll, Lights Out, Filet Relay, Archer-ival, Quicksand Cache |
| 2 vs 2 | Toad Bandstand, Bobsled Run, Handcar Havoc, Balloon Burst, Sky Pilots, Speed Hockey, Cake Factory, Dungeon Dash, Magnet Carta, Looney Lumberjacks, Torpedo Targets, Destruction Duet |
| Battle | Grab Bag, Bumper Balloon Cars, Rakin' 'em In, Day at the Races, Hot Bob-omb, Face Lift, Crazy Cutters, Bowser's Big Blast |

### Random Item and Duel Minigames

Id: `random_item_and_duel_minigames`, off by default.

Picks the Item Space minigames and duel minigames from every board, instead of each board's own. Each board normally
has one item minigame and one duel minigame. With this, each time one is played, it's a random board's instead, and
every board's is played before any is played again.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Blocked Minigames | `blocked_item_and_duel_minigames` | choices: any of the minigames below | none |

A blocked minigame is never played. If every minigame of a kind is blocked, all of that kind are played.

| Kind | Minigames |
|------|------------|
| Duel | Quick Draw Corks, Saber Slashes, Mushroom Brew, Time Bomb, Psychic Safari, Rock, Paper, Mario |
| Item | Bowser Slots, Roll Out the Barrels, Coffin Congestion, Hammer Slammer, Give Me a Brake!, Mallet-Go-Round |

## Bingo

The other features here need [Connect to Bingo](#connect-to-bingo) on, connected to a game on
[Mario Party Bingo](https://mp.bingo/).

### Connect to Bingo

Id: `connect_to_bingo`, off by default.

Connects to a game on [Mario Party Bingo](https://mp.bingo/). While connected, the game sends each
player's character, coins, stars, items, panel color (blue or red, for the minigame teams), whether they're a
computer, and the current turn, so the bingo page can show them. If it can't connect, or the connection drops, it tries
again every 5 seconds. It also receives the bingo cards, which some features use (such as [Rank by Bingo
Score](#rank-by-bingo-score)), and corrections from the bingo game's admins, who can set a player's character, coins,
stars and items.

In netplay, the host's address is used, and only the host connects, for everyone. What the site sends reaches every
player's game at the same point.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Address | `bingo_url` | text: the bingo game's address | empty |

### Rank by Bingo Score

Id: `rank_players_by_bingo_score`, off by default.

Ranks the players by their bingo cards instead of by stars and coins, on the board and at the end of the game (the
winner and the final results): most bingos, then most squares, then most stars, then most coins; players still tied
are decided by the game's dice, as usual. A player's card is the one for their character. Without the cards (when not
connected to the bingo site), every player has 0 bingos and 0 squares, so the ranking is by stars and coins as usual.

### Players on the Bingo Page

Id: `player_info`, on by default.

Shows the players on the bingo site's page, next to the cards, and keeps them up to date: each player's character,
coins, stars, items, panel color and whether they're a computer. It changes nothing in the game.
