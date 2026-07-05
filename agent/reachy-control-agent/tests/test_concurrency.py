from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.concurrency import (  # noqa: E402
    OperationFailed,
    OperationManager,
    ResourceLockRegistry,
)


class OperationManagerTests(unittest.IsolatedAsyncioTestCase):
    async def test_submit_and_wait_returns_success_result(self) -> None:
        manager = OperationManager()

        operation = await manager.submit(
            module="nas",
            kind="nas.mount",
            resource_key="mount:/mnt/reachy-media",
            work=lambda: {"mounted": True},
        )
        status = await manager.wait(operation["operationId"], timeout=1)

        self.assertEqual(operation["status"], "queued")
        self.assertEqual(status["status"], "succeeded")
        self.assertEqual(status["result"]["mounted"], True)

    async def test_failed_operation_keeps_structured_error(self) -> None:
        manager = OperationManager()

        def fail() -> None:
            raise OperationFailed("nas_mount_failed", "helper failed", {"stderr": "nope"})

        operation = await manager.submit(
            module="nas",
            kind="nas.mount",
            resource_key="mount:/mnt/reachy-media",
            work=fail,
        )
        status = await manager.wait(operation["operationId"], timeout=1)

        self.assertEqual(status["status"], "failed")
        self.assertEqual(status["error"]["code"], "nas_mount_failed")
        self.assertEqual(status["error"]["detail"]["stderr"], "nope")

    async def test_duplicate_active_operation_returns_existing_id(self) -> None:
        manager = OperationManager()
        gate = asyncio.Event()
        calls = 0

        async def work() -> dict[str, bool]:
            nonlocal calls
            calls += 1
            await gate.wait()
            return {"done": True}

        first = await manager.submit(module="media", kind="media.recording.start", resource_key="recording:daemon", work=work)
        second = await manager.submit(module="media", kind="media.recording.start", resource_key="recording:daemon", work=work)
        gate.set()
        status = await manager.wait(first["operationId"], timeout=1)

        self.assertEqual(first["operationId"], second["operationId"])
        self.assertEqual(calls, 1)
        self.assertEqual(status["status"], "succeeded")

    async def test_completed_operation_retention_is_bounded(self) -> None:
        manager = OperationManager(completed_limit=1)

        first = await manager.submit(module="media", kind="one", resource_key="r1", work=lambda: {"one": True})
        await manager.wait(first["operationId"], timeout=1)
        second = await manager.submit(module="media", kind="two", resource_key="r2", work=lambda: {"two": True})
        await manager.wait(second["operationId"], timeout=1)

        self.assertIsNone(await manager.get(first["operationId"]))
        self.assertIsNotNone(await manager.get(second["operationId"]))


class ResourceLockRegistryTests(unittest.IsolatedAsyncioTestCase):
    async def test_resource_locks_serialize_same_resource(self) -> None:
        locks = ResourceLockRegistry()
        events: list[str] = []

        async def worker(name: str) -> None:
            async with locks.acquire("media-root:/mnt/reachy-media"):
                events.append(f"{name}:enter")
                await asyncio.sleep(0.01)
                events.append(f"{name}:exit")

        await asyncio.gather(worker("a"), worker("b"))

        self.assertEqual(events, ["a:enter", "a:exit", "b:enter", "b:exit"])


if __name__ == "__main__":
    unittest.main()
