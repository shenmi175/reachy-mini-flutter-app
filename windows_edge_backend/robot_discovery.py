from __future__ import annotations

import asyncio
import hashlib
import json
import os
import socket
import struct
import time
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any, Awaitable, Callable, Iterable

import httpx

try:
    from zeroconf import ServiceStateChange
    from zeroconf.asyncio import AsyncServiceBrowser, AsyncZeroconf
except ImportError:  # pragma: no cover - deployment requirements install zeroconf
    ServiceStateChange = None
    AsyncServiceBrowser = None
    AsyncZeroconf = None

from .config import EdgeBackendConfig


SERVICE_TYPE = "_reachy-mini._tcp.local."
DEFAULT_HOSTNAME = "reachy-mini.local"


@dataclass(frozen=True)
class RobotCandidate:
    hardware_id: str
    name: str
    ipv4: str
    daemon_port: int = 8000
    agent_port: int = 8044
    version: str = ""
    source: str = "mdns"
    reachable: bool = True

    @property
    def daemon_url(self) -> str:
        return f"http://{self.ipv4}:{self.daemon_port}"

    @property
    def agent_url(self) -> str:
        return f"http://{self.ipv4}:{self.agent_port}"

    def public_dict(self, *, selected: bool) -> dict[str, Any]:
        return {
            "hardwareId": self.hardware_id,
            "name": self.name,
            "ipv4": self.ipv4,
            "daemonUrl": self.daemon_url,
            "agentUrl": self.agent_url,
            "version": self.version,
            "source": self.source,
            "reachable": self.reachable,
            "selected": selected,
        }


CandidateProvider = Callable[[float], Awaitable[list[RobotCandidate]]]
RouteProvider = Callable[[str], str]


def default_selection_path() -> Path:
    program_data = os.getenv("PROGRAMDATA")
    root = Path(program_data) if program_data else Path(os.getenv("LOCALAPPDATA", "."))
    return root / "ReachyMini" / "config" / "robot-selection.json"


def route_local_ipv4(remote_ipv4: str) -> str:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.connect((remote_ipv4, 8000))
        selected = str(probe.getsockname()[0] or "")
    parsed = socket.inet_aton(selected)
    if not parsed or selected.startswith("127.") or selected.startswith("169.254."):
        raise OSError(f"No usable IPv4 route to {remote_ipv4}")
    return selected


class RobotDiscoveryResolver:
    def __init__(
        self,
        base_config: EdgeBackendConfig,
        *,
        selection_path: str | Path | None = None,
        candidate_provider: CandidateProvider | None = None,
        route_provider: RouteProvider | None = None,
    ) -> None:
        self._base_config = base_config
        self._selection_path = Path(selection_path) if selection_path else default_selection_path()
        self._candidate_provider = candidate_provider or discover_candidates
        self._route_provider = route_provider or route_local_ipv4
        self._lock = asyncio.Lock()
        self._candidates: list[RobotCandidate] = []
        self._selected: RobotCandidate | None = None
        self._selected_hardware_id = self._read_selection()
        self._state = "initializing"
        self._error = ""
        self._local_ipv4 = ""
        self._last_scan_at = ""
        self._scanning = False
        self._revision = 0
        self._rebind_state = "checking"
        self._rebind_error = ""

    @property
    def effective_config(self) -> EdgeBackendConfig:
        selected = self._selected
        if selected is None:
            return replace(
                self._base_config,
                robot_daemon_url="http://127.0.0.1:1",
                machine_agent_url="http://127.0.0.1:1",
            )
        return replace(
            self._base_config,
            robot_daemon_url=selected.daemon_url,
            machine_agent_url=selected.agent_url,
        )

    @property
    def selected(self) -> RobotCandidate | None:
        return self._selected

    async def refresh(self, *, timeout: float = 2.0) -> dict[str, Any]:
        async with self._lock:
            self._scanning = True
            self._error = ""
            try:
                try:
                    candidates = await self._candidate_provider(timeout)
                except Exception as exc:  # discovery must remain observable, not fatal
                    candidates = []
                    self._error = str(exc)
                self._candidates = _deduplicate(candidates)
                self._last_scan_at = _utc_now()
                selected = None
                if self._selected_hardware_id:
                    selected = next(
                        (item for item in self._candidates if item.hardware_id == self._selected_hardware_id),
                        None,
                    )
                    if selected is None:
                        self._state = "selected_robot_unavailable"
                        self._error = self._error or "The selected Reachy Mini was not discovered."
                elif len(self._candidates) == 1:
                    selected = self._candidates[0]
                    self._selected_hardware_id = selected.hardware_id
                    self._write_selection(selected)
                elif len(self._candidates) > 1:
                    self._state = "selection_required"
                    self._error = "Multiple Reachy Mini robots were discovered."
                else:
                    self._state = "robot_not_found"
                    self._error = self._error or "No Reachy Mini was discovered."
                if selected is not None:
                    try:
                        local_ipv4 = self._route_provider(selected.ipv4)
                    except OSError as exc:
                        self._state = "route_unavailable"
                        self._error = str(exc)
                        selected = None
                        local_ipv4 = ""
                    else:
                        self._state = "ready"
                    self._local_ipv4 = local_ipv4
                else:
                    self._local_ipv4 = ""
                if self._selected != selected:
                    self._revision += 1
                self._selected = selected
            finally:
                self._scanning = False
            return self.public_dict()

    async def select(self, hardware_id: str) -> dict[str, Any]:
        normalized = hardware_id.strip()
        if not normalized:
            raise ValueError("hardwareId is required")
        async with self._lock:
            candidate = next(
                (item for item in self._candidates if item.hardware_id == normalized),
                None,
            )
            if candidate is None:
                raise LookupError("The requested robot is not an available discovery candidate")
            self._selected_hardware_id = candidate.hardware_id
            self._write_selection(candidate)
        return await self.refresh()

    async def refresh_route(self) -> dict[str, Any]:
        """Refresh only the host route; do not compete with Agent/Daemon polling."""
        async with self._lock:
            selected = self._selected
            if selected is None:
                return self.public_dict()
            previous = self._local_ipv4
            try:
                local_ipv4 = self._route_provider(selected.ipv4)
            except OSError as exc:
                self._state = "route_unavailable"
                self._error = str(exc)
                local_ipv4 = ""
            else:
                self._state = "ready"
                self._error = ""
            self._local_ipv4 = local_ipv4
            if previous != local_ipv4:
                self._revision += 1
            return self.public_dict()

    def public_dict(self) -> dict[str, Any]:
        selected_id = self._selected.hardware_id if self._selected else self._selected_hardware_id
        fingerprint = ""
        if self._selected and self._local_ipv4:
            raw = f"{self._selected.hardware_id}|{self._selected.ipv4}|{self._local_ipv4}"
            fingerprint = hashlib.sha256(raw.encode("utf-8")).hexdigest()
        return {
            "state": self._state,
            "scanning": self._scanning,
            "selectedHardwareId": selected_id or None,
            "selected": self._selected.public_dict(selected=True) if self._selected else None,
            "candidates": [
                item.public_dict(selected=item.hardware_id == selected_id) for item in self._candidates
            ],
            "localIpv4": self._local_ipv4 or None,
            "robotIpv4": self._selected.ipv4 if self._selected else None,
            "fingerprint": fingerprint or None,
            "rebindState": self._rebind_state if self._state == "ready" else "blocked",
            "rebindError": self._rebind_error or None,
            "error": self._error or None,
            "revision": self._revision,
            "lastScanAt": self._last_scan_at or None,
        }

    def set_rebind_state(self, state: str, error: str = "") -> None:
        if self._rebind_state == state and self._rebind_error == error:
            return
        self._rebind_state = state
        self._rebind_error = error
        self._revision += 1

    def _read_selection(self) -> str:
        try:
            payload = json.loads(self._selection_path.read_text(encoding="utf-8"))
            return str(payload.get("hardwareId") or "").strip()
        except (FileNotFoundError, OSError, ValueError, TypeError):
            return ""

    def _write_selection(self, candidate: RobotCandidate) -> None:
        self._selection_path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self._selection_path.with_suffix(".tmp")
        payload = {
            "schemaVersion": 1,
            "hardwareId": candidate.hardware_id,
            "name": candidate.name,
            "lastKnownIpv4": candidate.ipv4,
            "updatedAt": _utc_now(),
        }
        temporary.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        os.replace(temporary, self._selection_path)


class RobotDiscoveryEvents:
    """Wake discovery on Zeroconf add/update/remove events."""

    def __init__(self) -> None:
        self._event = asyncio.Event()
        self._zeroconf: Any = None
        self._browser: Any = None
        self._loop: asyncio.AbstractEventLoop | None = None

    async def start(self) -> bool:
        if AsyncZeroconf is None or AsyncServiceBrowser is None:
            return False
        self._loop = asyncio.get_running_loop()
        self._zeroconf = AsyncZeroconf()
        self._browser = AsyncServiceBrowser(
            self._zeroconf.zeroconf,
            [SERVICE_TYPE],
            handlers=[self._on_service_state_change],
        )
        return True

    async def wait(self, timeout: float) -> bool:
        try:
            await asyncio.wait_for(self._event.wait(), timeout=timeout)
        except TimeoutError:
            return False
        self._event.clear()
        return True

    async def close(self) -> None:
        if self._browser is not None:
            await self._browser.async_cancel()
            self._browser = None
        if self._zeroconf is not None:
            await self._zeroconf.async_close()
            self._zeroconf = None

    def _on_service_state_change(
        self,
        zeroconf: Any,
        service_type: str,
        name: str,
        state_change: Any,
    ) -> None:
        # zeroconf invokes handlers with these exact keyword names in current
        # releases.  Keep the public callback signature compatible even though
        # the event payload is only used as a wake-up signal here.
        del zeroconf, service_type, name, state_change
        loop = self._loop
        if loop is not None:
            loop.call_soon_threadsafe(self._event.set)


async def discover_candidates(timeout: float = 2.0) -> list[RobotCandidate]:
    records = await asyncio.to_thread(_browse_mdns, timeout)
    if not records:
        records = await asyncio.to_thread(_hostname_records, DEFAULT_HOSTNAME)
    async with httpx.AsyncClient(timeout=httpx.Timeout(3.0, connect=1.0), trust_env=False) as client:
        probed = await asyncio.gather(*(_probe_candidate(client, record) for record in records))
    return [candidate for candidate in probed if candidate is not None]


def _browse_mdns(timeout: float) -> list[dict[str, Any]]:
    query = struct.pack("!HHHHHH", 0, 0, 1, 0, 0, 0) + _dns_name(SERVICE_TYPE) + struct.pack("!HH", 12, 1)
    packets: list[bytes] = []
    deadline = time.monotonic() + max(0.1, timeout)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP) as client:
        client.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        client.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
        client.settimeout(0.2)
        client.sendto(query, ("224.0.0.251", 5353))
        while time.monotonic() < deadline:
            try:
                packet, _address = client.recvfrom(65535)
                packets.append(packet)
            except TimeoutError:
                continue
            except OSError:
                break
    ptrs: set[str] = set()
    srv: dict[str, tuple[str, int]] = {}
    txt: dict[str, dict[str, str]] = {}
    addresses: dict[str, list[str]] = {}
    for packet in packets:
        try:
            for name, record_type, rdata, offset in _dns_records(packet):
                if record_type == 12:
                    ptrs.add(_read_dns_name(packet, offset)[0].lower())
                elif record_type == 33 and len(rdata) >= 6:
                    port = struct.unpack("!H", rdata[4:6])[0]
                    target = _read_dns_name(packet, offset + 6)[0].lower()
                    srv[name.lower()] = (target, port)
                elif record_type == 16:
                    txt[name.lower()] = _parse_txt(rdata)
                elif record_type == 1 and len(rdata) == 4:
                    addresses.setdefault(name.lower(), []).append(socket.inet_ntoa(rdata))
        except (IndexError, ValueError, struct.error):
            continue
    records: list[dict[str, Any]] = []
    for instance in ptrs:
        target, port = srv.get(instance, ("", 8000))
        properties = txt.get(instance, {})
        for address in addresses.get(target, []):
            records.append(
                {
                    "name": properties.get("robot_name") or instance.split(".", 1)[0],
                    "ipv4": address,
                    "port": port,
                    "hardwareId": properties.get("unit_id") or "",
                    "version": properties.get("version") or "",
                    "source": "mdns",
                }
            )
    return records


def _dns_name(value: str) -> bytes:
    labels = value.rstrip(".").split(".")
    return b"".join(bytes([len(label.encode("utf-8"))]) + label.encode("utf-8") for label in labels) + b"\0"


def _read_dns_name(packet: bytes, offset: int) -> tuple[str, int]:
    labels: list[str] = []
    consumed = offset
    jumped = False
    seen: set[int] = set()
    while True:
        if offset >= len(packet) or offset in seen:
            raise ValueError("Invalid DNS name")
        seen.add(offset)
        length = packet[offset]
        if length == 0:
            if not jumped:
                consumed = offset + 1
            break
        if length & 0xC0 == 0xC0:
            if offset + 1 >= len(packet):
                raise ValueError("Invalid DNS pointer")
            pointer = ((length & 0x3F) << 8) | packet[offset + 1]
            if not jumped:
                consumed = offset + 2
            offset = pointer
            jumped = True
            continue
        offset += 1
        labels.append(packet[offset : offset + length].decode("utf-8", errors="replace"))
        offset += length
        if not jumped:
            consumed = offset
    return ".".join(labels) + ".", consumed


def _dns_records(packet: bytes) -> list[tuple[str, int, bytes, int]]:
    if len(packet) < 12:
        return []
    _ident, _flags, questions, answers, authorities, additional = struct.unpack("!HHHHHH", packet[:12])
    offset = 12
    for _ in range(questions):
        _name, offset = _read_dns_name(packet, offset)
        offset += 4
    records: list[tuple[str, int, bytes, int]] = []
    for _ in range(answers + authorities + additional):
        name, offset = _read_dns_name(packet, offset)
        record_type, _klass, _ttl, length = struct.unpack("!HHIH", packet[offset : offset + 10])
        offset += 10
        rdata_offset = offset
        rdata = packet[offset : offset + length]
        offset += length
        records.append((name, record_type, rdata, rdata_offset))
    return records


def _parse_txt(value: bytes) -> dict[str, str]:
    result: dict[str, str] = {}
    offset = 0
    while offset < len(value):
        length = value[offset]
        offset += 1
        item = value[offset : offset + length].decode("utf-8", errors="replace")
        offset += length
        key, separator, content = item.partition("=")
        if separator:
            result[key] = content
    return result


def _hostname_records(hostname: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    try:
        infos = socket.getaddrinfo(hostname, 8000, socket.AF_INET, socket.SOCK_STREAM)
    except socket.gaierror:
        return records
    for info in infos:
        address = str(info[4][0])
        if not any(record["ipv4"] == address for record in records):
            records.append(
                {"name": "reachy-mini", "ipv4": address, "port": 8000, "source": "mdns-host"}
            )
    return records


async def _probe_candidate(
    client: httpx.AsyncClient,
    record: dict[str, Any],
) -> RobotCandidate | None:
    ipv4 = str(record.get("ipv4") or "")
    if not ipv4:
        return None
    try:
        agent, daemon = await asyncio.gather(
            client.get(f"http://{ipv4}:8044/api/v2/health"),
            client.get(f"http://{ipv4}:{int(record.get('port') or 8000)}/api/daemon/status"),
        )
        agent.raise_for_status()
        daemon.raise_for_status()
        agent_payload = agent.json()
        daemon_payload = daemon.json()
    except (httpx.HTTPError, ValueError, TypeError):
        return None
    hardware_id = str(record.get("hardwareId") or _find_key(agent_payload, "hardware_id") or _find_key(daemon_payload, "hardware_id") or "")
    if not hardware_id:
        return None
    return RobotCandidate(
        hardware_id=hardware_id,
        name=str(record.get("name") or _find_key(daemon_payload, "robot_name") or "Reachy Mini"),
        ipv4=ipv4,
        daemon_port=int(record.get("port") or 8000),
        version=str(record.get("version") or _find_key(agent_payload, "version") or ""),
        source=str(record.get("source") or "mdns"),
    )


def _find_key(value: Any, key: str) -> Any:
    if isinstance(value, dict):
        if key in value:
            return value[key]
        for nested in value.values():
            found = _find_key(nested, key)
            if found not in {None, ""}:
                return found
    elif isinstance(value, list):
        for nested in value:
            found = _find_key(nested, key)
            if found not in {None, ""}:
                return found
    return None


def _deduplicate(candidates: Iterable[RobotCandidate]) -> list[RobotCandidate]:
    by_hardware_id: dict[str, RobotCandidate] = {}
    for candidate in candidates:
        if candidate.hardware_id:
            by_hardware_id[candidate.hardware_id] = candidate
    return sorted(by_hardware_id.values(), key=lambda item: (item.name.lower(), item.hardware_id))


def _utc_now() -> str:
    from datetime import UTC, datetime

    return datetime.now(UTC).isoformat()
