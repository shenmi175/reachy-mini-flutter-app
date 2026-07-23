param(
    [Parameter(Mandatory = $true)]
    [string]$Version,
    [string]$RuntimeRoot = (Join-Path $PSScriptRoot "runtime"),
    [string]$Configuration = "Release",
    [string]$CertificateThumbprint = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$payload = Join-Path $PSScriptRoot "payload"
$appPayload = Join-Path $payload "app"
$servicePayload = Join-Path $payload "service"
$out = Join-Path $root "dist\installer"

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw ".NET SDK is required to build the WiX bundle."
}

New-Item -ItemType Directory -Force $appPayload, $servicePayload, $out | Out-Null
Copy-Item -Recurse -Force (Join-Path $root "build\windows\x64\runner\Release\*") $appPayload
if (-not (Get-Command dart -ErrorAction SilentlyContinue)) {
    throw "Dart SDK is required to build ReachyBackendController.exe."
}
$controllerSource = Join-Path $root "tool\reachy_backend_controller.dart"
$controllerOutput = Join-Path $appPayload "ReachyBackendController.exe"
dart compile exe $controllerSource -o $controllerOutput
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $controllerOutput)) {
    throw "Failed to compile ReachyBackendController.exe."
}
Copy-Item -Recurse -Force (Join-Path $root "windows_edge_backend") (Join-Path $appPayload "windows_edge_backend")
Copy-Item -Recurse -Force (Join-Path $root "tools") (Join-Path $appPayload "tools")
Copy-Item -Recurse -Force (Join-Path $root "windows_native") (Join-Path $appPayload "windows_native")
Copy-Item -Force (Join-Path $PSScriptRoot "manifest.json") $appPayload

$pythonRuntime = Join-Path $RuntimeRoot "python"
$gstreamerRuntime = Join-Path $RuntimeRoot "gstreamer-1.28.5"
if (-not (Test-Path $pythonRuntime) -or -not (Test-Path $gstreamerRuntime)) {
    throw "Pinned embedded Python and GStreamer 1.28.5 runtimes are required under installer/runtime."
}
Copy-Item -Recurse -Force $pythonRuntime (Join-Path $appPayload "runtime\python")
Copy-Item -Recurse -Force $gstreamerRuntime (Join-Path $appPayload "runtime\gstreamer")

$liveKitVersion = "1.13.3"
$liveKitArchiveSha256 = "D29786E63A11DE390FB8051191A30520CFB687D8F6CB5063B6EF0F748F029727"
$liveKitArchive = Join-Path $env:TEMP "livekit_$liveKitVersion`_windows_amd64.zip"
$liveKitUri = "https://github.com/livekit/livekit/releases/download/v$liveKitVersion/livekit_$liveKitVersion`_windows_amd64.zip"
if (-not (Test-Path -LiteralPath $liveKitArchive) -or
    (Get-FileHash -LiteralPath $liveKitArchive -Algorithm SHA256).Hash -ne $liveKitArchiveSha256) {
    Invoke-WebRequest -Uri $liveKitUri -OutFile $liveKitArchive
}
if ((Get-FileHash -LiteralPath $liveKitArchive -Algorithm SHA256).Hash -ne $liveKitArchiveSha256) {
    throw "Pinned LiveKit $liveKitVersion archive checksum mismatch."
}
$liveKitRuntime = Join-Path $appPayload "runtime\livekit"
New-Item -ItemType Directory -Force $liveKitRuntime | Out-Null
Expand-Archive -LiteralPath $liveKitArchive -DestinationPath $liveKitRuntime -Force
if (-not (Test-Path -LiteralPath (Join-Path $liveKitRuntime "livekit-server.exe"))) {
    throw "Pinned LiveKit archive did not contain livekit-server.exe."
}
Copy-Item -Force (Join-Path $root "windows_native\livekit.yaml") $liveKitRuntime

$runtimeState = Join-Path $appPayload ".reachy-edge"
New-Item -ItemType Directory -Force $runtimeState | Out-Null
Copy-Item -Force (Join-Path $root "windows_edge_backend\config.example.toml") (Join-Path $runtimeState "config.toml")
$pinnedPython = Join-Path $appPayload "runtime\python\python.exe"
$probe = 'import fastapi, json, sys, uvicorn, windows_edge_backend; assert sys.version_info[:2] == (3, 13); print(json.dumps({"pythonVersion":sys.version.split()[0],"executable":sys.executable}))'
$previousPythonPath = $env:PYTHONPATH
try {
    $env:PYTHONPATH = "$appPayload;$appPayload\runtime\python\Lib\site-packages"
    $fingerprint = (& $pinnedPython -c $probe) | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0) { throw "Pinned installer Python failed its dependency probe." }
} finally {
    $env:PYTHONPATH = $previousPythonPath
}
$fingerprint | Add-Member -NotePropertyName interpreterSha256 -NotePropertyValue ((Get-FileHash $pinnedPython -Algorithm SHA256).Hash) -Force
$fingerprint | Add-Member -NotePropertyName requirementsSha256 -NotePropertyValue ((Get-FileHash (Join-Path $root "windows_edge_backend\requirements.txt") -Algorithm SHA256).Hash) -Force
[IO.File]::WriteAllText((Join-Path $runtimeState "python-runtime.json"), ($fingerprint | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))

$winsw = Join-Path $root ".reachy-edge\service\ReachyEdgeService.exe"
$winswXml = Join-Path $servicePayload "ReachyEdgeService.xml"
if (-not (Test-Path $winsw)) {
    throw "Pinned WinSW payload is missing; runtime downloads are forbidden."
}
Copy-Item -Force $winsw (Join-Path $servicePayload "ReachyEdgeService.exe")
Copy-Item -Force $winsw (Join-Path $servicePayload "ReachyLiveKitService.exe")
$serviceConfig = @'
<service>
  <id>ReachyMiniEdge</id>
  <name>Reachy Mini Edge Gateway</name>
  <description>Windows Edge API and supervised Reachy media bridge.</description>
  <executable>%BASE%\runtime\python\python.exe</executable>
  <arguments>-m windows_edge_backend</arguments>
  <workingdirectory>%BASE%</workingdirectory>
  <env name="PYTHONPATH" value="%BASE%;%BASE%\runtime\python\Lib\site-packages" />
  <env name="REACHY_EDGE_CONFIG" value="%BASE%\.reachy-edge\config.toml" />
  <env name="REACHY_EDGE_RUNTIME_IDENTITY_PATH" value="%BASE%\.reachy-edge\edge-runtime.json" />
  <logpath>%ProgramData%\ReachyMini\logs</logpath>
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
'@
[IO.File]::WriteAllText($winswXml, $serviceConfig, [Text.UTF8Encoding]::new($false))

$liveKitWinswXml = Join-Path $servicePayload "ReachyLiveKitService.xml"
$liveKitServiceConfig = @'
<service>
  <id>ReachyMiniLiveKit</id>
  <name>Reachy Mini LiveKit</name>
  <description>Native local LiveKit media server for Reachy Mini.</description>
  <executable>%BASE%\runtime\livekit\livekit-server.exe</executable>
  <arguments>--config "%BASE%\runtime\livekit\livekit.yaml"</arguments>
  <workingdirectory>%BASE%</workingdirectory>
  <logpath>%ProgramData%\ReachyMini\logs</logpath>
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
'@
[IO.File]::WriteAllText($liveKitWinswXml, $liveKitServiceConfig, [Text.UTF8Encoding]::new($false))

dotnet build (Join-Path $PSScriptRoot "ReachyMiniControl.Package.wixproj") `
    -c $Configuration -p:SuiteVersion=$Version -p:PayloadRoot=$payload
$msi = Get-ChildItem (Join-Path $PSScriptRoot "bin\$Configuration") -Recurse -Filter ReachyMiniControl.msi | Select-Object -First 1
if (-not $msi) { throw "MSI build did not produce ReachyMiniControl.msi." }
Copy-Item -Force $msi.FullName $payload

dotnet build (Join-Path $PSScriptRoot "ReachyMiniControl.wixproj") `
    -c $Configuration -p:SuiteVersion=$Version -p:PayloadRoot=$payload
$bundle = Get-ChildItem (Join-Path $PSScriptRoot "bin\$Configuration") -Recurse -Filter ReachyMiniControl.exe | Select-Object -First 1
if (-not $bundle) { throw "Bundle build did not produce ReachyMiniControl.exe." }
$final = Join-Path $out "ReachyMiniControl-$Version-x64.exe"
Copy-Item -Force $bundle.FullName $final

if ($CertificateThumbprint) {
    & signtool sign /sha1 $CertificateThumbprint /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 $final
}
Get-FileHash -Algorithm SHA256 $final | Format-List
