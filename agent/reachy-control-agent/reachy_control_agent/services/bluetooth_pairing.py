from __future__ import annotations

import asyncio
from collections.abc import Callable
from typing import Any

from .audio import command_errors
from .controlled_commands import CommandOutput, ControlledCommandRunner, ManagedCommandSession

Invalidator = Callable[..., None]
Clock = Callable[[], float]


class BluetoothPairingService:
    def __init__(
        self,
        runner: ControlledCommandRunner,
        now: Clock,
        invalidate: Invalidator,
    ) -> None:
        self.runner = runner
        self.now = now
        self.invalidate = invalidate
        self._expires_at = 0.0
        self._timer_task: asyncio.Task[None] | None = None
        self._agent: ManagedCommandSession | None = None

    async def start_pairing(self, duration_seconds: int = 120) -> dict[str, Any]:
        duration = max(10, min(300, int(duration_seconds)))
        agent_result = await self._ensure_agent()
        if not agent_result.ok:
            results = [
                agent_result,
                await self.runner.run(["bluetoothctl", "discoverable", "no"], timeout=5),
                await self.runner.run(["bluetoothctl", "pairable", "no"], timeout=5),
            ]
            agent_stop_result = await self._stop_agent()
            if agent_stop_result:
                results.append(agent_stop_result)
            self._expires_at = 0.0
            self._cancel_timer()
            self.invalidate("controller")
            return self._response(False, results)

        results = [
            agent_result,
            await self.runner.run(["bluetoothctl", "power", "on"], timeout=5),
            await self.runner.run(["bluetoothctl", "pairable", "yes"], timeout=5),
            await self.runner.run(["bluetoothctl", "discoverable", "yes"], timeout=5),
        ]
        if all(result.ok for result in results):
            self._expires_at = self.now() + duration
            self._cancel_timer()
            self._timer_task = asyncio.create_task(self._auto_stop_pairing(duration))
        else:
            self._expires_at = 0.0
            self._cancel_timer()
            results.extend([
                await self.runner.run(["bluetoothctl", "discoverable", "no"], timeout=5),
                await self.runner.run(["bluetoothctl", "pairable", "no"], timeout=5),
            ])
            agent_stop_result = await self._stop_agent()
            if agent_stop_result:
                results.append(agent_stop_result)
        self.invalidate("controller")
        return self._response(all(result.ok for result in results), results)

    async def stop_pairing(self) -> dict[str, Any]:
        return await self._stop_pairing(cancel_timer=True)

    async def expire_if_needed(self) -> None:
        if self._expires_at and self._expires_at <= self.now():
            await self._stop_pairing(cancel_timer=True)

    def pairing_state(self) -> dict[str, Any]:
        seconds = max(0, int(round(self._expires_at - self.now())))
        active = seconds > 0
        agent_active = bool(self._agent and self._agent.running)
        return {
            "active": active,
            "expiresAt": int(self._expires_at * 1000) if active else None,
            "secondsRemaining": seconds if active else 0,
            "timeoutSeconds": seconds if active else 0,
            "agentActive": agent_active,
            "agentCapability": "DisplayYesNo" if agent_active else None,
            "latestRequest": self._agent.latest_pairing_request if self._agent else None,
        }

    async def _auto_stop_pairing(self, duration: int) -> None:
        try:
            await asyncio.sleep(duration)
            await self._stop_pairing(cancel_timer=False)
        except asyncio.CancelledError:
            return

    async def _stop_pairing(self, cancel_timer: bool) -> dict[str, Any]:
        self._expires_at = 0.0
        if cancel_timer:
            self._cancel_timer()
        results = [
            await self.runner.run(["bluetoothctl", "discoverable", "no"], timeout=5),
            await self.runner.run(["bluetoothctl", "pairable", "no"], timeout=5),
        ]
        agent_result = await self._stop_agent()
        if agent_result:
            results.append(agent_result)
        self.invalidate("controller")
        return self._response(all(result.ok for result in results), results)

    async def _ensure_agent(self) -> CommandOutput:
        argv = ["bluetoothctl", "<pairing-agent-session>"]
        if self._agent and self._agent.running:
            return CommandOutput(argv, 0, "DisplayYesNo pairing agent already active")
        await self._stop_agent()
        session, result = await self.runner.start_bluetooth_pairing_agent()
        if result.ok and session:
            self._agent = session
        return result

    async def _stop_agent(self) -> CommandOutput | None:
        if not self._agent:
            return None
        session = self._agent
        self._agent = None
        return await session.close()

    def _cancel_timer(self) -> None:
        if self._timer_task:
            self._timer_task.cancel()
            self._timer_task = None

    def _response(self, ok: bool, results: list[CommandOutput]) -> dict[str, Any]:
        return {
            "ok": ok,
            "pairing": self.pairing_state(),
            "commands": [result.as_dict() for result in results],
            "errors": command_errors(results),
            "timestamp": int(self.now() * 1000),
        }
