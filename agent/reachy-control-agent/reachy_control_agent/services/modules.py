from __future__ import annotations

from typing import Any

MODULE_STATUSES = {
    "health": "v2-owned",
    "snapshot": "v2-owned",
    "modules": "v2-owned",
    "commands": "v2-owned",
    "logs": "v2-owned",
    "metrics": "v2-owned",
    "live": "v2-owned",
    "webrtc": "v2-owned",
    "media": "v2-owned",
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
        "commands",
            "logs",
            "metrics",
            "live",
        "webrtc",
        "media",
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
                "GET /api/v2/cameras",
                "GET /api/v2/cameras/stream",
                "GET /api/v2/media/library/config",
                "PUT /api/v2/media/library/config",
                "GET /api/v2/media/library/status",
                "GET /api/v2/media/library/files",
                "POST /api/v2/media/library/captures",
                "GET /api/v2/media/library/files/{file_id}/thumbnail",
                "GET /api/v2/media/library/files/{file_id}/download",
                "POST /api/v2/media/library/files/{file_id}/archive",
                "DELETE /api/v2/media/library/files/{file_id}",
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
                "GET /api/v2/logs/recent",
                "GET /api/v2/metrics/catalog",
                "GET /api/v2/metrics/summary",
                "GET /api/v2/metrics/recent",
                "POST /api/v2/commands",
                "COMMAND media.webrtc_ptt.start",
                "COMMAND media.webrtc_ptt.stop",
                "WS /ws/v2/live",
                "WS /ws/v2/daemon-webrtc",
            ],
            "legacy": [],
        },
    }
