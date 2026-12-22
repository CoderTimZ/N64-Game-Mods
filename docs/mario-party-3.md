# Mario Party 3

The features of the `marioparty3` package (Game Mods - Mario Party 3), for the US version of Mario Party 3. Turn them
on in RMG's Game Mods dialog (right-click the game, then "Edit Mod Settings"), and set their settings there. The ids are the
ones in the package's section of `mupen64plus.cfg`.

The package also works with custom boards made with PartyPlanner64 (any ROM named `MarioParty3`). The features check
that the game's main code is the US version's, and stay off, with a warning in the log, where it isn't.

| Feature | Id | Default |
|---------|----|---------|
| [Set Characters](#set-characters) | `configured_characters` | off |
| [Team Scores](#team-scores) | `team_scores` | off |
| [Team Minigames](#team-minigames) | `team_minigames` | off |
| [Last Place Rolls Twice](#last-place-rolls-twice) | `last_place_double_roll` | off |
| [Team Control](#team-control) | `team_control` | off |
| [Widescreen](#widescreen) | `widescreen` | off |
| [Sharper Board Maps](#sharper-board-maps) | `sharper_custom_board_maps` | off |
| [Player Faces on the Full Map](#player-faces-on-the-full-map) | `map_player_faces` | off |
| [Reverse Mushroom Choice at Junctions](#reverse-mushroom-choice-at-junctions) | `reverse_junctions` | off |
| [Turn Counter](#turn-counter) | `turn_counter` | on |
| [Duels on Any Turn](#duels-on-any-turn) | `always_duel` | off |
| [Random Bonus Stars](#random-bonus-stars) | `random_bonus` | off |
| [No Repeated Minigames](#no-repeated-minigames) | `prevent_repeat_minigames` | off |
| [Enhanced Taunts](#enhanced-taunts) | `enhanced_taunts` | off |
| [Random Chance Time Order](#random-chance-time-order) | `random_chance_order` | off |
| [Items on the Final Turn](#items-on-the-final-turn) | `items_on_final_turn` | off |
| [Extra Spaces](#extra-spaces) | `extra_spaces` | off |
| [Lucky Spaces](#lucky-spaces) | `lucky_spaces` | off |
| [Reveal Hidden Blocks](#reveal-hidden-blocks) | `reveal_hidden_blocks` | off |
| [Double-Coin Minigames](#double-coin-minigames) | `double_coin_minigames` | off |
| [M.P.I.Q. Permadeath](#mpiq-permadeath) | `mpiq_permadeath` | off |
| [Final Results Stay](#final-results-stay) | `final_results_do_not_proceed` | off |
| [Better Last Five Turns Present](#better-last-five-turns-present) | `improve_last_five_turns_bonus` | off |
| [Single-Use Battle Spaces](#single-use-battle-spaces) | `single_use_battle_spaces` | off |
| [Unlock Everything](#unlock-everything) | `unlock_everything` | off |
| [Map Scroll Speed](#map-scroll-speed) | `map_scroll_speed` | off |
| [No Black Bars on the Board](#no-black-bars-on-the-board) | `no_board_black_bars` | off |
| [Item Minigame Variety](#item-minigame-variety) | `increase_item_game_variety` | off |
| [Toad's Shop Chance](#toads-shop-chance) | `toad_shop_chance` | off |
| [No Early Wacky Watch](#no-early-wacky-watch) | `replace_wacky_watch` | off |
| [Start the Next Board](#start-the-next-board) | `auto_start_next_board` | off |
| [Balance Super Hard Computers](#balance-super-hard-computers) | `balance_super_hard_cpu` | off |
| [Chance Time Swaps](#chance-time-swaps) | `chance_swap_instead_of_transfer` | off |
| [Chance Time Outcomes](#chance-time-outcomes) | `chance_prize_replace` | off |
| [Rank by Bingo Score](#rank-by-bingo-score) | `rank_players_by_bingo_score` | off |
| [Random Item Shop Stock](#random-item-shop-stock) | `random_item_shop_rank_and_phase` | off |
| [Fair Randomness](#fair-randomness) | `uniform_random_targets` | off |
| [Battle Coin Distribution](#battle-coin-distribution) | `battle_coin_distribution` | off |
| [Chance Time with the Same Characters](#chance-time-with-the-same-characters) | `chance_time_fix` | on |
| [Bingo Names in the Game](#bingo-names-in-the-game) | `bingo_player_names` | off |
| [Mario Party Superstars Minigames](#mario-party-superstars-minigames) | `superstars_minigames` | off |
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
| Waluigi | `team_waluigi` | choice, as Mario | No Team |
| Daisy | `team_daisy` | choice, as Mario | No Team |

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
| Player 1 | `character_1` | choice: Any, Mario, Luigi, Peach, Yoshi, Wario, DK, Waluigi, Daisy | Any |
| Player 2 | `character_2` | choice, as Player 1 | Any |
| Player 3 | `character_3` | choice, as Player 1 | Any |
| Player 4 | `character_4` | choice, as Player 1 | Any |

Any leaves the player's character to the game.

### Enhanced Taunts

Id: `enhanced_taunts`, off by default.

Plays a character voice when a player presses a button by itself. During a game, a human player pressing one of these
buttons on its own plays their character saying:

| Button | Voice |
|--------|-------|
| L | taunt |
| D-pad Right | being chosen |
| D-pad Left | getting an item |
| D-pad Down | winning a star |
| D-pad Up | winning a minigame |
| C-Right | despair |
| C-Left | despair (another) |
| C-Down, C-Up | losing a minigame |

## Team play

These use the [Teams](#teams) setting.

### Team Scores

Id: `team_scores`, off by default.

Teammates share their coins and stars. Whenever a player gains or loses coins or stars, their teammates get the same
total, so each team has one shared wallet. This covers the board, Chance Time, Bowser's events, the Last Five Turns
event, the results of minigames, Battles and Game Guy minigames, and the bonus stars. Each team also shares the Coin
Star record (most coins held at once); the other bonus star records stay per player.

- **Duels** can't be against a teammate.
- **Battles:** each team pays into the pot once.
- **Chance Time** between teammates changes nothing.
- **Boo** can't steal from the player's teammates.
- **Bonus stars** go to teams: a team gets each bonus star once when any of its players wins it (teammates tied for
  one get it once), and teammates finish with the same number of stars.
- **Bowser's** Coin Potluck and Bowser Revolution work as usual (each change isn't counted twice).
- **Bingo corrections** to a player's coins or stars apply to their teammates too.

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

### Turn Counter

Id: `turn_counter`, on by default.

Shows the turn number ("current / total") at the top of the board, between the top players' panels. It's hidden while
the pause menu is open.

### Duels on Any Turn

Id: `always_duel`, off by default.

Lets duels happen on any turn. The game's other conditions for a duel, such as having coins to wager, still apply.

### Last Place Rolls Twice

Id: `last_place_double_roll`, off by default.

From turn 2, a player in last place (fewest stars, then fewest coins; players tied for last all get it) hits two dice
blocks instead of one. A Golden Mushroom still gives three. Computer players get it too.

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

### Fair Randomness

Id: `uniform_random_targets`, off by default.

Makes the game's random choices of a player equally likely for every player, instead of favoring the leader. This
covers the Warp Block and the other items that pick a random player, and the computer players' choices that use the
same pick. Boo's "random" option picks equally among the opponents who have something to steal. It also fixes the
game's own mistake there: a random coin steal always took from the lowest-placed opponent with coins.

A Golden Mushroom's first two dice also match only by chance, as often as any two dice do. The game makes them match 1
time in 10 (1 in 6 once someone has rolled three 7s), on top of that.

### Reverse Mushroom Choice at Junctions

Id: `reverse_junctions`, off by default.

Lets a player who uses a Reverse Mushroom on a space where paths join choose which way to go back. Where paths join, a
player walking backward through the space is asked which way to go. But in the game, a player who uses a Reverse
Mushroom while standing on it isn't asked: they go back the way they came, or, if a reverse move ended them there, the
way the board picks.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| When | `reverse_junctions_mode` | choice: Double Reverse, Always | Double Reverse |

- **Double Reverse:** a player chooses the way back whenever the way they came isn't clear, that is, unless they walked
  forward onto the space themselves and haven't moved since. A player whose Reverse Mushroom move ended there is asked
  when they use another one, and so is a player who was put there by a board's event. A Warp Block swaps the two
  players' ways too: a player swapped onto a space the other player walked onto goes back the way that player came.
  Boards made with PartyPlanner64 since it asks at joins by itself already work this way, so there this does nothing.
- **Always:** a player who uses a Reverse Mushroom on a space where paths join always chooses the way back, even if they
  got there walking forward.

Only spaces where paths join ask: where the path forks forward, there's only one way back. A player already walking
backward without a Reverse Mushroom (turned around at a closed gate) isn't asked: the Reverse Mushroom turns them
forward. Computer players choose their way as the board has them choose when walking through the space. It works on the
original boards and on boards made with PartyPlanner64, older or newer.

### Start the Next Board

Id: `auto_start_next_board`, off by default.

Starts a new game on the next board when a game ends. After the final results, the next board starts instead of
returning to the castle grounds, in this order: Chilly Waters, Deep Bloober Sea, Spiny Desert, Woody Woods, Creepy
Cavern, Waluigi's Island, then Chilly Waters again. It starts like any new game, with the same players and settings:
everyone has the usual starting coins and no stars or items, and the features start over too (such as Lucky Spaces and
the minigame order).

### Final Results Stay

Id: `final_results_do_not_proceed`, off by default.

Keeps the final results on screen until a player presses A and Z together.

### Unlock Everything

Id: `unlock_everything`, off by default.

Unlocks the minigames, the Super Hard computer level and Waluigi's Island. The save file isn't changed: turning the
feature off locks them again.

## Items

### Items on the Final Turn

Id: `items_on_final_turn`, off by default.

Keeps Item Spaces and shops working on the final turn: Item Spaces, the Item Shops and Toad's shop work as they do on
the turns before it.

### Random Item Shop Stock

Id: `random_item_shop_rank_and_phase`, off by default.

Makes the Item Shops' stock independent of the player's place and how far into the game it is. What a shop sells, and
what an Item Bag bought there holds, depend on the stage of the game (early, middle or late) and the player's place.
With this feature, each visit uses a random place (1st to 4th, all equally likely) and the stage of a random turn of the
game, so each stage is as likely as the share of turns it covers. The shop's stock and its Item Bag use the same ones.

### Item Minigame Variety

Id: `increase_item_game_variety`, off by default.

Makes the item minigames offer 5 different random items. The items are any of the common items: never the Koopa Kard,
Barter Box, Lucky Charm or Wacky Watch.

### Toad's Shop Chance

Id: `toad_shop_chance`, off by default (the game's own chance).

How likely a shop is to be Toad's rather than Baby Bowser's.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Chance | `toad_chance` | percentage, 0% to 100% | 50% |

0 makes every shop Baby Bowser's, 1 every shop Toad's.

### No Early Wacky Watch

Id: `replace_wacky_watch`, off by default.

Replaces Wacky Watches with other rare items until near the end of the game. A Wacky Watch a player gets while more
than the set number of turns remain, counting the current one, becomes a Koopa Kard, Barter Box or Lucky Charm instead.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Turns | `replace_wacky_watch_before_remaining_turns` | whole number, 0 to 50 | 5 |

Wacky Watches are allowed only when this many turns or fewer remain: 5 allows them in the last 5 turns.

## Chance Time

### Chance Time with the Same Characters

Id: `chance_time_fix`, on by default.

Chance Time picks two different players when two players are the same character. The game picks by character, so it
could pick the wrong one, or the same player twice.

### Random Chance Time Order

Id: `random_chance_order`, off by default.

Chance Time's three blocks stop in a random order, with every order equally likely. The game's own order is random
too, but it favors some orders over others.

### Chance Time Swaps

Id: `chance_swap_instead_of_transfer`, off by default.

Makes Chance Time's "all coins" and "all stars" outcomes swap the two players' totals. Instead of one player giving all
their coins or stars to the other, the two players exchange totals. The messages say so. It applies to the outcome after
[Chance Time Outcomes](#chance-time-outcomes) has replaced it, so an outcome replaced with an "all coins" or "all stars"
one swaps too.

### Chance Time Outcomes

Id: `chance_prize_replace`, off by default.

Replaces Chance Time outcomes with others: each outcome becomes the one set here. Each setting is a choice of All
coins, 30 coins, 20 coins, 10 coins, 1 coin, All stars, 3 stars, 2 stars or 1 star, and its default is the outcome
itself (no change). For example, setting All stars to 1 star and All coins to 30 coins makes those outcomes milder.

| Setting (the outcome) | Id | Default |
|-----------------------|----|---------|
| All Coins | `chance_prize_coins_all` | All Coins |
| 30 Coins | `chance_prize_coins_30` | 30 Coins |
| 20 Coins | `chance_prize_coins_20` | 20 Coins |
| 10 Coins | `chance_prize_coins_10` | 10 Coins |
| 1 Coin | `chance_prize_coins_1` | 1 Coin |
| All Stars | `chance_prize_stars_all` | All Stars |
| 3 Stars | `chance_prize_stars_3` | 3 Stars |
| 2 Stars | `chance_prize_stars_2` | 2 Stars |
| 1 Star | `chance_prize_stars_1` | 1 Star |

## Bonus stars

### Random Bonus Stars

Id: `random_bonus`, off by default.

Replaces the end-of-game bonus stars (the Minigame, Coin and Happening Stars) with 3 chosen at random. The stars are
picked when the bonus stars are given out, from those with a name here that at least one player has done anything
towards (if fewer than 3 qualify, from all of them). The announcements name each star and what it was for, and ties
work as usual. If fewer than 3 stars have a name, the game's own bonus stars are used. It only matters in games played
with bonus stars on.

Each setting is the name of a bonus star, shown in the game as "the *name* Star". Leave a name empty to stop that star
being picked. Keep names short (the message windows are small). Letters the game's font doesn't have are shown as `?`.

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
| Game Guy Spaces | `bonus_game_guy` | landed on the most Game Guy Spaces | Gambling |
| Lucky Spaces | `bonus_lucky` | landed on the most Lucky Spaces (with [Lucky Spaces](#lucky-spaces) on) | Lucky |

All of them are text.

### Better Last Five Turns Present

Id: `improve_last_five_turns_bonus`, off by default.

Makes the Last Five Turns event's present for the predicted winner always coins: 10, 20 or 30 (20 is the most likely),
never Baby Bowser or Whomp.

## Spaces

### Adding a space type in Lua

Require version 2 of this package in your manifest with `requires = {{"marioparty3", version = 2}}`.
Register the type when your feature module loads, before setup. A feature that doubles the usual coin award on
10% of Blue Spaces can be this small.

```lua
local name = ...
local spaces = require "marioparty3.mp3_extra_spaces"

spaces.register_type {
  name = name,
  texture = asset("double.rgba"),
  ratio = 0.10,
  on_coins = function(space, player, amount)
    return amount * 2
  end,
}

return {}
```

Put a 32 × 32 texture in `assets/double.rgba` with four bytes per pixel in red, green, blue, alpha order.
Use a stable unique name such as the full module name from `...`. Append a suffix for a second type from the same
module. The shared renderer assigns numeric IDs in a deterministic order, reserving the old Lucky and gold IDs.
During gameplay, `spaces.type_id(name)` gives the current ID and `spaces.get(i)` gives the assignment at index
`i`. Save names if you need persistent references. A save loaded without a type leaves those spaces blue.

The ratio is a fraction from 0 to 1 of the board's Blue Spaces. Types draw from the available spaces in order
after Extra Spaces. An existing assignment stays put, so use a fresh board to test a new type. The board keeps
the native Blue Space for movement, events and minigame colours. The renderer handles textures, the map,
hidden block placement, save states and rollback.

The callbacks below are optional. Space and player indices start at zero. Returning nothing keeps the normal result.

| Callback | Result |
| --- | --- |
| `on_land(space, player)` | Run custom logic. Optionally return `game.SPACE.BLUE`, `game.SPACE.RED` or `game.SPACE.ITEM` from `local game = require "marioparty3"` to choose the landing event. |
| `on_coins(space, player, amount)` | Return a replacement coin award. The normal Blue Space award already includes the last-turn multiplier. |
| `on_count(space, player)` | Return true if your feature counted this landing and wants to suppress the Blue Space count. |
| `on_visitor(space, player)` | For an Item Space event, return 0 or 1 to select the visitor. |

See [Lucky Spaces](../marioparty3/lucky_spaces.lua) for an example using all four callbacks.

### Extra Spaces

Id: `extra_spaces`, off by default.

Turns some of a board's Blue Spaces into other kinds of space. Each setting is how much of the board should be that
type, counting every space a player can land on, including the board's own spaces of that type. For example, 0.1 Item
Spaces on a board with 80 such spaces makes 8 of them Item Spaces: if the board already has 5, 3 Blue Spaces become
Item Spaces. Only Blue Spaces are changed, and only up to the fraction (a board that already has more of a type keeps
them). Star Spaces are never changed.

The spaces are chosen when a game starts on a board and stay for the whole game, through save states. A new game picks
new ones.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Red Spaces | `red_space_ratio` | percentage, 0% to 100% | 0% |
| ? Spaces | `happening_space_ratio` | percentage, 0% to 100% | 0% |
| ! Spaces | `chance_space_ratio` | percentage, 0% to 100% | 0% |
| Item Spaces | `item_space_ratio` | percentage, 0% to 100% | 0% |
| Bank Spaces | `bank_space_ratio` | percentage, 0% to 100% | 0% |
| Battle Spaces | `battle_space_ratio` | percentage, 0% to 100% | 0% |
| Bowser Spaces | `bowser_space_ratio` | percentage, 0% to 100% | 0% |
| Game Guy Spaces | `game_guy_space_ratio` | percentage, 0% to 100% | 0% |

With all its settings at 0 (the default), it changes nothing. A setting above 0 here, or [Lucky Spaces](#lucky-spaces)
or [Reveal Hidden Blocks](#reveal-hidden-blocks) on, also moves the hidden blocks (the Item, Coin and Star blocks) to
random Blue Spaces that aren't Lucky Spaces.

### Lucky Spaces

Id: `lucky_spaces`, off by default.

Turns some of a board's Blue Spaces into Lucky Spaces. Lucky Spaces have their own picture, on the board and the map,
and landing on one either works as an Item Space or gives more coins than a Blue Space:

- **An Item Space**, with the Item chance: Toad's or Baby Bowser's item event, equally likely.
- **Coins** otherwise: 7, 10, 12, 15 or 20 at random, or 12, 15 or 20 when a Blue Space would give 6 coins instead of
  3.

Landing on a Lucky Space doesn't count as a Blue Space for the Blue bonus star, and counts for the Lucky bonus star
instead. At the end of the game, the detailed results (Start, at the final results) have a Lucky Spaces column after
Blue Spaces, with how many Lucky Spaces each player landed on.

Lucky Spaces are chosen with the [extra spaces](#extra-spaces), from the Blue Spaces those leave, and stay for the
whole game in the same way. Hidden blocks are never on a Lucky Space.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Lucky Spaces | `lucky_space_ratio` | percentage, 0% to 100% | 25% |
| Item Chance | `lucky_space_item_chance` | percentage, 0% to 100% | 33.3% |

Lucky Spaces is the fraction of the board's Blue Spaces that become Lucky Spaces. Item chance is the chance that a
Lucky Space works as an Item Space instead of giving coins: 0 always gives coins, 1 always works as an Item Space.

### Reveal Hidden Blocks

Id: `reveal_hidden_blocks`, off by default.

Shows where the hidden blocks are near the end of the game: the spaces with the hidden Item, Coin and Star blocks are
shown in gold. The blocks still work as usual.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Turns | `reveal_hidden_blocks_on_remaining_turns` | whole number, 1 to 50 | 1 |

When this many turns or fewer remain, counting the current one, the blocks are shown: 1 on the final turn only, 5 in
the last 5 turns.

### Single-Use Battle Spaces

Id: `single_use_battle_spaces`, off by default.

Turns a Battle Space into a Blue Space once a battle has been played on it. The Blue Space stays for the rest of the
game, and the other changed spaces (like Lucky Spaces) never take it. A battle the roulette makes worth 0 coins is
cancelled, and leaves the Battle Space as it is.

## Minigames

### No Repeated Minigames

Id: `prevent_repeat_minigames`, off by default.

Plays every minigame of a kind before any of them is played again. Each kind of minigame chosen by a roulette
(4-player, 1 vs 3, 2 vs 2, Battle and duel) goes through all of its minigames in a random order before starting again.
A minigame played recently doesn't come up again soon after the order starts again either. The roulette still shows
several minigames, but always stops on the next one. Minigames you haven't unlocked yet are included. It works on the
Party mode boards, not in Duel mode.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Blocked Minigames | `blocked_minigames` | choices: any of the minigames below | none |

A blocked minigame is never played: it can still appear on a roulette, but the roulette never stops on it. If every
minigame of a kind is blocked, all of that kind are played. The blocked minigames only matter while this feature is
on. Item, Game Guy and other special minigames can't be blocked.

| Kind | Minigames |
|------|------------|
| 4-Player | Treadmill Grill, Toadstool Titan, Aces High, Bounce 'n' Trounce, Ice Rink Risk, Chip Shot Challenge, Parasol Plummet, Messy Memory, Picture Imperfect, Mario's Puzzle Party, The Beat Goes On, M.P.I.Q., Curtain Call, Water Whirled, Frigid Bridges, Awful Tower, Cheep Cheep Chase, Pipe Cleaners, Snowball Summit, Rockin' Raceway |
| 1 vs 3 | Hand, Line and Sinker, Coconut Conk, Spotlight Swim, Boulder Ball, Crazy Cogs, Hide and Sneak, Ridiculous Relay, Thwomp Pull, River Raiders, Tidal Toss |
| 2 vs 2 | Eatsa Pizza, Baby Bowser Broadside, Pump, Pump and Away, Hyper Hydrants, Picking Panic, Cosmic Coaster, Puddle Paddle, Etch 'n' Catch, Log Jam, Slot Synch |
| Battle | Locked Out, All Fired Up, Stacked Deck, Three Door Monty, Merry-Go-Chomp, Slap Down, Storm Chasers, Eye Sore |
| Duel | Vine With Me, Popgun Pick-Off, End of the Line, Bowser Toss, Baby Bowser Bonkers, Motor Rooter, Silly Screws, Crowd Cover, Tick Tock Hop, Fowl Play |

### Double-Coin Minigames

Id: `double_coin_minigames`, off by default.

Doubles the coins from the minigame of every fifth turn. On turns 5, 10, 15 and so on, a message announces a bonus
minigame, and the end-of-round minigame's coins are doubled. Battle, duel and Game Guy results aren't doubled.

### Battle Coin Distribution

Id: `battle_coin_distribution`, off by default (the game's own: 70% to 1st, 30% to 2nd).

How a Battle minigame's pot is shared out by place. Each setting is the fraction of the pot for that place.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| 1st | `battle_coins_1st` | percentage, 0% to 100% | 70% |
| 2nd | `battle_coins_2nd` | percentage, 0% to 100% | 30% |
| 3rd | `battle_coins_3rd` | percentage, 0% to 100% | 0% |
| 4th | `battle_coins_4th` | percentage, 0% to 100% | 0% |

The fractions can't add up to more than 1; if they do, the log shows an error and the game's own are used. Anything
left over goes where the game puts a battle's leftover coins. Players tied for a place share its coins, and a place
nobody finished in gives its share to the place above it.

### Balance Super Hard Computers

Id: `balance_super_hard_cpu`, off by default.

Makes Super Hard computer players easier in the minigames where they're hardest to beat. In these minigames, a Super
Hard computer plays at a lower level:

- Normal: Toadstool Titan
- Hard: Baby Bowser Broadside, Hyper Hydrants, The Beat Goes On, Cheep Cheep Chase, Popgun Pick-Off, Bowser Toss,
  Silly Screws

In Log Jam, a computer teamed with a human makes mistakes like one teamed with a computer. Without this, a human's
computer partner never presses a wrong button, at any level.

In Slot Synch, a computer teamed with a human plays at its level, like one teamed with a computer: its level sets how
quickly it stops and how often it misses. It aims for +3, or for the human's symbol once the human has stopped, unless
that's -1 (then it stays off -1, so the round scores nothing). Without this, a human's computer partner never misses,
and stops on whatever symbol the human stopped on, even -1.

### M.P.I.Q. Permadeath

Id: `mpiq_permadeath`, off by default.

In M.P.I.Q., a player who answers wrong stays out for the rest of the minigame. Normally a wrong answer only locks a
player out of that question. If all four players are locked out, they're all let back in.

## Bingo

The other features here need [Connect to Bingo](#connect-to-bingo) on, connected to a game on
[Mario Party Bingo](https://mp.bingo/).

### Connect to Bingo

Id: `connect_to_bingo`, off by default.

Connects to a game on [Mario Party Bingo](https://mp.bingo/). While connected, the game sends each
player's character, coins, stars, items, panel color (blue or red, for the minigame teams), whether they're a
computer, and the current turn, so the bingo page can show them. If it can't connect, or the connection drops, it tries
again every 5 seconds. It also receives the bingo cards, which some features use (see [Bingo](#bingo)), and corrections
from the bingo game's admins, who can set a player's character, coins, stars and items.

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

### Bingo Names in the Game

Id: `bingo_player_names`, off by default.

In the game itself, calls each player by their bingo card's name instead of their character's name. Wherever the game
names a character (in messages, menus, the duel opponent list and the minigame help), it shows the name of that
character's bingo card, in the character's color. A card named "CPU" shows the character's name. A name the game grays
out (like a player who can't be chosen in a menu) stays gray. It changes nothing on the bingo page.

### Mario Party Superstars Minigames

Id: `superstars_minigames`, off by default.

Plays the minigames in Mario Party Superstars instead. The 4-player, 1 vs 3, 2 vs 2, Battle and duel roulettes show
Mario Party Superstars minigames, going through all of each kind before repeating, as [No Repeated
Minigames](#no-repeated-minigames) does. Battles use the 4-player minigames other than the coin minigames, in the
same order as the 4-player roulette. A roulette shows at most one coin minigame (in yellow) and one Bowser minigame
(in red). Duels between two humans show three Superstars choices. If either duelist is a CPU, the game plays
a Mario Party 3 duel without waiting for bingo results. Item, Game Guy and special minigames stay Mario Party 3's.

When the roulette stops, the game tells the players which minigame to play in Mario Party Superstars, and who's on
which side, then waits. Enter the results on the bingo page, and the game carries on with them:

- **4-player, 1 vs 3 and 2 vs 2:** each player's coins, shown on the usual results screen.
- **Battle:** each player's place; the pot is shared out as usual (or by the [Battle Coin
  Distribution](#battle-coin-distribution)).
- **Duel:** the winner, or a tie.

| Setting | Id | Type | Default |
|---------|----|------|---------|
| Blocked Minigames | `blocked_superstars_minigames` | choices: any of the minigames below | none |

Blocked Minigames work as in No Repeated Minigames: a blocked one can still appear on the roulette, but the roulette
never stops on it, and if every minigame of a kind is blocked, all of that kind are played. Coin minigames are marked
(coin), Bowser minigames (Bowser).

| Kind | Minigames |
|------|------------|
| 4-Player | Mushroom Mix-Up, Bombs Away, Shy Guy Says, Crazy Cutters, Tipsy Tourney, Face-Lift (Bowser), Hammer Drop (coin), Cast Aways (coin), Dizzy Dancing, Bumper Balls, Hot Rope Jump, Tread Carefully, Bumper Balloon Cars, Sneak 'n' Snore, Mecha Marathon, Slot-Car Derby, Bowser's Big Blast, Roll Call, Honeycomb Havoc, Snowball Summit, Ice-Rink Risk, Bounce 'n' Trounce, Storm Chasers, Mush Pit, Cheep Cheep Chase, Chip-Shot Challenge, Rockin' Raceway, Messy Memory, Parasol Plummet (coin), Trace Race, Booksquirm, Paths of Peril, Dinger Derby, Leaf Leap, Pushy Penguins, Coney Island, Bill Blasters, Night-Light Fright, Later Skater, Catch You Letter, Trap Ease Artist, What Goes Up..., Snow Whirled, Dark 'n' Crispy (Bowser), Pit Boss (Bowser), X-Ray Payday (coin), Monty's Revenge, The Final Countdown, Pokey Pummel, Manor of Escape, Goomba Spotting, Flash Forward, Rapid River Race |
| 1 vs 3 | Piranha's Pursuit, Tug o' War, Archer-ival, Look Away, Quicksand Cache (coin), Tidal Toss, Boulder Ball, Coconut Conk, Spotlight Swim, Hide-and-Sneak, River Raiders (coin), GOOOOOOOAL!!, Money Belts (coin), Squared Away, Tube It or Lose It, Pogo-a-Go-Go, Tackle Takedown, Skewer Scurry |
| 2 vs 2 | Bobsled Run, Handcar Havoc, Dungeon Dash, Speed Hockey, Balloon Burst, Cake Factory, Sky Pilots, Etch 'n' Catch, Picking Panic, Eatsa Pizza, Puddle Paddle (coin), Dungeon Duos, Revers-a-Bomb, Burnstile, Rocky Road, Cashapult (coin), Paint Misbehavin', Winner or Dinner (coin) |
| Duel | Ticktock Hop, Vine with Me, Motor Rooter, Mass Meteor, Spin Doctor |

## Display

### Widescreen

Id: `widescreen`, off by default.

Plays the game in 16:9 widescreen. The game draws a 424x240 picture instead of 320x240: the board, minigames and menus
show more to the sides, with the HUD moved to fit (like the players' panels, in the corners on the board). Set the video
plugin to stretch the picture to 16:9, or it's squeezed into 4:3. It needs the Expansion Pak (on by default in RMG).

It also works with custom boards made with PartyPlanner64.

The feature takes effect when the game boots, so restart the game after changing it, and don't load save states made
with it set the other way.

#### Credits

This feature is an adaptation of [gamemasterplc's widescreen patch for Mario Party
3](https://www.youtube.com/watch?v=DME9IiB77fg), licensed under the [Creative Commons Attribution license (CC BY
3.0)](https://creativecommons.org/licenses/by/3.0/). The patch changes the ROM; the Game Mods make its changes as the
game runs ([`widescreen.lua`](../marioparty3/widescreen.lua) and
[`widescreen_tables.lua`](../marioparty3/widescreen_tables.lua)). What's changed from the patch:

- The background images the patch widened are made from the game's own images as they're loaded (their sides extended,
  tiled or mirrored, or the image stretched or zoomed), instead of being the patch's. Most are close to the patch's;
  a few the patch partly redrew are simpler here, like the castle's hills and the clouds in two minigame backgrounds,
  and one board picture, which is stretched.
- Memory is laid out so that it also works with custom boards (the patch's framebuffers and depth buffer are where they
  keep their main heap).
- Some of the patch's changes were made to the instruction next to the one intended, or with the wrong register, which
  broke a store, a call or a load there (most of them in the Minigame Room). They're made where they were meant to be.
- The patch's changes to ROM offsets (for its own file system) and two changes that aren't for widescreen aren't made.
- A few values the patch missed are moved too, like where an item being bought appears on the board.
- The detailed results (Start, at the final results) scroll to their last column (Game Guy Spaces), which the patch
  never showed.
- The night sky at the end of a game (where the results are announced) fills the wider screen.

### Sharper Board Maps

Id: `sharper_custom_board_maps`, off by default.

On original and PartyPlanner64 boards, press Z on a turn to see the current board background at 640x480.
This replaces the original boards' hand-drawn maps and PartyPlanner64's 320x240 copies. If the board changes
backgrounds between turns, the map follows along, including the seasons in Seasonal Woodland.

Requires the Expansion Pak. The extra detail is visible when the emulator renders above the N64's resolution.
On original and PartyPlanner64 boards, the game uses its own tile decoders to prepare the sharper map
while you play. Visible board tiles take priority. Opening the map early, changing backgrounds or loading
an older save state can leave some work to finish when you press Z. If a custom board has too little
free memory to keep a map ready, the game builds it on demand.

### Player Faces on the Full Map

Id: `map_player_faces`, off by default.

Replaces the four corner labels on the full map (Z) with each player's face near their space. The selected
player's background flashes red and the others stay blue. Each line points to the center of the player's
space, even when several players share it. The game looks for nearby room clear of spaces, board icons and
other faces. This option works with or without [Sharper Board Maps](#sharper-board-maps).

## AI Players and Automatic Marking

These two features are off by default. Use RMG with Game Mods API 9 or later. Start the Mario Party AI match server before enabling either feature. The default server runs on the same machine as RMG. In netplay only the host connects to the match server.

On the Bingo tab, enable **Connect to Mario Party AI Server** and set **Server Address** once (default `ws://127.0.0.1:8770`). Use the server's host and port for LAN games.

- **AI Players** connects to `/decide`. Choose a service, model and effort for all CPUs or customize individual characters. Untimed decisions wait for answers, including minigame difficulty. Timed decisions keep the game's deadline.
- **Automatic Marking** sends gameplay events to `/log`. Set the room address in Connect to Bingo for automatic marks. Without a room the match server only records the game.

Leave API Keys blank to use credentials configured on the server. RMG masks keys in the dialog and excludes both fields from shared netplay settings. Keys entered here are saved in RMG's settings file and sent to the chosen match server. Use a server you trust.

When upgrading from standalone copies, remove the old `UserGameMods/ai_decide` and `UserGameMods/event_log` packages. Enable the features and reselect your AI settings in Mario Party 3. The shared server address stays in place.
