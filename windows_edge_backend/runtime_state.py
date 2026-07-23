from __future__ import annotations

import json
import os
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class MediaRuntimePolicy:
    capture_enabled: bool = True
    updated_at: float = 0.0

    def public_dict(self) -> dict[str, Any]:
        return {
            "captureEnabled": self.capture_enabled,
            "updatedAt": self.updated_at or None,
        }


class MediaRuntimePolicyStore:
    def __init__(self, path: str | Path) -> None:
        self.path = Path(path).expanduser().resolve()
        self._policy = self._load()

    @property
    def policy(self) -> MediaRuntimePolicy:
        return self._policy

    @property
    def capture_enabled(self) -> bool:
        return self._policy.capture_enabled

    def set_capture_enabled(self, enabled: bool) -> MediaRuntimePolicy:
        self._policy = MediaRuntimePolicy(
            capture_enabled=bool(enabled),
            updated_at=time.time(),
        )
        self._persist()
        return self._policy

    def _load(self) -> MediaRuntimePolicy:
        if not self.path.exists():
            return MediaRuntimePolicy()
        try:
            value = json.loads(self.path.read_text(encoding="utf-8"))
            if not isinstance(value, dict) or not isinstance(value.get("captureEnabled"), bool):
                return MediaRuntimePolicy()
            updated_at = value.get("updatedAt")
            return MediaRuntimePolicy(
                capture_enabled=value["captureEnabled"],
                updated_at=float(updated_at) if isinstance(updated_at, (int, float)) else 0.0,
            )
        except (OSError, ValueError, TypeError, json.JSONDecodeError):
            return MediaRuntimePolicy()

    def _persist(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.path.with_name(f".{self.path.name}.{os.getpid()}.tmp")
        payload = {
            "captureEnabled": self._policy.capture_enabled,
            "updatedAt": self._policy.updated_at,
        }
        temporary.write_text(
            json.dumps(payload, indent=2, sort_keys=True),
            encoding="utf-8",
        )
        os.replace(temporary, self.path)
