param(
  [Parameter(Mandatory = $true)]
  [string]$ReachyHost,

  [string]$User = "pollen",
  [int]$Port = 22,
  [string]$KeyPath = "",
  [string]$RemoteDir = "/tmp/reachy-control-agent-deploy",
  [switch]$SkipVerify,
  [switch]$BatchMode,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Require-Command {
  param([string]$Name)
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
    throw "Required command not found on PATH: $Name"
  }
}

function Invoke-Checked {
  param(
    [string]$Exe,
    [string[]]$ArgumentList
  )
  Write-Host "[deploy] $Exe $($ArgumentList -join ' ')"
  & $Exe @ArgumentList
  if ($LASTEXITCODE -ne 0) {
    throw "$Exe failed with exit code $LASTEXITCODE"
  }
}

function Quote-Sh {
  param([string]$Value)
  return "'" + $Value.Replace("'", "'""'""'") + "'"
}

function Join-RemotePath {
  param(
    [string]$Left,
    [string]$Right
  )
  return $Left.TrimEnd("/") + "/" + $Right.TrimStart("/")
}

Require-Command "ssh.exe"
Require-Command "scp.exe"
Require-Command "tar.exe"

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentRoot = Split-Path -Parent $scriptRoot
$repoRoot = Split-Path -Parent $agentRoot
$target = "$User@$ReachyHost"
$remoteDir = $RemoteDir.TrimEnd("/")
$remoteArchive = Join-RemotePath $remoteDir "reachy-control-agent.tar.gz"
$remoteInstaller = Join-RemotePath $remoteDir "install-agent-from-archive.sh"
$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("reachy-control-agent-" + [System.Guid]::NewGuid().ToString("N"))
$archive = Join-Path $tempDir "reachy-control-agent.tar.gz"
$installer = Join-Path $tempDir "install-agent-from-archive.sh"

New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

try {
  $tarArgs = @(
    "-czf", $archive,
    "-C", $repoRoot,
    "--exclude=reachy-control-agent/.venv",
    "--exclude=reachy-control-agent/**/__pycache__",
    "--exclude=reachy-control-agent/.pytest_cache",
    "reachy-control-agent"
  )
  Invoke-Checked "tar.exe" $tarArgs

  $verifyFlag = if ($SkipVerify) { "1" } else { "0" }
  $remoteArchiveQuoted = Quote-Sh $remoteArchive
  $workDirQuoted = Quote-Sh (Join-RemotePath $remoteDir "work")
  $installerText = @"
#!/usr/bin/env bash
set -euo pipefail

ARCHIVE=$remoteArchiveQuoted
WORK_DIR=$workDirQuoted
SKIP_VERIFY=$verifyFlag

rm -rf "`$WORK_DIR"
mkdir -p "`$WORK_DIR"
tar -xzf "`$ARCHIVE" -C "`$WORK_DIR"
cd "`$WORK_DIR/reachy-control-agent"
sudo bash ./deploy/install-agent.sh
if [ "`$SKIP_VERIFY" != "1" ]; then
  bash ./deploy/verify-bluetooth-audio.sh
fi
"@
  [System.IO.File]::WriteAllText($installer, $installerText.Replace("`r`n", "`n"), [System.Text.Encoding]::ASCII)

  $sshOptions = @("-o", "StrictHostKeyChecking=accept-new")
  if ($BatchMode) {
    $sshOptions += @("-o", "BatchMode=yes")
  }
  if ($KeyPath.Trim()) {
    $resolvedKey = (Resolve-Path -LiteralPath $KeyPath).Path
    $sshOptions += @("-i", $resolvedKey)
  }

  $sshArgs = @("-p", [string]$Port) + $sshOptions
  $scpArgs = @("-P", [string]$Port) + $sshOptions

  if ($DryRun) {
    Write-Host "[deploy] Dry run complete. Archive packaging validated."
    Write-Host "[deploy] Target: $target"
    Write-Host "[deploy] Remote archive: $remoteArchive"
    Write-Host "[deploy] Remote installer: $remoteInstaller"
    Write-Host "[deploy] Re-run without -DryRun to copy and install on Reachy."
    return
  }

  Invoke-Checked "ssh.exe" ($sshArgs + @($target, "mkdir -p $(Quote-Sh $remoteDir)"))
  Invoke-Checked "scp.exe" ($scpArgs + @($archive, "${target}:$remoteArchive"))
  Invoke-Checked "scp.exe" ($scpArgs + @($installer, "${target}:$remoteInstaller"))
  Invoke-Checked "ssh.exe" (@("-tt") + $sshArgs + @($target, "chmod +x $(Quote-Sh $remoteInstaller) && bash $(Quote-Sh $remoteInstaller)"))

  Write-Host "[deploy] Control Agent deployment finished."
  Write-Host "[deploy] Verify from Windows: curl.exe -s http://$ReachyHost`:8044/api/v2/health"
} finally {
  Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}
