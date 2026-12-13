# The client's window: its title (old and new way to open it), "help" typed into it, and the button without Node.js.
. "$PSScriptRoot\lib.ps1"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
New-Item -ItemType Directory -Force out | Out-Null
$bad = 0
$A = [Windows.Automation.AutomationElement]; $T = [Windows.Automation.TreeScope]; $All = [Windows.Automation.Condition]::TrueCondition
function Verdict($ok, $m) { if ($ok) { "PASS  $m" } else { $script:bad++; "FAIL  $m" } }
function Shot($n) {
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height
  [Drawing.Graphics]::FromImage($i).CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save("$PWD\out\$n.png")
}
function Consoles { @($A::RootElement.FindAll($T::Children, $All) | Where-Object { $_.Current.ClassName -in 'CASCADIA_HOSTING_WINDOW_CLASS', 'ConsoleWindowClass' }) }
function Text($w) {
  foreach ($e in $w.FindAll($T::Subtree, $All)) {
    $p = $null
    if ($e.TryGetCurrentPattern([Windows.Automation.TextPattern]::Pattern, [ref]$p)) { $x = $p.DocumentRange.GetText(20000); if ($x -match 'sentinel|Sentinel') { return $x } }
  }
}
function Clients { @(Get-CimInstance Win32_Process | Where-Object { $_.Name -in 'node.exe', 'powershell.exe' -and $_.CommandLine -match 'my tools' }) }

# ─── title, old way and new way, with a space in the path ───
$dir = "$env:RUNNER_TEMP\my tools\bin"; New-Item -ItemType Directory -Force $dir | Out-Null
Copy-Item $Cli $dir; $c = "$dir\sentinel-node-manager.js"
if (-not (Get-AppProc).Count) { Start-App }
foreach ($title in 'OLD', 'Sentinel Node Manager CLI') {
  $before = @(Consoles | ForEach-Object { $_.Current.NativeWindowHandle })
  & node "$PSScriptRoot\title.mjs" $title $c
  Start-Sleep 10
  $w = Consoles | Where-Object { $_.Current.NativeWindowHandle -notin $before } | Select-Object -First 1
  $name = if ($w) { $w.Current.Name } else { '(no new window)' }
  $runs = [bool](Clients | Where-Object Name -eq 'node.exe')
  Shot "title-$(if ($title -eq 'OLD') { 'old' } else { 'new' })"
  if ($title -eq 'OLD') { "CONTROL  old form: window title [$name], client runs: $runs" }
  else {
    Verdict ($name -match 'Sentinel Node Manager CLI') "new form: window title [$name]"
    Verdict $runs 'new form: the client starts from a path with a space'
    if ($w) {
      [Windows.Forms.SendKeys]::SendWait('') # loads the message loop
      try { $w.SetFocus() } catch { "focus: $_" }
      Start-Sleep 1
      [Windows.Forms.SendKeys]::SendWait('help{ENTER}')
      Start-Sleep 6
      Shot 'help'
      $x = Text $w
      if (-not $x) { 'NOT TESTED  help: the text of the window cannot be read, see help.png' }
      else { Verdict ($x -match 'nodes\.list' -and $x -match 'wallet\.get') "help typed in the window lists the commands ($($x.Length) characters on it)" }
    }
  }
  Clients | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep 3
}

# ─── the button without Node.js on the PATH ───
$node = (Get-Command node).Source; $path = $env:PATH
Stop-App
$env:PATH = (($path -split ';') | Where-Object { $_ -and -not (Test-Path (Join-Path $_ 'node.exe')) }) -join ';'
& "$env:SystemRoot\System32\where.exe" node *> $null
"control: where node exits $LASTEXITCODE without it (must not be 0)"
$env:SNM_AUTO_START_CLI = '1'; $env:SNM_AUTO_START_CLI_TOKEN = 'i-understand-this-opens-a-local-control-channel'
$null = Start-Process (Get-AppExe) -PassThru
$env:PATH = $path
Start-Sleep 15
function Find($name, $sec = 15) {
  $until = (Get-Date).AddSeconds($sec)
  do {
    foreach ($p in Get-AppProc) {
      if ($p.MainWindowHandle -eq 0) { continue }
      $e = $A::FromHandle($p.MainWindowHandle).FindAll($T::Descendants, $All) | Where-Object { $_.Current.Name -match $name } | Select-Object -First 1
      if ($e) { return $e }
    }
    Start-Sleep 1
  } while ((Get-Date) -lt $until)
}
function Press($name) { $e = Find $name; $p = $null; if ($e -and $e.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); Start-Sleep 2; $true } else { $false } }
$null = Press '^Skip$'; $null = Press '^CLI$'
$n0 = (Consoles).Count
if (-not (Press 'Open in PowerShell')) { 'NOT TESTED  without Node.js: the button could not be pressed' }
else {
  $m = Find 'needs Node\.js' 8
  Shot 'no-node'
  Verdict ([bool]$m) "without Node.js the app says: $($m.Current.Name)"
  Verdict ((Consoles).Count -eq $n0) 'and opens no window'
}
Stop-App
exit $bad
