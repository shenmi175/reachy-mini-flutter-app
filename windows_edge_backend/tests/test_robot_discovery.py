from __future__ import annotations

import json
from pathlib import Path

import pytest

from windows_edge_backend.config import EdgeBackendConfig
from windows_edge_backend.robot_discovery import RobotCandidate, RobotDiscoveryEvents, RobotDiscoveryResolver


def candidate(hardware_id: str, ipv4: str) -> RobotCandidate:
    return RobotCandidate(
        hardware_id=hardware_id,
        name=f"Reachy {hardware_id}",
        ipv4=ipv4,
        version="1.8.4",
    )


def test_discovery_event_handler_accepts_zeroconf_keyword_arguments() -> None:
    events = RobotDiscoveryEvents()

    events._on_service_state_change(
        zeroconf=object(),
        service_type="_reachy-mini._tcp.local.",
        name="reachy._reachy-mini._tcp.local.",
        state_change=object(),
    )


@pytest.mark.asyncio
async def test_unique_robot_is_selected_and_persisted(tmp_path: Path) -> None:
    async def provider(_timeout: float) -> list[RobotCandidate]:
        return [candidate("robot-a", "192.168.1.108")]

    selection = tmp_path / "robot-selection.json"
    resolver = RobotDiscoveryResolver(
        EdgeBackendConfig(
            robot_daemon_url="http://192.168.1.9:8000",
            machine_agent_url="http://192.168.1.9:8044",
        ),
        selection_path=selection,
        candidate_provider=provider,
        route_provider=lambda _ip: "192.168.1.104",
    )

    state = await resolver.refresh()

    assert state["state"] == "ready"
    assert state["scanning"] is False
    assert state["selectedHardwareId"] == "robot-a"
    assert state["localIpv4"] == "192.168.1.104"
    assert resolver.effective_config.robot_daemon_url == "http://192.168.1.108:8000"
    assert json.loads(selection.read_text(encoding="utf-8"))["hardwareId"] == "robot-a"


@pytest.mark.asyncio
async def test_multiple_robots_require_selection_then_remember_hardware_id(tmp_path: Path) -> None:
    robots = [candidate("robot-a", "192.168.1.108"), candidate("robot-b", "192.168.1.109")]

    async def provider(_timeout: float) -> list[RobotCandidate]:
        return robots

    selection = tmp_path / "robot-selection.json"
    resolver = RobotDiscoveryResolver(
        EdgeBackendConfig(),
        selection_path=selection,
        candidate_provider=provider,
        route_provider=lambda _ip: "192.168.1.104",
    )
    assert (await resolver.refresh())["state"] == "selection_required"

    selected = await resolver.select("robot-b")

    assert selected["state"] == "ready"
    assert selected["robotIpv4"] == "192.168.1.109"
    restored = RobotDiscoveryResolver(
        EdgeBackendConfig(),
        selection_path=selection,
        candidate_provider=provider,
        route_provider=lambda _ip: "192.168.1.104",
    )
    assert (await restored.refresh())["selectedHardwareId"] == "robot-b"


@pytest.mark.asyncio
async def test_remembered_robot_never_falls_over_to_another_robot(tmp_path: Path) -> None:
    selection = tmp_path / "robot-selection.json"
    selection.write_text('{"hardwareId":"robot-a"}', encoding="utf-8")

    async def provider(_timeout: float) -> list[RobotCandidate]:
        return [candidate("robot-b", "192.168.1.109")]

    resolver = RobotDiscoveryResolver(
        EdgeBackendConfig(),
        selection_path=selection,
        candidate_provider=provider,
        route_provider=lambda _ip: "192.168.1.104",
    )

    state = await resolver.refresh()

    assert state["state"] == "selected_robot_unavailable"
    assert state["selectedHardwareId"] == "robot-a"
    assert state["selected"] is None
    assert resolver.effective_config.robot_daemon_url == "http://127.0.0.1:1"


@pytest.mark.asyncio
async def test_robot_ip_change_keeps_identity_and_updates_fingerprint(tmp_path: Path) -> None:
    current = [candidate("robot-a", "192.168.1.108")]

    async def provider(_timeout: float) -> list[RobotCandidate]:
        return current

    resolver = RobotDiscoveryResolver(
        EdgeBackendConfig(),
        selection_path=tmp_path / "selection.json",
        candidate_provider=provider,
        route_provider=lambda _ip: "192.168.1.104",
    )
    before = await resolver.refresh()
    current[:] = [candidate("robot-a", "192.168.1.118")]

    after = await resolver.refresh()

    assert after["selectedHardwareId"] == "robot-a"
    assert after["robotIpv4"] == "192.168.1.118"
    assert after["fingerprint"] != before["fingerprint"]


@pytest.mark.asyncio
async def test_local_route_change_ignores_legacy_fixed_addresses(tmp_path: Path) -> None:
    local_ipv4 = ["192.168.1.106"]

    async def provider(_timeout: float) -> list[RobotCandidate]:
        return [candidate("robot-a", "192.168.1.108")]

    resolver = RobotDiscoveryResolver(
        EdgeBackendConfig(
            robot_daemon_url="http://192.168.1.9:8000",
            machine_agent_url="http://192.168.1.9:8044",
        ),
        selection_path=tmp_path / "selection.json",
        candidate_provider=provider,
        route_provider=lambda _ip: local_ipv4[0],
    )
    before = await resolver.refresh()
    local_ipv4[0] = "192.168.1.104"

    after = await resolver.refresh()

    assert before["localIpv4"] == "192.168.1.106"
    assert after["localIpv4"] == "192.168.1.104"
    assert after["fingerprint"] != before["fingerprint"]
    assert resolver.effective_config.livekit_ws_url == "ws://127.0.0.1:7880"


@pytest.mark.asyncio
async def test_candidate_without_hardware_id_is_never_available(tmp_path: Path) -> None:
    async def provider(_timeout: float) -> list[RobotCandidate]:
        return [candidate("", "192.168.1.108")]

    resolver = RobotDiscoveryResolver(
        EdgeBackendConfig(),
        selection_path=tmp_path / "selection.json",
        candidate_provider=provider,
        route_provider=lambda _ip: "192.168.1.104",
    )

    state = await resolver.refresh()

    assert state["state"] == "robot_not_found"
    assert state["candidates"] == []
    assert state["selected"] is None
