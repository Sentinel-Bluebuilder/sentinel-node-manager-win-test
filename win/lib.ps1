# Start, stop and query the installed app on a throwaway runner.
$Cfg = Join-Path $env:APPDATA 'sentinel-node-manager-solana'
$Cli = Join-Path $env:SRC 'bin\sentinel-node-manager.js'

function Get-AppExe {
  (Get-ChildItem "$env:LOCALAPPDATA\Programs" -Recurse -Filter 'Sentinel Node Manager Solana.exe' -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
}

function Get-AppProc {
  $exe = Get-AppExe
  @(Get-Process | Where-Object { $_.Path -and $_.Path -eq $exe })
}

function Stop-App {
  Get-AppProc | Stop-Process -Force -ErrorAction SilentlyContinue
  $n = 0
  while ((Get-AppProc).Count -and $n++ -lt 20) { Start-Sleep 1 }
  if ((Get-AppProc).Count) { throw 'the app did not stop' }
  Remove-Item (Join-Path $Cfg 'cli-endpoint.json') -ErrorAction SilentlyContinue
}

function Start-App {
  $env:SNM_AUTO_START_CLI = '1'
  $env:SNM_AUTO_START_CLI_TOKEN = 'i-understand-this-opens-a-local-control-channel'
  $t = Get-Date
  $null = Start-Process (Get-AppExe) -PassThru
  while (((Get-Date) - $t).TotalSeconds -lt 90) {
    if (Test-Path (Join-Path $Cfg 'cli-endpoint.json')) {
      $null = & node $Cli -e 'settings.get' 2>$null
      if ($LASTEXITCODE -eq 0) {
        "app answers after $([int]((Get-Date) - $t).TotalSeconds) s"
        return
      }
    }
    Start-Sleep 2
  }
  throw 'the app never answered on its CLI pipe'
}

function Save-Logs($to) {
  New-Item -ItemType Directory -Force $to | Out-Null
  Copy-Item (Join-Path $Cfg 'logs') $to -Recurse -Force -ErrorAction SilentlyContinue
  Copy-Item "$env:SRC\tests\e2e\e2e-calls.json", "$env:SRC\tests\e2e\cli-rest-state.json", "$env:SRC\tests\e2e\reports" $to -Recurse -Force -ErrorAction SilentlyContinue
}

# A half-started Docker accepts a call and never answers, so every question has a time limit.
function Test-Docker {
  $p = Start-Process 'C:\Program Files\Docker\Docker\resources\bin\docker.exe' -ArgumentList '--context', 'desktop-linux', 'info', '--format', '{{.OSType}}' -PassThru -WindowStyle Hidden
  $null = $p.Handle
  if (-not $p.WaitForExit(10000)) { $p.Kill(); return $false }
  $p.ExitCode -eq 0
}

function Repair-Docker {
  if (Test-Docker) { 'Docker answers'; return }
  Start-Service com.docker.service -ErrorAction SilentlyContinue
  Get-Process 'Docker Desktop', 'com.docker.backend' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  wsl.exe --shutdown
  Start-Sleep 3
  Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
  $t = Get-Date
  while (((Get-Date) - $t).TotalSeconds -lt 240) { if (Test-Docker) { "Docker started again after $([int]((Get-Date) - $t).TotalSeconds) s"; return }; Start-Sleep 5 }
  'Docker did not come back in 240 s; going on without it'
}
