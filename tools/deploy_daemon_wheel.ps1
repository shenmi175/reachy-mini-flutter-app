param(
  [string]$RobotHost = "pollen@192.168.1.108",
  [string]$SshKey = "C:\Users\99299\.ssh\reachy_mini_ed25519",
  [string]$DaemonVenv = "/venvs/mini_daemon",
  [string]$AgentVenv = "/opt/reachy-control-agent/.venv",
  [switch]$SkipAgent
)

$ErrorActionPreference = "Stop"

throw "tools/deploy_daemon_wheel.ps1 is deprecated. Do not deploy custom daemon wheels from this workspace; deploy Control Agent changes only."

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$DaemonRoot = Join-Path $Root "external\reachy_mini"
$AgentRoot = Join-Path $Root "agent\reachy-control-agent"

if (!(Test-Path $DaemonRoot)) {
  throw "Daemon source not found: $DaemonRoot"
}
if (!(Test-Path $SshKey)) {
  throw "SSH key not found: $SshKey"
}

function Invoke-Checked {
  param([string]$FilePath, [string[]]$Arguments)
  $previousErrorActionPreference = $ErrorActionPreference
  $global:LASTEXITCODE = 0
  try {
    $ErrorActionPreference = "Continue"
    & $FilePath @Arguments 2>&1 | ForEach-Object { [Console]::Out.WriteLine($_.ToString()) }
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }
  if ($exitCode -ne 0) {
    throw "$FilePath failed with exit code $exitCode"
  }
}

function Build-Wheel {
  param([string]$ProjectRoot, [string]$Pattern)
  Push-Location $ProjectRoot
  try {
    $resolvedRoot = (Resolve-Path $ProjectRoot).Path
    $targets = @()
    $targets += Get-ChildItem -LiteralPath $resolvedRoot -Recurse -Directory -Filter "__pycache__" -Force
    foreach ($name in @("build")) {
      $path = Join-Path $resolvedRoot $name
      if (Test-Path -LiteralPath $path) {
        $targets += Get-Item -LiteralPath $path
      }
    }
    foreach ($target in $targets) {
      $full = $target.FullName
      if (-not $full.StartsWith($resolvedRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to delete outside project root: $full"
      }
      Remove-Item -LiteralPath $full -Recurse -Force
    }
    Invoke-Checked python @("-m", "build", "--wheel")
    $wheel = Get-ChildItem -Path (Join-Path $ProjectRoot "dist") -Filter $Pattern |
      Sort-Object LastWriteTime -Descending |
      Select-Object -First 1
    if ($null -eq $wheel) {
      throw "Wheel not found for pattern $Pattern"
    }
    return $wheel.FullName
  } finally {
    Pop-Location
  }
}

Write-Host "Building daemon wheel from $DaemonRoot"
$DaemonWheel = Build-Wheel $DaemonRoot "reachy_mini-*.whl"
$DaemonWheelName = Split-Path $DaemonWheel -Leaf
Write-Host "Daemon wheel: $DaemonWheelName"

$AgentWheel = $null
$AgentWheelName = $null
if (!$SkipAgent) {
  if (!(Test-Path $AgentRoot)) {
    throw "Agent source not found: $AgentRoot"
  }
  Write-Host "Building Control Agent wheel from $AgentRoot"
  $AgentWheel = Build-Wheel $AgentRoot "reachy_control_agent-*.whl"
  $AgentWheelName = Split-Path $AgentWheel -Leaf
  Write-Host "Agent wheel: $AgentWheelName"
}

Write-Host "Uploading wheel(s) to $RobotHost"
Invoke-Checked scp @("-i", $SshKey, $DaemonWheel, "$RobotHost`:/tmp/$DaemonWheelName")
if (!$SkipAgent -and $AgentWheel -and $AgentWheelName) {
  Invoke-Checked scp @("-i", $SshKey, $AgentWheel, "$RobotHost`:/tmp/$AgentWheelName")
}

$RemoteScript = @"
set -eu
echo "[deploy] installing daemon wheel"
$DaemonVenv/bin/python -m pip install --force-reinstall --no-deps /tmp/$DaemonWheelName
chmod +x $DaemonVenv/lib/python3.12/site-packages/reachy_mini/daemon/app/services/wireless/launcher.sh
if [ -f /etc/systemd/system/reachy-mini-daemon.service.d/overlay.conf ]; then
  sudo mv /etc/systemd/system/reachy-mini-daemon.service.d/overlay.conf /etc/systemd/system/reachy-mini-daemon.service.d/overlay.conf.disabled-`$(date +%Y%m%d%H%M%S)
fi
sudo systemctl daemon-reload
sudo systemctl disable --now bluealsa-aplay.service 2>/dev/null || true
systemctl --user mask --now pipewire-pulse.service pipewire.service wireplumber.service pipewire-pulse.socket pipewire.socket 2>/dev/null || true
sudo systemctl restart reachy-mini-daemon.service
for attempt in `$(seq 1 120); do
  if curl -fsS http://127.0.0.1:8000/api/daemon/status >/tmp/reachy-daemon-status.json 2>/dev/null; then
    break
  fi
  if [ "`$attempt" = "120" ]; then
    echo "[deploy] daemon did not become healthy"
    systemctl status reachy-mini-daemon.service --no-pager -l || true
    journalctl -u reachy-mini-daemon.service -n 120 --no-pager || true
    exit 1
  fi
  sleep 2
done
"@

if (!$SkipAgent -and $AgentWheelName) {
  $RemoteScript += @"

echo "[deploy] installing Control Agent wheel"
sudo $AgentVenv/bin/python -m pip install --force-reinstall --no-deps /tmp/$AgentWheelName
mkdir -p /opt/reachy-control-agent/deploy
sudo mkdir -p /etc/systemd/system/reachy-control-agent.service.d
printf '[Service]\nWorkingDirectory=/opt/reachy-control-agent/deploy\n' | sudo tee /etc/systemd/system/reachy-control-agent.service.d/wheel.conf >/dev/null
sudo systemctl daemon-reload
sudo systemctl restart reachy-control-agent.service
sleep 3
"@
} else {
  $RemoteScript += @"

mkdir -p /opt/reachy-control-agent/deploy
sudo mkdir -p /etc/systemd/system/reachy-control-agent.service.d
printf '[Service]\nWorkingDirectory=/opt/reachy-control-agent/deploy\n' | sudo tee /etc/systemd/system/reachy-control-agent.service.d/wheel.conf >/dev/null
sudo systemctl daemon-reload
sudo systemctl restart reachy-control-agent.service
sleep 3
"@
}

$RemoteScript += @"

echo "[deploy] daemon status"
systemctl is-active reachy-mini-daemon.service
echo "[deploy] agent status"
systemctl is-active reachy-control-agent.service
echo "[deploy] daemon health"
curl -fsS http://127.0.0.1:8000/api/daemon/status >/tmp/reachy-daemon-status.json
cat /tmp/reachy-daemon-status.json
echo
echo "[deploy] agent health"
curl -fsS http://127.0.0.1:8044/api/v2/health
echo
"@

Write-Host "Installing on robot and restarting services"
$RemoteScript = $RemoteScript.Replace("`r`n", "`n").Replace("`r", "`n")
$RemoteTemp = Join-Path ([System.IO.Path]::GetTempPath()) ("reachy-deploy-" + [System.Guid]::NewGuid().ToString("N") + ".sh")
[System.IO.File]::WriteAllText($RemoteTemp, $RemoteScript, [System.Text.UTF8Encoding]::new($false))
try {
  Invoke-Checked scp @("-i", $SshKey, $RemoteTemp, "$RobotHost`:/tmp/reachy-deploy.sh")
  Invoke-Checked ssh @("-i", $SshKey, $RobotHost, "bash /tmp/reachy-deploy.sh")
} finally {
  Remove-Item -LiteralPath $RemoteTemp -Force -ErrorAction SilentlyContinue
}

Write-Host "Deployment completed"
