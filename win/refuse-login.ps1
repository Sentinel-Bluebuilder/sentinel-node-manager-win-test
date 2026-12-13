# Makes the test server refuse this lane's login, as a lost server would: only once its node waits for the bond.
# Touches the login file of our own test user and nothing else.
. "$PSScriptRoot\lib.ps1"
$nodes = & node $Cli -e 'nodes.list' 2>$null | Out-String | ConvertFrom-Json
$n = @($nodes | Where-Object { $_.target -eq 'remote' -and $_.moniker -eq 'cli-rest' })
if ($n.Count -ne 1 -or $n[0].removalStage -ne 'unbonding') { "not done: remote nodes $($n.Count), stage $($n[0].removalStage)"; exit 1 }
"node $($n[0].moniker) waits for its bond until $($n[0].unbondsAt)"
$ssh = '-o', 'BatchMode=yes', '-o', 'IdentitiesOnly=yes', '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=15', '-p', $env:SSH_PORT, '-i', $env:SSH_KEYFILE, "$env:SSH_USER@$env:SSH_HOST"
icacls $env:SSH_KEYFILE /inheritance:r /grant:r "$($env:USERNAME):F" | Out-Null
& ssh @ssh 'echo login-works'
if ($LASTEXITCODE) { 'not done: the login did not work before the change, so a refusal after it would prove nothing'; exit 1 }
& ssh @ssh 'mv ~/.ssh/authorized_keys ~/.ssh/authorized_keys.aside'
if ($LASTEXITCODE) { 'the login file was not moved'; exit 1 }
& ssh @ssh 'echo still-works' 2>&1 | ForEach-Object { "$_" }
if ($LASTEXITCODE -eq 0) { 'the server still accepts the login'; exit 1 }
'the server now refuses the login'
Stop-App
Start-App
exit 0
