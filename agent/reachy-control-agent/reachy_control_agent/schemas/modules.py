from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel, Field

from .envelope import ApiError, ApiMeta, dump_model


class ModuleDescriptor(BaseModel):
    id: str
    status: str

    class Config:
        extra = "allow"


class ModuleRoutes(BaseModel):
    v2: list[str] = Field(default_factory=list)
    legacy: list[str] = Field(default_factory=list)

    class Config:
        extra = "allow"


class ModulesPayload(BaseModel):
    modules: list[ModuleDescriptor]
    routes: ModuleRoutes

    class Config:
        extra = "allow"


def modules_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(ModulesPayload(**dict(data)))


class ModulesEnvelope(BaseModel):
    ok: bool
    data: ModulesPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
