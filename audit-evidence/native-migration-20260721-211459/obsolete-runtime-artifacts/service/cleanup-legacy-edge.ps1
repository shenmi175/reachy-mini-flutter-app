$ErrorActionPreference = 'Stop'
$expectedOwner = 40416
$expectedRoot = 41900
$owners = @(Get-NetTCPConnection -LocalPort 8050 -State Listen -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty OwningProcess -Unique)
if ($owners.Count -eq 0) { exit 0 }
if ($owners.Count -ne 1 -or [int]$owners[0] -ne $expectedOwner) {
    throw "Refusing legacy cleanup: expected port owner $expectedOwner, found $($owners -join ', ')"
}
$health = Invoke-RestMethod -Uri 'http://127.0.0.1:8050/api/v1/health' -TimeoutSec 3
if ($health.data.service -ne 'windows-edge-backend') {
    throw 'Refusing legacy cleanup: health identity mismatch'
}
& taskkill.exe /PID $expectedRoot /T /F | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Legacy Edge taskkill failed with $LASTEXITCODE" }
$deadline = (Get-Date).AddSeconds(10)
while ((Get-Date) -lt $deadline -and
    (Get-NetTCPConnection -LocalPort 8050 -State Listen -ErrorAction SilentlyContinue)) {
    Start-Sleep -Milliseconds 200
}
if (Get-NetTCPConnection -LocalPort 8050 -State Listen -ErrorAction SilentlyContinue) {
    throw 'Legacy Edge cleanup completed but port 8050 remains occupied'
}
