param(
    [Parameter(Position = 0)]
    [ValidateSet('setup', 'up', 'down', 'restart', 'status', 'logs', 'doctor', 'dev')]
    [string]$Command = 'status',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$RuntimeRoot = Join-Path $Root '.reachy-edge'
$RuntimeIdentityPath = Join-Path $RuntimeRoot 'edge-runtime.json'
$RuntimeFingerprintPath = Join-Path $RuntimeRoot 'python-runtime.json'
$ConfigPath = Join-Path $RuntimeRoot 'config.toml'
$ConfigExample = Join-Path $Root 'windows_edge_backend\config.example.toml'
$ServiceRoot = Join-Path $RuntimeRoot 'service'
$LogRoot = Join-Path $RuntimeRoot 'logs'
$RunStatePath = Join-Path $RuntimeRoot 'run.json'
$FlutterExitCodePath = Join-Path $RuntimeRoot 'flutter-exit-code.txt'
$FlutterRunner = Join-Path $Root 'tools\flutter-dev-runner.ps1'
$ServiceExe = Join-Path $ServiceRoot 'ReachyEdgeService.exe'
$ServiceXml = Join-Path $ServiceRoot 'ReachyEdgeService.xml'
$EdgeVenvRoot = Join-Path $Root '.venv'
$EdgePython = Join-Path $EdgeVenvRoot 'Scripts\python.exe'
$EdgeVenvConfig = Join-Path $EdgeVenvRoot 'pyvenv.cfg'
$EdgeVenvSitePackages = Join-Path $EdgeVenvRoot 'Lib\site-packages'
$Requirements = Join-Path $Root 'windows_edge_backend\requirements.txt'
$MediaRoot = Join-Path $Root 'edge-media'
$LatestFrame = Join-Path $MediaRoot 'latest-frame.jpg'
$BridgeScript = Join-Path $Root 'tools\edge_media_bridge_gst.py'
$ControllerSource = Join-Path $Root 'tool\reachy_backend_controller.dart'
$ControllerRoot = Join-Path $RuntimeRoot 'controller'
$ControllerExe = Join-Path $ControllerRoot 'ReachyBackendController.exe'
$ServiceName = 'ReachyMiniEdge'
$LiveKitServiceName = 'ReachyMiniLiveKit'
$LiveKitVersion = '1.13.3'
$LiveKitArchiveSha256 = 'D29786E63A11DE390FB8051191A30520CFB687D8F6CB5063B6EF0F748F029727'
$LiveKitRuntimeRoot = Join-Path $RuntimeRoot 'livekit'
$LiveKitExe = Join-Path $LiveKitRuntimeRoot 'livekit-server.exe'
$LiveKitConfig = Join-Path $LiveKitRuntimeRoot 'livekit.yaml'
$LiveKitServiceExe = Join-Path $ServiceRoot 'ReachyLiveKitService.exe'
$LiveKitServiceXml = Join-Path $ServiceRoot 'ReachyLiveKitService.xml'
$ResumeTaskName = 'Reachy Mini Backend Resume'
$FirewallRuleGroup = 'Reachy Mini Control'
$FirewallRuleNames = @(
    'Reachy Mini Edge WebRTC (TCP)',
    'Reachy Mini Edge WebRTC (UDP)'
)
$LiveKitFirewallRuleName = 'Reachy Mini Native LiveKit'
$WinSwUri = 'https://github.com/winsw/winsw/releases/download/v2.12.0/WinSW-x64.exe'
$WinSwSha256 = '05B82D46AD331CC16BDC00DE5C6332C1EF818DF8CEEFCD49C726553209B3A0DA'

function Ensure-Directory([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path | Out-Null
    }
}

function Get-GStreamerPython {
    if (-not (Test-Path -LiteralPath $EdgePython)) {
        throw 'The repository .venv is missing; run setup first.'
    }
    $probe = "import gi; gi.require_version('Gst', '1.0'); from gi.repository import Gst; Gst.init(None)"
    & $EdgePython -c $probe
    if ($LASTEXITCODE -ne 0) {
        throw 'The repository .venv cannot load GStreamer GI bindings.'
    }
    return $EdgePython
}

function Get-EdgeServicePython {
    if (-not (Test-Path -LiteralPath $EdgeVenvConfig)) {
        throw 'The repository .venv is missing; run setup first.'
    }
    # WinSW must supervise the real interpreter process.  When LocalSystem
    # launches the venv redirector it can leave the base interpreter alive
    # after the wrapper reports STOPPED, producing an unkillable orphan that
    # still owns port 8050.  The venv site-packages remain isolated through
    # PYTHONPATH below, so running the recorded base executable is equivalent
    # for this service while preserving one process owner for WinSW.
    $recordedExecutable = Get-Content -LiteralPath $EdgeVenvConfig |
        Where-Object { $_ -match '^executable\s*=\s*(.+)$' } |
        Select-Object -First 1
    if ($recordedExecutable -and $recordedExecutable -match '^executable\s*=\s*(.+)$') {
        $candidate = $Matches[1].Trim()
        if (Test-Path -LiteralPath $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return Get-VenvBasePython
}

function Get-VenvBasePython {
    if ($env:REACHY_EDGE_PYTHON -and (Test-Path -LiteralPath $env:REACHY_EDGE_PYTHON)) {
        return (Resolve-Path -LiteralPath $env:REACHY_EDGE_PYTHON).Path
    }
    $knownCandidates = @(
        "$env:LOCALAPPDATA\Programs\Python\Python313\python.exe",
        'D:\Anaconda3\python.exe'
    )
    foreach ($known in $knownCandidates) {
        if (Test-Path -LiteralPath $known) { return $known }
    }
    throw 'Set REACHY_EDGE_PYTHON to a Python 3.13 interpreter used only to create the repository .venv.'
}

function Test-Edge {
    try {
        $response = Invoke-RestMethod -Uri 'http://127.0.0.1:8050/api/v1/health' -TimeoutSec 2
        return $response.ok -eq $true
    } catch {
        return $false
    }
}

function Wait-Edge([int]$TimeoutSeconds = 30) {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-Edge) { return }
        Start-Sleep -Milliseconds 500
    }
    throw 'Edge API did not become healthy on http://127.0.0.1:8050.'
}

function Get-ServiceRecord {
    return Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
}

function Get-ServiceProcessId {
    $record = Get-CimInstance Win32_Service -Filter "Name='$ServiceName'" -ErrorAction SilentlyContinue
    if ($null -eq $record) { return 0 }
    return [int]$record.ProcessId
}

function Get-EdgePortOwner {
    $owners = @(Get-NetTCPConnection -LocalPort 8050 -State Listen -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty OwningProcess -Unique)
    if ($owners.Count -eq 0) { return 0 }
    if ($owners.Count -ne 1) { throw "Edge port 8050 has multiple owners: $($owners -join ', ')" }
    return [int]$owners[0]
}

function Get-EdgeRuntimeIdentity {
    if (-not (Test-Path -LiteralPath $RuntimeIdentityPath)) { return $null }
    try {
        return Get-Content -LiteralPath $RuntimeIdentityPath -Raw | ConvertFrom-Json
    } catch {
        throw "Edge runtime identity is invalid: $RuntimeIdentityPath"
    }
}

function Test-ProcessDescendsFrom([int]$ProcessId, [int]$AncestorId) {
    if ($ProcessId -le 0 -or $AncestorId -le 0) { return $false }
    $seen = [System.Collections.Generic.HashSet[int]]::new()
    $current = $ProcessId
    while ($current -gt 0 -and $seen.Add($current)) {
        if ($current -eq $AncestorId) { return $true }
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$current" -ErrorAction SilentlyContinue
        if ($null -eq $process) { return $false }
        $current = [int]$process.ParentProcessId
    }
    return $false
}

function Assert-EdgeRuntimeOwned {
    $owner = Get-EdgePortOwner
    if ($owner -le 0) { throw 'Edge API is not listening on port 8050.' }
    $identity = Get-EdgeRuntimeIdentity
    if ($null -eq $identity) { throw "Edge port 8050 owner $owner has no runtime identity file." }
    if ([int]$identity.pid -ne $owner) {
        throw "Edge runtime identity PID $($identity.pid) does not own port 8050 (owner $owner)."
    }
    if ($identity.service -ne 'windows-edge-backend') {
        throw "Edge runtime identity has unexpected service '$($identity.service)'."
    }
    if ([IO.Path]::GetFullPath([string]$identity.workingDirectory) -ne $Root) {
        throw 'Edge runtime working directory does not match this workspace.'
    }
    $servicePid = Get-ServiceProcessId
    if (-not (Test-ProcessDescendsFrom $owner $servicePid)) {
        throw "Edge port owner $owner is not a descendant of WinSW service PID $servicePid."
    }
}

function Stop-OwnedOrphanEdge([int]$ExpectedServicePid = 0) {
    $owner = Get-EdgePortOwner
    if ($owner -le 0) { return }
    $identity = Get-EdgeRuntimeIdentity
    if ($null -eq $identity -or [int]$identity.pid -ne $owner) {
        throw "Refusing to stop unknown Edge port owner $owner without a matching runtime identity."
    }
    if ($identity.service -ne 'windows-edge-backend' -or
        [IO.Path]::GetFullPath([string]$identity.workingDirectory) -ne $Root) {
        throw "Refusing to stop Edge port owner $owner because its identity does not match this workspace."
    }
    if ([int]$identity.bindPort -ne 8050) {
        throw "Refusing to stop Edge port owner $owner because its identity has the wrong bind port."
    }
    if ($ExpectedServicePid -gt 0 -and [int]$identity.parentPid -ne $ExpectedServicePid) {
        throw "Refusing to stop Edge port owner $owner because its recorded WinSW parent does not match."
    }
    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$owner" -ErrorAction SilentlyContinue
    if ($null -eq $process -or
        -not [string]::Equals([IO.Path]::GetFullPath([string]$process.ExecutablePath), [IO.Path]::GetFullPath([string]$identity.executable), [StringComparison]::OrdinalIgnoreCase) -or
        [string]$process.CommandLine -notmatch '(?i)-m\s+windows_edge_backend') {
        throw "Refusing to stop Edge port owner $owner because its executable or command line does not match."
    }
    $actualStartedAt = (Get-Process -Id $owner -ErrorAction Stop).StartTime.ToUniversalTime()
    $recordedStartedAt = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]([double]$identity.startedAt * 1000)).UtcDateTime
    if ([Math]::Abs(($actualStartedAt - $recordedStartedAt).TotalSeconds) -gt 5) {
        throw "Refusing to stop Edge port owner $owner because its creation time does not match."
    }
    try {
        $health = Invoke-RestMethod -Uri 'http://127.0.0.1:8050/api/v1/health' -TimeoutSec 2
        if ($health.data.service -ne 'windows-edge-backend') {
            throw 'Health identity mismatch'
        }
    } catch {
        throw "Refusing to stop Edge port owner $owner because health identity could not be verified."
    }
    & taskkill.exe /PID $owner /T /F | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Failed to terminate owned Edge process tree $owner." }
    $deadline = (Get-Date).AddSeconds(10)
    while ((Get-Date) -lt $deadline -and (Get-EdgePortOwner) -gt 0) {
        Start-Sleep -Milliseconds 200
    }
    if ((Get-EdgePortOwner) -gt 0) { throw 'Owned Edge process stopped but port 8050 remains occupied.' }
    Remove-Item -LiteralPath $RuntimeIdentityPath -Force -ErrorAction SilentlyContinue
}

function Assert-Administrator {
    if (-not (Test-Administrator)) {
        throw 'WinSW service installation requires an elevated PowerShell session.'
    }
}

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-EdgeFirewallRuleProblems {
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath $EdgePython)) {
        $problems.Add('Edge Python executable is missing')
        return $problems
    }
    $expectedProgram = Get-EdgeServicePython
    foreach ($ruleName in $FirewallRuleNames) {
        $rule = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue |
            Where-Object { $_.Enabled -eq 'True' -and $_.Direction -eq 'Inbound' -and $_.Action -eq 'Allow' } |
            Select-Object -First 1
        if ($null -eq $rule) {
            $problems.Add("Missing or disabled inbound firewall rule: $ruleName")
            continue
        }
        $application = $rule | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
        if ($null -eq $application -or
            -not [string]::Equals([IO.Path]::GetFullPath([string]$application.Program), $expectedProgram, [StringComparison]::OrdinalIgnoreCase)) {
            $problems.Add("Firewall rule targets the wrong executable: $ruleName")
        }
    }
    return $problems
}

function Ensure-EdgeFirewallRules {
    Assert-Administrator
    $program = Get-EdgeServicePython
    $protocols = @('TCP', 'UDP')
    for ($index = 0; $index -lt $FirewallRuleNames.Count; $index++) {
        $name = $FirewallRuleNames[$index]
        Get-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue |
            Remove-NetFirewallRule -ErrorAction Stop
        New-NetFirewallRule `
            -DisplayName $name `
            -Group $FirewallRuleGroup `
            -Description 'Allows Reachy Mini WebRTC ICE and media traffic for the pinned Edge runtime.' `
            -Direction Inbound `
            -Action Allow `
            -Enabled True `
            -Profile Any `
            -Program $program `
            -Protocol $protocols[$index] `
            -RemoteAddress LocalSubnet | Out-Null
    }
    Get-NetFirewallRule -DisplayName $LiveKitFirewallRuleName -ErrorAction SilentlyContinue |
        Remove-NetFirewallRule -ErrorAction Stop
    New-NetFirewallRule `
        -DisplayName $LiveKitFirewallRuleName `
        -Group $FirewallRuleGroup `
        -Description 'Allows the native Reachy Mini LiveKit media runtime.' `
        -Direction Inbound `
        -Action Allow `
        -Enabled True `
        -Profile Any `
        -Program $LiveKitExe `
        -RemoteAddress LocalSubnet | Out-Null
    $problems = @(Get-EdgeFirewallRuleProblems)
    if ($problems.Count -gt 0) {
        throw "Unable to verify Edge firewall rules: $($problems -join '; ')"
    }
}

function Assert-WinSwHash {
    if (-not (Test-Path -LiteralPath $ServiceExe)) {
        throw 'WinSW executable is missing.'
    }
    $actual = (Get-FileHash -LiteralPath $ServiceExe -Algorithm SHA256).Hash
    if ($actual -ne $WinSwSha256) {
        throw "WinSW SHA-256 mismatch. Expected $WinSwSha256 but found $actual."
    }
}

function Ensure-WinSw {
    if (-not (Test-Path -LiteralPath $ServiceExe)) {
        Invoke-WebRequest -Uri $WinSwUri -OutFile $ServiceExe
    }
    Assert-WinSwHash
    Copy-Item -LiteralPath $ServiceExe -Destination $LiveKitServiceExe -Force
}

function Ensure-NativeLiveKit {
    Ensure-Directory $LiveKitRuntimeRoot
    $archive = Join-Path $env:TEMP "livekit_$LiveKitVersion`_windows_amd64.zip"
    $uri = "https://github.com/livekit/livekit/releases/download/v$LiveKitVersion/livekit_$LiveKitVersion`_windows_amd64.zip"
    if (-not (Test-Path -LiteralPath $archive) -or
        (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $LiveKitArchiveSha256) {
        Invoke-WebRequest -Uri $uri -OutFile $archive
    }
    $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    if ($actual -ne $LiveKitArchiveSha256) {
        throw "LiveKit archive SHA-256 mismatch. Expected $LiveKitArchiveSha256 but found $actual."
    }
    Expand-Archive -LiteralPath $archive -DestinationPath $LiveKitRuntimeRoot -Force
    if (-not (Test-Path -LiteralPath $LiveKitExe)) {
        throw 'The verified LiveKit archive did not contain livekit-server.exe.'
    }
    Copy-Item -LiteralPath (Join-Path $Root 'windows_native\livekit.yaml') -Destination $LiveKitConfig -Force
}

function Write-LiveKitServiceConfig {
    $xml = @"
<service>
  <id>$LiveKitServiceName</id>
  <name>Reachy Mini LiveKit</name>
  <description>Native local LiveKit media server for Reachy Mini.</description>
  <executable>$LiveKitExe</executable>
  <arguments>--config &quot;$LiveKitConfig&quot;</arguments>
  <workingdirectory>$Root</workingdirectory>
  <logpath>$LogRoot</logpath>
  <log mode="roll-by-size-time">
    <sizeThreshold>10485760</sizeThreshold>
    <pattern>yyyyMMdd</pattern>
    <autoRollAtTime>00:00:00</autoRollAtTime>
    <zipOlderThanNumDays>7</zipOlderThanNumDays>
    <zipDateFormat>yyyyMMdd</zipDateFormat>
  </log>
  <onfailure action="restart" delay="5 sec" />
  <onfailure action="none" />
  <stoptimeout>30 sec</stoptimeout>
</service>
"@
    [IO.File]::WriteAllText($LiveKitServiceXml, $xml, [Text.UTF8Encoding]::new($false))
}

function Grant-CurrentUserServiceControl([string]$TargetServiceName) {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $lines = & sc.exe sdshow $TargetServiceName
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to read the $TargetServiceName service security descriptor."
    }
    $sddlLine = $lines | Where-Object { $_.Trim().StartsWith('D:') } | Select-Object -Last 1
    if (-not $sddlLine) {
        throw "$TargetServiceName returned an empty service security descriptor."
    }
    $sddl = $sddlLine.Trim()
    # Query + start + stop only. The desktop controller cannot reconfigure or
    # delete the service and does not require an elevated Flutter process.
    $ace = "(A;;CCLCSWRPWPLOCRRC;;;$sid)"
    $sidPattern = [regex]::Escape($sid)
    $existingPattern = "\(A;;[^;]*;;;$sidPattern\)"
    if ([regex]::IsMatch($sddl, $existingPattern)) {
        $updated = [regex]::Replace($sddl, $existingPattern, $ace)
    } else {
        $saclIndex = $sddl.IndexOf('S:')
        $updated = if ($saclIndex -ge 0) {
            $sddl.Insert($saclIndex, $ace)
        } else {
            "$sddl$ace"
        }
    }
    if ($updated -eq $sddl) { return }
    & sc.exe sdset $TargetServiceName $updated | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to grant the current user query/start/stop access to $TargetServiceName."
    }
}

function Build-BackendController {
    if (-not (Test-Path -LiteralPath $ControllerSource)) {
        throw "Backend controller source is missing: $ControllerSource"
    }
    $dart = Get-Command dart -ErrorAction SilentlyContinue
    if ($null -eq $dart) {
        throw 'Dart SDK is required to build ReachyBackendController.exe.'
    }
    Ensure-Directory $ControllerRoot
    & $dart.Source compile exe $ControllerSource -o $ControllerExe
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $ControllerExe)) {
        throw 'Failed to build ReachyBackendController.exe.'
    }
}

function Ensure-BackendDataAccess {
    Assert-Administrator
    $dataRoot = Join-Path $env:ProgramData 'ReachyMini'
    $stateRoot = Join-Path $dataRoot 'state'
    Ensure-Directory $stateRoot
    $account = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    & icacls.exe $dataRoot /grant:r "${account}:(OI)(CI)M" /T /C | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Unable to grant the current user access to ReachyMini ProgramData.'
    }
}

function Set-PermanentManualStartupPolicy {
    Assert-Administrator
    Unregister-ScheduledTask -TaskName $ResumeTaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-ItemProperty `
        -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' `
        -Name 'Docker Desktop' `
        -ErrorAction SilentlyContinue
    foreach ($name in @($LiveKitServiceName, $ServiceName)) {
        Set-Service -Name $name -StartupType Manual
    }
}

function Write-ManualDesiredState {
    $preferenceRoot = Join-Path $env:LOCALAPPDATA 'ReachyMini'
    Ensure-Directory $preferenceRoot
    $preferencePath = Join-Path $preferenceRoot 'backend-preference.json'
    $temporary = "$preferencePath.migrating"
    $payload = [ordered]@{
        schemaVersion = 2
        desiredState = 'off'
        updatedAt = (Get-Date).ToUniversalTime().ToString('o')
    }
    [IO.File]::WriteAllText(
        $temporary,
        ($payload | ConvertTo-Json -Compress),
        [Text.UTF8Encoding]::new($false)
    )
    Move-Item -LiteralPath $temporary -Destination $preferencePath -Force
}

function Invoke-BackendController([string[]]$Arguments) {
    if (-not (Test-Path -LiteralPath $ControllerExe)) {
        throw 'ReachyBackendController.exe is missing; run tools/reachy.ps1 setup first.'
    }
    $env:REACHY_ROOT = $Root
    & $ControllerExe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Reachy backend controller failed with exit code $LASTEXITCODE."
    }
}

function Ensure-RuntimeConfig([string]$GstPython) {
    $utf8NoBom = [Text.UTF8Encoding]::new($false)
    $content = Get-Content -LiteralPath $ConfigExample -Raw
    $content = $content.Replace('api_key = "replace-me"', 'api_key = "devkey"')
    $content = $content.Replace('api_secret = "replace-me"', 'api_secret = "devsecretdevsecretdevsecretdev12"')
    $bridgeCommand = "bridge_command = '" + $GstPython + " tools\edge_media_bridge_gst.py'"
    $content = [regex]::Replace($content, '(?m)^bridge_command\s*=.*$', $bridgeCommand)
    $temporary = "$ConfigPath.migrating"
    [IO.File]::WriteAllText($temporary, $content, $utf8NoBom)
    Move-Item -LiteralPath $temporary -Destination $ConfigPath -Force
    $env:REACHY_EDGE_CONFIG = $ConfigPath
    $previousPythonPath = $env:PYTHONPATH
    try {
        $env:PYTHONPATH = "$Root;$EdgeVenvSitePackages"
        & $EdgePython -c 'from windows_edge_backend.config import EdgeBackendConfig; print(EdgeBackendConfig.load().config_hash)'
        if ($LASTEXITCODE -ne 0) { throw "Invalid schema v2 Edge config: $ConfigPath" }
    } finally {
        $env:PYTHONPATH = $previousPythonPath
    }
}

function Write-ServiceConfig {
    $servicePython = Get-EdgeServicePython
    $edgePythonPath = "$Root;$EdgeVenvSitePackages"
    Assert-EdgeServicePython -ServicePython $servicePython -PythonPath $edgePythonPath
    $xml = @"
<service>
  <id>$ServiceName</id>
  <name>Reachy Mini Edge Gateway</name>
  <description>Windows Edge API and supervised Reachy media bridge.</description>
  <executable>$servicePython</executable>
  <arguments>-m windows_edge_backend</arguments>
  <workingdirectory>$Root</workingdirectory>
  <env name="PYTHONPATH" value="$edgePythonPath" />
  <env name="REACHY_EDGE_CONFIG" value="$ConfigPath" />
  <env name="REACHY_EDGE_RUNTIME_IDENTITY_PATH" value="$RuntimeIdentityPath" />
  <logpath>$LogRoot</logpath>
  <log mode="roll-by-size-time">
    <sizeThreshold>10485760</sizeThreshold>
    <pattern>yyyyMMdd</pattern>
    <autoRollAtTime>00:00:00</autoRollAtTime>
    <zipOlderThanNumDays>7</zipOlderThanNumDays>
    <zipDateFormat>yyyyMMdd</zipDateFormat>
  </log>
  <onfailure action="restart" delay="5 sec" />
  <onfailure action="none" />
  <stoptimeout>45 sec</stoptimeout>
</service>
"@
    [IO.File]::WriteAllText($ServiceXml, $xml, [Text.UTF8Encoding]::new($false))
}

function Assert-EdgeServicePython([string]$ServicePython, [string]$PythonPath) {
    if (-not (Test-Path -LiteralPath $ServicePython)) {
        throw "The configured Edge service interpreter is missing: $ServicePython"
    }
    $previousPythonPath = $env:PYTHONPATH
    try {
        $env:PYTHONPATH = $PythonPath
        $probe = @'
import hashlib, importlib.metadata as md, json, pathlib, sys
if sys.version_info[:2] != (3, 13):
    raise SystemExit(f"Python 3.13 required, got {sys.version.split()[0]}")
import fastapi, uvicorn, windows_edge_backend
packages = {name: md.version(name) for name in ("fastapi", "uvicorn", "httpx", "livekit")}
print(json.dumps({"pythonVersion": sys.version.split()[0], "executable": str(pathlib.Path(sys.executable).resolve()), "packages": packages}, separators=(",", ":")))
'@
        # Windows PowerShell 5 rewrites quotes inside a multi-line argument to
        # `python -c`.  Feed the probe through stdin so the validated source is
        # identical in elevated and non-elevated sessions.
        $probeJson = $probe | & $ServicePython -
        if ($LASTEXITCODE -ne 0 -or -not $probeJson) {
            throw 'The configured Edge service interpreter failed its version or dependency probe.'
        }
        $fingerprint = $probeJson | ConvertFrom-Json
        $fingerprint | Add-Member -NotePropertyName requirementsSha256 -NotePropertyValue ((Get-FileHash -LiteralPath $Requirements -Algorithm SHA256).Hash) -Force
        $fingerprint | Add-Member -NotePropertyName interpreterSha256 -NotePropertyValue ((Get-FileHash -LiteralPath $ServicePython -Algorithm SHA256).Hash) -Force
        $fingerprint | Add-Member -NotePropertyName verifiedAt -NotePropertyValue ((Get-Date).ToUniversalTime().ToString('o')) -Force
        [IO.File]::WriteAllText(
            $RuntimeFingerprintPath,
            ($fingerprint | ConvertTo-Json -Depth 5),
            [Text.UTF8Encoding]::new($false)
        )
    } finally {
        $env:PYTHONPATH = $previousPythonPath
    }
}

function Setup-Reachy {
    if (-not (Test-Administrator)) {
        throw 'Reachy setup requires one elevated PowerShell run to install the two manual-start native services and grant start/stop rights.'
    }
    Ensure-Directory $RuntimeRoot
    Ensure-Directory $ServiceRoot
    Ensure-Directory $LogRoot
    Ensure-Directory $MediaRoot
    if (Test-Edge) {
        $mediaStatus = (Invoke-RestMethod -Uri 'http://127.0.0.1:8050/api/v1/media/status' -TimeoutSec 3).data
        if ($mediaStatus.recording.running -eq $true -or $mediaStatus.recording.state -eq 'recording') {
            throw 'Runtime migration is refused while a recording is active. Stop and finalize the recording first.'
        }
    }
    $existing = Get-ServiceRecord
    if ($null -ne $existing) {
        $previousServicePid = Get-ServiceProcessId
        if ($existing.Status -ne 'Stopped') {
            Stop-Service -Name $ServiceName -Force
            (Get-Service -Name $ServiceName).WaitForStatus('Stopped', (New-TimeSpan -Seconds 60))
        }
        Stop-OwnedOrphanEdge -ExpectedServicePid $previousServicePid
    }
    $legacyLockPath = Join-Path (Join-Path $env:ProgramData 'ReachyMini\state') 'backend-controller.lock'
    if (Test-Path -LiteralPath $legacyLockPath) {
        $legacyLock = Get-Item -LiteralPath $legacyLockPath
        if ($legacyLock.Length -eq 0) {
            Remove-Item -LiteralPath $legacyLockPath -Force
        }
    }
    Build-BackendController
    if (-not (Test-Path -LiteralPath $EdgePython)) {
        $basePython = Get-VenvBasePython
        & $basePython -m venv $EdgeVenvRoot
        if ($LASTEXITCODE -ne 0) { throw 'Failed to create the repository Python 3.13 virtual environment.' }
    }
    & $EdgePython -m pip install --require-hashes -r $Requirements --index-url https://pypi.org/simple
    if ($LASTEXITCODE -ne 0) { throw 'Failed to install locked Edge dependencies.' }
    $gstPython = Get-GStreamerPython
    Ensure-RuntimeConfig $gstPython
    & $EdgePython $BridgeScript --check
    if ($LASTEXITCODE -ne 0) { throw 'GStreamer bridge dependency check failed.' }
    Ensure-NativeLiveKit
    Ensure-WinSw
    Write-ServiceConfig
    Write-LiveKitServiceConfig
    $existing = Get-ServiceRecord
    if ($null -eq $existing) {
        Assert-Administrator
        & $ServiceExe install
        if ($LASTEXITCODE -ne 0) { throw 'WinSW failed to install ReachyMiniEdge.' }
    } else {
        if ($existing.Status -ne 'Stopped') { throw 'ReachyMiniEdge must be stopped before updating its service configuration.' }
        # WinSW 2.12 reads the colocated XML on each service start.
    }
    $existingLiveKit = Get-Service -Name $LiveKitServiceName -ErrorAction SilentlyContinue
    if ($null -eq $existingLiveKit) {
        & $LiveKitServiceExe install
        if ($LASTEXITCODE -ne 0) { throw 'WinSW failed to install ReachyMiniLiveKit.' }
    } elseif ($existingLiveKit.Status -ne 'Stopped') {
        throw 'ReachyMiniLiveKit must be stopped before updating its service configuration.'
    }
    Set-PermanentManualStartupPolicy
    Grant-CurrentUserServiceControl $ServiceName
    Grant-CurrentUserServiceControl $LiveKitServiceName
    Ensure-BackendDataAccess
    Ensure-EdgeFirewallRules
    Write-ManualDesiredState
    Write-Host 'Reachy Mini native backend setup completed. Services remain stopped until started from the app.'
}

function Start-Reachy {
    Invoke-BackendController @('start', '--json-lines')
}

function Stop-ActiveMedia {
    if (Test-Edge) {
        try {
            $media = (Invoke-RestMethod -Uri 'http://127.0.0.1:8050/api/v1/media/status' -TimeoutSec 3).data
            if ($media.recording.running -eq $true -and -not $Force) {
                Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8050/api/v1/media/recordings/stop' -TimeoutSec 45 | Out-Null
            }
            $bridgeActive = (
                $media.video.bridge.running -eq $true -or
                [int]$media.video.bridge.activeLeaseCount -gt 0 -or
                $media.daemonMedia.edgeOwnership.edgeOwned -eq $true
            )
            if ($bridgeActive) {
                Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8050/api/v1/media/bridge/stop' -ContentType 'application/json' -Body '{}' -TimeoutSec 10 | Out-Null
            }
        } catch {
            if (-not $Force) { throw }
        }
    }
}

function Stop-Reachy {
    $arguments = @('stop', '--json-lines', '--allow-recording-stop')
    if ($Force) { $arguments += '--force' }
    Invoke-BackendController $arguments
}

function Restart-Reachy {
    $arguments = @('restart', '--json-lines', '--allow-recording-stop')
    if ($Force) { $arguments += '--force' }
    Invoke-BackendController $arguments
}

function Show-Status {
    Invoke-BackendController @('status', '--json')
}

function Show-Logs {
    if (Test-Path -LiteralPath $LogRoot) {
        Get-ChildItem -LiteralPath $LogRoot -File | Sort-Object LastWriteTime -Descending | Select-Object -First 3 | ForEach-Object {
            Write-Host "`n$($_.FullName)"
            Get-Content -LiteralPath $_.FullName -Tail 100
        }
    }
}

function Invoke-Doctor {
    $failures = [System.Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath $EdgePython)) { $failures.Add('Edge Python environment missing') }
    if (-not (Test-Path -LiteralPath $LiveKitExe)) { $failures.Add('Native LiveKit runtime missing') }
    if (-not (Test-Path -LiteralPath $ConfigPath)) { $failures.Add("Edge config missing: $ConfigPath") }
    if ((Test-Path -LiteralPath $ConfigPath) -and (Test-Path -LiteralPath $EdgePython)) {
        $env:REACHY_EDGE_CONFIG = $ConfigPath
        & $EdgePython -c 'from windows_edge_backend.config import EdgeBackendConfig; EdgeBackendConfig.load()'
        if ($LASTEXITCODE -ne 0) { $failures.Add('Edge config TOML is invalid') }
    }
    if (Test-Path -LiteralPath $ServiceExe) {
        try { Assert-WinSwHash } catch { $failures.Add($_.Exception.Message) }
    } else {
        $failures.Add('WinSW service wrapper missing; run setup in an elevated PowerShell session')
    }
    try {
        $null = Get-GStreamerPython
        & $EdgePython $BridgeScript --check
        if ($LASTEXITCODE -ne 0) { $failures.Add('GStreamer bridge check failed') }
    } catch {
        $failures.Add($_.Exception.Message)
    }
    if (-not (Test-Edge)) { $failures.Add('Edge API offline') }
    if (Test-Edge) {
        try { Assert-EdgeRuntimeOwned } catch { $failures.Add($_.Exception.Message) }
    }
    try {
        @(Get-EdgeFirewallRuleProblems) | ForEach-Object { $failures.Add($_) }
    } catch {
        $failures.Add("Unable to inspect Edge firewall rules: $($_.Exception.Message)")
    }
    if ($failures.Count -gt 0) {
        $failures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
        throw "Reachy doctor found $($failures.Count) problem(s)."
    }
    Write-Host 'Reachy doctor passed.'
}

function Start-Development {
    Start-Reachy
    $null = Get-Command flutter -ErrorAction Stop
    Remove-Item -LiteralPath $FlutterExitCodePath -Force -ErrorAction SilentlyContinue
    $arguments = @(
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        ('"{0}"' -f $FlutterRunner),
        '-Root',
        ('"{0}"' -f $Root),
        '-ExitCodePath',
        ('"{0}"' -f $FlutterExitCodePath)
    )
    $process = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WorkingDirectory $Root -NoNewWindow -PassThru
    @{ flutterPid = $process.Id; startedAt = (Get-Date).ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath $RunStatePath -Encoding UTF8
    try {
        $process.WaitForExit()
        if (-not (Test-Path -LiteralPath $FlutterExitCodePath)) {
            throw 'flutter runner exited without writing its exit code'
        }
        $exitCode = [int](Get-Content -LiteralPath $FlutterExitCodePath -Raw)
        if ($exitCode -ne 0) { throw "flutter run exited with code $exitCode" }
    } finally {
        Remove-Item -LiteralPath $RunStatePath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $FlutterExitCodePath -Force -ErrorAction SilentlyContinue
    }
}

switch ($Command) {
    'setup' { Setup-Reachy }
    'up' { Start-Reachy }
    'down' { Stop-Reachy }
    'restart' { Restart-Reachy }
    'status' { Show-Status }
    'logs' { Show-Logs }
    'doctor' { Invoke-Doctor }
    'dev' { Start-Development }
}
