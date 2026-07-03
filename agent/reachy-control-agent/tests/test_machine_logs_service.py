from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.controlled_commands import CommandOutput  # noqa: E402
from reachy_control_agent.services.machine_logs import MachineLogService  # noqa: E402


class FakeRunner:
    def __init__(self, *, exists: bool = True, output: CommandOutput | None = None) -> None:
        self.exists_value = exists
        self.output = output
        self.calls: list[list[str]] = []

    def exists(self, command: str) -> bool:
        return self.exists_value and command == "journalctl"

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.calls.append(argv)
        return self.output or CommandOutput(
            argv,
            0,
            stdout="2026-06-29T12:00:00+00:00 reachy-mini systemd[1]: reachy-mini-daemon.service: Started\n",
        )


class MachineLogServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_recent_logs_returns_journal_entries(self) -> None:
        runner = FakeRunner()
        service = MachineLogService(runner=runner)  # type: ignore[arg-type]

        body = await service.recent(limit=20)

        self.assertTrue(body["ok"])
        self.assertFalse(body["data"]["degraded"])
        self.assertEqual(body["data"]["entries"][-1]["domain"], "machine")
        self.assertEqual(body["data"]["entries"][-1]["category"], "journal")
        self.assertIn("reachy-mini-daemon.service", body["data"]["entries"][-1]["details"]["raw"])
        self.assertEqual(runner.calls[0][0], "journalctl")

    async def test_recent_logs_degrades_when_journalctl_is_unavailable(self) -> None:
        service = MachineLogService(runner=FakeRunner(exists=False))  # type: ignore[arg-type]

        body = await service.recent(limit=20)

        self.assertTrue(body["ok"])
        self.assertTrue(body["data"]["degraded"])
        self.assertEqual(body["data"]["errors"][0]["code"], "journalctl_unavailable")


if __name__ == "__main__":
    unittest.main()
