# Runs a package's tests (the modules in its tests folder, run in RMG's test mode: see lib/test.lua) in a portable
# RMG, and prints the test log. The RMG gets this repository's packages in its Data\GameMods folder (the user folder
# of a portable RMG, which comes before downloaded mods), and the test states it doesn't have from -States.
#
#   tools\run-tests.ps1 -Rmg C:\RMG-Test -Rom "R:\ROMs\Mario Golf (U) [!].z64" -Tests make_tee_state,expand_meet_area `
#       -Config "auto_swing=false;expand_meet_area=true"
#
# -Tests: test names (none: all of them). -Config: settings over the package's ("id=value;id=value", a list's choices
# separated by |). -Arg: an argument for the tests. The output (test.log, RMG's output, a picture of a stalled run) is in
# tools\out\<Name>.
param(
    [Parameter(Mandatory = $true)][string]$Rmg,
    [Parameter(Mandatory = $true)][string]$Rom,
    [string[]]$Tests = @(),
    [string]$Config = "",
    [string]$Arg = "",
    [string]$States = "",
    [int]$TimeoutMinutes = 20,
    [string]$Name = "tests",
    [int]$Profile = 0, # (every this many frames, the time the scripts' handlers took, in rmg.out)
    [int]$StallSeconds = 120 # (no test log line for this long: the run is stuck, so it's stopped; 0: never)
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$out = "$PSScriptRoot\out\$Name"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force $out | Out-Null

robocopy $repo "$Rmg\Data\GameMods" /MIR /XD .git .github tools docs /XF *.md LICENSE .git* /NFL /NDL /NJH /NJS /NP | Out-Null
if ($States) {
    New-Item -ItemType Directory -Force "$Rmg\TestStates" | Out-Null
    robocopy $States "$Rmg\TestStates" *.st /XC /XN /XO /NFL /NDL /NJH /NJS /NP | Out-Null
}

$env:N64TEST = ($Tests -join ",")
$env:N64TEST_LOG = "$out\test.log"
$env:N64TEST_ARG = $Arg
$env:N64TEST_CONFIG = $Config
$env:N64TEST_PROFILE = if ($Profile -gt 0) { "$Profile" } else { "" }
$p = Start-Process -FilePath "$Rmg\RMG.exe" -ArgumentList @("--debug-messages", "--quit-after-emulation", "`"$Rom`"") `
    -WorkingDirectory $Rmg -PassThru -RedirectStandardOutput "$out\rmg.out" -RedirectStandardError "$out\rmg.err"
"RMG started: PID $($p.Id)"
# A run whose test log gets no line for $StallSeconds is stuck (the game waits for something the test doesn't do, or
# never boots): it's stopped then, with a picture of its window (stall.png) and a STALL line in the test log.
. "$PSScriptRoot\shots.ps1"
[Shots]::SetProcessDPIAware() | Out-Null
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$logSize = -1
$lastLine = Get-Date
while (-not $p.WaitForExit(5000)) {
    $size = if (Test-Path "$out\test.log") { (Get-Item "$out\test.log").Length } else { 0 }
    if ($size -ne $logSize) { $logSize = $size; $lastLine = Get-Date }
    $quiet = [int]((Get-Date) - $lastLine).TotalSeconds
    if ($StallSeconds -gt 0 -and $quiet -ge $StallSeconds) {
        $shot = if ([Shots]::Save([uint32]$p.Id, "$out\stall.png")) { "picture: $out\stall.png" } else { "no picture (no window)" }
        Stop-Process -Id $p.Id -Force
        $p.WaitForExit(10000) | Out-Null
        $last = if (Test-Path "$out\test.log") { (Get-Content "$out\test.log" -Tail 1) } else { "" }
        if (-not $last) { $last = "(no test line: the game may not have booted)" }
        $stall = "STALL: no test log line for $quiet s, stopped; the last: $last; $shot"
        Add-Content -Path "$out\test.log" -Value $stall -Encoding utf8
        $stall
        break
    }
    if ((Get-Date) -ge $deadline) {
        Stop-Process -Id $p.Id -Force
        "Timed out after $TimeoutMinutes minutes"
        break
    }
}
foreach ($v in "N64TEST", "N64TEST_LOG", "N64TEST_ARG", "N64TEST_CONFIG", "N64TEST_PROFILE") { Remove-Item "Env:$v" -ErrorAction SilentlyContinue }
if (Test-Path "$out\test.log") { Get-Content "$out\test.log" } else { "No test log" }
"Game Mods lines:"
Select-String -Path "$out\rmg.out", "$out\rmg.err" -Pattern "Game Mods|test mode|rror" | Select-Object -First 30 | ForEach-Object { $_.Line }
"Output: $out"
# (the exit code: 0 if every test passed)
$passed = (Test-Path "$out\test.log") -and (Select-String -Path "$out\test.log" -Pattern "DONE \d+ passed, 0 failed" -Quiet)
exit $(if ($passed) { 0 } else { 1 })
