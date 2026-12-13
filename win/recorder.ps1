# A sign of life every 2 s, flushed to disk first, then sent out. When nothing gets out for 60 s it notes the state of
# the network, restarts the adapter and goes on trying: a machine that lives without a network tells its story later.
$f = "$env:RUNNER_TEMP\rec-$env:BUILD.txt"
$s = [IO.FileStream]::new($f, 'Append', 'Write', 'ReadWrite')
function Note($m) { $b = [Text.Encoding]::UTF8.GetBytes("$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  $m`n"); $s.Write($b, 0, $b.Length); $s.Flush($true) }
function Send {
  Copy-Item $f "$f.up.txt" -Force
  Copy-Item "$f.up.txt" "$env:RUNNER_TEMP\up-$env:BUILD.txt" -Force
  $p = Start-Process gh -ArgumentList 'release', 'upload', "run-$env:GITHUB_RUN_ID", "$env:RUNNER_TEMP\up-$env:BUILD.txt", '--clobber', '-R', $env:GITHUB_REPOSITORY -PassThru -WindowStyle Hidden
  $null = $p.Handle
  if (-not $p.WaitForExit(10000)) { $p.Kill(); return $false }
  $p.ExitCode -eq 0
}
function Network { "adapters: $((Get-NetAdapter | ForEach-Object { "$($_.Name)=$($_.Status)" }) -join ', '); addresses: $((Get-NetIPAddress -AddressFamily IPv4 | ForEach-Object { $_.InterfaceAlias }) -join ', '); default routes: $(@(Get-NetRoute -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue).Count)" }
$good = Get-Date; $fixed = $false; $last = [DateTime]::MinValue
Note "start; $(Network)"
while ($true) {
  $n = @(Get-Process 'Docker Desktop', 'com.docker.backend', 'vmmemWSL' -ErrorAction SilentlyContinue | Group-Object Name | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', '
  $m = "$([int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)) MB memory, $([int]((Get-PSDrive C).Free / 1GB)) GB disk free"
  Note "$n; $m; $(Get-Content out\cells.txt -Tail 1 -ErrorAction SilentlyContinue)"
  # Written every 2 s, sent every 30 s: GitHub allows 1000 requests an hour for all jobs together, key backups included.
  if (((Get-Date) - $last).TotalSeconds -lt 30) { Start-Sleep 2; continue }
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
