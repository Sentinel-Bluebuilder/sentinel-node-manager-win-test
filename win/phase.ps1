# phase.ps1 <name> <latest start, minutes into the job> <app: up|down> <command...>
# Runs one phase, keeps its output and exit code, saves redacted evidence off the runner.
param([string]$Name, [int]$Latest, [string]$App, [Parameter(ValueFromRemainingArguments)][string[]]$Cmd)
. "$PSScriptRoot\lib.ps1"
$min = [int][Math]::Floor(([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$env:JOB_T0) / 60)
$log = "$env:RUNNER_TEMP\phase-$Name.log"
$note = ''
if ($min -gt $Latest) {
  "NOT RUN: $Name would start at minute $min, limit $Latest" | Out-File $log -Encoding utf8
  $rc = 99
} else {
  "== $Name at minute $min, $([DateTime]::UtcNow.ToString('s'))Z"
  if ($App -eq 'up' -and -not (Get-AppProc).Count) { $note = 'app was not running, started again'; $note; Start-App }
  $saver = Start-Process pwsh -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile', '-File', "$PSScriptRoot\keysaver.ps1"
  $exe = $Cmd[0]; $rest = @($Cmd | Select-Object -Skip 1)
  & $exe @rest 2>&1 | ForEach-Object { "$_" } | Out-File $log -Encoding utf8
  $rc = $LASTEXITCODE
  Stop-Process -Id $saver.Id -Force -ErrorAction SilentlyContinue
}
"$Name`t$rc`tminute $min`t$([DateTime]::UtcNow.ToString('s'))Z`t$note" | Add-Content "$env:RUNNER_TEMP\phases.txt"
if ($env:EV) { . "$PSScriptRoot\ev.ps1"; if (-not (Send-Ev "$env:RUNNER_TEMP\phases.txt")) { 'WARNING: exit code not sent' } }
if (Test-Path (Join-Path $Cfg 'nodes\*')) { & pwsh -NoProfile -File "$PSScriptRoot\keysaver.ps1" -Once; if ($LASTEXITCODE) { 'WARNING: no key backup after this phase' } }
& node "$PSScriptRoot\collect.mjs" | Out-Null
& "$env:SystemRoot\System32\tar.exe" -czf "$env:RUNNER_TEMP\evidence.tgz" out
& pwsh -NoProfile -File "$PSScriptRoot\seal.ps1" "$env:RUNNER_TEMP\evidence.tgz" "$env:RUNNER_TEMP\evidence.cms"
if ($LASTEXITCODE) { "$Name finished, exit code $rc; WARNING: evidence not encrypted, so not uploaded"; exit $rc }
if ($env:EV) { $sent = Send-Ev "$env:RUNNER_TEMP\evidence.cms" }
else { & gh release upload "run-$env:GITHUB_RUN_ID" "$env:RUNNER_TEMP\evidence.cms" --clobber -R $env:GITHUB_REPOSITORY; $sent = $LASTEXITCODE -eq 0 }
if (-not $sent) { 'WARNING: evidence upload failed' }
"$Name finished, exit code $rc"
exit $rc
