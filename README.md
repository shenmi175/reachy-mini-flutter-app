# Reachy Mini Flutter

Flutter migration target for the Reachy Mini desktop control and monitoring app.

## Migration Docs

Read these before making migration changes:

- `AGENTIC.md` - global migration rules, architecture boundaries, and testing policy.
- `docs/migration-roadmap.md` - phased migration plan and status tracker.

Source app:

- `F:\project\reachu-mini-app\desktop-control`

Target priority:

1. Windows Flutter MVP for monitoring and primary control.
2. Windows feature parity for desktop-only capabilities.
3. Windows release hardening.
4. Android and iOS adaptation later.

Current integration target:

- Reachy Mini host: `192.168.1.108`
- Control Agent: `http://192.168.1.108:8044`
- Daemon REST: `http://192.168.1.108:8000`
- Testbench: `http://192.168.1.108:8042`

Desktop-only by default:

- SSH
- NAS setup
- Windows proxy setup
- Control Agent deployment

## Embedded Control Agent

The Control Agent is now maintained inside this workspace at:

- `agent\reachy-control-agent`

Use this embedded copy for new Agent-side fixes. The old `F:\project\reachu-mini-app\reachy-control-agent`
copy is a historical reference unless a task explicitly asks to compare against it.

Agent validation:

```powershell
cd agent\reachy-control-agent
python -m compileall reachy_control_agent
python -m unittest discover -s tests -p "test*.py"
```

## Development

```powershell
flutter pub get
flutter run -d windows
```

Run full validation at phase boundaries, not after every small migration step:

```powershell
flutter analyze
flutter test
flutter build windows
```
