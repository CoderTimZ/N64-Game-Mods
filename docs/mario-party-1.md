# Mario Party 1

The features of the `marioparty1` package (Game Mods - Mario Party), for the US version of Mario Party. Turn them on
in RMG's Game Mods dialog (right-click the game, then "Edit Mod Settings"), and set their settings there. The ids are the
ones in the package's section of `mupen64plus.cfg`.

The package also works with custom boards made with PartyPlanner64 (any ROM named `MarioParty`). A feature that changes
the game's code checks that it's the US version's code, and stays off, with a warning in the log, where it isn't.

| Feature | Id | Default |
|---------|----|---------|
| [Set Characters](#set-characters) | `configured_characters` | off |
| [Team Scores](#team-scores) | `team_scores` | off |
| [Team Minigames](#team-minigames) | `team_minigames` | off |
| [Team Control](#team-control) | `team_control` | off |
| [Dice Block Weights](#dice-block-weights) | `block_weights` | on |
| [No Repeated Minigames](#no-repeated-minigames) | `prevent_repeat_minigames` | off |
| [Random Bonus Stars](#random-bonus-stars) | `random_bonus` | off |
| [Extra Spaces](#extra-spaces) | `extra_spaces` | off |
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
total, so each team has one shared wallet. This covers the board, board events, Chance Time, Bowser, Boo, minigame
results and the bonus stars:

- **Chance Time** between teammates changes nothing. Between players of different teams, both teams' players get the
  result.
- **Boo** can't steal from the player's teammates. A computer player steals from the opponent with the most coins (or
  stars) instead.
- **Bowser's** event that sets everyone's coins to the average works as usual (the change isn't counted twice).
- **Bonus stars** go to teams: a team gets each bonus star once when any of its players wins it (teammates tied for
  one get it once), and teammates finish with the same number of stars.
- **Bingo corrections** to a player's coins or stars apply to their teammates too.

The Coin Star record (most coins held at once) is shared too. The other bonus star records, such as minigame coins and
the spaces each player has landed on, stay per player.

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
results: their turns, and their character in minigames. So in a game of one human and one computer per team, each
human plays for both of their team's characters. A team of two humans doesn't work: the higher-numbered controller's
player is taken over too.

## Board

### Dice Block Weights

Id: `block_weights`, on by default.

How often each kind of dice block is used when a player rolls. A block's chance is its weight divided by the total of
all the weights. The default makes each special block a 1 in 32 chance and the normal block 27 in 32. A block with
weight 0 is never used; with every weight 0, it's always the normal block.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Plus Block | `block_weight_plus` | number, 0 to 1000 | 1 |
| Minus Block | `block_weight_minus` | number, 0 to 1000 | 1 |
| Speed Block | `block_weight_speed` | number, 0 to 1000 | 1 |
| Slow Block | `block_weight_slow` | number, 0 to 1000 | 1 |
| Warp Block | `block_weight_warp` | number, 0 to 1000 | 1 |
| Normal Dice Block | `block_weight_normal` | number, 0 to 1000 | 27 |

### Map Scroll Speed

Id: `map_scroll_speed`, off by default.

How fast the board map scrolls. The map is the view opened with B at the dice block or at a junction.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Multiplier | `map_scroll_speed_multiplier` | number, 0.1 to 10 | 1 |

The multiplier is the scroll speed as a multiple of the normal one: 2 scrolls twice as fast.

### No Black Bars on the Board

Id: `no_board_black_bars`, off by default.

The board fills the screen. The game crops its view of the board with a black border, 16 pixels wide at the sides and
12 high at the top and bottom; this removes it. The wipes that close and open the board's view still work, reaching
the screen's edges.

## Bonus stars

### Random Bonus Stars

Id: `random_bonus`, off by default.

Replaces the end-of-game bonus stars (the Game, Coin and Happening Stars) with 3 chosen at random. The stars are picked
when the bonus stars are given out, from those with a name here that at least one player has a count above zero for (if
fewer than 3 qualify, from all of them). The announcements name each star and what it was for, and ties work as usual.
If fewer than 3 stars have a name, the game's own bonus stars are used.

Each setting is the name of a bonus star, shown in the game as "the *name* Star". Leave a name empty to stop that star
being picked. Keep names short (the message windows are small), and stick to letters, digits and spaces: characters
outside plain ASCII are shown as `?`, and some punctuation doesn't show as typed.

| Setting | Id | Awarded to the player who | Default |
|---------|----|---------------------------|---------|
| Minigame Coins | `bonus_minigame` | collected the most coins in minigames | Game |
| Most Coins | `bonus_coin` | held the most coins at one time | Coin |
| ? Spaces | `bonus_happening` | landed on the most ? Spaces | Happening |
| Red Spaces | `bonus_red` | landed on the most Red Spaces | Unlucky |
| Blue Spaces | `bonus_blue` | landed on the most Blue Spaces | Blue |
| Minigame Spaces | `bonus_minigame_space` | landed on the most Minigame Spaces | Game Space |
| ! Spaces | `bonus_chance` | landed on the most ! Spaces | Chance |
| Mushroom Spaces | `bonus_mushroom` | landed on the most Mushroom Spaces | Mushroom |
| Bowser Spaces | `bonus_bowser` | landed on the most Bowser Spaces | Bowser |

All of them are text.

## Spaces

### Extra Spaces

Id: `extra_spaces`, off by default.

Turns some of a board's Blue Spaces into other kinds of space. Each setting is how much of the board should be that
type, counting every space a player can land on, including the board's own spaces of that type. For example, 0.15 Red
Spaces on a board with 100 such spaces makes 15 of them Red Spaces: if the board already has 6, 9 Blue Spaces become Red
Spaces. Only Blue Spaces are changed, and only up to the fraction (a board that already has more of a type keeps them).
Star Spaces are never changed.

The spaces are chosen when a game starts on a board and stay for the whole game, through save states. A new game picks
new ones.

Changed spaces work like the board's own: landing on one counts towards that type's bonus star and colors the
player's panel. A changed ! Space starts Chance Time. A changed ? Space counts as a ? Space but has no board happening,
since each board's happenings belong to particular spaces.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Red Spaces | `red_space_ratio` | percentage, 0% to 100% | 0% |
| Minigame Spaces | `minigame_space_ratio` | percentage, 0% to 100% | 0% |
| ? Spaces | `happening_space_ratio` | percentage, 0% to 100% | 0% |
| ! Spaces | `chance_space_ratio` | percentage, 0% to 100% | 0% |
| Mushroom Spaces | `mushroom_space_ratio` | percentage, 0% to 100% | 0% |
| Bowser Spaces | `bowser_space_ratio` | percentage, 0% to 100% | 0% |

## Minigames

### No Repeated Minigames

Id: `prevent_repeat_minigames`, off by default.

Plays every minigame of a kind before any of them is played again. Each kind of minigame (4-player, 1 vs 3, 2 vs 2,
and the 1-player games of Minigame Spaces) goes through all of its minigames in a random order before starting again.
A minigame played recently doesn't come up again soon after the order starts again either. The roulette still shows
several minigames, but always stops on the next one. Each new game starts a new order.

The Game Mods choose the minigame themselves, so the game's own rules for it are skipped. Among them is the one that
avoids minigames needing more coins than players have.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Blocked Minigames | `blocked_minigames` | choices: any of the minigames below | none |

A blocked minigame is never played: it can still appear on the roulette, but the roulette never stops on it. If every
minigame of a kind is blocked, all of that kind are played. The blocked minigames only matter while this feature is
on.

| Kind | Minigames |
|------|------------|
| 4-Player | Buried Treasure, Treasure Divers, Hot Bob-omb, Musical Mushroom, Crazy Cutter, Face Lift, Balloon Burst, Coin Block Blitz, Skateboard Scamper, Box Mountain Mayhem, Platform Peril, Mushroom Mix-Up, Grab Bag, Bumper Balls, Tipsy Tourney, Bombs Away, Slot Car Derby, Mario Bandstand, Shy Guy Says, Cast Aways, Key-pa-Way, Running of the Bulb, Hot Rope Jump, Hammer Drop |
| 1 vs 3 | Pipe Maze, Bash 'n' Cash, Bowl Over, Coin Block Bash, Tightrope Treachery, Crane Game, Piranha's Pursuit, Tug o' War, Paddle Battle, Coin Shower Flower |
| 2 vs 2 | Bobsled Run, Desert Dash, Bombsketball, Handcar Havoc, Deep Sea Divers |
| 1-player (Minigame Spaces) | Memory Match, Slot Machine, Shell Game, Ghost Guess, Pedal Power, Whack-a-Plant, Ground Pound, Teetering Towers, Knock Block Tower, Limbo Dance |

## Bingo

The other features here need [Connect to Bingo](#connect-to-bingo) on, connected to a game on
[Mario Party Bingo](https://mp.bingo/).

### Connect to Bingo

Id: `connect_to_bingo`, off by default.

Connects to a game on [Mario Party Bingo](https://mp.bingo/), at its address. While connected, the game sends each
player's character, coins, stars, panel color (blue or red, for the minigame teams), whether they're a computer, and
the current turn, so the bingo page can show them. If it can't connect, or the connection drops, it tries again every 5
seconds. It also receives the bingo cards, which some features use (such as [Rank by Bingo
Score](#rank-by-bingo-score)), and corrections from the bingo game's admins, who can set a player's character, coins and
stars.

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
coins, stars, panel color and whether they're a computer. It changes nothing in the game.
