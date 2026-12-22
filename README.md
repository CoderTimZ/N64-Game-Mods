# N64 Game Mods

Game Mods that add options and fixes to Mario Party 1, 2 and 3 and Mario Golf 64, and connect the Mario Party games to
the [Mario Party Bingo](https://mp.bingo/) website.

They're Lua packages for [CoderTimZ's fork of RMG](https://github.com/CoderTimZ/RMG) (Rosalie's Mupen GUI), which runs
them alongside the game: they watch and change the game as it runs. They don't work with other emulators.

| Game | Package | Documentation |
|------|---------|---------------|
| Mario Party (US) | `marioparty1` | [Mario Party 1](docs/mario-party-1.md) |
| Mario Party 2 (US) | `marioparty2` | [Mario Party 2](docs/mario-party-2.md) |
| Mario Party 3 (US) | `marioparty3` | [Mario Party 3](docs/mario-party-3.md) |
| Mario Golf (US) | `mariogolf64` | [Mario Golf 64](docs/mario-golf-64.md) |

`mp_lib` isn't a game's package: it's the code the three Mario Party packages share. `lib/` has the standard
library modules every package can use (`rmg.json`, `rmg.random`, `rmg.math` and `rmg.test`).

The Game Mods work with the US versions of the games: they rely on where things are in those versions' memory. Custom
Mario Party boards made with PartyPlanner64, and Mario Golf ROMs built from its decomp, work too (see each game's page).

## What they do

Most features are off until you turn them on, so the games play as normal. Some of what they can do:

- **Teams:** play 2 vs 2, with teammates sharing coins and stars, team minigames, and a human controlling their
  computer teammate too.
- **Bingo:** send each player's coins, stars and items to a game on [mp.bingo](https://mp.bingo/), rank the final
  results by bingo score, and (in Mario Party 3) show the players' bingo names and have the roulettes pick Mario Party
  Superstars minigames.
- **Spaces, bonus stars and minigames:** turn Blue Spaces into other kinds, add Lucky Spaces (Mario Party 2 and 3),
  pick random bonus stars, and keep the minigame roulette from repeating minigames or choosing ones you've blocked.
- **Board:** faster map scrolling, the board without its black border, duels on any turn, and a double roll for the
  player in last place.
- **Mario Party 3:** widescreen (16:9), sharper maps on original and custom boards, player face markers, a turn counter,
  and changes to items, Chance Time and minigames.
- **Mario Golf:** the shot's real percentages, more even meet areas, and an automatic impact press.

## Installing and updating

RMG installs and updates the Game Mods itself: there's nothing to download by hand. If its "check for Game Mods
updates" setting is on, RMG checks this repository's latest release when it starts (at most once an hour), and asks
before installing a new one. The Game Mods dialog also has a "Check for updates" button. RMG installs them into an
`N64GameMods` folder in its data folder (in a portable RMG, `Data\N64GameMods`), and replaces that folder whole with
each update.

## Settings

In RMG's game list, right-click a game and choose "Edit Mod Settings". The dialog lists the game's features: turn them on,
and set their settings there. Restart the game for changes to take effect.

RMG keeps the settings in `mupen64plus.cfg`, in a section for each package named `Game Mods - <package name>`, such as
`[Game Mods - Mario Golf]`. The ids in that section are the feature and setting ids on each game's page.

## Mario Party AI Server

[AI Players and Automatic Marking](docs/mario-party-3.md#ai-players-and-automatic-marking) are optional features in the Mario Party 3 package. On the Bingo tab, enable **Connect to Mario Party AI Server** and enter the **Server Address** once for both features.

## Netplay

The Game Mods work in RMG's netplay. The host's RMG sends its Game Mods (the packages and their shared settings) to the
guests, who keep them in memory only, and everyone plays with the host's mods and settings: the guests' own files are
never changed. Only one machine talks to the bingo site, for everyone.

## Developing

To work on the Game Mods, clone this repository anywhere, and copy its packages and `lib` into RMG's `N64GameMods`
folder (in its data folder; in a portable RMG, `Data\N64GameMods`) after each change, as a development build: with a
`mods.json` whose version isn't a release's, such as

```json
{"version": "dev", "commit": "...", "api": 5}
```

RMG doesn't check for updates on its own while `N64GameMods` holds a development build, so a release doesn't replace
it without asking (installing one from the Game Mods dialog does replace the whole folder: don't clone into it).
Restart the game to run your changes.

RMG looks for packages in two folders in its data folder:

1. `N64GameMods`: this repository's packages, as a release or a development build. RMG updates it.
2. `UserGameMods`: everyone else's packages. RMG never changes it.

A package's id is its folder's name (what `require` and a manifest's `requires` use), so it must be unique across both
folders: a second folder of the same name is skipped, with an error in the log.

Every package for a game runs together, yours next to this repository's. A module's `require "x"` finds its own
package's `x.lua`, else the module named `x` in full (`marioparty3`, `mp_lib.mp_extra_spaces`); its `config` is its own package's settings, and
`config_of("<id>")` is another package's.
[Writing a package of your own](docs/writing-a-package.md) explains how to add features next to this repository's, and
`samples/sample_mp3` is a small one (the tests run it with Mario Party 3's; releases don't have it).

Each game's package has a `manifest.lua` (its name, the games it's for, and its features and settings), an `init.lua`,
a `.lua` module for each feature, an `assets` folder and a `tests` folder. The scripts' API is documented at the top of
`Source/RMG-GameMods/Runtime.cpp` and `Source/RMG-GameMods/Library.cpp` in [RMG](https://github.com/CoderTimZ/RMG), and
the manifest's format in `Source/RMG-GameMods/Manifest.hpp`.

### Tests

Each game's package has tests in its `tests` folder, which play the game in RMG and check the features in the running
game. They run in RMG's test mode: RMG started with the `N64TEST` environment variable set (`lib/test.lua` explains
it). A test is short: it loads a save state of a key moment (a board's first turn, a shop...), does one thing and
checks what the feature did. The states are made from boot, with every feature off, by recipes in the tests, the first
time a test needs one.

`tools/test-setup.ps1` makes a portable test RMG from an RMG build (its settings and ROM paths go in
`tools/tests.local.json`), and `tools/test.ps1` runs tests in it and prints the results:

```powershell
.\tools\test.ps1 mp3 turn_counter            # a feature's tests
.\tools\test.ps1 mp3                         # a game's tests
```

The test RMG runs minimized and quits when the run ends. With `-Keep` it stays open for the next run, which then starts
at once with the scripts as they are on disk: handy for editing a test and running it again. The comments at the top of
the scripts list their parameters.

### API version

RMG has one number for the API it offers the Game Mods, the Game Mods API version (starting at 1), and each package's
manifest declares the API it needs with `api = N`. The API only grows: functions are added, never removed or changed. A
change that packages start depending on raises the number.

RMG skips a package that needs a newer API than its own, and says it "needs a newer RMG" in its log and in the Game Mods
dialog. In netplay, a guest whose RMG is too old for the host's packages is told to update RMG.

## Releases

Every push to `master` builds a release, tagged `r` and a number that only goes up (there are no other version numbers),
and titled with the tag, the date and the commit, such as `r142 · 2026-12-07 · 3d7aab85`. Its one asset,
`N64-Game-Mods.zip`, holds the packages, `lib/` and `mods.json`:

```json
{"version": "r142", "commit": "...", "api": 1}
```

where `api` is the highest API version any package needs. Branches and pull requests are only checked: every `.lua`
file must compile, and every manifest must load and declare `api` (`tools/check.lua`).

## License

[MIT](LICENSE)
