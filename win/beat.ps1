# Every 30 s: what the machine is doing, sent off it, so a frozen machine or a lost network is visible from outside.
$f = "$env:RUNNER_TEMP\beat-$env:BUILD.txt"
while ($true) {
  $p = @(Get-Process 'Docker Desktop', 'com.docker.backend', 'vmmemWSL' -ErrorAction SilentlyContinue | Group-Object Name | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', '
  $m = [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)
  "$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  free memory $m MB; $p; $(Get-Content out\cells.txt -Tail 1 -ErrorAction SilentlyContinue)" | Add-Content $f
  & gh release upload "run-$env:GITHUB_RUN_ID" $f --clobber -R $env:GITHUB_REPOSITORY 2> $null
  # The running phase's own log, encrypted: without it a lost machine takes the last lines with it.
  $l = Get-ChildItem "$env:RUNNER_TEMP\phase-*.log" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
  if ($l) {
    Copy-Item $l.FullName "$env:RUNNER_TEMP\phase-now.txt" -Force
    & pwsh -NoProfile -File "$PSScriptRoot\seal.ps1" "$env:RUNNER_TEMP\phase-now.txt" "$env:RUNNER_TEMP\phase-now.cms"
    if (-not $LASTEXITCODE) { & gh release upload "run-$env:GITHUB_RUN_ID" "$env:RUNNER_TEMP\phase-now.cms" --clobber -R $env:GITHUB_REPOSITORY 2> $null }
  }
  Start-Sleep $(if ($env:BEAT) { [int]$env:BEAT } else { 30 })
}
