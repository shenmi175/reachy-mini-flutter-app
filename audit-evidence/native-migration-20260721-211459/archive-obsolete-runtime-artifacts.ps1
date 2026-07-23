$ErrorActionPreference = 'Stop'
$runtimeRoot = [IO.Path]::GetFullPath('E:\develop\reachy_mini_flutter\.reachy-edge')
$expectedRoot = [IO.Path]::GetFullPath('E:\develop\reachy_mini_flutter\.reachy-edge')
if (-not [string]::Equals($runtimeRoot, $expectedRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Unexpected runtime root: $runtimeRoot"
}

$archive = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'obsolete-runtime-artifacts'))
New-Item -ItemType Directory -Path $archive -Force | Out-Null

$relativeFiles = @(
    'current-audit-path.txt',
    'dev-wrapper.pid',
    'flutter-settings-audit-exit.txt',
    'network-binding.json',
    'runtime.json',
    'controller\reachybackendcontroller.new.exe',
    'service\cleanup-legacy-edge.ps1'
)

foreach ($relative in $relativeFiles) {
    $source = [IO.Path]::GetFullPath((Join-Path $runtimeRoot $relative))
    if (-not $source.StartsWith($runtimeRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Unexpected obsolete runtime path: $source"
    }
    if (Test-Path -LiteralPath $source) {
        $destination = Join-Path $archive $relative
        New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
        Move-Item -LiteralPath $source -Destination $destination -Force
    }
}

$logRoot = Join-Path $runtimeRoot 'logs'
$logArchive = Join-Path $archive 'logs-before-native-validation'
New-Item -ItemType Directory -Path $logArchive -Force | Out-Null
Get-ChildItem -LiteralPath $logRoot -File -ErrorAction SilentlyContinue | ForEach-Object {
    Move-Item -LiteralPath $_.FullName -Destination (Join-Path $logArchive $_.Name) -Force
}
