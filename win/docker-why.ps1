# Which part of a running node makes the machine disappear when Docker Desktop is told to stop? No wallet, no chain.
param([string]$Variant)
. "$PSScriptRoot\lib.ps1"
New-Item -ItemType Directory -Force out | Out-Null
$docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
function Say($m) { $l = "$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  $m"; Write-Host $l; $l | Add-Content out\cells.txt }
Start-App
$a = @('--context', 'desktop-linux', 'run', '-d', '--name', 'why', '--restart', 'unless-stopped',
  '--cap-add', 'NET_ADMIN', '--cap-add', 'NET_RAW', '--device', '/dev/net/tun', '--security-opt', 'apparmor=unconfined', '--security-opt', 'systempaths=unconfined',
  '--sysctl', 'net.ipv4.ip_forward=1', '--sysctl', 'net.ipv4.conf.all.src_valid_mark=1', '--sysctl', 'net.ipv6.conf.all.disable_ipv6=0',
  '-p', '24000:24000/tcp', '-p', '24000:24000/udp')
$cmd = 'while true; do date > /tmp/x; sleep 1; done'
if ($Variant -in 'bind', 'all', 'direct') {
  $d = "$env:RUNNER_TEMP\why-data"; New-Item -ItemType Directory -Force $d | Out-Null
  $a += '-v', "${d}:/data"
  $cmd = 'while true; do date >> /data/x; sync; sleep 1; done'
}
if ($Variant -in 'wg', 'all', 'direct') { $cmd = "apk add -q iproute2 && ip link add wg0 type wireguard && ip addr add 10.9.0.1/24 dev wg0 && ip link set wg0 up && echo wg-up; $cmd" }
$o = & $docker @a alpine sh -c $cmd 2>&1 | Select-Object -Last 1
Say "variant $Variant, container: $o"
Start-Sleep 40
Say "state: $(& $docker --context desktop-linux ps --format '{{.Status}} {{.Ports}}' 2>&1); log: $(& $docker --context desktop-linux logs why 2>&1 | Select-Object -Last 2)"
Start-Sleep 15
for ($i = 1; $i -le 2; $i++) {
  Say "round ${i}: stopping"
  if ($Variant -eq 'direct') { & $docker desktop stop --timeout 90 *> $null; Say "docker desktop stop: exit $LASTEXITCODE" }
  else { $r = (& node $Cli -e 'docker.quit' 2>&1 | Out-String).Trim() -replace '\s+', ' '; Say "docker.quit: $r" }
  Start-Sleep 20
  Say "still alive 20 s later; engine up: $(Test-Docker)"
  Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
  $t = Get-Date; while (-not (Test-Docker) -and ((Get-Date) - $t).TotalSeconds -lt 150) { Start-Sleep 3 }
  Say "engine up again: $(Test-Docker) after $([int]((Get-Date) - $t).TotalSeconds) s"
  Start-Sleep 15
}
Say "ALIVE AT THE END: $Variant"
