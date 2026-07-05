from __future__ import annotations

import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import HTTPException  # noqa: E402

from reachy_control_agent.schemas.nas import NasConfigRequest  # noqa: E402
from reachy_control_agent.services.nas import (  # noqa: E402
    DEFAULT_HELPER_PATH,
    CommandResult,
    NasConfigStore,
    NasService,
    validate_config,
)


class StaticConfigStore:
    def __init__(
        self,
        *,
        host: str = "192.168.1.105",
        export_path: str = "/volume3/reachy-media",
        label: str | None = "Lab NAS",
    ) -> None:
        self.payload = validate_config(
            NasConfigRequest(
                host=host,
                exportPath=export_path,
                mountPoint="/mnt/reachy-media",
                label=label,
            )
        )

    def get_config(self) -> dict[str, Any]:
        return dict(self.payload)

    def update_config(self, request: NasConfigRequest) -> dict[str, Any]:
        self.payload = validate_config(request)
        return dict(self.payload)


class FakeRunner:
    def __init__(self, *, showmount: str, mounted: bool = False, helper_ok: bool = True) -> None:
        self.showmount = showmount
        self.mounted = mounted
        self.helper_ok = helper_ok
        self.calls: list[list[str]] = []

    def __call__(self, argv: list[str], timeout: float = 5) -> CommandResult:
        self.calls.append(argv)
        if argv[:2] == ["showmount", "-e"] or argv[:2] == ["/usr/sbin/showmount", "-e"]:
            return CommandResult(0, self.showmount)
        if argv[:3] == ["ip", "route", "get"]:
            return CommandResult(0, f"{argv[3]} dev wlan0 src 192.168.1.108 uid 1000\n")
        if argv[:2] == ["systemd-escape", "--path"] and "--suffix=mount" in argv:
            return CommandResult(0, "mnt-reachy\\x2dmedia.mount\n")
        if argv[:2] == ["systemd-escape", "--path"] and "--suffix=automount" in argv:
            return CommandResult(0, "mnt-reachy\\x2dmedia.automount\n")
        if argv[:2] == ["systemctl", "show"]:
            if "automount" in argv[2]:
                return CommandResult(0, "LoadState=loaded\nActiveState=active\nSubState=waiting\nResult=success\n")
            active = "active" if self.mounted else "failed"
            substate = "mounted" if self.mounted else "failed"
            result = "success" if self.mounted else "timeout"
            return CommandResult(
                0,
                "LoadState=loaded\n"
                f"ActiveState={active}\n"
                f"SubState={substate}\n"
                f"Result={result}\n"
                "What=192.168.1.105:/volume3/reachy-media\n"
                "Where=/mnt/reachy-media\n"
                "Type=nfs\n"
                "Options=rw\n",
            )
        if argv[:3] == ["sudo", "-n", DEFAULT_HELPER_PATH]:
            if self.helper_ok:
                self.mounted = argv[3] == "mount"
                return CommandResult(0, "ok\n")
            return CommandResult(1, stderr="helper failed")
        return CommandResult(127, stderr=f"unexpected command: {argv}")


class SlowRunner(FakeRunner):
    def __call__(self, argv: list[str], timeout: float = 5) -> CommandResult:
        time.sleep(0.08)
        return super().__call__(argv, timeout=timeout)


class NasServiceTests(unittest.TestCase):
    def test_config_validation_rejects_non_nfs_wrong_mount_and_bad_export(self) -> None:
        with self.assertRaises(HTTPException) as protocol:
            validate_config(NasConfigRequest(protocol="smb"))
        with self.assertRaises(HTTPException) as mount:
            validate_config(NasConfigRequest(mountPoint="/tmp/reachy-media"))
        with self.assertRaises(HTTPException) as export:
            validate_config(NasConfigRequest(exportPath="../reachy"))

        self.assertEqual(protocol.exception.detail["code"], "nas_protocol_unsupported")
        self.assertEqual(mount.exception.detail["code"], "nas_mountpoint_not_allowed")
        self.assertEqual(export.exception.detail["code"], "nas_export_path_invalid")

    def test_missing_config_is_incomplete_without_hardcoded_nas_defaults(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            store = NasConfigStore(config_path=Path(tmp) / "nas.json")
            service = NasService(config_store=store, runner=FakeRunner(showmount=""))

            config = store.get_config()
            status = service.status()

            self.assertEqual(config["host"], "")
            self.assertEqual(config["exportPath"], "")
            self.assertIsNone(config["label"])
            self.assertFalse(status["mounted"])
            self.assertEqual(status["errors"][0]["code"], "nas_config_incomplete")

    def test_config_store_persists_user_values(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "nas.json"
            store = NasConfigStore(config_path=path)

            saved = store.update_config(
                NasConfigRequest(
                    host="nas.lan",
                    exportPath="/exports/reachy",
                    mountPoint="/mnt/reachy-media",
                    label="Studio NAS",
                )
            )
            reloaded = NasConfigStore(config_path=path).get_config()

            self.assertEqual(saved["host"], "nas.lan")
            self.assertEqual(reloaded["host"], "nas.lan")
            self.assertEqual(reloaded["exportPath"], "/exports/reachy")
            self.assertEqual(reloaded["label"], "Studio NAS")

    @patch("reachy_control_agent.services.nas._tcp_open", return_value=True)
    def test_discover_reports_export_authorization_blocker(self, _tcp: Any) -> None:
        runner = FakeRunner(showmount="Export list for 192.168.1.105:\n/volume3/reachy-media 192.168.2.10\n")
        service = NasService(config_store=StaticConfigStore(), runner=runner)

        body = service.discover()
        errors = body["network"]["exports"]["errors"]

        self.assertFalse(body["ok"])
        self.assertEqual(errors[0]["code"], "nas_export_not_authorized")
        self.assertEqual(errors[0]["detail"]["robotIp"], "192.168.1.108")
        self.assertIn("192.168.1.0/24", errors[0]["detail"]["suggested"])

    @patch("reachy_control_agent.services.nas._tcp_open", return_value=True)
    def test_discover_keeps_active_mount_state(self, _tcp: Any) -> None:
        runner = FakeRunner(
            showmount="Export list for 192.168.1.105:\n/volume3/reachy-media 192.168.1.0/24\n",
            mounted=True,
        )
        service = NasService(config_store=StaticConfigStore(), runner=runner)

        body = service.discover()

        self.assertTrue(body["mounted"])
        self.assertEqual(body["mount"]["source"], "192.168.1.105:/volume3/reachy-media")

    @patch("reachy_control_agent.services.nas._tcp_open", return_value=True)
    def test_status_uses_systemd_and_does_not_probe_mountpoint_when_unmounted(self, _tcp: Any) -> None:
        runner = FakeRunner(showmount="Export list for 192.168.1.105:\n/volume3/reachy-media 192.168.1.0/24\n")
        service = NasService(config_store=StaticConfigStore(), runner=runner)

        body = service.status()
        commands = [" ".join(call) for call in runner.calls]

        self.assertFalse(body["mounted"])
        self.assertTrue(any("systemctl show mnt-reachy\\x2dmedia.mount" in command for command in commands))
        self.assertFalse(any(command.startswith("findmnt ") for command in commands))

    def test_status_parallelizes_mount_and_network_probes(self) -> None:
        def slow_tcp(_host: str, _port: int) -> bool:
            time.sleep(0.08)
            return True

        runner = SlowRunner(showmount="Export list for 192.168.1.105:\n/volume3/reachy-media 192.168.1.0/24\n")
        service = NasService(config_store=StaticConfigStore(), runner=runner)

        started = time.perf_counter()
        with patch("reachy_control_agent.services.nas._tcp_open", slow_tcp):
            body = service.status()
        elapsed = time.perf_counter() - started

        self.assertFalse(body["mounted"])
        self.assertLess(elapsed, 0.55)

    @patch("pathlib.Path.exists", return_value=True)
    @patch("reachy_control_agent.services.nas._tcp_open", return_value=True)
    def test_mount_calls_allowlisted_helper_and_reports_active_mount(self, _tcp: Any, _exists: Any) -> None:
        runner = FakeRunner(showmount="Export list for 192.168.1.105:\n/volume3/reachy-media 192.168.1.0/24\n")
        service = NasService(config_store=StaticConfigStore(), runner=runner)

        body = service.mount()

        self.assertTrue(body["mounted"])
        self.assertIn(
            ["sudo", "-n", DEFAULT_HELPER_PATH, "mount", "nfs", "192.168.1.105", "/volume3/reachy-media", "/mnt/reachy-media"],
            runner.calls,
        )

    @patch("pathlib.Path.exists", return_value=True)
    def test_mount_rejects_incomplete_config_before_helper(self, _exists: Any) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            runner = FakeRunner(showmount="")
            service = NasService(config_store=NasConfigStore(config_path=Path(tmp) / "nas.json"), runner=runner)

            with self.assertRaises(HTTPException) as caught:
                service.mount()

            self.assertEqual(caught.exception.detail["code"], "nas_config_incomplete")
            self.assertFalse(any(call[:3] == ["sudo", "-n", DEFAULT_HELPER_PATH] for call in runner.calls))

    @patch("pathlib.Path.exists", return_value=True)
    @patch("reachy_control_agent.services.nas._tcp_open", return_value=True)
    def test_unmount_calls_helper_and_preserves_config(self, _tcp: Any, _exists: Any) -> None:
        runner = FakeRunner(
            showmount="Export list for 192.168.1.105:\n/volume3/reachy-media 192.168.1.0/24\n",
            mounted=True,
        )
        store = StaticConfigStore(label="Studio NAS")
        service = NasService(config_store=store, runner=runner)

        body = service.unmount()

        self.assertFalse(body["mounted"])
        self.assertEqual(store.get_config()["host"], "192.168.1.105")
        self.assertEqual(store.get_config()["label"], "Studio NAS")
        self.assertIn(["sudo", "-n", DEFAULT_HELPER_PATH, "unmount"], runner.calls)

    def test_read_write_test_writes_reads_and_cleans_up(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            service = NasService(config_store=NasConfigStore(config_path=Path("missing.json")))
            service.get_config = lambda: {  # type: ignore[method-assign]
                "enabled": True,
                "protocol": "nfs",
                "host": "192.168.1.105",
                "exportPath": "/volume3/reachy-media",
                "mountPoint": tmp,
                "label": "test",
            }
            service.status = lambda: {"mounted": True}  # type: ignore[method-assign]

            result = service.read_write_test()

            self.assertTrue(result["ok"])
            self.assertEqual(list(Path(tmp).glob(".reachy_nas_write_test.*")), [])


if __name__ == "__main__":
    unittest.main()
