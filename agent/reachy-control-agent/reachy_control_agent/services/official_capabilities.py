from __future__ import annotations

from typing import Any


UNSUPPORTED_OFFICIAL_DAEMON_CAPABILITY = "unsupported_official_daemon_capability"


def official_daemon_gap(
    capability: str,
    message: str,
    *,
    alternatives: list[str] | tuple[str, ...] = (),
    status_code: int = 501,
    detail: dict[str, Any] | None = None,
) -> dict[str, Any]:
    payload: dict[str, Any] = {
        "ok": False,
        "available": False,
        "supported": False,
        "error": UNSUPPORTED_OFFICIAL_DAEMON_CAPABILITY,
        "code": UNSUPPORTED_OFFICIAL_DAEMON_CAPABILITY,
        "capability": capability,
        "message": message,
        "statusCode": status_code,
        "officialDaemon": True,
    }
    if alternatives:
        payload["alternatives"] = list(alternatives)
    if detail:
        payload["detail"] = detail
    return payload


def official_daemon_audio_mixer_gap() -> dict[str, Any]:
    return official_daemon_gap(
        "media.audio_mixer",
        "The official Reachy Mini daemon does not expose a Bluetooth/WebRTC audio mixer API.",
        alternatives=(
            "Use official daemon WebRTC media for camera/microphone streams.",
            "Use official daemon /api/media/clear_incoming_audio for queued WebRTC audio cleanup.",
            "Keep Bluetooth device pairing and diagnostics in the Control Agent.",
        ),
        detail={
            "backend": "official-reachy-mini-daemon",
            "managedBy": "control-agent",
            "running": False,
            "activeSources": 0,
        },
    )
