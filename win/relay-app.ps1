# relay-app.ps1 <verb>: the unpacked app and Docker Desktop on this runner, for tests/e2e/relay-e2e.mjs.
#   start | kill | stop       the app with its CLI server on (stops only the app this script runs)
#   docker-restart | docker-stop | docker-start | vm-kill
param([Parameter(Mandatory)][string]$Verb)
$ErrorActionPreference = 'Stop'
$Exe = Join-Path $env:SRC 'release\win-unpacked\Sentinel Node Manager Solana.exe'
$Cfg = Join-Path $env:APPDATA 'sentinel-node-manager-solana'
$DockerExe = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'

function Get-App { @(Get-Process | Where-Object { $_.Path -and $_.Path -eq $Exe }) }

function Test-Docker {
  $p = Start-Process $DockerExe -ArgumentList 'info', '--format', '{{.OSType}}' -PassThru -WindowStyle Hidden
  $null = $p.Handle
  if (-not $p.WaitForExit(15000)) { $p.Kill(); return $false }
  $p.ExitCode -eq 0
}

function Wait-Docker([int]$Seconds = 600) {
  $t = Get-Date
  while (-not (Test-Docker)) {
    if (((Get-Date) - $t).TotalSeconds -gt $Seconds) { throw "Docker did not answer within $Seconds s" }
    Start-Sleep 5
  }
  "Docker answers after $([int]((Get-Date) - $t).TotalSeconds) s"
}

function Stop-App {
  Get-App | Stop-Process -Force
  $n = 0
  while ((Get-App).Count -and $n++ -lt 30) { Start-Sleep 1 }
  if ((Get-App).Count) { throw 'the app did not stop' }
  Remove-Item (Join-Path $Cfg 'cli-endpoint.json') -ErrorAction SilentlyContinue
}

function Start-App {
  if ((Get-App).Count) { 'the app runs already'; return }
  $env:SNM_AUTO_START_CLI = '1'
  $env:SNM_AUTO_START_CLI_TOKEN = 'i-understand-this-opens-a-local-control-channel'
  $t = Get-Date
  $null = Start-Process $Exe -PassThru -RedirectStandardOutput "$env:RUNNER_TEMP\app-out.log" -RedirectStandardError "$env:RUNNER_TEMP\app-err.log"
  $cli = Join-Path $env:SRC 'bin\sentinel-node-manager.js'
  while (((Get-Date) - $t).TotalSeconds -lt 120) {
    if (Test-Path (Join-Path $Cfg 'cli-endpoint.json')) {
      $null = & node $cli -e 'settings.get' 2>$null
      if ($LASTEXITCODE -eq 0) { "app answers after $([int]((Get-Date) - $t).TotalSeconds) s"; return }
    }
    Start-Sleep 2
  }
  throw 'the app never answered on its CLI pipe'
}

switch ($Verb) {
  'start' { Start-App }
  'kill' { Stop-App }
  'stop' { Stop-App }
  'docker-restart' {
    & $DockerExe desktop restart
    if ($LASTEXITCODE) {
      'docker desktop restart refused; restarting the Docker Desktop program'
      Get-Process 'Docker Desktop', 'com.docker.backend' -ErrorAction SilentlyContinue | Stop-Process -Force
      Start-Sleep 3
      Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
    }
    Wait-Docker
  }
  'docker-stop' {
    & $DockerExe desktop stop
    if ($LASTEXITCODE) { Get-Process 'Docker Desktop', 'com.docker.backend' -ErrorAction SilentlyContinue | Stop-Process -Force }
    $t = Get-Date
    while ((Test-Docker) -and ((Get-Date) - $t).TotalSeconds -lt 120) { Start-Sleep 3 }
    if (Test-Docker) { throw 'Docker still answers after a stop' }
    'Docker stopped'
  }
  'docker-start' {
    & $DockerExe desktop start
    if ($LASTEXITCODE) { Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe' }
    Wait-Docker
  }
  # The nearest thing to a laptop's sleep here: Docker's Linux machine is gone at once, without a clean stop.
  'vm-kill' { wsl.exe --terminate docker-desktop; "wsl terminate exit $LASTEXITCODE" }
  default { throw "unknown verb $Verb" }
}
