from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.bluetooth_pairing import BluetoothPairingService  # noqa: E402
from reachy_control_agent.services.controlled_commands import CommandOutput, ControlledCommandRunner  # noqa: E402


class FakePairingAgentSession:
    def __init__(self, runner: "FakePairingRunner") -> None:
        self.runner = runner
        self.running = True
        self.latest_pairing_request = {"address": "11:22:33:44:55:66", "marker": "passkey:123456"}

    async def close(self, timeout: float = 3.0) -> CommandOutput:
        self.running = False
        self.runner.agent_sessions_closed += 1
        return CommandOutput(["bluetoothctl", "<pairing-agent-session>"], 0, "closed")


class FakePairingRunner(ControlledCommandRunner):
    def __init__(self) -> None:
        self.calls: list[list[str]] = []
        self.agent_sessions_started = 0
        self.agent_sessions_closed = 0

    async def start_bluetooth_pairing_agent(self) -> tuple[FakePairingAgentSession, CommandOutput]:
        self.agent_sessions_started += 1
        self.calls.append(["bluetoothctl", "<pairing-agent-session>"])
        return FakePairingAgentSession(self), CommandOutput(["bluetoothctl", "<pairing-agent-session>"], 0, "agent registered")

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.validate(argv)
        self.calls.append(argv)
        return CommandOutput(argv, 0, "ok")


class BluetoothPairingServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_start_and_stop_pairing_owns_agent_and_invalidation(self) -> None:
        now = 1000.0
        invalidated: list[tuple[str, ...]] = []
        runner = FakePairingRunner()
        service = BluetoothPairingService(runner, lambda: now, lambda *keys: invalidated.append(keys))

        started = await service.start_pairing(30)

        self.assertTrue(started["ok"])
        self.assertTrue(started["pairing"]["active"])
        self.assertTrue(started["pairing"]["agentActive"])
        self.assertEqual(started["pairing"]["agentCapability"], "DisplayYesNo")
        self.assertEqual(runner.agent_sessions_started, 1)
        self.assertIn(["bluetoothctl", "pairable", "yes"], runner.calls)
        self.assertIn(["bluetoothctl", "discoverable", "yes"], runner.calls)

        stopped = await service.stop_pairing()

        self.assertTrue(stopped["ok"])
        self.assertFalse(stopped["pairing"]["active"])
        self.assertFalse(stopped["pairing"]["agentActive"])
        self.assertEqual(runner.agent_sessions_closed, 1)
        self.assertIn(["bluetoothctl", "pairable", "no"], runner.calls)
        self.assertIn(["bluetoothctl", "discoverable", "no"], runner.calls)
        self.assertEqual(invalidated, [("controller",), ("controller",)])

    async def test_expire_if_needed_turns_pairing_off(self) -> None:
        now = 1000.0
        runner = FakePairingRunner()
        service = BluetoothPairingService(runner, lambda: now, lambda *keys: None)

        await service.start_pairing(10)
        now = 1011.0
        await service.expire_if_needed()

        state = service.pairing_state()
        self.assertFalse(state["active"])
        self.assertFalse(state["agentActive"])
        self.assertEqual(runner.agent_sessions_closed, 1)
        self.assertIn(["bluetoothctl", "pairable", "no"], runner.calls)
        self.assertIn(["bluetoothctl", "discoverable", "no"], runner.calls)


if __name__ == "__main__":
    unittest.main()
