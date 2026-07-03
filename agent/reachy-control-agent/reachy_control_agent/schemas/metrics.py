from __future__ import annotations

from typing import Any

from pydantic import BaseModel

from .envelope import ApiError, ApiMeta


class MetricsEnvelope(BaseModel):
    ok: bool
    data: Any | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
