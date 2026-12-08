# Copies the Game Mods into RMG's user GameMods folder, as the release has them: each package (a folder with a
# manifest.lua) and lib, without their tests. Each is mirrored: files deleted here go there too. The other folders
# there are left alone. A computer without the folder is skipped (nothing to do).
#
#   tools\sync-gamemods.ps1                      # to %APPDATA%\RMG\Data\GameMods
#   tools\sync-gamemods.ps1 -Target D:\RMG\Data\GameMods
param([string]$Target = "$env:APPDATA\RMG\Data\GameMods")

$repo = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $Target -PathType Container)) { exit 0 }

$folders = @(Get-ChildItem -LiteralPath $repo -Directory | Where-Object { Test-Path (Join-Path $_.FullName "manifest.lua") } |
             ForEach-Object Name) + "lib"
$failed = $false
foreach ($name in $folders) {
    robocopy (Join-Path $repo $name) (Join-Path $Target $name) /MIR /XD tests /NJH /NJS /NFL /NDL /NP /R:2 /W:1 | Out-Null
    if ($LASTEXITCODE -ge 8) {
        [Console]::Error.WriteLine("sync-gamemods: copying $name to $Target failed (robocopy exit code $LASTEXITCODE)")
        $failed = $true
    }
}
if ($failed) { exit 1 }
exit 0
