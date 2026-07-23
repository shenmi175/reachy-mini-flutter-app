$ErrorActionPreference = 'Stop'
$target = Get-Process -Id 16080 -ErrorAction SilentlyContinue
if ($null -eq $target) {
    exit 0
}
if ($target.ProcessName -ne 'powershell' -or
    $target.StartTime -lt [datetime]'2026-07-21T21:20:00') {
    throw 'Refusing to stop an unverified process.'
}
Stop-Process -Id 16080 -Force
