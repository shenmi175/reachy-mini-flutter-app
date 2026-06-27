from __future__ import annotations

from typing import Any

from .command_model import CommandDependencies, CommandResult


def command_failure_from_exception(exc: Exception) -> dict[str, Any] | None:
    status_code = getattr(exc, "status_code", None)
    detail = getattr(exc, "detail", None)
    if status_code is None or detail is None:
        return None
    return {"error": detail, "statusCode": status_code}


def service_payload_ok(payload: Any) -> bool:
    if not isinstance(payload, dict):
        return True
    return payload.get("ok") is not False and payload.get("success") is not False


def service_result(payload: dict[str, Any]) -> CommandResult:
    return service_payload_ok(payload), payload


async def reject_deep_standby(deps: CommandDependencies, message: str) -> CommandResult | None:
    if await deps.runtime_mode() == "deep_standby":
        return False, {"error": message, "statusCode": 409}
    return None


def string_param(params: dict[str, Any], *keys: str) -> str:
    for key in keys:
        value = params.get(key)
        if value is not None:
            return str(value).strip()
    return ""


def duration_seconds(params: dict[str, Any]) -> tuple[int | None, dict[str, Any] | None]:
    value = params.get("durationSeconds", params.get("duration_seconds", 120))
    try:
        duration = int(value)
    except (TypeError, ValueError):
        return None, {"error": "durationSeconds must be an integer", "statusCode": 422}
    if duration < 10 or duration > 300:
        return None, {"error": "durationSeconds must be between 10 and 300", "statusCode": 422}
    return duration, None
