from __future__ import annotations

import hashlib
import json
import os
import tomllib
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Mapping


DEFAULT_BACKEND_MODE = "windows_edge_backend"
CONFIG_SCHEMA_VERSION = 2
DEFAULT_DAEMON_URL = "http://reachy-mini.local:8000"
DEFAULT_MACHINE_AGENT_URL = "http://reachy-mini.local:8044"
DEFAULT_LIVEKIT_PORT = 7880
DEFAULT_LIVEKIT_API_KEY = "devkey"
DEFAULT_LIVEKIT_API_SECRET = "devsecretdevsecretdevsecretdev12"
DEFAULT_LIVEKIT_ROOM = "reachy-mini-lan"
DEFAULT_MEDIA_ROOT = "edge-media"
DEFAULT_LATEST_FRAME_PATH = ""
DEFAULT_MEDIA_BRIDGE_COMMAND = ""
DEFAULT_BRIDGE_SOURCE = "daemon"
DEFAULT_DAEMON_ICE_POLICY = "route_pinned"
DEFAULT_BRIDGE_STDIO_TAIL_LINES = 200
DEFAULT_BRIDGE_LEASE_TTL_SECONDS = 45
DEFAULT_BRIDGE_LEASE_REAP_INTERVAL_SECONDS = 5
DEFAULT_LATEST_FRAME_MAX_AGE_SECONDS = 2
DEFAULT_STATUS_PROBE_TIMEOUT_MS = 3000
DEFAULT_RUNTIME_STATE_PATH = str(
    Path(os.getenv("LOCALAPPDATA", ".")) / "ReachyMiniEdge" / "runtime.json"
)
DEFAULT_BRIDGE_WORKING_DIRECTORY = os.getcwd()
DEFAULT_TOKEN_TTL_SECONDS = 3600
DEFAULT_BIND_HOST = "127.0.0.1"
DEFAULT_BIND_PORT = 8050
DEFAULT_LOG_RETENTION_LIMIT = 200
DEFAULT_LOG_LEVEL = "INFO"

ALLOWED_LOG_LEVELS = {"DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"}
ALLOWED_BRIDGE_SOURCES = {"daemon"}


@dataclass(frozen=True)
class EdgeBackendConfig:
    schema_version: int = CONFIG_SCHEMA_VERSION
    backend_mode: str = DEFAULT_BACKEND_MODE
    robot_daemon_url: str = DEFAULT_DAEMON_URL
    machine_agent_url: str = DEFAULT_MACHINE_AGENT_URL
    livekit_port: int = DEFAULT_LIVEKIT_PORT
    livekit_api_key: str = DEFAULT_LIVEKIT_API_KEY
    livekit_api_secret: str = DEFAULT_LIVEKIT_API_SECRET
    livekit_room: str = DEFAULT_LIVEKIT_ROOM
    media_root: str = DEFAULT_MEDIA_ROOT
    latest_frame_path: str = DEFAULT_LATEST_FRAME_PATH
    media_bridge_command: str = DEFAULT_MEDIA_BRIDGE_COMMAND
    bridge_source: str = DEFAULT_BRIDGE_SOURCE
    daemon_ice_policy: str = DEFAULT_DAEMON_ICE_POLICY
    bridge_stdio_tail_lines: int = DEFAULT_BRIDGE_STDIO_TAIL_LINES
    bridge_lease_ttl_seconds: int = DEFAULT_BRIDGE_LEASE_TTL_SECONDS
    bridge_lease_reap_interval_seconds: int = DEFAULT_BRIDGE_LEASE_REAP_INTERVAL_SECONDS
    latest_frame_max_age_seconds: int = DEFAULT_LATEST_FRAME_MAX_AGE_SECONDS
    status_probe_timeout_ms: int = DEFAULT_STATUS_PROBE_TIMEOUT_MS
    runtime_state_path: str = DEFAULT_RUNTIME_STATE_PATH
    bridge_working_directory: str = DEFAULT_BRIDGE_WORKING_DIRECTORY
    token_ttl_seconds: int = DEFAULT_TOKEN_TTL_SECONDS
    bind_host: str = DEFAULT_BIND_HOST
    bind_port: int = DEFAULT_BIND_PORT
    log_retention_limit: int = DEFAULT_LOG_RETENTION_LIMIT
    log_level: str = DEFAULT_LOG_LEVEL

    @property
    def livekit_api_url(self) -> str:
        return f"http://127.0.0.1:{self.livekit_port}"

    @property
    def livekit_ws_url(self) -> str:
        return f"ws://127.0.0.1:{self.livekit_port}"

    @classmethod
    def from_env(cls, environ: Mapping[str, str] | None = None) -> "EdgeBackendConfig":
        source = environ if environ is not None else os.environ
        return cls(
            backend_mode=_clean_string(
                source.get("REACHY_EDGE_BACKEND_MODE"),
                DEFAULT_BACKEND_MODE,
            ),
            livekit_port=_clean_int(
                source.get("REACHY_EDGE_LIVEKIT_PORT"),
                DEFAULT_LIVEKIT_PORT,
                field="liveKitPort",
                minimum=1,
                maximum=65535,
            ),
            livekit_api_key=_clean_string(
                source.get("REACHY_EDGE_LIVEKIT_API_KEY"),
                DEFAULT_LIVEKIT_API_KEY,
            ),
            livekit_api_secret=_clean_string(
                source.get("REACHY_EDGE_LIVEKIT_API_SECRET"),
                DEFAULT_LIVEKIT_API_SECRET,
            ),
            livekit_room=_clean_room_name(
                source.get("REACHY_EDGE_LIVEKIT_ROOM"),
                DEFAULT_LIVEKIT_ROOM,
            ),
            media_root=_clean_string(
                source.get("REACHY_EDGE_MEDIA_ROOT"),
                DEFAULT_MEDIA_ROOT,
            ),
            latest_frame_path=_clean_optional_string(
                source.get("REACHY_EDGE_LATEST_FRAME_PATH"),
                DEFAULT_LATEST_FRAME_PATH,
            ),
            media_bridge_command=_clean_optional_string(
                source.get("REACHY_EDGE_MEDIA_BRIDGE_COMMAND"),
                DEFAULT_MEDIA_BRIDGE_COMMAND,
            ),
            bridge_source=_clean_bridge_source(
                source.get("REACHY_EDGE_BRIDGE_SOURCE"),
                DEFAULT_BRIDGE_SOURCE,
            ),
            bridge_stdio_tail_lines=_clean_int(
                source.get("REACHY_EDGE_BRIDGE_STDIO_TAIL_LINES"),
                DEFAULT_BRIDGE_STDIO_TAIL_LINES,
                field="bridgeStdioTailLines",
                minimum=10,
                maximum=5000,
            ),
            bridge_lease_ttl_seconds=_clean_int(
                source.get("REACHY_EDGE_BRIDGE_LEASE_TTL_SECONDS"),
                DEFAULT_BRIDGE_LEASE_TTL_SECONDS,
                field="bridgeLeaseTtlSeconds",
                minimum=15,
                maximum=3600,
            ),
            bridge_lease_reap_interval_seconds=_clean_int(
                source.get("REACHY_EDGE_BRIDGE_LEASE_REAP_INTERVAL_SECONDS"),
                DEFAULT_BRIDGE_LEASE_REAP_INTERVAL_SECONDS,
                field="bridgeLeaseReapIntervalSeconds",
                minimum=1,
                maximum=300,
            ),
            latest_frame_max_age_seconds=_clean_int(
                source.get("REACHY_EDGE_LATEST_FRAME_MAX_AGE_SECONDS"),
                DEFAULT_LATEST_FRAME_MAX_AGE_SECONDS,
                field="latestFrameMaxAgeSeconds",
                minimum=1,
                maximum=30,
            ),
            status_probe_timeout_ms=_clean_int(
                source.get("REACHY_EDGE_STATUS_PROBE_TIMEOUT_MS"),
                DEFAULT_STATUS_PROBE_TIMEOUT_MS,
                field="statusProbeTimeoutMs",
                minimum=250,
                maximum=10000,
            ),
            runtime_state_path=_clean_string(
                source.get("REACHY_EDGE_RUNTIME_STATE_PATH"),
                DEFAULT_RUNTIME_STATE_PATH,
            ),
            bridge_working_directory=_clean_string(
                source.get("REACHY_EDGE_BRIDGE_WORKING_DIRECTORY"),
                DEFAULT_BRIDGE_WORKING_DIRECTORY,
            ),
            token_ttl_seconds=_clean_int(
                source.get("REACHY_EDGE_TOKEN_TTL_SECONDS"),
                DEFAULT_TOKEN_TTL_SECONDS,
                field="tokenTtlSeconds",
                minimum=60,
                maximum=86400,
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

    @classmethod
    def from_toml(cls, path: str | Path) -> "EdgeBackendConfig":
        config_path = Path(path).expanduser().resolve()
        try:
            with config_path.open("rb") as stream:
                document = tomllib.load(stream)
        except FileNotFoundError as exc:
            raise ConfigValidationError(
                "edge_config_file_missing",
                "Edge configuration file does not exist",
                {"path": str(config_path)},
            ) from exc
        except tomllib.TOMLDecodeError as exc:
            raise ConfigValidationError(
                "edge_config_toml_invalid",
                "Edge configuration file is not valid TOML",
                {"path": str(config_path), "error": str(exc)},
            ) from exc
        _validate_schema_v2(document, config_path)
        values = {
            "REACHY_EDGE_BACKEND_MODE": _toml_value(document, "edge", "backend_mode"),
            "REACHY_EDGE_LIVEKIT_PORT": _toml_value(document, "livekit", "port"),
            "REACHY_EDGE_LIVEKIT_API_KEY": _toml_value(document, "livekit", "api_key"),
            "REACHY_EDGE_LIVEKIT_API_SECRET": _toml_value(document, "livekit", "api_secret"),
            "REACHY_EDGE_LIVEKIT_ROOM": _toml_value(document, "livekit", "room"),
            "REACHY_EDGE_MEDIA_ROOT": _toml_value(document, "media", "root"),
            "REACHY_EDGE_LATEST_FRAME_PATH": _toml_value(document, "media", "latest_frame_path"),
            "REACHY_EDGE_MEDIA_BRIDGE_COMMAND": _toml_value(document, "media", "bridge_command"),
            "REACHY_EDGE_BRIDGE_SOURCE": _toml_value(document, "media", "bridge_source"),
            "REACHY_EDGE_BRIDGE_STDIO_TAIL_LINES": _toml_value(document, "media", "stdio_tail_lines"),
            "REACHY_EDGE_BRIDGE_LEASE_TTL_SECONDS": _toml_value(document, "media", "lease_ttl_seconds"),
            "REACHY_EDGE_BRIDGE_LEASE_REAP_INTERVAL_SECONDS": _toml_value(document, "media", "lease_reap_interval_seconds"),
            "REACHY_EDGE_LATEST_FRAME_MAX_AGE_SECONDS": _toml_value(document, "media", "latest_frame_max_age_seconds"),
            "REACHY_EDGE_STATUS_PROBE_TIMEOUT_MS": _toml_value(document, "edge", "status_probe_timeout_ms"),
            "REACHY_EDGE_RUNTIME_STATE_PATH": _toml_value(document, "edge", "runtime_state_path"),
            "REACHY_EDGE_BRIDGE_WORKING_DIRECTORY": _toml_value(document, "media", "working_directory"),
            "REACHY_EDGE_TOKEN_TTL_SECONDS": _toml_value(document, "livekit", "token_ttl_seconds"),
            "REACHY_EDGE_BIND_HOST": _toml_value(document, "edge", "bind_host"),
            "REACHY_EDGE_BIND_PORT": _toml_value(document, "edge", "bind_port"),
            "REACHY_EDGE_LOG_LIMIT": _toml_value(document, "edge", "log_retention_limit"),
            "REACHY_EDGE_LOG_LEVEL": _toml_value(document, "edge", "log_level"),
        }
        return cls.from_env({key: str(value) for key, value in values.items() if value is not None})

    @classmethod
    def load(cls, environ: Mapping[str, str] | None = None) -> "EdgeBackendConfig":
        source = environ if environ is not None else os.environ
        return cls.from_toml(source.get("REACHY_EDGE_CONFIG", ".reachy-edge/config.toml"))

    @property
    def config_hash(self) -> str:
        canonical = json.dumps(asdict(self), sort_keys=True, separators=(",", ":"))
        return hashlib.sha256(canonical.encode("utf-8")).hexdigest()

    def public_dict(self) -> dict[str, Any]:
        return {
            "schemaVersion": self.schema_version,
            "configHash": self.config_hash,
            "backendMode": self.backend_mode,
            "liveKitPort": self.livekit_port,
            "liveKitApiSecretConfigured": bool(self.livekit_api_secret),
            "liveKitRoom": self.livekit_room,
            "mediaRoot": self.media_root,
            "latestFramePathConfigured": bool(self.latest_frame_path),
            "mediaBridgeConfigured": bool(self.media_bridge_command),
            "bridgeSource": self.bridge_source,
            "bridgeStdioTailLines": self.bridge_stdio_tail_lines,
            "bridgeLeaseTtlSeconds": self.bridge_lease_ttl_seconds,
            "bridgeLeaseReapIntervalSeconds": self.bridge_lease_reap_interval_seconds,
            "latestFrameMaxAgeSeconds": self.latest_frame_max_age_seconds,
            "statusProbeTimeoutMs": self.status_probe_timeout_ms,
            "runtimeStatePath": self.runtime_state_path,
            "bridgeWorkingDirectory": self.bridge_working_directory,
            "tokenTtlSeconds": self.token_ttl_seconds,
            "bindHost": self.bind_host,
            "bindPort": self.bind_port,
            "logRetentionLimit": self.log_retention_limit,
            "logLevel": self.log_level,
            "mediaPipeline": {
                "enabled": bool(self.media_bridge_command),
                "state": "configured" if self.media_bridge_command else "blocked",
                "reason": "media bridge command configured"
                if self.media_bridge_command
                else "REACHY_EDGE_MEDIA_BRIDGE_COMMAND is not configured",
                "fallbackJpeg": "screenshot_only",
            },
        }

class ConfigValidationError(ValueError):
    def __init__(self, code: str, message: str, detail: dict[str, Any]) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail


_SCHEMA_V2_KEYS: dict[str, set[str]] = {
    "edge": {
        "backend_mode",
        "status_probe_timeout_ms",
        "runtime_state_path",
        "bind_host",
        "bind_port",
        "log_retention_limit",
        "log_level",
    },
    "livekit": {"port", "api_key", "api_secret", "room", "token_ttl_seconds"},
    "media": {
        "root",
        "latest_frame_path",
        "bridge_command",
        "bridge_source",
        "stdio_tail_lines",
        "lease_ttl_seconds",
        "lease_reap_interval_seconds",
        "latest_frame_max_age_seconds",
        "working_directory",
    },
}


def _validate_schema_v2(document: Mapping[str, Any], path: Path) -> None:
    version = document.get("schema_version")
    if version != CONFIG_SCHEMA_VERSION:
        raise ConfigValidationError(
            "edge_config_schema_unsupported",
            "Edge configuration must use schema version 2",
            {"path": str(path), "expected": CONFIG_SCHEMA_VERSION, "actual": version},
        )
    unknown_sections = sorted(
        key for key in document if key != "schema_version" and key not in _SCHEMA_V2_KEYS
    )
    legacy_keys: list[str] = []
    for section, allowed in _SCHEMA_V2_KEYS.items():
        value = document.get(section, {})
        if not isinstance(value, Mapping):
            raise ConfigValidationError(
                "edge_config_toml_invalid_table",
                f"TOML section [{section}] must be a table",
                {"section": section},
            )
        legacy_keys.extend(
            f"{section}.{key}" for key in value if key not in allowed
        )
    if unknown_sections or legacy_keys:
        raise ConfigValidationError(
            "edge_config_legacy_key",
            "Legacy or unknown configuration keys are not accepted after migration",
            {"path": str(path), "sections": unknown_sections, "keys": sorted(legacy_keys)},
        )


def _toml_value(document: Mapping[str, Any], table: str, key: str) -> Any:
    section = document.get(table)
    if section is None:
        return None
    if not isinstance(section, Mapping):
        raise ConfigValidationError(
            "edge_config_toml_invalid_table",
            f"TOML section [{table}] must be a table",
            {"section": table},
        )
    return section.get(key)


def _clean_string(value: Any, default: str) -> str:
    if value is None:
        return default
    cleaned = str(value).strip()
    if not cleaned:
        return default
    return cleaned


def _clean_optional_string(value: Any, default: str) -> str:
    if value is None:
        return default
    return str(value).strip()


def _clean_room_name(value: Any, default: str) -> str:
    cleaned = _clean_string(value, default)
    if len(cleaned) > 128:
        raise ConfigValidationError(
            "edge_config_invalid_room",
            "liveKitRoom is too long",
            {"field": "liveKitRoom", "maximum": 128},
        )
    return cleaned


def _clean_bridge_source(value: Any, default: str) -> str:
    cleaned = _clean_string(value, default).lower()
    if cleaned not in ALLOWED_BRIDGE_SOURCES:
        raise ConfigValidationError(
            "edge_config_invalid_bridge_source",
            "bridgeSource must be daemon",
            {
                "field": "bridgeSource",
                "value": cleaned,
                "allowed": sorted(ALLOWED_BRIDGE_SOURCES),
            },
        )
    return cleaned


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
