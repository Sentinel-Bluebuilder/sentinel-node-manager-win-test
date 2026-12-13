# A sign of life every 2 s, flushed to disk first, then sent out. When nothing gets out for 60 s it notes the state of
# the network, restarts the adapter and goes on trying: a machine that lives without a network tells its story later.
$f = "$env:RUNNER_TEMP\rec-$env:BUILD.txt"
. "$PSScriptRoot\ev.ps1"
$s = [IO.FileStream]::new($f, 'Append', 'Write', 'ReadWrite')
function Note($m) { $b = [Text.Encoding]::UTF8.GetBytes("$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  $m`n"); $s.Write($b, 0, $b.Length); $s.Flush($true) }
function Send {
  Copy-Item $f "$env:RUNNER_TEMP\up-$env:BUILD.txt" -Force
  $ok = Send-Ev "$env:RUNNER_TEMP\up-$env:BUILD.txt"
  $l = Get-ChildItem "$env:RUNNER_TEMP\phase-*.log" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
  if ($ok -and $l) {
    Copy-Item $l.FullName "$env:RUNNER_TEMP\phase-now.txt" -Force
    & pwsh -NoProfile -File "$PSScriptRoot\seal.ps1" "$env:RUNNER_TEMP\phase-now.txt" "$env:RUNNER_TEMP\now-$($l.BaseName).cms"
    if (-not $LASTEXITCODE) { $null = Send-Ev "$env:RUNNER_TEMP\now-$($l.BaseName).cms" }
  }
  $ok
}
function Network { "adapters: $((Get-NetAdapter | ForEach-Object { "$($_.Name)=$($_.Status)" }) -join ', '); addresses: $((Get-NetIPAddress -AddressFamily IPv4 | ForEach-Object { $_.InterfaceAlias }) -join ', '); default routes: $(@(Get-NetRoute -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue).Count)" }
$good = Get-Date; $fixed = $false; $last = [DateTime]::MinValue
Note "start; $(Network)"
while ($true) {
  $n = @(Get-Process 'Docker Desktop', 'com.docker.backend', 'vmmemWSL' -ErrorAction SilentlyContinue | Group-Object Name | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', '
  $m = "$([int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)) MB memory, $([int]((Get-PSDrive C).Free / 1GB)) GB disk free"
  Note "$n; $m; $(Get-Content out\cells.txt -Tail 1 -ErrorAction SilentlyContinue)"
  # Written every 2 s, sent over SSH every 6 s, with the running phase's log, encrypted.
  if (((Get-Date) - $last).TotalSeconds -lt 6) { Start-Sleep 2; continue }
  $last = Get-Date
  if (Send) { if (((Get-Date) - $good).TotalSeconds -gt 30) { Note "NETWORK BACK after $([int]((Get-Date) - $good).TotalSeconds) s" }; $good = Get-Date; $fixed = $false }
  else {
    Note "cannot send; $(Network)"
    if (-not $fixed -and ((Get-Date) - $good).TotalSeconds -gt 60) {
      $fixed = $true
      Note "events: $((Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = (Get-Date).AddMinutes(-4); Level = 1, 2, 3 } -ErrorAction SilentlyContinue | Select-Object -First 12 | ForEach-Object { "$($_.ProviderName) $($_.Id)" }) -join '; ')"
      Get-NetAdapter -Physical | Restart-NetAdapter -ErrorAction SilentlyContinue
      Note "adapter restarted; $(Network)"
    }
  }
  Start-Sleep 2
}
