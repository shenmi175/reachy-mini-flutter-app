from __future__ import annotations

from typing import Any

from . import config


def runtime_config(runtime: Any, name: str) -> Any:
    try:
        return getattr(runtime, name)
    except AttributeError:
        return getattr(config, name)
