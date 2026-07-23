from __future__ import annotations

from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


def _source(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8").lower()


def test_removed_runtime_files_do_not_exist() -> None:
    removed = (
        "docker-compose.livekit.yml",
        "docker",
    )

    assert [relative for relative in removed if (ROOT / relative).exists()] == []


def test_edge_has_no_legacy_media_runtime_or_compatibility_routes() -> None:
    app = _source("windows_edge_backend/app.py")
    config = _source("windows_edge_backend/config.py")
    robot_services = _source("windows_edge_backend/robot_services.py")
    services = _source("windows_edge_backend/media_services.py")
    bridge = _source("tools/edge_media_bridge_gst.py")

    assert "/api/v1/livekit/ingress/whip" not in app
    assert "livekitegressrecorder" not in services
    assert "whipclientsink" not in bridge
    assert "--whip" not in bridge
    assert "robot_bind_address" not in config
    assert "daemon_ice_local_address" not in config
    assert "config.robot_bind_address" not in robot_services


def test_flutter_and_controller_have_no_legacy_runtime_commands() -> None:
    edge_catalog = _source("lib/src/services/endpoints/edge_catalog.dart")
    controller = _source("tool/reachy_backend_controller.dart")
    runtime_script = _source("tools/reachy.ps1")

    assert "/api/v1/livekit/ingress/whip" not in edge_catalog
    assert "starting_docker" not in controller
    assert "case 'resume'" not in controller
    assert "docker.exe" not in runtime_script
    assert "purge-legacy-runtime" not in runtime_script
    assert "reachy_mini_flutter-ingress-1" not in runtime_script
    assert "reachy_mini_flutter-egress-1" not in runtime_script
