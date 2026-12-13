# Encrypts a file for the test owner. The key that opens it is not on GitHub.
param([string]$In, [string]$Out)
$o = 'C:\Program Files\Git\usr\bin\openssl.exe'; if (-not (Test-Path $o)) { $o = (Get-Command openssl).Source }
& $o cms -encrypt -binary -aes256 -outform DER -in $In -out $Out "$PSScriptRoot\backup-cert.pem"
exit $LASTEXITCODE
