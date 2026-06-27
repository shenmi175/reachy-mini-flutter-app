from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.bluetooth_mixer import BluetoothMixerService, MixerCapability  # noqa: E402


class FakeProcess:
    def __init__(self) -> None:
        self._returncode: int | None = None
        self.terminated = False
        self.killed = False

    @property
    def returncode(self) -> int | None:
        return self._returncode

    def terminate(self) -> None:
        self.terminated = True
        self._returncode = 0

    def kill(self) -> None:
        self.killed = True
        self._returncode = -9

    async def wait(self) -> int:
        if self._returncode is None:
            self._returncode = 0
        return self._returncode


class BluetoothMixerServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_restart_starts_worker_when_capabilities_are_available(self) -> None:
        started: list[list[str]] = []

        async def starter(argv: list[str], _env: dict[str, str]) -> FakeProcess:
            started.append(argv)
            return FakeProcess()

        async def probe() -> MixerCapability:
            return MixerCapability(available=True, checks={"gstPython": True, "bluealsa": True}, errors=[])

        service = BluetoothMixerService(now=lambda: 1000.0, process_starter=starter, capability_probe=probe)
        payload = await service.restart()

        self.assertTrue(payload["ok"])
        self.assertTrue(payload["mixer"]["running"])
        self.assertEqual(payload["mixer"]["outputDevice"], "bluealsa")
        self.assertEqual(started[0][-2:], ["--output-device", "bluealsa"])

    async def test_restart_reports_dependency_failure(self) -> None:
        async def probe() -> MixerCapability:
            return MixerCapability(
                available=False,
                checks={"gstPython": False},
                errors=[{"code": "mixer_python_gst_missing", "message": "Gst missing", "severity": "error"}],
            )

        service = BluetoothMixerService(now=lambda: 1000.0, capability_probe=probe)
        payload = await service.restart()

        self.assertFalse(payload["ok"])
        self.assertFalse(payload["mixer"]["available"])
        self.assertEqual(payload["mixer"]["lastError"], "Gst missing")


if __name__ == "__main__":
    unittest.main()
