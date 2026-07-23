from __future__ import annotations

from pathlib import Path

from .audio import BLUEALSA_SERVICE
from .bluetooth import normalize_mac_address

NAS_HELPER = "/opt/reachy-control-agent/deploy/nas-mount-helper.sh"
BLUETOOTH_HELPER = "/opt/reachy-control-agent/deploy/bluetooth-player-helper.sh"

def validate_controlled_command(argv: list[str]) -> None:
    if not argv:
        raise ValueError("empty command")
    command = Path(argv[0]).name
    if command == "bluetoothctl":
        validate_bluetoothctl(argv)
        return
    if command == "bluealsa-cli":
        validate_bluealsa_cli(argv)
        return
    if command == "bluealsa-aplay":
        if argv in (["bluealsa-aplay", "--version"], ["bluealsa-aplay", "--help"]):
            return
        raise ValueError("bluealsa-aplay is only allowlisted for version probing")
    if command == "busctl":
        validate_busctl(argv)
        return
    if command == "systemctl":
        validate_systemctl(argv)
        return
    if command == "journalctl":
        validate_journalctl(argv)
        return
    if command == "sudo":
        validate_sudo(argv)
        return
    raise ValueError(f"command is not allowlisted: {command}")


def validate_bluetoothctl(argv: list[str]) -> None:
    if len(argv) < 2:
        raise ValueError("bluetoothctl subcommand required")
    subcommand = argv[1]
    if subcommand == "show" and len(argv) == 2:
        return
    if subcommand == "devices" and len(argv) in {2, 3}:
        if len(argv) == 2 or argv[2] in {"Connected", "Paired", "Trusted"}:
            return
    if subcommand == "info" and len(argv) == 3:
        normalize_mac_address(argv[2])
        return
    if subcommand in {"pair", "trust", "connect", "disconnect", "remove"} and len(argv) == 3:
        normalize_mac_address(argv[2])
        return
    if subcommand in {"discoverable", "pairable"} and len(argv) == 3 and argv[2] in {"yes", "no"}:
        return
    if subcommand == "power" and len(argv) == 3 and argv[2] in {"on", "off"}:
        return
    raise ValueError(f"bluetoothctl command is not allowlisted: {' '.join(argv[1:])}")


def validate_bluealsa_cli(argv: list[str]) -> None:
    if argv == ["bluealsa-cli", "list-pcms"]:
        return
    raise ValueError(f"bluealsa-cli command is not allowlisted: {' '.join(argv[1:])}")


def validate_systemctl(argv: list[str]) -> None:
    readable_services = {BLUEALSA_SERVICE}
    if len(argv) == 3 and argv[1] == "is-active" and argv[2] in readable_services:
        return
    if len(argv) == 3 and argv[1] == "is-enabled" and argv[2] in readable_services:
        return
    if (
        len(argv) == 8
        and argv[1] == "show"
        and argv[2].startswith("reachy-bluetooth-audio@")
        and argv[2].endswith(".service")
        and argv[3:] == [
            "--property=MainPID",
            "--property=ActiveState",
            "--property=SubState",
            "--property=ExecMainStatus",
            "--no-pager",
        ]
    ):
        normalize_mac_address(argv[2][len("reachy-bluetooth-audio@") : -len(".service")])
        return
    raise ValueError(f"systemctl command is not allowlisted: {' '.join(argv[1:])}")


def validate_sudo(argv: list[str]) -> None:
    if argv == [
        "sudo",
        "-n",
        "journalctl",
        "-u",
        "reachy-control-agent.service",
        "-u",
        "reachy-mini-daemon.service",
        "-n",
        "80",
        "--no-pager",
        "-o",
        "short-iso",
    ]:
        return
    if argv == ["sudo", "-n", "systemctl", "restart", "reachy-mini-daemon.service"]:
        return
    if argv == ["sudo", "-n", "systemctl", "--no-block", "restart", "reachy-control-agent.service"]:
        return
    if len(argv) == 5 and argv[:3] == ["sudo", "-n", BLUETOOTH_HELPER]:
        if argv[3] in {"start", "stop"}:
            normalize_mac_address(argv[4])
            return
        if argv[3] == "inspect" and argv[4].isdigit() and int(argv[4]) > 0:
            return
    if len(argv) == 8 and argv[:3] == ["sudo", "-n", NAS_HELPER]:
        if argv[3] == "mount" and argv[4] == "nfs" and argv[7] == "/mnt/reachy-media":
            _validate_nas_host(argv[5])
            _validate_nas_export(argv[6])
            return
    if argv == ["sudo", "-n", NAS_HELPER, "unmount"]:
        return
    raise ValueError(f"sudo command is not allowlisted: {' '.join(argv[1:])}")


def validate_busctl(argv: list[str]) -> None:
    if argv == ["busctl", "--system", "tree", "org.bluez", "--list"]:
        return
    if (
        len(argv) == 7
        and argv[:4] == ["busctl", "--system", "get-property", "org.bluez"]
        and argv[5:] == ["org.bluez.MediaTransport1", "State"]
        and argv[4].startswith("/org/bluez/hci0/dev_")
        and "/fd" in argv[4]
    ):
        return
    raise ValueError(f"busctl command is not allowlisted: {' '.join(argv[1:])}")


def _validate_nas_host(value: str) -> None:
    if not value or "/" in value or "\\" in value or value.startswith("-") or ".." in value:
        raise ValueError("NAS host is not allowlisted")
    if not all(char.isalnum() or char in ".-" for char in value):
        raise ValueError("NAS host is not allowlisted")


def _validate_nas_export(value: str) -> None:
    if not value.startswith("/") or "/../" in value or value.endswith("/.."):
        raise ValueError("NAS export path is not allowlisted")
    if not all(char.isalnum() or char in "/._@:+-" for char in value):
        raise ValueError("NAS export path is not allowlisted")


def validate_journalctl(argv: list[str]) -> None:
    allowed_prefix = [
        "journalctl",
        "-u",
        "reachy-control-agent.service",
        "-u",
        "reachy-mini-daemon.service",
    ]
    if len(argv) == 10 and argv[:5] == allowed_prefix and argv[5] == "-n" and argv[7:] == ["--no-pager", "-o", "short-iso"]:
        _validate_limit(argv[6])
        return
    raise ValueError(f"journalctl command is not allowlisted: {' '.join(argv[1:])}")


def _validate_limit(value: str) -> None:
    try:
        limit = int(value)
    except ValueError as exc:
        raise ValueError("journalctl limit must be numeric") from exc
    if limit < 1 or limit > 200:
        raise ValueError("journalctl limit must be between 1 and 200")
