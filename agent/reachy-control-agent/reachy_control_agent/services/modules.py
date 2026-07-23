from __future__ import annotations

from typing import Any

MODULE_STATUSES = {
    "health": "v2-owned",
    "snapshot": "v2-owned",
    "modules": "v2-owned",
    "operations": "v2-owned",
    "commands": "v2-owned",
    "logs": "v2-owned",
    "metrics": "v2-owned",
    "live": "v2-owned",
    "nas": "v2-owned",
    "moves": "v2-owned",
    "look": "v2-owned",
    "bluetooth": "v2-owned",
    "audio": "v2-owned",
}


def module_registry() -> dict[str, Any]:
    modules = [
        "health",
        "snapshot",
        "modules",
        "operations",
        "commands",
        "logs",
        "metrics",
        "live",
        "nas",
        "moves",
        "look",
        "bluetooth",
        "audio",
    ]
    return {
        "modules": [
            {
                "id": module,
                "status": MODULE_STATUSES[module],
            }
            for module in modules
        ],
        "routes": {
            "v2": [
                "GET /api/v2/health",
                "GET /api/v2/snapshot",
                "GET /api/v2/modules",
                "GET /api/v2/operations/{operation_id}",
                "GET /api/v2/nas/config",
                "PUT /api/v2/nas/config",
                "GET /api/v2/nas/status",
                "POST /api/v2/nas/discover",
                "POST /api/v2/nas/mount",
                "POST /api/v2/nas/unmount",
                "POST /api/v2/nas/test",
                "GET /api/v2/moves",
                "GET /api/v2/moves/sim/{move_type}/{name}",
                "GET /api/v2/moves/audio/emotion/{name}",
                "GET /api/v2/model/urdf/{path:path}",
                "GET /api/v2/look/status",
                "GET /api/v2/look/modes",
                "GET /api/v2/bluetooth/status",
                "GET /api/v2/bluetooth/devices",
                "GET /api/v2/audio/routes",
                "GET /api/v2/audio/diagnostics",
                "POST /api/v2/audio/bluetooth-exclusive/start",
                "POST /api/v2/audio/bluetooth-exclusive/stop",
                "GET /api/v2/logs/recent",
                "GET /api/v2/metrics/catalog",
                "GET /api/v2/metrics/summary",
                "GET /api/v2/metrics/recent",
                "POST /api/v2/commands",
                "WS /ws/v2/live",
            ],
            "legacy": [],
        },
    }
