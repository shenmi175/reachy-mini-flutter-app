from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.controlled_commands import CommandOutput  # noqa: E402
from reachy_control_agent.services import system_control  # noqa: E402


class FakeRunner:
    def __init__(self, output: CommandOutput | None = None) -> None:
        self.calls: list[list[str]] = []
        self.output = output

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.calls.append(argv)
        return self.output or CommandOutput(argv, 0, stdout="ok")


class SystemControlServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_restart_agent_uses_no_block_allowlisted_service(self) -> None:
        runner = FakeRunner()

        ok, payload = await system_control.restart_agent(runner, delay_seconds=0)  # type: ignore[arg-type]
        await asyncio.sleep(0.01)

        self.assertTrue(ok)
        self.assertEqual(
            runner.calls,
            [["sudo", "-n", "systemctl", "--no-block", "restart", "reachy-control-agent.service"]],
        )
        self.assertTrue(payload["accepted"])
        self.assertEqual(payload["service"], "reachy-control-agent.service")

    async def test_restart_daemon_waits_for_daemon_status(self) -> None:
        runner = FakeRunner()
        calls: list[str] = []

        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            calls.append(url)
            return True, {"state": "running"}

        ok, payload = await system_control.restart_daemon(
            object(),  # type: ignore[arg-type]
            "http://daemon",
            runner,  # type: ignore[arg-type]
            get_json,  # type: ignore[arg-type]
            timeout_seconds=0.1,
        )

        self.assertTrue(ok)
        self.assertEqual(runner.calls, [["sudo", "-n", "systemctl", "restart", "reachy-mini-daemon.service"]])
        self.assertEqual(calls, ["http://daemon/api/daemon/status"])
        self.assertEqual(payload["daemon"], {"state": "running"})


if __name__ == "__main__":
    unittest.main()
