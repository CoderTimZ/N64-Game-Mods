# Writing a package of your own

You can add your own features to a game without changing this repository's packages. Your package runs next to
them, its features show up in the same Edit Mod Settings window, and RMG's updates never touch it.
[`samples/sample_mp3`](../samples/sample_mp3) is a complete small one to start from.

## Where it goes

Put your package in a folder of its own in RMG's `UserGameMods` folder (in RMG's data folder; in a portable RMG,
`Data\UserGameMods`). The folder's name is the package's id: letters, digits and `_`, and different from every other
package's, this repository's included (`marioparty3`, `mp_lib`, ...). RMG skips a second folder with a name it already
has, with an error in its log.

Restart the game to run your changes.

## What's in it

- `manifest.lua`: what the package is. It returns a table of plain data: its `name` (what the player sees), the
  `api` it needs (3 for package dependencies, 4 for named servers, 5 for sensitive text fields), its `version`, the `games` it's for, the packages it `requires`, its
  `features` with their settings, and optionally `sections` (tabs). The format is documented at the top of
  `Source/RMG-GameMods/Manifest.hpp` in [RMG](https://github.com/CoderTimZ/RMG).
- A `.lua` module for each feature, named after its id (`starting_coins.lua` for the feature `starting_coins`). Its
  `setup()` sets up its hooks, and it runs only while the player has the feature on.
- Optionally an `init.lua` (the module `require "<your folder>"` loads), other modules your features share, an
  `assets` folder, and a `tests` folder.

The scripts' API (hooks, memory, `state`, `call_game`...) is documented at the top of `Source/RMG-GameMods/Runtime.cpp`
and `Source/RMG-GameMods/Library.cpp` in RMG.

## Using this repository's packages

List the packages your scripts use in `requires`, with the version you need:

```lua
requires = {{"marioparty3", version = 1}},
```

Then `require "marioparty3"` gives you the game's data and helpers (where the players are, the scenes, the
minigames...). Use only what the top of its `init.lua` lists as its interface: that part only grows, and each
addition raises the package's version, so a package that needs an addition asks for that version. If the player's copy
is older, RMG turns your package off and tells them which package to update, instead of running it against code it
doesn't know. Everything else in a package can change with any release.

`mp_lib` has what the Mario Party games share; its interface is at the top of its `init.lua` too.

## Modules, settings and state

- `require "x"` finds your own package's `x.lua`, else the module whose full name is `x`. Full names are
  `<folder>.<file>`, and a package's `init.lua` is just `<folder>`: `require "marioparty3"`,
  `require "mp_lib.mp_extra_spaces"`, or the standard library's `require "rmg.random"`. So another package's module
  is always by its full name.
- `config.<id>` is your package's settings (and features' switches), and only yours. `config_of("marioparty3")` is
  another package's, for following them (its teams, say).
- `state_of("x")` and `call("x", ...)` find modules the way `require` does. In tests, `state_of("x")` is how you
  read a module's state.

## Sensitive text fields

Use `api = 5` and set `sensitive = true` on a text setting to mask it in RMG. The **Hold to show** button reveals the value only while pressed. This controls the dialog display only. The value still lives in the normal settings file and the package can read it.

For local credentials also set `host = false` so netplay leaves them out of the host's shared settings.

```lua
{id = "key", name = "API Key", type = "text", default = "", sensitive = true, host = false}
```

## Netplay

In netplay, everyone plays with the host's packages and shared settings. Guests keep their own values for settings with `host = false`.

## Testing

A package's `tests` folder has tests that play the game in RMG's test mode (`lib/test.lua` explains them). In this
repository, `tools\test.ps1 mp3` runs Mario Party 3's tests together with the samples' that are for the game, so the
sample checks that `marioparty3`'s interface still works for a package of someone else's.
