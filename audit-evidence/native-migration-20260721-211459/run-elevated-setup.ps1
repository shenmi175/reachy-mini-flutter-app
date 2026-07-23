$ErrorActionPreference = 'Stop'
$logPath = Join-Path $PSScriptRoot 'elevated-setup.log'
Start-Transcript -LiteralPath $logPath -Force | Out-Null
$exitCode = 0
try {
    & 'E:\develop\reachy_mini_flutter\tools\reachy.ps1' setup
    if ($LASTEXITCODE -ne 0) {
        throw "Setup returned exit code $LASTEXITCODE."
    }
} catch {
    $_ | Format-List * -Force | Out-String |
        Add-Content -LiteralPath (Join-Path $PSScriptRoot 'elevated-setup-error.log')
    $exitCode = 1
} finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
