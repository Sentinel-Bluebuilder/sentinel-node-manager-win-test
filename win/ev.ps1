# Evidence goes to our own test server over SSH when EV is set, so that GitHub's request limit cannot stop it.
$EvKey = "$env:RUNNER_TEMP\ev-key"
$EvOpt = @('-q', '-i', $EvKey, '-o', 'BatchMode=yes', '-o', 'IdentitiesOnly=yes', '-o', 'StrictHostKeyChecking=accept-new', '-o', "UserKnownHostsFile=$env:RUNNER_TEMP\ev-hosts", '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=5', '-o', 'ServerAliveCountMax=3')
$EvTo = "$env:SSH_USER@$env:SSH_HOST"
function Set-EvKey([string]$key) {
  [IO.File]::WriteAllText($EvKey, $key.Trim().Replace("`r", '') + "`n")
  icacls $EvKey /inheritance:r /grant:r "$($env:USERNAME):F" | Out-Null
}
function Invoke-Ev([string]$cmd) { & ssh @EvOpt -p $env:SSH_PORT $EvTo $cmd }
# Sends under a temporary name first: a machine lost in the middle must not leave half a file under the real one.
function Send-Ev([string]$file) {
  $n = Split-Path $file -Leaf; $t = "$n.$PID.part"
  & scp @EvOpt -P $env:SSH_PORT $file "${EvTo}:evidence/$env:BUILD/$t" 2> $null
  if ($LASTEXITCODE) { return $false }
  Invoke-Ev "mv evidence/$env:BUILD/$t evidence/$env:BUILD/$n" 2> $null
  $LASTEXITCODE -eq 0
}
