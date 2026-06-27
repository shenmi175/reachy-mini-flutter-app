from __future__ import annotations

import asyncio
import shutil
import subprocess
import time
from dataclasses import dataclass
from typing import Any

from .bluetooth import latest_passkey, pairing_prompt_marker
from .controlled_command_policy import validate_controlled_command


@dataclass(frozen=True)
class CommandOutput:
    argv: list[str]
    returncode: int
    stdout: str = ""
    stderr: str = ""
    timed_out: bool = False

    @property
    def ok(self) -> bool:
        return self.returncode == 0 and not self.timed_out

    def as_dict(self) -> dict[str, Any]:
        return {
            "argv": self.argv,
            "returncode": self.returncode,
            "stdout": self.stdout,
            "stderr": self.stderr,
            "timedOut": self.timed_out,
        }


class ManagedCommandSession:
    def __init__(self, argv: list[str], process: asyncio.subprocess.Process) -> None:
        self.argv = argv
        self.process = process
        self._stdout_chunks: list[str] = []
        self._autoresponder_task: asyncio.Task[None] | None = None
        self.latest_pairing_request: dict[str, Any] | None = None

    @property
    def running(self) -> bool:
        return self.process.returncode is None

    async def write_lines(self, lines: list[str]) -> None:
        if not self.process.stdin:
            raise BrokenPipeError("managed session stdin is not available")
        for line in lines:
            self.process.stdin.write(f"{line}\n".encode("utf-8"))
        await self.process.stdin.drain()

    async def wait_for_output(
        self,
        success_patterns: tuple[str, ...],
        failure_patterns: tuple[str, ...] = (),
        timeout: float = 3.0,
        description: str = "expected output",
    ) -> CommandOutput:
        if not self.process.stdout:
            return CommandOutput(self.argv, 1, "", "managed session stdout is not available")
        deadline = time.monotonic() + timeout
        failure_seen = ""
        while True:
            output = "".join(self._stdout_chunks)
            if any(pattern in output for pattern in success_patterns):
                return CommandOutput(self.argv, 0, output)
            for pattern in failure_patterns:
                if pattern in output:
                    failure_seen = pattern
                    break
            if self.process.returncode is not None:
                message = f"bluetoothctl pairing agent exited while waiting for {description}"
                if failure_seen:
                    message = f"{message}; saw {failure_seen}"
                return CommandOutput(self.argv, int(self.process.returncode or 0), output, message)
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                message = f"timed out waiting for {description}"
                if failure_seen:
                    message = f"{message}; saw {failure_seen}"
                return CommandOutput(self.argv, -1, output, message, timed_out=True)
            try:
                line = await asyncio.wait_for(self.process.stdout.readline(), timeout=remaining)
            except asyncio.TimeoutError:
                message = f"timed out waiting for {description}"
                if failure_seen:
                    message = f"{message}; saw {failure_seen}"
                return CommandOutput(self.argv, -1, output, message, timed_out=True)
            if not line:
                if self.process.returncode is None:
                    await asyncio.sleep(0.05)
                    continue
                continue
            self._stdout_chunks.append(_decode(line))

    async def close(self, timeout: float = 3.0) -> CommandOutput:
        if self._autoresponder_task:
            self._autoresponder_task.cancel()
            self._autoresponder_task = None
        if self.process.returncode is not None:
            return CommandOutput(self.argv, int(self.process.returncode or 0), "already exited")
        try:
            await self.write_lines(["quit"])
            try:
                await asyncio.wait_for(self.process.wait(), timeout=timeout)
            except asyncio.TimeoutError:
                self.process.terminate()
                try:
                    await asyncio.wait_for(self.process.wait(), timeout=timeout)
                except asyncio.TimeoutError:
                    self.process.kill()
                    await self.process.wait()
        except (BrokenPipeError, ProcessLookupError):
            if self.process.returncode is None:
                await self.process.wait()
        return CommandOutput(self.argv, int(self.process.returncode or 0), "closed")

    def start_autoresponder(self) -> None:
        if self._autoresponder_task or not self.process.stdout:
            return
        self._autoresponder_task = asyncio.create_task(self._autorespond())

    async def _autorespond(self) -> None:
        if not self.process.stdout:
            return
        buffer = ""
        answered_markers: set[str] = set()
        try:
            while self.process.returncode is None:
                chunk = await self.process.stdout.read(512)
                if not chunk:
                    await asyncio.sleep(0.05)
                    continue
                text = _decode(chunk)
                self._stdout_chunks.append(text)
                buffer = (buffer + text)[-4000:]
                passkey = latest_passkey(buffer)
                if passkey:
                    self.latest_pairing_request = {"kind": "passkey", "passkey": passkey, "timestamp": int(time.time() * 1000)}
                marker = pairing_prompt_marker(buffer)
                if marker and marker not in answered_markers:
                    answered_markers.add(marker)
                    await self.write_lines(["yes"])
        except (asyncio.CancelledError, BrokenPipeError, ProcessLookupError):
            return


class ControlledCommandRunner:
    def exists(self, command: str) -> bool:
        return shutil.which(command) is not None

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.validate(argv)
        try:
            process = await asyncio.create_subprocess_exec(
                *argv,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
            )
            try:
                stdout_bytes, stderr_bytes = await asyncio.wait_for(process.communicate(), timeout=timeout)
            except asyncio.TimeoutError:
                process.kill()
                stdout_bytes, stderr_bytes = await process.communicate()
                return CommandOutput(argv, -1, _decode(stdout_bytes), _decode(stderr_bytes), timed_out=True)
            return CommandOutput(argv, int(process.returncode or 0), _decode(stdout_bytes), _decode(stderr_bytes))
        except FileNotFoundError as exc:
            return CommandOutput(argv, 127, "", str(exc))

    async def start_bluetooth_pairing_agent(self) -> tuple[ManagedCommandSession | None, CommandOutput]:
        argv = ["bluetoothctl", "<pairing-agent-session>"]
        try:
            process = await asyncio.create_subprocess_exec(
                "bluetoothctl",
                stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE,
                stderr=subprocess.STDOUT,
            )
            session = ManagedCommandSession(argv, process)
            await session.write_lines(["agent DisplayYesNo"])
            agent_result = await session.wait_for_output(
                ("Agent registered",),
                ("Failed to register agent object",),
                timeout=5,
                description="DisplayYesNo agent registration",
            )
            if not agent_result.ok:
                await session.close()
                return None, agent_result
            await session.write_lines(["default-agent"])
            default_result = await session.wait_for_output(
                ("Default agent request successful",),
                ("No agent is registered", "Failed to request default agent"),
                timeout=5,
                description="default pairing agent registration",
            )
            if not default_result.ok:
                await session.close()
                return None, default_result
            session.start_autoresponder()
            return session, CommandOutput(argv, 0, default_result.stdout)
        except FileNotFoundError as exc:
            return None, CommandOutput(argv, 127, "", str(exc))
        except (BrokenPipeError, ProcessLookupError) as exc:
            return None, CommandOutput(argv, 1, "", str(exc))

    def validate(self, argv: list[str]) -> None:
        validate_controlled_command(argv)


def _decode(value: bytes | None) -> str:
    return (value or b"").decode("utf-8", errors="replace")
