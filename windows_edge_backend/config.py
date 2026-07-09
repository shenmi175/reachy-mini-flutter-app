from __future__ import annotations

import os
from dataclasses import dataclass, replace
from typing import Any, Mapping
from urllib.parse import urlparse


DEFAULT_BACKEND_MODE = "windows_edge_backend"
DEFAULT_DAEMON_URL = "http://reachy-mini.local:8000"
DEFAULT_MACHINE_AGENT_URL = "http://reachy-mini.local:8044"
DEFAULT_BIND_HOST = "127.0.0.1"
DEFAULT_BIND_PORT = 8050
DEFAULT_LOG_RETENTION_LIMIT = 200
DEFAULT_LOG_LEVEL = "INFO"

ALLOWED_LOG_LEVELS = {"DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"}


@dataclass(frozen=True)
class EdgeBackendConfig:
    backend_mode: str = DEFAULT_BACKEND_MODE
    robot_daemon_url: str = DEFAULT_DAEMON_URL
    machine_agent_url: str = DEFAULT_MACHINE_AGENT_URL
    bind_host: str = DEFAULT_BIND_HOST
    bind_port: int = DEFAULT_BIND_PORT
    log_retention_limit: int = DEFAULT_LOG_RETENTION_LIMIT
    log_level: str = DEFAULT_LOG_LEVEL

    @classmethod
    def from_env(cls, environ: Mapping[str, str] | None = None) -> "EdgeBackendConfig":
        source = environ if environ is not None else os.environ
        return cls(
            backend_mode=_clean_string(
                source.get("REACHY_EDGE_BACKEND_MODE"),
                DEFAULT_BACKEND_MODE,
            ),
            robot_daemon_url=_clean_url(
                source.get("REACHY_EDGE_ROBOT_DAEMON_URL"),
                DEFAULT_DAEMON_URL,
                field="robotDaemonUrl",
            ),
            machine_agent_url=_clean_url(
                source.get("REACHY_EDGE_MACHINE_AGENT_URL"),
                DEFAULT_MACHINE_AGENT_URL,
                field="machineAgentUrl",
            ),
            bind_host=_clean_string(
                source.get("REACHY_EDGE_BIND_HOST"),
                DEFAULT_BIND_HOST,
            ),
            bind_port=_clean_int(
                source.get("REACHY_EDGE_BIND_PORT"),
                DEFAULT_BIND_PORT,
                field="bindPort",
                minimum=1,
                maximum=65535,
            ),
            log_retention_limit=_clean_int(
                source.get("REACHY_EDGE_LOG_LIMIT"),
                DEFAULT_LOG_RETENTION_LIMIT,
                field="logRetentionLimit",
                minimum=1,
                maximum=10000,
            ),
            log_level=_clean_log_level(source.get("REACHY_EDGE_LOG_LEVEL")),
        )

    def public_dict(self) -> dict[str, Any]:
        return {
            "backendMode": self.backend_mode,
            "robotDaemonUrl": self.robot_daemon_url,
            "machineAgentUrl": self.machine_agent_url,
            "bindHost": self.bind_host,
            "bindPort": self.bind_port,
            "logRetentionLimit": self.log_retention_limit,
            "logLevel": self.log_level,
            "mediaPipeline": {
                "enabled": False,
                "state": "not_started",
                "reason": "P0-01 does not implement media pipeline behavior",
            },
        }

    def updated(self, payload: Mapping[str, Any]) -> "EdgeBackendConfig":
        allowed = {
            "backendMode",
            "robotDaemonUrl",
            "machineAgentUrl",
            "bindHost",
            "bindPort",
            "logRetentionLimit",
            "logLevel",
        }
        unknown = sorted(str(key) for key in payload.keys() if str(key) not in allowed)
        if unknown:
            raise ConfigValidationError(
                "edge_config_unknown_field",
                "Unknown config field",
                {"fields": unknown},
            )

        next_config = self
        if "backendMode" in payload:
            next_config = replace(
                next_config,
                backend_mode=_clean_string(payload.get("backendMode"), DEFAULT_BACKEND_MODE),
            )
        if "robotDaemonUrl" in payload:
            next_config = replace(
                next_config,
                robot_daemon_url=_clean_url(
                    payload.get("robotDaemonUrl"),
                    DEFAULT_DAEMON_URL,
                    field="robotDaemonUrl",
                ),
            )
        if "machineAgentUrl" in payload:
            next_config = replace(
                next_config,
                machine_agent_url=_clean_url(
                    payload.get("machineAgentUrl"),
                    DEFAULT_MACHINE_AGENT_URL,
                    field="machineAgentUrl",
                ),
            )
        if "bindHost" in payload:
            next_config = replace(
                next_config,
                bind_host=_clean_string(payload.get("bindHost"), DEFAULT_BIND_HOST),
            )
        if "bindPort" in payload:
            next_config = replace(
                next_config,
                bind_port=_clean_int(
                    payload.get("bindPort"),
                    DEFAULT_BIND_PORT,
                    field="bindPort",
                    minimum=1,
                    maximum=65535,
                ),
            )
        if "logRetentionLimit" in payload:
            next_config = replace(
                next_config,
                log_retention_limit=_clean_int(
                    payload.get("logRetentionLimit"),
                    DEFAULT_LOG_RETENTION_LIMIT,
                    field="logRetentionLimit",
                    minimum=1,
                    maximum=10000,
                ),
            )
        if "logLevel" in payload:
            next_config = replace(next_config, log_level=_clean_log_level(payload.get("logLevel")))
        return next_config


class ConfigValidationError(ValueError):
    def __init__(self, code: str, message: str, detail: dict[str, Any]) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail


def _clean_string(value: Any, default: str) -> str:
    if value is None:
        return default
    cleaned = str(value).strip()
    if not cleaned:
        return default
    return cleaned


def _clean_url(value: Any, default: str, *, field: str) -> str:
    cleaned = _clean_string(value, default)
    parsed = urlparse(cleaned)
    if parsed.scheme not in {"http", "https"} or not parsed.netloc:
        raise ConfigValidationError(
            "edge_config_invalid_url",
            f"{field} must be an http(s) URL",
            {"field": field, "value": cleaned},
        )
    return cleaned.rstrip("/")


def _clean_int(value: Any, default: int, *, field: str, minimum: int, maximum: int) -> int:
    if value is None or value == "":
        return default
    try:
        parsed = int(value)
    except (TypeError, ValueError) as exc:
        raise ConfigValidationError(
            "edge_config_invalid_integer",
            f"{field} must be an integer",
            {"field": field, "value": value},
        ) from exc
    if parsed < minimum or parsed > maximum:
        raise ConfigValidationError(
            "edge_config_out_of_range",
            f"{field} must be between {minimum} and {maximum}",
            {"field": field, "value": parsed, "minimum": minimum, "maximum": maximum},
        )
    return parsed


def _clean_log_level(value: Any) -> str:
    cleaned = _clean_string(value, DEFAULT_LOG_LEVEL).upper()
    if cleaned not in ALLOWED_LOG_LEVELS:
        raise ConfigValidationError(
            "edge_config_invalid_log_level",
            "logLevel is invalid",
            {"field": "logLevel", "value": cleaned, "allowed": sorted(ALLOWED_LOG_LEVELS)},
        )
    return cleaned
