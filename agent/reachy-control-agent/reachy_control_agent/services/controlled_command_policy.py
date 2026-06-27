from __future__ import annotations

import re
from pathlib import Path

from .audio import BLUEALSA_SYSTEM_SERVICES, USER_AUDIO_SERVICES
from .bluetooth import normalize_mac_address

ROUTE_ID_RE = re.compile(r"^[A-Za-z0-9_.:@-]{1,96}$")


def validate_controlled_command(argv: list[str]) -> None:
    if not argv:
        raise ValueError("empty command")
    command = Path(argv[0]).name
    if command == "bluetoothctl":
        validate_bluetoothctl(argv)
        return
    if command == "wpctl":
        validate_wpctl(argv)
        return
    if command == "pw-cli":
        validate_pw_cli(argv)
        return
    if command == "bluealsa-cli":
        validate_bluealsa_cli(argv)
        return
    if command == "systemctl":
        validate_systemctl(argv)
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


def validate_wpctl(argv: list[str]) -> None:
    if argv == ["wpctl", "status"]:
        return
    if len(argv) == 3 and argv[1] == "set-default" and ROUTE_ID_RE.match(argv[2]):
        return
    if len(argv) == 4 and argv[1] == "set-volume" and ROUTE_ID_RE.match(argv[2]) and re.match(r"^\d{1,3}%?$|^[01](\.\d+)?$", argv[3]):
        return
    raise ValueError(f"wpctl command is not allowlisted: {' '.join(argv[1:])}")


def validate_pw_cli(argv: list[str]) -> None:
    if len(argv) in {2, 3} and argv[1] in {"info", "list-objects", "ls"}:
        return
    raise ValueError(f"pw-cli command is not allowlisted: {' '.join(argv[1:])}")


def validate_bluealsa_cli(argv: list[str]) -> None:
    if argv == ["bluealsa-cli", "list-pcms"]:
        return
    raise ValueError(f"bluealsa-cli command is not allowlisted: {' '.join(argv[1:])}")


def validate_systemctl(argv: list[str]) -> None:
    if argv == ["systemctl", "daemon-reload"]:
        return
    if len(argv) == 4 and argv[1:3] == ["--user", "restart"] and argv[3] in set(USER_AUDIO_SERVICES):
        return
    if len(argv) == 3 and argv[1] == "is-active" and argv[2] in set(BLUEALSA_SYSTEM_SERVICES):
        return
    if len(argv) == 3 and argv[1] == "is-enabled" and argv[2] in set(BLUEALSA_SYSTEM_SERVICES):
        return
    if len(argv) == 4 and argv[1:3] == ["enable", "--now"] and argv[3] in set(BLUEALSA_SYSTEM_SERVICES):
        return
    if len(argv) == 3 and argv[1] == "restart" and argv[2] in set(BLUEALSA_SYSTEM_SERVICES):
        return
    raise ValueError(f"systemctl command is not allowlisted: {' '.join(argv[1:])}")
