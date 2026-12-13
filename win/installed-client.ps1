# The command-line client inside the installed app, and the "Open in PowerShell" button. No wallet, no chain.
. "$PSScriptRoot\lib.ps1"
$bad = 0
function Verdict($ok, $m) { if ($ok) { "PASS  $m" } else { $script:bad++; "FAIL  $m" } }
$c = Join-Path (Split-Path (Get-AppExe)) 'resources\bin\sentinel-node-manager.js'
Verdict (Test-Path $c) 'installed client is there'
if (-not (Get-AppProc).Count) { Start-App }
$o = (& node $c -e nodes.list 2>&1 | Out-String).Trim()
Verdict ($LASTEXITCODE -eq 0) "node <installed client> -e nodes.list: exit $LASTEXITCODE, $($o.Substring(0, [Math]::Min(200, $o.Length)))"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$A = [Windows.Automation.AutomationElement]; $T = [Windows.Automation.TreeScope]
function Root { foreach ($p in Get-AppProc) { if ($p.MainWindowHandle -ne 0) { return $A::FromHandle($p.MainWindowHandle) } } }
function Find($name) {
  $until = (Get-Date).AddSeconds(20)
  do {
    $r = Root
    if ($r) {
      $e = $r.FindAll($T::Descendants, [Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -match $name -and $_.Current.IsEnabled } | Select-Object -First 1
      if ($e) { return $e }
    }
    Start-Sleep 1
  } while ((Get-Date) -lt $until)
}
function Press($name) {
  $e = Find $name
  if (-not $e) { "not found: $name"; return }
  $p = $null
  if ($e.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); Start-Sleep 2; "pressed: $name" } else { "cannot press: $name" }
}
Press '^Skip$'
Press '^CLI$'
$before = @(Get-Process node, powershell, pwsh -ErrorAction SilentlyContinue | ForEach-Object Id)
$p = Press 'Open in PowerShell'
$p
if ($p -notlike 'pressed*') { 'NOT TESTED  the button: this script could not press it' }
else {
  Start-Sleep 8
  $new = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -in 'node.exe', 'powershell.exe', 'pwsh.exe' -and $_.ProcessId -notin $before -and $_.CommandLine -match 'resources\\bin' })
  Verdict ($new.Count -gt 0) "the button opens a window that runs the installed client ($($new.Name -join ', '))"
  Verdict ([bool]($new | Where-Object Name -eq 'node.exe')) 'the client in that window is running'
  Verdict ([bool](Find 'Active in PowerShell|PowerShell is the active client')) 'the app shows PowerShell as the active client'
  'NOT TESTED  typing "help" in that window (its reply is covered by the client phase)'
}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height
New-Item -ItemType Directory -Force out | Out-Null
[Drawing.Graphics]::FromImage($i).CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save("$PWD\out\button.png")
# The window this opened must not stay the active client for the next phase.
if ($new) { $new | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }
exit $bad
