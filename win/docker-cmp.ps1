# docker.quit / docker.forceQuit, each followed by docker.start, with the engine asked directly. No wallet, no chain.
param([string]$Install = 'default')
. "$PSScriptRoot\lib.ps1"
New-Item -ItemType Directory -Force out | Out-Null
$dd = 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
$t0 = Get-Date
$bad = 0
function Say($m) { $l = "$([DateTime]::UtcNow.ToString('HH:mm:ss'))Z  $m"; Write-Host $l; $l | Add-Content out\cells.txt }
function Service { "$((Get-Service com.docker.service -ErrorAction SilentlyContinue).Status)" }
function Procs { @(Get-Process 'Docker Desktop', 'com.docker.backend' -ErrorAction SilentlyContinue) }
function State { "Docker processes $((Procs).Count), service $(Service), engine up $(Test-Docker)" }
function Wait-Docker([bool]$want, [int]$sec) { $t = Get-Date; while (((Get-Date) - $t).TotalSeconds -lt $sec) { if ((Test-Docker) -eq $want) { return [int]((Get-Date) - $t).TotalSeconds }; Start-Sleep 3 }; return -1 }
function Nm($c) {
  $s = Get-Date; Say "> $c"
  $o = (& node $Cli -e $c 2>&1 | Out-String).Trim() -replace '\s+', ' '
  $rc = $LASTEXITCODE
  Say "$c -> exit $rc, $([int]((Get-Date) - $s).TotalSeconds) s: $($o.Substring(0, [Math]::Min(700, $o.Length)))"
  [pscustomobject]@{ Rc = $rc; Text = $o }
}
function Verdict($ok, $name) { if ($ok) { Say "PASS  $name" } else { $script:bad++; Say "FAIL  $name" } }
function Shot($n) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height
  [Drawing.Graphics]::FromImage($i).CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save("$PWD\out\$n.png")
}
function Cell($stop, $tag) {
  Say "--- $tag"
  # A repair would start Docker with administrator rights, which would spoil the last cells.
  if ($tag -like 'admin*' -and -not (Test-Docker)) { Say (Repair-Docker) }
  if (-not (Test-Docker)) { $script:bad++; Say "NOT VALID  ${tag}: Docker was not up before"; Shot "$tag-not-valid"; return }
  $svc = Service
  Say "before: $(State)"
  $q = Nm $stop
  $down = -not (Test-Docker)
  Say "right after the reply: $(State)"
  Verdict ($q.Rc -eq 0 -and $q.Text -match '"quit": true' -and $down) "$tag  $stop says quit: true and the engine is gone"
  if ($stop -eq 'docker.forceQuit') { Verdict ((Service) -eq $svc) "$tag  the Windows service is as before ($svc -> $(Service))" }
  $s = Nm 'docker.start'
  $u = Wait-Docker $true 150
  Say "engine up after $u s (-1 = not in 150 s); $(State)"
  Verdict ($s.Rc -eq 0 -and $u -ge 0) "$tag  docker.start brings the engine back"
  Shot $tag
}

Say "install: $Install, AlwaysRunService: $((Get-ChildItem "$env:APPDATA\Docker", "$env:ProgramData\DockerDesktop" -Filter '*settings*.json' -ErrorAction SilentlyContinue | Select-String -Pattern 'alwaysRunService"?\s*:\s*\w+' | ForEach-Object { $_.Matches.Value }) -join '; ')"
Start-App
$docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
Say "a container with a restart rule, as the app's nodes have: $(& $docker --context desktop-linux run -d --restart unless-stopped --name beat busybox sleep 100000 2>&1 | Select-Object -Last 1)"
Cell 'docker.quit' 'admin-quit'
Cell 'docker.forceQuit' 'admin-forceQuit'

try { Stop-App } catch { Say "app stop: $_" }
Copy-Item "$env:LOCALAPPDATA\Docker\log\host" out\docker-log -Recurse -Force -ErrorAction SilentlyContinue
Copy-Item (Join-Path $Cfg 'logs') out\app-logs -Recurse -Force -ErrorAction SilentlyContinue
Say "$bad failed or not valid"
exit $bad
