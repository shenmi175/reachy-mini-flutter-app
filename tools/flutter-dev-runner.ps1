param(
    [Parameter(Mandatory = $true)]
    [string]$Root,
    [Parameter(Mandatory = $true)]
    [string]$ExitCodePath
)

$ErrorActionPreference = 'Stop'
$exitCode = 1
try {
    Set-Location -LiteralPath $Root
    & flutter run -d windows
    if ($null -ne $LASTEXITCODE) {
        $exitCode = [int]$LASTEXITCODE
    }
} catch {
    Write-Error $_ -ErrorAction Continue
} finally {
    [IO.File]::WriteAllText($ExitCodePath, $exitCode.ToString())
}
exit $exitCode
