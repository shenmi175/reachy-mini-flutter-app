param(
  [Parameter(Mandatory = $true)]
  [string]$ReachyHost,

  [string]$User = "pollen",
  [int]$Port = 22,
  [string]$KeyPath = "",
  [string]$BuildPython = "",
  [string]$WheelPath = "",
  [string]$RemoteDir = "/tmp/reachy-control-agent-deploy",
  [switch]$SkipBuild,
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
  param([string]$Exe, [string[]]$ArgumentList)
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
  param([string]$Left, [string]$Right)
  return $Left.TrimEnd("/") + "/" + $Right.TrimStart("/")
}

function Resolve-BuildPython {
  if ($BuildPython.Trim()) {
    return (Get-Command $BuildPython -ErrorAction Stop).Source
  }
  $repositoryVenv = Join-Path (Split-Path -Parent (Split-Path -Parent $agentRoot)) ".venv\Scripts\python.exe"
  if (Test-Path -LiteralPath $repositoryVenv) {
    return (Resolve-Path -LiteralPath $repositoryVenv).Path
  }
  throw "Repository .venv is missing. Run tools/reachy.ps1 setup before building the Agent wheel."
}

Require-Command "ssh.exe"
Require-Command "scp.exe"

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentRoot = Split-Path -Parent $scriptRoot
$target = "$User@$ReachyHost"
$remoteDir = $RemoteDir.TrimEnd("/")
$pyproject = Join-Path $agentRoot "pyproject.toml"
$versionMatch = Select-String -LiteralPath $pyproject -Pattern '^version\s*=\s*"([^"]+)"$' | Select-Object -First 1
if (-not $versionMatch) { throw "Unable to read Agent version from $pyproject" }
$version = $versionMatch.Matches[0].Groups[1].Value

if (-not $SkipBuild -and -not $WheelPath.Trim()) {
  $python = Resolve-BuildPython
  Invoke-Checked $python @(
    "-m", "build", "--wheel", "--no-isolation",
    "--outdir", (Join-Path $agentRoot "dist"),
    $agentRoot
  )
}

$wheel = if ($WheelPath.Trim()) {
  Get-Item -LiteralPath (Resolve-Path -LiteralPath $WheelPath).Path
} else {
  Get-Item -LiteralPath (Join-Path $agentRoot "dist\reachy_control_agent-$version-py3-none-any.whl")
}
$wheelHash = (Get-FileHash -LiteralPath $wheel.FullName -Algorithm SHA256).Hash
$service = Join-Path $scriptRoot "reachy-control-agent.service"
$bluetoothService = Join-Path $scriptRoot "reachy-bluetooth-audio@.service"
$bluetoothHelper = Join-Path $scriptRoot "bluetooth-player-helper.sh"
$asoundrc = Join-Path $scriptRoot "reachymini-asoundrc"
$verify = Join-Path $scriptRoot "verify-bluetooth-audio.sh"
foreach ($required in @($service, $bluetoothService, $bluetoothHelper, $asoundrc, $verify)) {
  if (-not (Test-Path -LiteralPath $required)) { throw "Missing deployment file: $required" }
}

$remoteWheel = Join-RemotePath $remoteDir $wheel.Name
$remoteService = Join-RemotePath $remoteDir "reachy-control-agent.service"
$remoteBluetoothService = Join-RemotePath $remoteDir "reachy-bluetooth-audio@.service"
$remoteBluetoothHelper = Join-RemotePath $remoteDir "bluetooth-player-helper.sh"
$remoteAsoundrc = Join-RemotePath $remoteDir "reachymini-asoundrc"
$remoteVerify = Join-RemotePath $remoteDir "verify-bluetooth-audio.sh"
$remoteInstaller = Join-RemotePath $remoteDir "install-agent-wheel.sh"
$tempDir = Join-Path ([IO.Path]::GetTempPath()) ("reachy-agent-wheel-" + [Guid]::NewGuid().ToString("N"))
$installer = Join-Path $tempDir "install-agent-wheel.sh"
New-Item -ItemType Directory -Path $tempDir | Out-Null

try {
  $verifyFlag = if ($SkipVerify) { "1" } else { "0" }
  $installerText = @"
#!/usr/bin/env bash
set -euo pipefail

APP_DIR=/opt/reachy-control-agent
WHEEL=$(Quote-Sh $remoteWheel)
SERVICE_FILE=$(Quote-Sh $remoteService)
BLUETOOTH_SERVICE_FILE=$(Quote-Sh $remoteBluetoothService)
BLUETOOTH_HELPER_FILE=$(Quote-Sh $remoteBluetoothHelper)
ASOUNDRC_FILE=$(Quote-Sh $remoteAsoundrc)
VERIFY_SCRIPT=$(Quote-Sh $remoteVerify)
MIN_VERSION=$(Quote-Sh $version)
SKIP_VERIFY=$verifyFlag

if ! sudo -n true; then
  echo SUDO_NOPASSWD_REQUIRED >&2
  exit 23
fi

sudo mkdir -p "`$APP_DIR"
sudo install -d -o pollen -g pollen /var/lib/reachy-control-agent
if getent group systemd-journal >/dev/null 2>&1; then
  sudo usermod -a -G systemd-journal pollen
fi
printf '%s\n' \
  'pollen ALL=(root) NOPASSWD: /usr/bin/journalctl -u reachy-control-agent.service -u reachy-mini-daemon.service -n 80 --no-pager -o short-iso' | \
  sudo tee /etc/sudoers.d/reachy-control-agent-journal >/dev/null
sudo chmod 0440 /etc/sudoers.d/reachy-control-agent-journal
sudo visudo -cf /etc/sudoers.d/reachy-control-agent-journal
if [ ! -x "`$APP_DIR/.venv/bin/python" ]; then
  sudo python3 -m venv "`$APP_DIR/.venv"
fi
if ! sudo "`$APP_DIR/.venv/bin/python" - <<'PY'
import fastapi
import httpx
import psutil
import uvicorn
import websockets
PY
then
  sudo "`$APP_DIR/.venv/bin/pip" install \
    "fastapi>=0.110" "uvicorn[standard]>=0.27" "httpx>=0.27" \
    "psutil>=5.9" "websockets>=12"
fi
sudo "`$APP_DIR/.venv/bin/pip" install --no-deps --force-reinstall "`$WHEEL"
sudo rm -f /tmp/*camera-preview* /tmp/*latest-frame* 2>/dev/null || true
sudo find /var/lib/reachy-control-agent -maxdepth 2 -type f \
  \( -name '*camera-preview*' -o -name '*latest-frame*' \) -delete 2>/dev/null || true
sudo install -m 0644 "`$SERVICE_FILE" /etc/systemd/system/reachy-control-agent.service
sudo install -m 0644 "`$BLUETOOTH_SERVICE_FILE" /etc/systemd/system/reachy-bluetooth-audio@.service
sudo install -m 0755 "`$BLUETOOTH_HELPER_FILE" "`$APP_DIR/deploy/bluetooth-player-helper.sh"
if [ -f /home/pollen/.asoundrc ] && ! cmp -s "`$ASOUNDRC_FILE" /home/pollen/.asoundrc; then
  sudo cp -a /home/pollen/.asoundrc /home/pollen/.asoundrc.pre-control-agent
fi
sudo install -o pollen -g pollen -m 0644 "`$ASOUNDRC_FILE" /home/pollen/.asoundrc
printf '%s\n' \
  'pollen ALL=(root) NOPASSWD: /opt/reachy-control-agent/deploy/bluetooth-player-helper.sh start *' \
  'pollen ALL=(root) NOPASSWD: /opt/reachy-control-agent/deploy/bluetooth-player-helper.sh stop *' \
  'pollen ALL=(root) NOPASSWD: /opt/reachy-control-agent/deploy/bluetooth-player-helper.sh inspect *' | \
  sudo tee /etc/sudoers.d/reachy-control-agent-bluetooth >/dev/null
sudo chmod 0440 /etc/sudoers.d/reachy-control-agent-bluetooth
sudo visudo -cf /etc/sudoers.d/reachy-control-agent-bluetooth
sudo systemctl daemon-reload
if systemctl list-unit-files bluealsa.service >/dev/null 2>&1; then
  sudo systemctl enable --now bluealsa.service
fi
if systemctl list-unit-files bluealsa-aplay.service >/dev/null 2>&1; then
  sudo systemctl disable --now bluealsa-aplay.service || true
fi
systemctl --user mask --now \
  pipewire-pulse.service pipewire.service wireplumber.service \
  pipewire-pulse.socket pipewire.socket 2>/dev/null || true
sudo systemctl enable reachy-control-agent.service
sudo systemctl restart reachy-control-agent.service
if [ "`$SKIP_VERIFY" != "1" ]; then
  REACHY_CONTROL_AGENT_MIN_VERSION="`$MIN_VERSION" bash "`$VERIFY_SCRIPT"
fi
systemctl status reachy-control-agent.service --no-pager
"@
  [IO.File]::WriteAllText(
    $installer,
    $installerText.Replace("`r`n", "`n"),
    [Text.Encoding]::ASCII
  )

  $sshOptions = @("-o", "StrictHostKeyChecking=accept-new")
  if ($BatchMode) { $sshOptions += @("-o", "BatchMode=yes") }
  if ($KeyPath.Trim()) {
    $sshOptions += @("-i", (Resolve-Path -LiteralPath $KeyPath).Path)
  }
  $sshArgs = @("-p", [string]$Port) + $sshOptions
  $scpArgs = @("-P", [string]$Port) + $sshOptions

  Write-Host "[deploy] Agent wheel: $($wheel.FullName)"
  Write-Host "[deploy] Version: $version"
  Write-Host "[deploy] SHA-256: $wheelHash"
  if ($DryRun) {
    Write-Host "[deploy] Dry run complete; no robot connection was attempted."
    return
  }

  Invoke-Checked "ssh.exe" ($sshArgs + @($target, "mkdir -p $(Quote-Sh $remoteDir)"))
  Invoke-Checked "scp.exe" ($scpArgs + @($wheel.FullName, "${target}:$remoteWheel"))
  Invoke-Checked "scp.exe" ($scpArgs + @($service, "${target}:$remoteService"))
  Invoke-Checked "scp.exe" ($scpArgs + @($bluetoothService, "${target}:$remoteBluetoothService"))
  Invoke-Checked "scp.exe" ($scpArgs + @($bluetoothHelper, "${target}:$remoteBluetoothHelper"))
  Invoke-Checked "scp.exe" ($scpArgs + @($asoundrc, "${target}:$remoteAsoundrc"))
  Invoke-Checked "scp.exe" ($scpArgs + @($verify, "${target}:$remoteVerify"))
  Invoke-Checked "scp.exe" ($scpArgs + @($installer, "${target}:$remoteInstaller"))
  Invoke-Checked "ssh.exe" (@("-tt") + $sshArgs + @(
    $target,
    "chmod +x $(Quote-Sh $remoteInstaller) $(Quote-Sh $remoteVerify) && bash $(Quote-Sh $remoteInstaller)"
  ))
  Write-Host "[deploy] Control Agent wheel deployment finished."
} finally {
  Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}
