$ErrorActionPreference = 'Stop'
$stateRoot = [IO.Path]::GetFullPath((Join-Path $env:ProgramData 'ReachyMini\state'))
$expectedRoot = [IO.Path]::GetFullPath('C:\ProgramData\ReachyMini\state')
if (-not [string]::Equals($stateRoot, $expectedRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Unexpected controller state root: $stateRoot"
}

$backup = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'controller-state-before-final-cleanup'))
if (-not $backup.StartsWith([IO.Path]::GetFullPath($PSScriptRoot), [StringComparison]::OrdinalIgnoreCase)) {
    throw "Unexpected backup root: $backup"
}
New-Item -ItemType Directory -Path $backup -Force | Out-Null

$operationPath = Join-Path $stateRoot 'backend-operation.json'
if (Test-Path -LiteralPath $operationPath) {
    $operation = Get-Content -LiteralPath $operationPath -Raw | ConvertFrom-Json
    if ($operation.state -notin @('completed', 'failed', 'faulted')) {
        throw "Refusing to archive active operation $($operation.id) in state $($operation.state)"
    }
}

$statePath = Join-Path $stateRoot 'backend-controller.json'
if (Test-Path -LiteralPath $statePath) {
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    if ($state.actualState -notin @('off', 'faulted')) {
        throw "Refusing to archive controller state while actualState=$($state.actualState)"
    }
}

foreach ($name in @('backend-controller.json', 'backend-operation.json', 'backend-health.json', 'backend-controller.lock')) {
    $path = Join-Path $stateRoot $name
    if (Test-Path -LiteralPath $path) {
        Move-Item -LiteralPath $path -Destination (Join-Path $backup $name) -Force
    }
}
