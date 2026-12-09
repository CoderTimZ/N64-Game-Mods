# Mario Golf 64

The features of the `mariogolf64` package (Game Mods - Mario Golf), for the US version of Mario Golf. Turn them on in
RMG's Game Mods dialog (right-click the game, then "Edit Mod Settings"). The ids are the ones in the package's section of
`mupen64plus.cfg`. Mario Golf has none of the Mario Party features, and its features have no settings of their own.

| Feature | Id | Default |
|---------|----|---------|
| [Shot Percentages](#shot-percentages) | `percentages` | on |
| [Expand Meet Area](#expand-meet-area) | `expand_meet_area` | off |
| [Improve Maple](#improve-maple) | `improve_maple` | off |
| [Auto Swing](#auto-swing) | `auto_swing` | off |
| [Imperfect Computer Swings](#imperfect-computer-swings) | `imperfect_cpu_meet_area` | off |

While any of the package's features is on, the game's own random numbers (its `rand()`, which the computer golfers and
the rain use) come from Game Mods' random numbers, which every netplay player has the same, instead of the game's
predictable sequence. This can't be turned off.

The swing features below are about the swing meter's impact point: the spot the meter's last press should hit for a
straight shot. A "step" is one position of the meter's cursor.

## Shot Percentages

Id: `percentages`, on by default.

Shows the meet area's and the power's percentages during a shot as the game uses them: lower in the rain, and always
100% for putts. The power bar is drawn at the shot's actual power.

## Expand Meet Area

Id: `expand_meet_area`, off by default.

Makes every club's meet area (the swing meter's sweet spot) closer to the same size. Clubs with a small meet area get a
bigger one, and clubs with a big one get a smaller one, halfway towards the same size, so the differences between clubs
(and so between characters) are halved.

## Improve Maple

Id: `improve_maple`, off by default.

Makes Maple's clubs better: their distance is 8% higher, and their shot speeds (for power and normal shots) are 12.5%
higher.

## Auto Swing

Id: `auto_swing`, off by default.

Hits the impact point automatically when a player doesn't press for it. If the swing meter reaches the end without the
impact press, the shot is hit close to the perfect impact point instead: exactly on it about half the time, and within
one step of it about 95% of the time.

## Imperfect Computer Swings

Id: `imperfect_cpu_meet_area`, off by default.

Makes computer players' impact slightly imperfect. Their shots are hit close to the perfect impact point rather than
exactly on it: exactly on it about two thirds of the time, and almost always within one step of it. It takes priority
over Auto Swing for computer players.

## ROMs rebuilt from the decomp

The package also works, with no extra files, with any ROM from a non-matching build of the
[Mario Golf 64 decomp](https://github.com/monde-lointain/mariogolf64) (with its options, mods and widescreen), though
their code and data are at other addresses. Such a build has a table of the addresses the Game Mods use (the decomp's
`include/system/plugin_layout.h`), which the package finds in the game's memory as the game starts, and its log names
the build's settings. The original US ROM it knows by its MD5. A ROM that's neither (such as one built from the decomp
before it had the table) plays without the features, and the log says so.

All these ROMs have the original's name, so they share the package's settings.
