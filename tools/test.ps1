# Runs Game Mods tests (see lib\test.lua) in the test RMG (tools\test-setup.ps1 makes it), and prints each result.
#
#   tools\test.ps1 mp3 lucky_spaces            # a feature's tests
#   tools\test.ps1 mp3 lucky_spaces.lands       # one test
#   tools\test.ps1 mp3                          # all of a game's tests
#   tools\test.ps1 mp3 "lucky*" -Show           # watch them (the window isn't minimized)
#   tools\test.ps1 mp3 lucky_spaces -Keep       # edit, run again, edit...: the test RMG stays open
#
# The game: mp1, mp2, mp3 or mg64 (its ROM is tests.local.json's). The test RMG starts minimized and never takes the
# focus from you, and it quits when the run ends. With -Keep it stays open instead (minimized, its game slowed to about
# 10 frames a second), so the next run starts at once (no 4 s RMG start) with the packages as they are then: it quits
# after 30 idle minutes, or at the end of the next run without -Keep.
#
# A test that fails has a screenshot at the failure. If the emulator stops responding (no heartbeat for 5 s), or quits,
# the test that was running fails, and the others go on in a new RMG.
param(
    [Parameter(Mandatory = $true, Position = 0)][ValidateSet("mp1", "mp2", "mp3", "mg64")][string]$Game,
    [Parameter(Position = 1, ValueFromRemainingArguments = $true)][string[]]$Tests = @(),
    [switch]$Show,          # the window isn't minimized
    [switch]$Keep,          # the test RMG stays open afterwards, for the next run
    [switch]$Restart,       # a new test RMG (the old one quits first)
    [switch]$Notes,         # print the tests' notes too
    [string]$Arg = "",      # an argument for the tests (N64TEST_ARG)
    [string]$Rmg = "",      # another test RMG's folder (a copy of tests.local.json's), to run tests alongside it
    [string]$GameMods = "", # more folders of packages for the test RMG (";" between them): their tests run too
    [int]$HangSeconds = 5   # no heartbeat for this long: the emulator hung
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$local = "$PSScriptRoot\tests.local.json"
if (-not (Test-Path $local)) { throw "No ${local}: run tools\test-setup.ps1 first" }
$settings = Get-Content $local -Raw | ConvertFrom-Json
$otherRmg = $Rmg # (PowerShell names ignore case: $rmg is $Rmg)
$rmg = if ($otherRmg) { (Resolve-Path $otherRmg).Path } else { $settings.rmg }
$serve = "$rmg\Serve"
# (each test RMG's logs: tools\out for tests.local.json's, tools\out\<folder> for another)
$out = if ($otherRmg) { "$PSScriptRoot\out\$(Split-Path -Leaf $rmg)" } else { "$PSScriptRoot\out" }
New-Item -ItemType Directory -Force $serve, $out, "$rmg\TestStates", "$rmg\Screenshots" | Out-Null
$log = "$out\test.log"
# (after an abort or a relaunch, the rest of the tests log to test.1.log, test.2.log...: the runner reads a new file from
# its start, never lines that were there before)
$script:logCount = 0
Get-ChildItem "$out\test.*.log" -ErrorAction SilentlyContinue | Remove-Item -ErrorAction SilentlyContinue
function Switch-Log {
    $script:logCount++
    $script:log = "$out\test.$($script:logCount).log"
    Remove-Item $script:log -ErrorAction SilentlyContinue
}
$beat = "$serve\heartbeat"
$infoFile = "$serve\server.json"
$started = Get-Date

# The test RMG's title bar names the test that's running (for watching or recording a run)
Add-Type -Namespace TestRmg -Name Win32 -MemberDefinition @"
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool SetWindowText(IntPtr hWnd, string text);
"@
function Set-RmgTitle($process, [string]$text) {
    try {
        $process.Refresh()
        if ($process.MainWindowHandle -ne [IntPtr]::Zero) { [TestRmg.Win32]::SetWindowText($process.MainWindowHandle, $text) | Out-Null }
    } catch { }
}

function Get-Server {
    if (-not (Test-Path $infoFile)) { return $null }
    $info = Get-Content $infoFile -Raw | ConvertFrom-Json
    $p = Get-Process -Id $info.pid -ErrorAction SilentlyContinue
    if ($p -and $p.Path -like "$rmg\*") { return @{ info = $info; process = $p } }
    return $null
}

function Stop-Server($server) {
    if (-not $server) { return }
    Set-Content -Path "$serve\command" -Value "quit" -Encoding ascii
    if (-not $server.process.WaitForExit(3000)) { Stop-Process -Id $server.process.Id -Force -ErrorAction SilentlyContinue }
    Remove-Item "$serve\command", $infoFile -ErrorAction SilentlyContinue
}

# Starts a test RMG with the ROM, running these tests
function Start-Server([string]$romKey, [string[]]$names) {
    $rom = $settings.roms.$romKey
    if (-not $rom -or -not (Test-Path -LiteralPath $rom)) { throw "No ROM for $romKey (tests.local.json): $rom" }
    Remove-Item "$serve\command", $beat -ErrorAction SilentlyContinue
    # (never empty: PowerShell removes a variable set to "", and RMG without N64TEST isn't in test mode)
    $env:N64TEST = if ($names.Count -gt 0) { $names -join "," } else { "*" }
    $env:N64TEST_CONFIG = ""
    $env:N64TEST_ARG = $Arg
    $env:N64TEST_LOG = $log
    $env:N64TEST_SERVE = $serve
    $env:N64TEST_HEARTBEAT = $beat
    # (the packages as they are here, and the samples: packages of other people's, which run with this repository's)
    $env:N64TEST_GAME_MODS = "$repo;$repo\samples"
    if ($GameMods) { $env:N64TEST_GAME_MODS += ";$GameMods" }
    $window = if ($Show) { "normal" } else { "minimized" }
    $env:N64TEST_WINDOW = $window
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = "$rmg\RMG.exe"
    $psi.Arguments = "--debug-messages --quit-after-emulation `"$rom`""
    $psi.WorkingDirectory = $rmg
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    # (RMG's output, for when the scripts can't start: drained as it comes, so RMG never waits on a full pipe)
    $script:rmgOut = New-Object Collections.Concurrent.ConcurrentQueue[string]
    $handler = { if ($EventArgs.Data) { $Event.MessageData.Enqueue($EventArgs.Data) } }
    Register-ObjectEvent -InputObject $p -EventName OutputDataReceived -Action $handler -MessageData $script:rmgOut | Out-Null
    Register-ObjectEvent -InputObject $p -EventName ErrorDataReceived -Action $handler -MessageData $script:rmgOut | Out-Null
    $p.BeginOutputReadLine()
    $p.BeginErrorReadLine()
    foreach ($v in "N64TEST", "N64TEST_CONFIG", "N64TEST_ARG", "N64TEST_LOG", "N64TEST_SERVE", "N64TEST_HEARTBEAT",
                   "N64TEST_GAME_MODS", "N64TEST_WINDOW") { Remove-Item "Env:$v" -ErrorAction SilentlyContinue }
    @{ pid = $p.Id; rom = $romKey; window = $window; shown = [bool]$Show } | ConvertTo-Json |
        Set-Content -Path $infoFile -Encoding utf8
    return @{ info = (Get-Content $infoFile -Raw | ConvertFrom-Json); process = $p; fresh = $true }
}

# Runs the tests with the ROM (in the running test RMG, or a new one); returns the tests that need another ROM
function Invoke-Tests([string]$romKey, [string[]]$names) {
    $server = Get-Server
    if ($server -and ($Restart -or $server.info.rom -ne $romKey -or [bool]$server.info.shown -ne [bool]$Show)) {
        Stop-Server $server
        $server = $null
    }
    $script:Restart = $false
    Remove-Item $log -ErrorAction SilentlyContinue
    # (a log that's still there, held by an RMG that's quitting, would be read as this run's: a new one instead)
    while (Test-Path $log) { Switch-Log }
    if ($server) {
        # (the command file is written whole, then renamed: RMG never reads half of one)
        "names=$($names -join ',')`nconfig=`narg=$Arg`nlog=$log" | Set-Content -Path "$serve\command.new" -Encoding ascii -NoNewline
        Move-Item -Force "$serve\command.new" "$serve\command"
    } else {
        $server = Start-Server $romKey $names
    }

    $queue = [Collections.Generic.List[string]]::new()
    foreach ($n in $names) { $queue.Add($n) }
    $done = @{}
    $needRom = @{}
    $current = $null
    $read = 0
    $lastBeat = Get-Date
    $beatText = ""
    $aborts = 0
    $graceUntil = if ($server.fresh) { (Get-Date).AddSeconds(30) } else { Get-Date }
    $beatSeen = -not $server.fresh
    while ($true) {
        Start-Sleep -Milliseconds 50
        # The log's new lines
        $lines = @()
        if (Test-Path $log) {
            try {
                $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
                $fs.Seek($read, 'Begin') | Out-Null
                $sr = New-Object IO.StreamReader($fs)
                $text = $sr.ReadToEnd()
                $sr.Close()
                $end = $text.LastIndexOf("`n")
                if ($end -ge 0) {
                    $read += [Text.Encoding]::UTF8.GetByteCount($text.Substring(0, $end + 1))
                    $lines = $text.Substring(0, $end).Split("`n") | ForEach-Object { $_.TrimEnd("`r") }
                }
            } catch { }
        }
        $finished = $false
        foreach ($line in $lines) {
            if ($line -match '^QUEUE (.*)$') {
                $queue = [Collections.Generic.List[string]]::new()
                foreach ($n in $Matches[1].Split(",")) { if ($n) { $queue.Add($n) } }
                Write-Host "$($queue.Count) tests"
            } elseif ($line -match '^START (.*)$') {
                $current = $Matches[1]
                Set-RmgTitle $server.process "$($Game.ToUpper()) test: $current"
            } elseif ($line -match '^PASS (\S+) \((\d+) frames, ([\d.]+) s\)') {
                $done[$Matches[1]] = "PASS"; $current = $null; $aborts = 0
                Write-Host ("PASS  {0}  {1} s" -f $Matches[1], $Matches[3]) -ForegroundColor Green
            } elseif ($line -match '^FAIL ([^:]+): (.*)$') {
                $done[$Matches[1]] = "FAIL"; $current = $null; $aborts = 0
                Write-Host "FAIL  $($Matches[1]): $($Matches[2])" -ForegroundColor Red
            } elseif ($line -match '^NEEDROM (\S+) (\S+)') {
                $done[$Matches[2]] = "NEEDROM"
                if (-not $needRom[$Matches[1]]) { $needRom[$Matches[1]] = [Collections.Generic.List[string]]::new() }
                $needRom[$Matches[1]].Add($Matches[2])
            } elseif ($line -match '^SCREENSHOT (.*)$') {
                Write-Host "      screenshot $($Matches[1])" -ForegroundColor DarkGray
            } elseif ($line -match '^(ERROR|SCRIPTS STOPPED) (.*)$') {
                Write-Host "      $line" -ForegroundColor Yellow
            } elseif ($line -match '^ABORT (.*)$') {
                Write-Host "      $line" -ForegroundColor Yellow
                if ($current) {
                    $done[$current] = "FAIL"
                    Write-Host "FAIL  ${current}: the scripts stopped" -ForegroundColor Red
                    $current = $null
                }
                $aborts++
                $rest = @($queue | Where-Object { -not $done.ContainsKey($_) -and -not $_.StartsWith("@") })
                if ($rest.Count -eq 0 -or $aborts -ge 2) { $finished = $true; break }
                # (the runner goes on with the rest: RMG waits for them; in a new log, which RMG starts over)
                Switch-Log
                $read = 0
                "names=$($rest -join ',')`nconfig=`narg=$Arg`nlog=$log" | Set-Content -Path "$serve\command.new" -Encoding ascii -NoNewline
                Move-Item -Force "$serve\command.new" "$serve\command"
            } elseif ($line -eq "DONE") {
                $finished = $true; break
            } elseif ($Notes) {
                Write-Host "      $line" -ForegroundColor DarkGray
            }
        }
        if ($finished) { break }

        # The watchdogs: RMG quit, or its heartbeat stopped
        $hung = $null
        if ($server.process.HasExited) {
            $hung = "RMG quit (exit code $($server.process.ExitCode))"
        } elseif ((Get-Date) -gt $graceUntil) {
            $now = if (Test-Path $beat) { try { Get-Content $beat -Raw -ErrorAction Stop } catch { $beatText } } else { "" }
            if ($now -ne $beatText) { $beatText = $now; $lastBeat = Get-Date }
            elseif (((Get-Date) - $lastBeat).TotalSeconds -ge $HangSeconds) { $hung = "the emulator stopped responding for $HangSeconds s" }
        } elseif (Test-Path $beat) {
            $graceUntil = Get-Date
            $beatSeen = $true
        }
        if ($hung -and -not $beatSeen) { Write-Host "      the test RMG never started its scripts (not in test mode?)" -ForegroundColor Yellow }
        if ($hung) {
            Write-Host "      $hung" -ForegroundColor Yellow
            if ($script:rmgOut) {
                $tail = @($script:rmgOut.ToArray() | Select-Object -Last 8)
                foreach ($l in $tail) { Write-Host "      | $l" -ForegroundColor DarkGray }
            }
            if (-not $server.process.HasExited) { Stop-Process -Id $server.process.Id -Force -ErrorAction SilentlyContinue }
            Remove-Item $infoFile -ErrorAction SilentlyContinue
            $victim = if ($current) { $current } else { @($queue | Where-Object { -not $done.ContainsKey($_) })[0] }
            if ($victim) {
                $done[$victim] = "FAIL"
                Write-Host "FAIL  ${victim}: $hung" -ForegroundColor Red
            }
            $current = $null
            $rest = @($queue | Where-Object { -not $done.ContainsKey($_) -and -not $_.StartsWith("@") })
            if ($rest.Count -eq 0) { break }
            Switch-Log
            $server = Start-Server $romKey $rest
            $read = 0
            $graceUntil = (Get-Date).AddSeconds(30)
            $beatSeen = $false
            $beatText = ""
        }
    }
    foreach ($n in $queue) {
        if (-not $n.StartsWith("@") -and -not $done.ContainsKey($n)) {
            $done[$n] = "FAIL"
            Write-Host "FAIL  ${n}: didn't run" -ForegroundColor Red
        }
    }
    foreach ($k in $done.Keys) { $script:results[$k] = $done[$k] }
    return $needRom
}

$script:results = @{}
if (Test-Path "$rmg\Screenshots") { Get-ChildItem "$rmg\Screenshots" -File | Remove-Item -ErrorAction SilentlyContinue }
# (the test RMG quits at the end, even after an error or Ctrl+C, unless -Keep)
try {
    $pending = @{ $Game = $Tests }
    $ran = @{}
    while ($pending.Count -gt 0) {
        $romKey = @($pending.Keys)[0]
        $names = $pending[$romKey]
        $pending.Remove($romKey)
        if ($ran[$romKey]) { continue }
        $ran[$romKey] = $true
        $more = Invoke-Tests $romKey $names
        foreach ($k in $more.Keys) {
            if (-not $settings.roms.$k) { foreach ($n in $more[$k]) { $script:results[$n] = "FAIL"; Write-Host "FAIL  ${n}: no ROM $k in tests.local.json" -ForegroundColor Red } }
            else { $pending[$k] = @($more[$k]) }
        }
    }
} finally {
    if (-not $Keep) { Stop-Server (Get-Server) }
}

$passed = @($script:results.Values | Where-Object { $_ -eq "PASS" }).Count
$failed = @($script:results.Values | Where-Object { $_ -eq "FAIL" }).Count
$color = if ($failed -eq 0) { "Green" } else { "Red" }
Write-Host ("{0} passed, {1} failed in {2:N1} s" -f $passed, $failed, ((Get-Date) - $started).TotalSeconds) -ForegroundColor $color
exit $(if ($failed -eq 0 -and $passed -gt 0) { 0 } else { 1 })
