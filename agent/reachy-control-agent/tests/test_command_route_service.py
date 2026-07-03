from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.commands import CommandEnvelope, CommandRequestV2, command_result_payload  # noqa: E402
from reachy_control_agent.services.command_route import CommandRouteService, recent_command_log_entries  # noqa: E402


class FakeClientContext:
    def __init__(self, owner: "FakeClientFactory") -> None:
        self._owner = owner

    async def __aenter__(self) -> object:
        self._owner.opened += 1
        return self._owner.client

    async def __aexit__(self, exc_type: object, exc: object, tb: object) -> object:
        self._owner.closed += 1
        return False


class FakeClientFactory:
    def __init__(self) -> None:
        self.client = object()
        self.opened = 0
        self.closed = 0

    def __call__(self) -> FakeClientContext:
        return FakeClientContext(self)


class CommandRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_command_schema_builds_result_payload_and_envelope(self) -> None:
        payload = command_result_payload("look.target", {"yaw": 0.1})
        envelope = CommandEnvelope(ok=True, data=payload, meta={"ts": 1, "module": "commands"})

        self.assertEqual(payload["commandId"], "look.target")
        self.assertEqual(payload["message"], "ok")
        self.assertEqual(envelope.data.commandId, "look.target")

    async def test_execute_returns_success_envelope(self) -> None:
        factory = FakeClientFactory()
        calls: list[tuple[object, str, dict[str, Any]]] = []

        async def run_command(client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            calls.append((client, command_id, params))
            return True, {"message": "accepted", "params": params}

        service = CommandRouteService(lambda: run_command, factory)  # type: ignore[arg-type]
        body = await service.execute(CommandRequestV2(id="look.target", params={"yaw": 0.1}))

        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "commands")
        self.assertEqual(body["data"]["commandId"], "look.target")
        self.assertEqual(body["data"]["message"], "accepted")
        self.assertIsInstance(body["data"]["requestId"], str)
        self.assertTrue(body["data"]["requestId"])
        self.assertEqual(calls, [(factory.client, "look.target", {"yaw": 0.1})])
        self.assertEqual(factory.opened, 1)
        self.assertEqual(factory.closed, 1)

    async def test_execute_returns_error_envelope(self) -> None:
        before = len(recent_command_log_entries(limit=200))

        async def run_command(_client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            return False, {"id": command_id, "params": params, "reason": "blocked"}

        service = CommandRouteService(lambda: run_command, FakeClientFactory())  # type: ignore[arg-type]
        body = await service.execute(CommandRequestV2(id="deep_standby", params={}))

        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "command_failed")
        self.assertEqual(body["error"]["detail"]["commandId"], "deep_standby")
        self.assertIsInstance(body["error"]["detail"]["requestId"], str)
        self.assertTrue(body["error"]["detail"]["requestId"])
        self.assertEqual(body["meta"]["module"], "commands")
        entries = recent_command_log_entries(limit=200)
        self.assertGreater(len(entries), before)
        self.assertEqual(entries[-1]["commandId"], "deep_standby")
        self.assertEqual(entries[-1]["requestId"], body["error"]["detail"]["requestId"])


if __name__ == "__main__":
    unittest.main()
