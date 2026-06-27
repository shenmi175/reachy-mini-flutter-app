# Embedded Control Agent

`agent/reachy-control-agent` is the independently maintained Control Agent source used by this Flutter migration.

The historical upstream/reference copy remains at:

- `F:\project\reachu-mini-app\reachy-control-agent`

Use the embedded copy for new Agent fixes unless a task explicitly says to compare against the historical source.

## Validation

```powershell
cd E:\develop\reachy_mini_flutter\agent\reachy-control-agent
python -m compileall reachy_control_agent
python -m unittest discover -s tests -p "test*.py"
```

## Deployment Target

- Host: `pollen@192.168.1.108`
- SSH key: `C:\Users\99299\.ssh\reachy_mini_ed25519`

Do not send robot motion or control commands while validating Agent health, snapshot, or live monitoring changes.
