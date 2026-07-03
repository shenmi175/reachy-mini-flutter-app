from __future__ import annotations

from typing import Any

from pydantic import BaseModel, Field

from .envelope import ApiError, ApiMeta, dump_model


class CommandRequestV2(BaseModel):
    id: str = Field(min_length=1)
    params: dict[str, Any] = Field(default_factory=dict)


class CommandResultPayload(BaseModel):
    commandId: str
    message: str = "ok"
    data: Any | None = None

    class Config:
        extra = "allow"


def command_result_payload(
    command_id: str,
    data: Any,
    message: str = "ok",
    request_id: str | None = None,
) -> dict[str, Any]:
    payload = dump_model(CommandResultPayload(commandId=command_id, message=message, data=data))
    if request_id:
        payload["requestId"] = request_id
    return payload


def command_error_detail(command_id: str, data: Any, request_id: str | None = None) -> dict[str, Any]:
    detail = {"commandId": command_id, "data": data}
    if request_id:
        detail["requestId"] = request_id
    return detail


class CommandEnvelope(BaseModel):
    ok: bool
    data: CommandResultPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
