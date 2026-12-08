# Rules for AI agents

## Copy the mods into RMG after every change

Whenever you change the Game Mods (any file in a package folder, such as `marioparty3/` or `mp_lib/`, or in `lib/`),
copy them into RMG's GameMods folder, `C:\Users\timzi\AppData\Roaming\RMG\Data\GameMods`, before you finish:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-gamemods.ps1
```

It copies each package and `lib` as the release has them (without `tests`), mirroring them: files deleted here are
deleted there too. Run it after edits, after a `git checkout`, `git reset` or merge that changes those files, and
before telling the user the work is done. Claude Code runs it by itself (the hooks in `.claude/settings.json`); other
agents run it themselves.
