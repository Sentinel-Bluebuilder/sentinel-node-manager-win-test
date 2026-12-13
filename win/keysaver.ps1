# Every 15 s: when the set of node keys changes, store it encrypted on this private repo's release.
# -Once: one pass, exit 1 when keys exist and could not be saved.
# Only the public certificate is here; the private key that opens it is not on GitHub.
param([switch]$Once, [string]$Data = (Join-Path $env:APPDATA 'sentinel-node-manager-solana\nodes'), [string]$All = "$env:RUNNER_TEMP\allkeys")
$log = "$env:RUNNER_TEMP\keysaver.log"
if ($env:EV) { . "$PSScriptRoot\ev.ps1" }
$openssl = 'C:\Program Files\Git\usr\bin\openssl.exe'
if (-not (Test-Path $openssl)) { $openssl = (Get-Command openssl).Source }
$last = ''
$failed = $false
while ($true) {
  $keys = @(Get-ChildItem $data -Recurse -File -Filter *.json -ErrorAction SilentlyContinue | Where-Object { $_.DirectoryName -match '\\keys(\\|$)' })
  $now = ($keys | ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName -ErrorAction SilentlyContinue).Hash)" }) -join ';'
  if ($keys.Count -and $now -ne $last) {
    # Keys are added to earlier ones: a removed node's folder disappears, its key must not.
    foreach ($k in $keys) {
      $to = Join-Path $all $k.FullName.Substring($data.Length + 1)
      New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
      Copy-Item $k.FullName $to -Force
    }
    $stamp = "$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())-$PID"
    $tar = "$env:RUNNER_TEMP\keys-$stamp.tar"; $f = "$env:RUNNER_TEMP\keys-$stamp.cms"
    & "$env:SystemRoot\System32\tar.exe" -cf $tar -C $all .
    & $openssl cms -encrypt -binary -aes256 -outform DER -in $tar -out $f "$PSScriptRoot\backup-cert.pem"
    $ok = $LASTEXITCODE -eq 0
    if ($ok -and $env:EV) { $ok = Send-Ev $f }
    elseif ($ok) { & gh release upload "run-$env:GITHUB_RUN_ID" $f --clobber -R $env:GITHUB_REPOSITORY; $ok = $LASTEXITCODE -eq 0 }
    Remove-Item $tar, $f -ErrorAction SilentlyContinue
    if ($ok) { $last = $now; "$([DateTime]::UtcNow.ToString('s'))Z saved keys-$stamp.cms, $($keys.Count) key file(s)" | Add-Content $log }
    else { $failed = $true; "$([DateTime]::UtcNow.ToString('s'))Z WARNING: key backup failed" | Add-Content $log }
  }
  if ($Once) { exit [int]($failed -or -not $keys.Count) }
  Start-Sleep 15
}
