-- Mario Golf (US), and builds of its decomp (github.com/monde-lointain/mariogolf64), which init.lua finds the addresses
-- of in their plugin layout table
return {
  name = "Mario Golf",
  api = 2,
  version = 1, -- (what other packages can rely on: see init.lua's header)
  games = {
    {md5 = "903E6929666531D72D05D1E4C522E305"}, -- (the original US ROM)
    {name = "MarioGolf64"},                     -- (any build: other versions than the decomp's have their features off)
  },
  features = {
    {id = "percentages", on = true, name = "Shot Percentages",
     description = "Shows the meet area's and the power's percentages as the game uses them (lower in the rain; " ..
                   "putts always 100%), and the power bar at the shot's actual power."},
    {id = "expand_meet_area", name = "Expand Meet Area",
     description = "Brings every club's meet area (the swing meter's sweet spot) halfway towards the same size, " ..
                   "halving the differences between characters."},
    {id = "improve_maple", name = "Improve Maple",
     description = "Maple's shots go 8% further and fly 12.5% faster."},
    {id = "auto_swing", name = "Auto Swing",
     description = "When the swing meter reaches its end without the impact press, the shot is hit close to the " ..
                   "perfect impact point instead: exactly on it about half the time."},
    {id = "imperfect_cpu_meet_area", name = "Imperfect Computer Swings",
     description = "Computer players hit close to the perfect impact point rather than always exactly on it."},
  },
}
