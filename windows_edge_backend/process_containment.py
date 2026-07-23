from __future__ import annotations

import contextlib
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Iterable
from uuid import uuid4


class ProcessContainmentError(RuntimeError):
    pass


class RuntimeIdentityFile:
    """Persist enough process identity for the service wrapper to verify ownership."""

    def __init__(self, path: str | Path, *, bind_host: str, bind_port: int) -> None:
        self.path = Path(path)
        self.bind_host = bind_host
        self.bind_port = bind_port
        self.nonce = uuid4().hex

    def __enter__(self) -> "RuntimeIdentityFile":
        self.path.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "service": "windows-edge-backend",
            "pid": os.getpid(),
            "parentPid": os.getppid(),
            "executable": str(Path(sys.executable).resolve()),
            "workingDirectory": str(Path.cwd().resolve()),
            "bindHost": self.bind_host,
            "bindPort": self.bind_port,
            "startedAt": time.time(),
            "nonce": self.nonce,
        }
        temporary = self.path.with_name(f".{self.path.name}.{os.getpid()}.tmp")
        temporary.write_text(
            json.dumps(payload, ensure_ascii=True, separators=(",", ":")),
            encoding="utf-8",
        )
        os.replace(temporary, self.path)
        return self

    def __exit__(self, *_: Any) -> None:
        try:
            current = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError, TypeError):
            return
        if current.get("pid") == os.getpid() and current.get("nonce") == self.nonce:
            with contextlib.suppress(OSError):
                self.path.unlink()


class SingleInstanceLock:
    def __init__(self, name: str) -> None:
        self.name = name
        self._handle: Any = None

    def __enter__(self) -> "SingleInstanceLock":
        if os.name != "nt":
            return self
        import ctypes
        from ctypes import wintypes

        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel32.CreateMutexW.argtypes = [wintypes.LPVOID, wintypes.BOOL, wintypes.LPCWSTR]
        kernel32.CreateMutexW.restype = wintypes.HANDLE
        handle = kernel32.CreateMutexW(None, False, f"Local\\{self.name}")
        if not handle:
            raise ProcessContainmentError(
                f"CreateMutexW failed: {ctypes.get_last_error()}"
            )
        if ctypes.get_last_error() == 183:
            kernel32.CloseHandle(handle)
            raise ProcessContainmentError("Another Windows Edge Backend instance is running")
        self._handle = handle
        return self

    def __exit__(self, *_: Any) -> None:
        if self._handle is None:
            return
        import ctypes

        ctypes.WinDLL("kernel32", use_last_error=True).CloseHandle(self._handle)
        self._handle = None


class ProcessContainment:
    """Own child processes so an Edge crash cannot leave media workers alive."""

    def __init__(self, name: str) -> None:
        self.name = name
        self._job: _WindowsJobObject | None = None
        if os.name == "nt":
            self._job = _WindowsJobObject(name)

    def spawn(self, args: list[str] | str, **kwargs: Any) -> subprocess.Popen[str]:
        if os.name == "nt":
            creationflags = int(kwargs.pop("creationflags", 0))
            creationflags |= int(getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0))
            process = subprocess.Popen(args, creationflags=creationflags, **kwargs)
            try:
                assert self._job is not None
                self._job.assign(process)
            except Exception:
                with contextlib.suppress(Exception):
                    process.kill()
                    process.wait(timeout=5)
                raise
            return process
        return subprocess.Popen(args, start_new_session=True, **kwargs)

    def terminate(self, process: subprocess.Popen[str], *, timeout: float = 5.0) -> None:
        if process.poll() is not None:
            process.wait(timeout=timeout)
            return
        if os.name == "nt" and self._job is not None:
            self._job.terminate()
        else:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(process.pid, signal.SIGTERM)
        try:
            process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            if os.name == "nt" and self._job is not None:
                self._job.terminate()
            else:
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(process.pid, signal.SIGKILL)
            process.wait(timeout=timeout)

    def close(self) -> None:
        if self._job is not None:
            self._job.close()
            self._job = None


class _WindowsJobObject:
    JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000
    JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9

    def __init__(self, name: str) -> None:
        import ctypes
        from ctypes import wintypes

        self._ctypes = ctypes
        self._kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        self._kernel32.CreateJobObjectW.argtypes = [wintypes.LPVOID, wintypes.LPCWSTR]
        self._kernel32.CreateJobObjectW.restype = wintypes.HANDLE
        self._kernel32.SetInformationJobObject.argtypes = [
            wintypes.HANDLE,
            ctypes.c_int,
            wintypes.LPVOID,
            wintypes.DWORD,
        ]
        self._kernel32.SetInformationJobObject.restype = wintypes.BOOL
        self._kernel32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
        self._kernel32.AssignProcessToJobObject.restype = wintypes.BOOL
        self._kernel32.TerminateJobObject.argtypes = [wintypes.HANDLE, wintypes.UINT]
        self._kernel32.TerminateJobObject.restype = wintypes.BOOL
        self._kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
        self._kernel32.CloseHandle.restype = wintypes.BOOL

        class IoCounters(ctypes.Structure):
            _fields_ = [
                ("ReadOperationCount", ctypes.c_ulonglong),
                ("WriteOperationCount", ctypes.c_ulonglong),
                ("OtherOperationCount", ctypes.c_ulonglong),
                ("ReadTransferCount", ctypes.c_ulonglong),
                ("WriteTransferCount", ctypes.c_ulonglong),
                ("OtherTransferCount", ctypes.c_ulonglong),
            ]

        class BasicLimitInformation(ctypes.Structure):
            _fields_ = [
                ("PerProcessUserTimeLimit", ctypes.c_longlong),
                ("PerJobUserTimeLimit", ctypes.c_longlong),
                ("LimitFlags", wintypes.DWORD),
                ("MinimumWorkingSetSize", ctypes.c_size_t),
                ("MaximumWorkingSetSize", ctypes.c_size_t),
                ("ActiveProcessLimit", wintypes.DWORD),
                ("Affinity", ctypes.c_size_t),
                ("PriorityClass", wintypes.DWORD),
                ("SchedulingClass", wintypes.DWORD),
            ]

        class ExtendedLimitInformation(ctypes.Structure):
            _fields_ = [
                ("BasicLimitInformation", BasicLimitInformation),
                ("IoInfo", IoCounters),
                ("ProcessMemoryLimit", ctypes.c_size_t),
                ("JobMemoryLimit", ctypes.c_size_t),
                ("PeakProcessMemoryUsed", ctypes.c_size_t),
                ("PeakJobMemoryUsed", ctypes.c_size_t),
            ]

        self._extended_limit_type = ExtendedLimitInformation
        self._handle = self._kernel32.CreateJobObjectW(
            None,
            f"Local\\ReachyEdge-{os.getpid()}-{name}",
        )
        if not self._handle:
            raise ProcessContainmentError(
                f"CreateJobObjectW failed: {ctypes.get_last_error()}"
            )
        limits = ExtendedLimitInformation()
        limits.BasicLimitInformation.LimitFlags = self.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if not self._kernel32.SetInformationJobObject(
            self._handle,
            self.JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
            ctypes.byref(limits),
            ctypes.sizeof(limits),
        ):
            error = ctypes.get_last_error()
            self.close()
            raise ProcessContainmentError(f"SetInformationJobObject failed: {error}")

    def assign(self, process: subprocess.Popen[str]) -> None:
        handle = getattr(process, "_handle", None)
        if handle is None or not self._kernel32.AssignProcessToJobObject(self._handle, handle):
            raise ProcessContainmentError(
                f"AssignProcessToJobObject failed: {self._ctypes.get_last_error()}"
            )

    def terminate(self) -> None:
        if self._handle and not self._kernel32.TerminateJobObject(self._handle, 1):
            raise ProcessContainmentError(
                f"TerminateJobObject failed: {self._ctypes.get_last_error()}"
            )

    def close(self) -> None:
        if self._handle:
            self._kernel32.CloseHandle(self._handle)
            self._handle = None


def cleanup_matching_orphans(
    command: str,
    *,
    working_directory: str | Path,
    excluded_pids: Iterable[int] = (),
) -> list[int]:
    """Terminate only stale workers matching both configured script and cwd."""

    script = _python_script_from_command(command)
    if script is None:
        return []
    try:
        import psutil  # type: ignore
    except ImportError:
        return []

    expected_script = script.resolve()
    expected_cwd = Path(working_directory).resolve()
    excluded = {os.getpid(), *excluded_pids}
    terminated: list[int] = []
    for process in psutil.process_iter(["pid", "cmdline", "cwd"]):
        try:
            pid = int(process.info["pid"])
            if pid in excluded:
                continue
            cmdline = [str(item) for item in process.info.get("cmdline") or []]
            candidate = _python_script_from_args(cmdline)
            cwd = process.info.get("cwd")
            if candidate is None or cwd is None:
                continue
            if candidate.resolve() != expected_script or Path(cwd).resolve() != expected_cwd:
                continue
            process.terminate()
            try:
                process.wait(timeout=3)
            except psutil.TimeoutExpired:
                process.kill()
                process.wait(timeout=3)
            terminated.append(pid)
        except (psutil.Error, OSError, ValueError):
            continue
    return terminated


def cleanup_stale_edge_runtime(
    identity_path: str | Path,
    *,
    working_directory: str | Path,
    bind_port: int,
) -> list[int]:
    """Remove one verified Edge orphan before acquiring the instance lock.

    This deliberately refuses healthy managed processes: the recorded parent
    must already be gone, and the listener, identity, cwd, command signature,
    and process creation time must all describe the same runtime.
    """
    if os.name != "nt":
        return []
    path = Path(identity_path)
    try:
        identity = json.loads(path.read_text(encoding="utf-8"))
        import psutil  # type: ignore
    except (ImportError, OSError, ValueError, TypeError):
        return []
    if identity.get("service") != "windows-edge-backend":
        return []
    try:
        expected_cwd = Path(working_directory).resolve()
        identity_cwd = Path(str(identity.get("workingDirectory") or "")).resolve()
        recorded_pid = int(identity.get("pid") or 0)
        recorded_parent_pid = int(identity.get("parentPid") or 0)
        recorded_port = int(identity.get("bindPort") or 0)
        started_at = float(identity.get("startedAt") or 0)
    except (OSError, TypeError, ValueError):
        return []
    if identity_cwd != expected_cwd or recorded_pid <= 0 or recorded_port != bind_port:
        return []

    listeners = {
        int(connection.pid)
        for connection in psutil.net_connections(kind="tcp")
        if connection.pid is not None
        and connection.status == psutil.CONN_LISTEN
        and connection.laddr
        and int(connection.laddr.port) == bind_port
    }
    if listeners != {recorded_pid}:
        return []
    try:
        process = psutil.Process(recorded_pid)
        if Path(process.cwd()).resolve() != expected_cwd:
            return []
        command = [str(item).lower() for item in process.cmdline()]
        if "-m" not in command or "windows_edge_backend" not in command:
            return []
        if started_at <= 0 or abs(float(process.create_time()) - started_at) > 120:
            return []
        parent = process.parent()
        if parent is not None or (
            recorded_parent_pid > 0 and psutil.pid_exists(recorded_parent_pid)
        ):
            return []
    except (psutil.Error, OSError, ValueError):
        return []

    processes = [*process.children(recursive=True), process]
    for candidate in processes:
        with contextlib.suppress(psutil.Error):
            candidate.terminate()
    _, alive = psutil.wait_procs(processes, timeout=5)
    for candidate in alive:
        with contextlib.suppress(psutil.Error):
            candidate.kill()
    _, alive = psutil.wait_procs(alive, timeout=5)
    if alive:
        raise ProcessContainmentError(
            f"Verified stale Edge runtime {recorded_pid} did not terminate"
        )
    with contextlib.suppress(OSError):
        path.unlink()
    return [candidate.pid for candidate in processes]


def _python_script_from_command(command: str) -> Path | None:
    if not command.strip():
        return None
    import shlex

    try:
        return _python_script_from_args(
            [item.strip('"') for item in shlex.split(command, posix=False)]
        )
    except ValueError:
        return None


def _python_script_from_args(args: list[str]) -> Path | None:
    for item in args:
        if item.lower().endswith(".py"):
            return Path(item)
    return None
