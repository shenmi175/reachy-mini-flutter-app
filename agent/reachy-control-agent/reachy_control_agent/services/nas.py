from __future__ import annotations

import ipaddress
import json
import os
import re
import shutil
import socket
import subprocess
import tempfile
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from fastapi import HTTPException

from ..schemas.nas import NasConfigRequest
from .controlled_command_policy import validate_controlled_command

NAS_MODULE = "nas"
NAS_PROTOCOL = "nfs"
NAS_MOUNT_POINT = "/mnt/reachy-media"
NAS_SAFE_OPTIONS = "rw,_netdev,nofail,x-systemd.device-timeout=10,timeo=14,retrans=2"
DEFAULT_CONFIG_PATH = Path.home() / ".config" / "reachy-control-agent" / "nas.json"
DEFAULT_HELPER_PATH = "/opt/reachy-control-agent/deploy/nas-mount-helper.sh"

HOST_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9.-]{0,253}$")
EXPORT_RE = re.compile(r"^/[A-Za-z0-9._/@:+-]+$")


@dataclass(frozen=True)
class CommandResult:
    returncode: int
    stdout: str = ""
    stderr: str = ""


class NasConfigStore:
    def __init__(self, config_path: Path | None = None) -> None:
        self.config_path = config_path or Path(os.getenv("REACHY_NAS_CONFIG", str(DEFAULT_CONFIG_PATH))).expanduser()

    def get_config(self) -> dict[str, Any]:
        data = self._read_config()
        request = NasConfigRequest(
            enabled=bool(data.get("enabled", True)),
            protocol=str(data.get("protocol") or NAS_PROTOCOL),
            host=str(data.get("host") or ""),
            exportPath=str(data.get("exportPath") or ""),
            mountPoint=str(data.get("mountPoint") or NAS_MOUNT_POINT),
            label=_string_or_none(data.get("label")),
        )
        return validate_config(request)

    def update_config(self, request: NasConfigRequest) -> dict[str, Any]:
        payload = validate_config(request)
        self.config_path.parent.mkdir(parents=True, exist_ok=True)
        self.config_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        return payload

    def _read_config(self) -> dict[str, Any]:
        try:
            if self.config_path.exists():
                data = json.loads(self.config_path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    return data
        except Exception:
            return {}
        return {}


class NasService:
    def __init__(
        self,
        config_store: NasConfigStore | None = None,
        *,
        helper_path: str | None = None,
        runner: Any | None = None,
    ) -> None:
        self.config_store = config_store or NasConfigStore()
        self.helper_path = helper_path or os.getenv("REACHY_NAS_HELPER", DEFAULT_HELPER_PATH)
        self._runner = runner or _run_command

    def get_config(self) -> dict[str, Any]:
        return self.config_store.get_config()

    def update_config(self, request: NasConfigRequest) -> dict[str, Any]:
        return self.config_store.update_config(request)

    def discover(self) -> dict[str, Any]:
        return self.status()

    def status(self) -> dict[str, Any]:
        config = self.get_config()
        incomplete = _config_incomplete_error(config)
        if incomplete is not None:
            return _status_payload(
                config,
                mounted=False,
                errors=[incomplete],
                extra={
                    "network": {"host": config.get("host") or None, "errors": [incomplete]},
                    "tools": self._tool_status(),
                },
            )
        with ThreadPoolExecutor(max_workers=3) as executor:
            mount_future = executor.submit(self._mount_status, config)
            network_future = executor.submit(self._network_status, config)
            tools_future = executor.submit(self._tool_status)
            mount = mount_future.result()
            network = network_future.result()
            tools = tools_future.result()
        errors = [*mount.get("errors", []), *network.get("errors", [])]
        mounted = bool(mount.get("mounted"))
        filesystem = self._filesystem_status(config) if mounted else {}
        errors.extend(filesystem.get("errors", []))
        return _status_payload(
            config,
            mounted=mounted,
            readable=filesystem.get("readable"),
            writable=filesystem.get("writable"),
            errors=errors,
            extra={
                "mount": mount,
                "network": network,
                "filesystem": filesystem,
                "tools": tools,
            },
        )

    def mount(self) -> dict[str, Any]:
        config = self.get_config()
        incomplete = _config_incomplete_error(config)
        if incomplete is not None:
            raise _nas_error(incomplete)
        readiness = self._network_status(config)
        if readiness.get("errors"):
            raise _nas_error(readiness["errors"][0])
        self._require_helper()
        command = [
            "sudo",
            "-n",
            self.helper_path,
            "mount",
            config["protocol"],
            config["host"],
            config["exportPath"],
            config["mountPoint"],
        ]
        validate_controlled_command(command)
        result = self._runner(command, timeout=40)
        if result.returncode != 0:
            raise HTTPException(
                status_code=500,
                detail={
                    "code": "nas_mount_failed",
                    "message": (result.stderr or result.stdout or "NAS mount helper failed").strip(),
                    "stdout": result.stdout,
                    "stderr": result.stderr,
                },
            )
        status = self.status()
        if not status.get("mounted"):
            raise HTTPException(status_code=500, detail={"code": "nas_mount_not_active", "message": "NAS mount did not become active"})
        return status

    def unmount(self) -> dict[str, Any]:
        self._require_helper()
        command = ["sudo", "-n", self.helper_path, "unmount"]
        validate_controlled_command(command)
        result = self._runner(command, timeout=25)
        if result.returncode != 0:
            raise HTTPException(
                status_code=500,
                detail={
                    "code": "nas_unmount_failed",
                    "message": (result.stderr or result.stdout or "NAS unmount helper failed").strip(),
                    "stdout": result.stdout,
                    "stderr": result.stderr,
                },
            )
        return self.status()

    def read_write_test(self) -> dict[str, Any]:
        config = self.get_config()
        status = self.status()
        if not status.get("mounted"):
            raise HTTPException(status_code=409, detail={"code": "nas_not_mounted", "message": "NAS mount is not active"})
        mount_point = Path(config["mountPoint"])
        payload = f"reachy-nas-write-test {uuid.uuid4()}\n".encode("utf-8")
        target = mount_point / f".reachy_nas_write_test.{uuid.uuid4().hex}"
        started = time.monotonic()
        try:
            with open(target, "wb") as handle:
                handle.write(payload)
                handle.flush()
                os.fsync(handle.fileno())
            read_back = target.read_bytes()
            if read_back != payload:
                raise OSError("read-back payload does not match")
        except Exception as exc:  # noqa: BLE001
            raise HTTPException(
                status_code=500,
                detail={"code": "nas_read_write_test_failed", "message": str(exc) or exc.__class__.__name__, "path": str(target)},
            ) from exc
        finally:
            try:
                target.unlink(missing_ok=True)
            except Exception:
                pass
        return {
            "ok": True,
            "path": str(mount_point),
            "bytesWritten": len(payload),
            "elapsedMs": int((time.monotonic() - started) * 1000),
        }

    def _network_status(self, config: dict[str, Any]) -> dict[str, Any]:
        host = config["host"]
        errors: list[dict[str, Any]] = []
        with ThreadPoolExecutor(max_workers=3) as executor:
            rpcbind_future = executor.submit(_tcp_open, host, 111)
            nfs_future = executor.submit(_tcp_open, host, 2049)
            exports_future = executor.submit(self._exports, config)
            rpcbind_open = rpcbind_future.result()
            nfs_open = nfs_future.result()
            exports = exports_future.result()
        if not rpcbind_open:
            errors.append(_error("nas_rpcbind_unreachable", f"NAS rpcbind port 111 is not reachable on {host}"))
        if not nfs_open:
            errors.append(_error("nas_nfs_unreachable", f"NAS NFS port 2049 is not reachable on {host}"))
        errors.extend(exports.get("errors", []))
        return {
            "host": host,
            "rpcbindOpen": rpcbind_open,
            "nfsOpen": nfs_open,
            "exports": exports,
            "errors": errors,
        }

    def _exports(self, config: dict[str, Any]) -> dict[str, Any]:
        tool = shutil.which("showmount") or "/usr/sbin/showmount"
        host = config["host"]
        result = self._runner([tool, "-e", host], timeout=6)
        if result.returncode != 0:
            return {
                "available": False,
                "entries": [],
                "errors": [_error("nas_exports_unavailable", (result.stderr or result.stdout or "showmount failed").strip())],
            }
        entries = _parse_showmount_exports(result.stdout)
        matching = next((entry for entry in entries if entry["path"] == config["exportPath"]), None)
        if matching is None:
            return {
                "available": True,
                "entries": entries,
                "matching": None,
                "authorized": False,
                "errors": [_error("nas_export_missing", f"Export {config['exportPath']} was not advertised by {host}")],
            }
        robot_ip = _route_source_ip(host, self._runner)
        authorized = _export_authorizes_robot(matching.get("clients", []), robot_ip)
        errors = []
        if not authorized:
            errors.append(
                _error(
                    "nas_export_not_authorized",
                    f"Export {config['exportPath']} is not authorized for robot IP {robot_ip or 'unknown'}",
                    {
                        "robotIp": robot_ip,
                        "clients": matching.get("clients", []),
                        "suggested": [robot_ip, _suggested_cidr(robot_ip)] if robot_ip else [],
                    },
                )
            )
        return {
            "available": True,
            "entries": entries,
            "matching": matching,
            "authorized": authorized,
            "robotIp": robot_ip,
            "errors": errors,
        }

    def _mount_status(self, config: dict[str, Any]) -> dict[str, Any]:
        mount_unit = _systemd_unit_name(config["mountPoint"], "mount", self._runner)
        automount_unit = _systemd_unit_name(config["mountPoint"], "automount", self._runner)
        mount = _systemctl_show(mount_unit, self._runner) if mount_unit else {}
        automount = _systemctl_show(automount_unit, self._runner) if automount_unit else {}
        mounted = mount.get("ActiveState") == "active" and mount.get("SubState") == "mounted"
        source = mount.get("What") or f"{config['host']}:{config['exportPath']}"
        errors: list[dict[str, Any]] = []
        expected_source = f"{config['host']}:{config['exportPath']}"
        if mount.get("What") and mount.get("What") != expected_source:
            errors.append(_error("nas_mount_source_mismatch", f"Mounted source is {mount.get('What')}, expected {expected_source}"))
        if not mounted and mount.get("Result") in {"timeout", "exit-code", "failed"}:
            errors.append(_error("nas_mount_inactive", f"NAS mount is not active: {mount.get('Result')}"))
        return {
            "mounted": mounted,
            "target": config["mountPoint"],
            "source": source,
            "expectedSource": expected_source,
            "fstype": mount.get("Type") or NAS_PROTOCOL,
            "options": mount.get("Options"),
            "mountUnit": mount_unit,
            "automountUnit": automount_unit,
            "mountState": mount.get("ActiveState"),
            "mountSubState": mount.get("SubState"),
            "automountState": automount.get("ActiveState"),
            "result": mount.get("Result"),
            "errors": errors,
        }

    def _filesystem_status(self, config: dict[str, Any]) -> dict[str, Any]:
        root = Path(config["mountPoint"])
        errors: list[dict[str, Any]] = []
        is_directory = root.is_dir()
        readable = is_directory and os.access(root, os.R_OK)
        writable = is_directory and os.access(root, os.W_OK)
        capacity: dict[str, Any] | None = None
        if is_directory:
            try:
                usage = shutil.disk_usage(root)
                capacity = {
                    "totalBytes": usage.total,
                    "usedBytes": usage.used,
                    "freeBytes": usage.free,
                    "percent": round((usage.used / usage.total) * 100, 1) if usage.total else None,
                }
            except Exception as exc:  # noqa: BLE001
                errors.append(_error("nas_capacity_unavailable", str(exc) or exc.__class__.__name__))
        if not is_directory:
            errors.append(_error("nas_mountpoint_not_directory", f"{root} is not a directory"))
        elif not readable:
            errors.append(_error("nas_mountpoint_not_readable", f"{root} is not readable"))
        return {
            "path": str(root),
            "isDirectory": is_directory,
            "readable": readable,
            "writable": writable,
            "capacity": capacity,
            "errors": errors,
        }

    def _tool_status(self) -> dict[str, bool]:
        return {
            "sudo": shutil.which("sudo") is not None,
            "systemctl": shutil.which("systemctl") is not None,
            "systemdEscape": shutil.which("systemd-escape") is not None,
            "showmount": shutil.which("showmount") is not None or Path("/usr/sbin/showmount").exists(),
            "mountNfs": shutil.which("mount.nfs") is not None or Path("/usr/sbin/mount.nfs").exists(),
            "helper": Path(self.helper_path).exists(),
        }

    def _require_helper(self) -> None:
        if not Path(self.helper_path).exists():
            raise HTTPException(
                status_code=500,
                detail={"code": "nas_helper_missing", "message": f"NAS mount helper is missing: {self.helper_path}"},
            )


def validate_config(request: NasConfigRequest) -> dict[str, Any]:
    protocol = request.protocol.strip().lower()
    host = request.host.strip()
    export_path = request.exportPath.strip()
    mount_point = request.mountPoint.strip()
    label = (request.label or "").strip() or None
    if protocol != NAS_PROTOCOL:
        raise HTTPException(status_code=400, detail={"code": "nas_protocol_unsupported", "message": "Only NFS is supported in v1"})
    if mount_point != NAS_MOUNT_POINT:
        raise HTTPException(status_code=400, detail={"code": "nas_mountpoint_not_allowed", "message": f"NAS mount point must be {NAS_MOUNT_POINT}"})
    if host and (not HOST_RE.fullmatch(host) or ".." in host):
        raise HTTPException(status_code=400, detail={"code": "nas_host_invalid", "message": "NAS host must be an IPv4 address or hostname"})
    if export_path and (not EXPORT_RE.fullmatch(export_path) or "/../" in export_path or export_path.endswith("/..")):
        raise HTTPException(status_code=400, detail={"code": "nas_export_path_invalid", "message": "NAS export path must be an absolute NFS export path"})
    return {
        "enabled": bool(request.enabled),
        "protocol": protocol,
        "host": host,
        "exportPath": export_path,
        "mountPoint": mount_point,
        "label": label[:128] if label else None,
    }


def _config_incomplete_error(config: dict[str, Any]) -> dict[str, Any] | None:
    missing: list[str] = []
    if not str(config.get("host") or "").strip():
        missing.append("host")
    if not str(config.get("exportPath") or "").strip():
        missing.append("exportPath")
    if missing:
        return _error(
            "nas_config_incomplete",
            "NAS host and export path must be configured before discovery or mount",
            {"missing": missing, "mountPoint": config.get("mountPoint") or NAS_MOUNT_POINT},
        )
    return None


def _status_payload(
    config: dict[str, Any],
    *,
    mounted: bool,
    readable: bool | None = None,
    writable: bool | None = None,
    errors: list[dict[str, Any]] | None = None,
    extra: dict[str, Any] | None = None,
) -> dict[str, Any]:
    payload = {
        "ok": bool(config.get("enabled")) and mounted and not errors,
        "enabled": bool(config.get("enabled")),
        "config": config,
        "mounted": mounted,
        "readable": readable,
        "writable": writable,
        "errors": errors or [],
    }
    if extra:
        payload.update(extra)
    return payload


def _run_command(argv: list[str], timeout: float = 5) -> CommandResult:
    try:
        completed = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False)
    except subprocess.TimeoutExpired as exc:
        return CommandResult(returncode=124, stdout=exc.stdout or "", stderr=exc.stderr or "command timed out")
    except FileNotFoundError as exc:
        return CommandResult(returncode=127, stderr=str(exc))
    return CommandResult(returncode=completed.returncode, stdout=completed.stdout, stderr=completed.stderr)


def _tcp_open(host: str, port: int) -> bool:
    try:
        with socket.create_connection((host, port), timeout=1.5):
            return True
    except OSError:
        return False


def _parse_showmount_exports(output: str) -> list[dict[str, Any]]:
    entries: list[dict[str, Any]] = []
    for line in output.splitlines():
        line = line.strip()
        if not line or line.lower().startswith("export list"):
            continue
        parts = line.split()
        if not parts or not parts[0].startswith("/"):
            continue
        clients = parts[1:] or ["*"]
        entries.append({"path": parts[0], "clients": clients})
    return entries


def _route_source_ip(host: str, runner: Any) -> str | None:
    result = runner(["ip", "route", "get", host], timeout=3)
    if result.returncode != 0:
        return None
    match = re.search(r"\bsrc\s+([0-9.]+)", result.stdout)
    return match.group(1) if match else None


def _export_authorizes_robot(clients: list[str], robot_ip: str | None) -> bool:
    if not clients or "*" in clients or "(everyone)" in clients:
        return True
    if robot_ip is None:
        return False
    try:
        ip = ipaddress.ip_address(robot_ip)
    except ValueError:
        return False
    for raw in clients:
        client = raw.strip().strip(",")
        if not client:
            continue
        if client in {"*", "(everyone)"}:
            return True
        try:
            if "/" in client and ip in ipaddress.ip_network(client, strict=False):
                return True
            if ip == ipaddress.ip_address(client):
                return True
        except ValueError:
            if client == robot_ip:
                return True
    return False


def _suggested_cidr(robot_ip: str | None) -> str | None:
    if not robot_ip:
        return None
    try:
        ip = ipaddress.ip_address(robot_ip)
        if ip.version == 4:
            octets = robot_ip.split(".")
            return ".".join(octets[:3] + ["0"]) + "/24"
    except ValueError:
        return None
    return None


def _systemd_unit_name(mount_point: str, suffix: str, runner: Any) -> str | None:
    result = runner(["systemd-escape", "--path", f"--suffix={suffix}", mount_point], timeout=3)
    if result.returncode != 0:
        return None
    return result.stdout.strip() or None


def _systemctl_show(unit: str | None, runner: Any) -> dict[str, str]:
    if not unit:
        return {}
    result = runner(
        [
            "systemctl",
            "show",
            unit,
            "--property=LoadState,ActiveState,SubState,Result,What,Where,Type,Options",
            "--no-pager",
        ],
        timeout=4,
    )
    if result.returncode != 0:
        return {}
    values: dict[str, str] = {}
    for line in result.stdout.splitlines():
        key, separator, value = line.partition("=")
        if separator:
            values[key] = value
    return values


def _error(code: str, message: str, detail: dict[str, Any] | None = None) -> dict[str, Any]:
    payload: dict[str, Any] = {"code": code, "message": message, "severity": "error"}
    if detail:
        payload["detail"] = detail
    return payload


def _nas_error(error: dict[str, Any]) -> HTTPException:
    return HTTPException(status_code=409, detail=error)


def _string_or_none(value: Any) -> str | None:
    return value if isinstance(value, str) and value else None
