-- A sample of a package of your own, next to this repository's (see docs/writing-a-package.md): it requires
-- marioparty3 and uses only what marioparty3's init.lua lists as its interface. The tests run it with Mario Party 3's
-- (tools\test.ps1 mp3), so a change to marioparty3 that breaks a package like this one shows up here first. It isn't
-- in the releases.
return {
  name = "Sample Mods",
  api = 3,
  version = 1,
  games = {{name = "MarioParty3"}},
  requires = {{"marioparty3", version = 1}},
  features = {
    {id = "starting_coins", name = "Extra Starting Coins",
     description = "Every player starts the party with this many coins more than the game's 10.",
     settings = {
       {id = "starting_coins_amount", name = "Coins", type = "number", integer = true, min = 0, max = 989,
        default = 20},
     }},
  },
}
