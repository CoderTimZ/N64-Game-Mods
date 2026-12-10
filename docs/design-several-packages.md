# Design: several packages per game, every author's alike

Status: steps 1 to 4 of [the work](#work-in-order) are built (uncommitted). RMG's `test-harness` branch
also changes `game_mods_folders` (its `N64TEST_GAME_MODS` folder), so merging it needs that function redone. It touches RMG (RMG-Core's `GameMods.cpp`, RMG-GameMods' `Manifest`, `Runtime`,
`Updates`, the settings dialog, the updater) and this repository's docs and tools.

## The problem

Today one package runs per game. Anyone who wants a feature of their own for Mario Party 3 has three ways to add it,
and each one goes wrong:

| They...                                              | What happens                                                         |
|------------------------------------------------------|----------------------------------------------------------------------|
| add a file to the downloaded release                 | the next update deletes it (it replaces that folder whole)           |
| copy `marioparty3` into their `GameMods` and edit it | it works, but it hides the release's `marioparty3`: no more updates  |
| write a package of their own for Mario Party 3       | only one package runs: "the game has several packages: X runs, Y doesn't" |

So the change is that every package that matches the game runs, and nothing in this repository needs editing for
someone else's to show up.

## The model: like RMG's cheats

RMG's cheats come from two places, the cheats that ship with RMG and the user's own (`Cheats-User`), and the cheat
list shows them together for the game. The two places only decide who changes them: an RMG update replaces the
shipped ones, and nothing touches the user's.

Game Mods works the same way:

- **`N64GameMods/`** (was `DownloadedGameMods/`): this repository's release. RMG updates it, replacing it whole as
  now, and nobody edits it.
- **`UserGameMods/`**: everyone else's packages, and anything the user installs or writes. RMG never changes it.

One difference from cheats: a cheat stands alone, but a feature needs the code that knows the game (`marioparty3`'s
`init.lua`, `mp_lib`). So someone else's package `requires` this repository's packages, which makes their modules an
interface others build on (see [Interfaces](#interfaces-between-packages)).

## Equal, not elevated

Every package is treated alike, whoever wrote it and whichever folder it's in. RMG never checks a package's name or
origin to decide anything. In particular:

- Every package that matches the game runs.
- The order is the same rule for all: a package's requirements run before it, and packages that don't depend on each
  other run in order of folder name.
- They share one settings dialog, with the same kinds of settings and the same tabs (see
  [Settings](#settings-and-the-dialog)).
- Netplay sends all of them, from the host.

Nothing hides or replaces anything else. Adding one feature to Mario Party 3 is one new folder in `UserGameMods/` (its
`manifest.lua` and the feature's `.lua`), whatever its name, and every one of this repository's packages keeps running
and updating next to it. Nobody copies this repository's packages anywhere to keep them.

A package's id (its folder name) is unique across both folders. Two folders with the same name are a mistake, not a
way to replace a package: RMG runs the first (in `N64GameMods/`) and skips the other, with an error in the log and
in the settings dialog saying to rename it. That tie-break is the only place the folders' order matters.

This repository's own copies for development (what `sync-gamemods.ps1` copies) go in `N64GameMods/`, as a
development build (see [Updates](#updates)), so they need no hiding either.

Why equal: elevating this repository's packages buys nothing a rule can't, and it would make a package written
outside it second-class for good (its hooks always after yours, its settings in a lesser place). With equal rules,
this repository could split its own packages the same way later, say a bingo package apart from the game's.

## Terms

| Term | Meaning |
|---|---|
| Game Mods | The whole system (RMG's menu items, the repository's name) |
| package | A folder with a `manifest.lua`. Its **id** is its folder name: what `require` and `requires` use, and what's unique |
| feature | One thing a package's manifest lists, which the player turns on or off |
| library | A package with no `games` (like `mp_lib`): it only runs when one that runs requires it |
| `N64GameMods/` | The release folder RMG updates |
| `UserGameMods/` | The user's folder, never changed by RMG |

Changes from today:

- The release moves from `DownloadedGameMods/` to `N64GameMods/`, and the user's folder from `GameMods/` to
  `UserGameMods/` (`CoreGetDownloadedGameModsDirectory` becomes `CoreGetN64GameModsDirectory`, a new
  `CoreGetUserGameModsDirectory`, and `CoreCreateDirectories` makes `UserGameMods`). These are the only two folders:
  RMG stops looking in its shared data folder's `GameMods` (nothing ever put packages there).
- No code moves anything: nobody has packages of their own yet. RMG just stops reading `DownloadedGameMods/` and
  `GameMods/` (delete them by hand), and the next update downloads into `N64GameMods/`. On your computer, the next
  `sync-gamemods.ps1` fills `N64GameMods/` as a dev build.
- A package is known by its folder name only. Today `requires` uses the manifest's `name` ("mp_lib" happens to be both)
  and hiding uses either; hiding goes away. `name` becomes only what the dialog shows ("Mario Party 3").
- "Add-on" isn't a term: there's nothing special about a package that requires another.

## What runs

For a ROM, RMG finds every package (in `N64GameMods/` and `UserGameMods/`; a folder name found twice is the error above) whose `games` match it, adds what they require, and orders them: requirements first, then by
folder name. Within a package, its features run in its manifest's order, as now. So hooks on the same address run in
that order across packages.

A package that can't run (bad manifest, a later API, a missing requirement) is off with an error in the log and a note
in the dialog, and the others still run. Today the game's one package failing means no mods.

## Modules

Today all modules share one flat namespace (`chance_time_fix`), which is fine with one game package but not with two.

- A package's `init.lua` stays the module named by its folder (`require "marioparty3"`): folder names are unique.
- Its other modules are named `<folder>.<file>` (`marioparty3.widescreen`).
- `require "x"` in a module finds its own package's `x.lua` (`<its folder>.x`), else the module named `x` as it is (a
  package's main module, a full name like `mp_lib.mp_extra_spaces`, or the standard library's `rmg.x`). Nothing else:
  another package's module is always by its full name, so what a name means doesn't depend on what else is installed.
  `state_of`, `call` and `test.seed` find modules the same way. (The game packages' requires of `mp_lib`'s modules
  were changed to full names.)
- A module's `...` (the `NAME` the modules use) is its full name.

## Settings and the dialog

Each package already has its own section in `mupen64plus.cfg` ("Game Mods - <name>"), which becomes "Game Mods -
<folder>" so it follows the package's id. (A setting not saved in the new section yet is read from the old one, named after the package's name, so players keep their settings; saving them writes them to the new one.)

In the scripts, `config` is the settings of the package the code is in, and only those: two packages with a setting of
the same id never see each other's. A package reads another's settings with `config_of("marioparty3")`: someone else's
team feature can follow the team settings you already have, and `mp_lib`, which has no settings, reads the game
package's (`mp.register(game, ...)` tells it which package that is).

The dialog shows every package's features. Tabs merge by name: a package's section named "Board" is in the same Board
tab as yours, after the packages before it. A package without sections gets a tab of its own, named after it. With
several packages, each feature's tooltip says which package it's from, and on a tab that has features from more than
one package, a small grey label next to each feature says so too (a tab of one package's has none, so the usual case
stays uncluttered). When the player opens Edit Mod Settings for a game with a package that's off, a message box says
which and why first (it needs a newer RMG, a package it requires is missing...); then the settings open, and if all of
the game's packages are off they still show their features.

## Servers

Today a package names one setting as its server's address, and RMG holds one connection. With several packages, each
package can have its server (`server.send` and `on_message` are its package's). The first version keeps one
connection: if two packages with servers are both on, the first in run order talks to its server, and the log says the
second doesn't. Bingo is the only server
now.

## Netplay

The host's package bytes become a list: each package's manifest, modules, assets and settings, in run order. A guest
runs exactly the host's packages, as now, including ones it doesn't have.

## Updates

- An update replaces `N64GameMods/` only. `UserGameMods/` is never touched.
- Development builds: `sync-gamemods.ps1` mirrors this repository's packages and `lib` into `N64GameMods/` (not
  `UserGameMods/`) and writes its `mods.json` with `"version": "dev"` and the commit. The updater doesn't check on its own
  while `N64GameMods/` holds a version that isn't a release (`ReleaseNumber` below 0); its menu item still offers
  the latest release, which replaces the build. This replaces `CoreHasOwnGameMods`, which today stops updates while
  the user's folder has any package at all: other people's packages in `UserGameMods/` never stop updates.
  (`sync-gamemods.ps1`'s target path, and `AGENTS.md`'s, become `%APPDATA%\RMG\Data\N64GameMods`.)
- A release's `mods.json` doesn't list its packages' versions: RMG checks each `requires` version as it loads the
  packages, the moment it matters, so a second list would only be something to keep in step.

## Interfaces between packages

Once others require `marioparty3` or `mp_lib`, their functions (`mp.players()`, the structs, `on_scene`) are an
interface: an update that renames one breaks someone else's package, and RMG updates yours without asking them.

- A manifest can have `version = N` (a whole number). `requires` can say what it needs:
  `requires = {"mp_lib", {"marioparty3", version = 4}}`. RMG turns off a package whose requirement is older than it
  needs, with a clear message.
- The rule is the API's: what a package lists as its interface only grows. A package's header comment says which
  functions are its interface, and the rest are its own.
- `samples/sample_mp3` is a sample package of someone else's: it requires `{"marioparty3", version = 1}` and uses
  only its interface. `tools	est.ps1 mp3` runs it with Mario Party 3's tests (in test mode, `N64TEST_GAME_MODS` can
  name several folders, separated by `;`), so a breaking change shows up here first. Releases don't have it.
  `tools/check.lua` checks every manifest's `version` and `requires`, the samples' too.
- [Writing a package of your own](writing-a-package.md) is the guide for other authors.

## API

All of this is Game Mods API 3: `config_of`, `version` and table `requires`, a package's modules' names, and several
packages per game. An RMG with API 2 skips a package that needs 3, as now. This repository's packages move to API 3
when they use any of it; until then they keep running on older RMGs.

## Work, in order

1. RMG: the folders become `N64GameMods` (the release) and `UserGameMods` (the user's). Package id = folder name in
   `requires`; a duplicate folder name is an error instead of hiding; the updater's development-build rule. This
   repository: `sync-gamemods.ps1` syncs into `N64GameMods/` with a dev `mods.json`, and `AGENTS.md` says so.
   (No API change.)
2. RMG: several packages per game: finding, order, modules' names, `config` per package and `config_of`, the
   netplay bytes, one server. API 3.
3. RMG: the dialog's merged tabs and package labels; the updater's new rule.
4. This repository: `version` in the manifests, interface comments in `mp_lib` and the game packages, docs for
   writing a package of your own, a sample in the tests.

## Open questions

- **Turning a whole package off.** With several, a "this package" switch in the dialog may be wanted. Features already
  default off, so it can wait.
- **Can a package change another's feature?** For example, turning one of yours off when its own replacement is on.
  Not in this design: the player turns things on and off.
