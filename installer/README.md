# Reachy Mini Control native installer

The release artifact is one signed `ReachyMiniControl-<version>-x64.exe` WiX
Burn bundle. Reachy does not require, start, stop, or inspect Docker Desktop or
WSL as part of backend readiness.

Runtime layout:

- immutable binaries: `%ProgramFiles%\Reachy Mini Control`
- machine configuration, state, logs and media: `%ProgramData%\ReachyMini`
- per-user preferences: `%LocalAppData%\ReachyMini`

Builds require a Flutter Windows release, the pinned embedded Python/GStreamer
payload, a vendored WinSW binary, and the checksum-verified LiveKit Server
1.13.3 Windows archive. Runtime downloads and `pip install` are forbidden after
the installer has been assembled. Upgrades are major-upgrade MSI
transactions; uninstallation removes the service and product binaries while
preserving ProgramData by default.

`ReachyBackendController.exe` is the only supported lifecycle authority for the
`ReachyMiniLiveKit` and `ReachyMiniEdge` services. Both services use permanent
manual start. Opening or refreshing the Flutter app only reads status; only an
explicit Start action launches the backend. There is no logon resume task.

The MSI registers local-subnet inbound TCP and UDP firewall exceptions for the
Edge Python and native LiveKit runtimes. These program-scoped rules are required
by WebRTC ICE: opening only the Edge HTTP port is insufficient because the RTC
clients use media ports. Development installs
apply and verify equivalent rules through an elevated `tools/reachy.ps1 setup`.

WiX v7 builds intentionally remain blocked until the project owner reviews and
accepts the OSMF EULA. The build must not auto-accept that legal agreement.
