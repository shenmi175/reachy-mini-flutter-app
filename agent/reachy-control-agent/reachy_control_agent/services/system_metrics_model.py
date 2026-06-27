from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any

MediaConfigProvider = Callable[[], dict[str, Any]]


@dataclass
class SystemMetricsRuntime:
    last_net: Any | None = None
    last_net_pernic: dict[str, Any] = field(default_factory=dict)
    last_net_time: float | None = None
    last_disk: Any | None = None
    last_disk_time: float | None = None
