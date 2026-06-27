from __future__ import annotations

import time
from typing import Any

from pydantic import BaseModel, Field

from .. import __version__


class ApiError(BaseModel):
    code: str
    message: str
    detail: Any | None = None


class ApiMeta(BaseModel):
    ts: int
    module: str
    source: str | None = None
    version: str = Field(default=__version__)


class ApiEnvelope(BaseModel):
    ok: bool
    data: Any | None = None
    error: ApiError | None = None
    meta: ApiMeta


def dump_model(model: BaseModel) -> dict[str, Any]:
    if hasattr(model, "model_dump"):
        return model.model_dump(exclude_none=True)  # type: ignore[attr-defined]
    return model.dict(exclude_none=True)


def now_ms() -> int:
    return int(time.time() * 1000)


def envelope_ok(data: Any, module: str, source: str | None = "control-agent") -> dict[str, Any]:
    return dump_model(ApiEnvelope(ok=True, data=data, meta=ApiMeta(ts=now_ms(), module=module, source=source)))


def envelope_error(code: str, message: str, module: str, detail: Any | None = None, source: str | None = "control-agent") -> dict[str, Any]:
    return dump_model(
        ApiEnvelope(
            ok=False,
            error=ApiError(code=code, message=message, detail=detail),
            meta=ApiMeta(ts=now_ms(), module=module, source=source),
        )
    )
