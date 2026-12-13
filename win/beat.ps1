# Every 30 s: what the machine is doing, sent off it, so a frozen machine or a lost network is visible from outside.
$f = "$env:RUNNER_TEMP\beat-$env:BUILD.txt"
while ($true) {
  $p = @(Get-Process 'Docker Desktop', 'com.docker.backend', 'vmmemWSL' -ErrorAction SilentlyContinue | Group-Object Name | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', '
  $m = [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)
  "$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  free memory $m MB; $p; $(Get-Content out\cells.txt -Tail 1 -ErrorAction SilentlyContinue)" | Add-Content $f
  & gh release upload "run-$env:GITHUB_RUN_ID" $f --clobber -R $env:GITHUB_REPOSITORY 2> $null
  Start-Sleep 30
}
