# docker.quit and docker.start with the real node of the main script. FIRST=yes: its container is stopped before.
. "$PSScriptRoot\lib.ps1"
New-Item -ItemType Directory -Force out | Out-Null
$docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
$bad = 0
function Say($m) { $l = "$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  $m"; $l; $l | Add-Content out\cells.txt }
function Nm($c) { (& node $Cli -e $c 2>&1 | Where-Object { "$_" -notmatch '^connecting|active|^\[system\]' } | Out-String).Trim() -replace '\s+', ' ' }
Say "containers: $(& $docker --context desktop-linux ps --format '{{.Names}} {{.Status}}' 2>&1)"
Start-Sleep 10
foreach ($stop in 'docker.quit', 'docker.forceQuit') {
  if ($env:FIRST -eq 'yes') { Say "docker.stopAllSentinel: $(Nm 'docker.stopAllSentinel')"; Start-Sleep 5 }
  Say "> $stop"
  Say "${stop}: $(Nm $stop)"
  Start-Sleep 30
  $up = Test-Docker; Say "alive 30 s later, engine up: $up"; if ($up) { $bad++ }
  Say "docker.start: $(Nm 'docker.start')"
  $t = Get-Date; while (-not (Test-Docker) -and ((Get-Date) - $t).TotalSeconds -lt 180) { Start-Sleep 3 }
  $up = Test-Docker; Say "engine up: $up after $([int]((Get-Date) - $t).TotalSeconds) s"; if (-not $up) { $bad++ }
  Start-Sleep 30
  if ($env:FIRST -eq 'yes') { foreach ($n in ((& node $Cli -e 'nodes.list' 2>$null | Out-String) | Select-String '"id": "([0-9a-f-]{36})"' -AllMatches).Matches) { Say "nodes.start: $(Nm "nodes.start $($n.Groups[1].Value)")" } }
  Say "containers: $(& $docker --context desktop-linux ps --format '{{.Names}} {{.Status}}' 2>&1)"
}
Say "ALIVE AT THE END, $bad wrong"
exit $bad
