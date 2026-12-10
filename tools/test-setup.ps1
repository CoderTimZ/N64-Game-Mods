# Makes (or refreshes) the portable RMG the tests run in, from an RMG build, with fresh settings made for the tests
# (never a copy of a player's own RMG), and writes tools\tests.local.json, which tools\test.ps1 reads.
#
#   tools\test-setup.ps1 -From C:\RMG\Bin\Release -To C:\RMG-Tests -Roms R:\ROMs\N64
#
# -From: an RMG build (RMG.exe and its folders; it must have test mode's test.restart). -To: the test RMG's folder
# (its binaries are replaced, its Config\mupen64plus.cfg written again; its TestStates are kept). -Roms: the folder
# with the ROMs, by their usual names (tests.local.json has each one's path: edit it for other names).
param(
    [Parameter(Mandatory = $true)][string]$From,
    [Parameter(Mandatory = $true)][string]$To,
    [string]$Roms = "",
    # (the game window's place: Qt's saveGeometry of the main window, base64; empty: RMG's own)
    [string]$Geometry = ""
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path "$From\RMG.exe")) { throw "No RMG.exe in $From" }
New-Item -ItemType Directory -Force $To | Out-Null

# The binaries and RMG's own data (not a player's: a build has none of theirs but what this skips)
robocopy $From $To /E /XJ /XD "$From\Config" "$From\Save" "$From\Screenshots" "$From\Cache" "$From\Data\N64GameMods" `
    "$From\Data\UserGameMods" "$From\Data\GameMods" "$From\Data\DownloadedGameMods" "$From\TestStates" /XF *.json mupen64plus.cfg *.dmp /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
Set-Content -Path "$To\portable.txt" -Value "" -Encoding ascii
foreach ($d in "Config", "TestStates", "Screenshots", "Save") { New-Item -ItemType Directory -Force "$To\$d" | Out-Null }

# The settings: Parallel video and RSP (they go together), 2x upscaling in a 1x window, the recompiler, no interrupt
# randomizing, muted audio, four controllers plugged in (the tests give their buttons), nothing that asks or checks
# for updates. Each game's overscan crop (left, right, top, bottom) is kept by its cartridge ID.
$crop = @{ "CLBE" = 32, 32, 24, 24; "NMWE" = 32, 32, 24, 24; "NMVE" = 32, 32, 24, 24; "NMFE" = 16, 16, 16, 16 }
$cfg = @"
[Core]

Version = 1.010000
OnScreenDisplay = False
R4300Emulator = 2
NoCompiledJump = False
AutoStateSlotIncrement = False
ScreenshotPath = "Screenshots"
SaveStatePath = "Save\State"
SaveSRAMPath = "Save\Game"
RandomizeInterrupt = False

[Rosalie's Mupen GUI]

PauseEmulationOnFocusLoss = False
ResumeEmulationOnFocus = False
AutomaticFullscreen = False
ConfirmDragDrop = False
OnScreenDisplayEnabled = False
CheckForUpdates = False
CheckForGameModsUpdates = False
DiscordRpc = False
ConfirmExitWhileInGame = False
HideCursorInEmulation = False

[Rosalie's Mupen GUI Core]

GFX_Plugin = "mupen64plus-video-parallel.dll"
AUDIO_Plugin = "RMG-Audio.dll"
INPUT_Plugin = "RMG-Input.dll"
RSP_Plugin = "mupen64plus-rsp-parallel.dll"
OverrideUserDirectories = True
UserDataDirectory = "Data"
UserCacheDirectory = "Cache"
OverrideGameSpecificSettings = False

[Rosalie's Mupen GUI Core Overlay]

RandomizeInterrupt = False
CPU_Emulator = 2
DisableExtraMem = False
CountPerOp = 0
CountPerOpDenomPot = 0
SiDmaDuration = -1

[Rosalie's Mupen GUI - Audio Plugin]

Volume = 0
Muted = True
Synchronize = False

[Rosalie's Mupen GUI RomBrowser]

Maximized = False

[Video-Parallel]

Upscaling = 2
WindowScale = 1
VSync = False
SynchronousRDP = True
SuperscaledReads = False
SuperscaledDither = True
WidescreenStretch = False
DeinterlaceMode = False
DownScale = 0
NativeTextLOD = False
NativeTextRECT = True

"@
if ($Geometry) { $cfg = $cfg.Replace("Maximized = False", "Maximized = False`r`nGeometry = `"$Geometry`"") }
foreach ($port in 0..3) {
    $cfg += @"
[Rosalie's Mupen GUI - Input Plugin Profile $port]

PluggedIn = True
DeviceName = "Keyboard"
DeviceNum = -1
Pak = 0
GameboyRom = ""
GameboySave = ""

"@
}
foreach ($id in $crop.Keys) {
    $c = $crop[$id]
    $cfg += @"
[Rosalie's Mupen GUI Crop $id]

OverrideCrop = True
CropLeft = $($c[0])
CropRight = $($c[1])
CropTop = $($c[2])
CropBottom = $($c[3])

"@
}
[IO.File]::WriteAllText("$To\Config\mupen64plus.cfg", $cfg, (New-Object Text.UTF8Encoding($false)))

# tools\tests.local.json: where the test RMG and the ROMs are (this computer's, so it isn't in the repository)
$local = "$PSScriptRoot\tests.local.json"
$settings = if (Test-Path $local) { Get-Content $local -Raw | ConvertFrom-Json } else { New-Object PSObject }
$settings | Add-Member -Force -NotePropertyName rmg -NotePropertyValue $To
if ($Roms) {
    $names = [ordered]@{
        mp1 = "Mario Party (U) [!].z64"; mp2 = "Mario Party 2 (U) [!].z64"; mp3 = "Mario Party 3 (U) [!].z64"
        mp3_seasonal_woodland = "Mario Party 3 - Seasonal Woodland.z64"; mg64 = "Mario Golf (U) [!].z64"
    }
    $paths = New-Object PSObject
    foreach ($k in $names.Keys) { $paths | Add-Member -NotePropertyName $k -NotePropertyValue (Join-Path $Roms $names[$k]) }
    $settings | Add-Member -Force -NotePropertyName roms -NotePropertyValue $paths
}
$settings | ConvertTo-Json -Depth 4 | Set-Content -Path $local -Encoding utf8
"Test RMG: $To"
"Settings: $local"
