# Runs the custom board tests (test/maptest.d) in the map test copy of RMG and prints the results. That RMG uses
# GLideN64 and the dynamic recompiler, and its only execution plugin is the test driver (none of the Mario Party
# plugins' features), which turns the speed limiter off.
#
#   .\test\run-map-test.ps1 -Tests trivia -Arg "state=TestStates/gff-p1-turn.st space=22 question=5 answer=0"
#   .\test\run-map-test.ps1 -Tests triviaAll -Arg "first=0 last=131"
#   .\test\run-map-test.ps1 -Demo -Tests demo -Arg "question=104"    # at the game's speed, with sound, in front
#   .\test\run-map-test.ps1 -WithPlugin -Config <MarioParty3.json> -Tests triviaMatrix   # with the MP3 plugin too
#   .\test\run-map-test.ps1 -Serve       # keeps RMG open for: .\test\send-command.ps1 -Game mp3 -Rmg <the map RMG> ...
#
# It builds the map test plugin (dub build -c mp3-map-test, or mp3-map-test-plugin for -WithPlugin), copies it into the
# map test RMG and runs RMG on the board's ROM. The plugin stops the emulator when the tests finish; the log is in
# TestLogs\ in the map test RMG.
param(
    [string[]]$Tests = @(),
    [string]$Rmg = "C:\Users\timzi\Code\RMG-MapTest",
    [string]$Rom = "R:\ROMs\N64\Mario Party 3 - Grunty$([char]0x2019)s Furnace Fun.z64",
    [int]$TimeoutMinutes = 30,
    [string]$Arg = "",
    [switch]$NoBuild,
    [switch]$WithPlugin,  # The Mario Party 3 plugin too (MapTestMP3.dll), playing with -Config
    [string]$Config = "", # The plugin's settings for -WithPlugin (copied to the map RMG's MarioParty3.json)
    [switch]$Serve, # Start RMG with the "serve" test and return
    [switch]$Demo   # To watch: sound on, and RMG's window left in front (the demo test turns the speed limiter on)
)

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot -Parent

if (-not $NoBuild) {
    Push-Location $repo
    $ErrorActionPreference = "Continue" # dub writes its normal output to stderr
    try {
        dub build --build=release -c $(if ($WithPlugin) { "mp3-map-test-plugin" } else { "mp3-map-test" }) 2>&1 | Where-Object { "$_" -notmatch "Up-to-date" } | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "The map test plugin didn't build" }
    } finally {
        Pop-Location
        $ErrorActionPreference = "Stop"
    }
}

$plugin = if ($WithPlugin) { "MapTestMP3" } else { "MapTest" }
Copy-Item "$repo\test-bin\$plugin.dll" "$Rmg\Plugin\Execution\$plugin.dll" -Force
if ($WithPlugin) {
    if (-not $Config) { throw "-WithPlugin needs -Config (the plugin's MarioParty3.json)" }
    Copy-Item $Config "$Rmg\MarioParty3.json" -Force
}
New-Item -ItemType Directory -Force "$Rmg\TestLogs", "$Rmg\TestCommands", "$Rmg\TestStates" | Out-Null
if ($Serve) { $Tests = @("serve") }

# The sound is off for tests (they run as fast as they can), on for a demo
$cfg = "$Rmg\Config\mupen64plus.cfg"
$muted = if ($Demo) { "False" } else { "True" }
$text = [IO.File]::ReadAllText($cfg) -replace '(?m)^Muted = \w+', "Muted = $muted"
# The board ROMs are Mario Party 3 to RMG (by their header's name), whose execution plugin is the test plugin
$text = $text -replace '(?m)^EXECUTION_Plugin = "MapTest(MP3)?\.dll"', "EXECUTION_Plugin = `"$plugin.dll`""
[IO.File]::WriteAllText($cfg, $text) # (no byte order mark, which Set-Content would write)

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$log = "TestLogs\map-$stamp.log"
$env:N64TEST = ($Tests -join ",")
$env:N64TEST_LOG = $log
$env:N64TEST_ARG = $Arg

# RMG shouldn't take the focus or cover other windows (as in run-tests.ps1)
Add-Type -Namespace Win32 -Name Window -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr process);
[DllImport("user32.dll")] public static extern bool AttachThreadInput(uint thread, uint to, bool attach);
[DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
'@
$focused = [Win32.Window]::GetForegroundWindow()

# RMG runs portable (portable.txt), so its paths are relative to the folder it starts in
$process = Start-Process -FilePath "$Rmg\RMG.exe" -ArgumentList @("--debug-messages", "--quit-after-emulation", "`"$Rom`"") `
    -WorkingDirectory $Rmg -PassThru -RedirectStandardOutput "$Rmg\TestLogs\map-$stamp.out" `
    -RedirectStandardError "$Rmg\TestLogs\map-$stamp.err"

$deadline = (Get-Date).AddSeconds(20)
while ($process.MainWindowHandle -eq 0 -and -not $process.HasExited -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 100
    $process.Refresh()
}
$window = $process.MainWindowHandle
if ($window -ne 0 -and -not $Demo) {
    foreach ($i in 1..10) {
        [Win32.Window]::SetWindowPos($window, [IntPtr]1, 0, 0, 0, 0, 0x13) | Out-Null # HWND_BOTTOM; no size, move, activation
        if ($focused -ne 0 -and [Win32.Window]::GetForegroundWindow() -eq $window) {
            $rmgThread = [Win32.Window]::GetWindowThreadProcessId($window, [IntPtr]::Zero)
            $thread = [Win32.Window]::GetCurrentThreadId()
            [Win32.Window]::AttachThreadInput($thread, $rmgThread, $true) | Out-Null
            [Win32.Window]::SetForegroundWindow($focused) | Out-Null
            [Win32.Window]::AttachThreadInput($thread, $rmgThread, $false) | Out-Null
        }
        Start-Sleep -Milliseconds 100
    }
}

if ($Serve) {
    Set-Content "$Rmg\TestCommands\mp3-log.txt" $log # For send-command.ps1
    Write-Host "Serving; log: $Rmg\$log"
    return
}
if (-not $process.WaitForExit($TimeoutMinutes * 60 * 1000)) {
    Stop-Process -Id $process.Id -Force
    Write-Warning "RMG didn't finish in $TimeoutMinutes minutes and was stopped"
}

Get-Content "$Rmg\$log"
$errors = Get-Content "$Rmg\TestLogs\map-$stamp.err" -ErrorAction SilentlyContinue
if ($errors) { Write-Host "RMG's error output:"; $errors | Out-Host }
Write-Host "Log: $Rmg\$log"
