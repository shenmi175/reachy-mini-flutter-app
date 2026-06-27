from __future__ import annotations

import re
from typing import Any

MAC_ADDRESS_RE = re.compile(r"^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$")

A2DP_UUIDS = {
    "0000110a-0000-1000-8000-00805f9b34fb",
    "0000110b-0000-1000-8000-00805f9b34fb",
    "0000110d-0000-1000-8000-00805f9b34fb",
}

UUID_CAPABILITIES = {
    "0000110a-0000-1000-8000-00805f9b34fb": "A2DP Source",
    "0000110b-0000-1000-8000-00805f9b34fb": "A2DP Sink",
    "0000110d-0000-1000-8000-00805f9b34fb": "A2DP",
    "0000110c-0000-1000-8000-00805f9b34fb": "AVRCP",
    "0000110e-0000-1000-8000-00805f9b34fb": "AVRCP",
    "0000110f-0000-1000-8000-00805f9b34fb": "AVRCP",
    "00001108-0000-1000-8000-00805f9b34fb": "HSP",
    "0000111e-0000-1000-8000-00805f9b34fb": "HFP",
    "00001101-0000-1000-8000-00805f9b34fb": "SPP",
}


def normalize_mac_address(address: str) -> str:
    normalized = address.strip().upper().replace("-", ":")
    if not MAC_ADDRESS_RE.match(normalized):
        raise ValueError("invalid Bluetooth device address")
    return normalized


def bluetooth_action_spec(action: str) -> tuple[str, list[str]]:
    specs = {
        "pair": ("pair", ["pairing successful", "already paired"]),
        "trust": ("trust", ["trust succeeded", "changing"]),
        "connect": ("connect", ["connection successful", "already connected"]),
        "disconnect": ("disconnect", ["disconnection successful", "successful disconnected", "not connected"]),
        "forget": ("remove", ["device has been removed", "not available"]),
    }
    if action not in specs:
        raise ValueError(f"unsupported Bluetooth action: {action}")
    return specs[action]


def parse_bluetoothctl_show(output: str) -> dict[str, Any]:
    data: dict[str, Any] = {
        "available": False,
        "powered": False,
        "discoverable": False,
        "pairable": False,
    }
    for raw_line in output.splitlines():
        line = raw_line.strip()
        if line.startswith("Controller "):
            parts = line.split(maxsplit=2)
            if len(parts) >= 2:
                data["address"] = parts[1].upper()
            if len(parts) >= 3:
                data["label"] = parts[2]
        elif ":" in line:
            key, value = [part.strip() for part in line.split(":", 1)]
            if key == "Name":
                data["name"] = value
            elif key == "Alias":
                data["alias"] = value
            elif key == "Powered":
                data["powered"] = yes_no(value)
            elif key == "Discoverable":
                data["discoverable"] = yes_no(value)
            elif key == "Pairable":
                data["pairable"] = yes_no(value)
    return data


def parse_bluetoothctl_devices(output: str) -> list[dict[str, Any]]:
    devices: list[dict[str, Any]] = []
    for raw_line in output.splitlines():
        line = raw_line.strip()
        if not line.startswith("Device "):
            continue
        parts = line.split(maxsplit=2)
        if len(parts) < 2:
            continue
        address = normalize_mac_address(parts[1])
        name = parts[2].strip() if len(parts) > 2 else address
        devices.append({"address": address, "name": name})
    return devices


def parse_bluetoothctl_info(output: str) -> dict[str, Any]:
    details: dict[str, Any] = {
        "paired": False,
        "trusted": False,
        "connected": False,
        "blocked": False,
        "uuids": [],
        "capabilities": [],
        "battery": None,
    }
    uuids: set[str] = set()
    capabilities: set[str] = set()
    for raw_line in output.splitlines():
        line = raw_line.strip()
        if line.startswith("Device "):
            parts = line.split(maxsplit=2)
            if len(parts) >= 2:
                details["address"] = normalize_mac_address(parts[1])
        elif ":" in line:
            key, value = [part.strip() for part in line.split(":", 1)]
            if key in {"Name", "Alias", "Icon"}:
                details[key[0].lower() + key[1:]] = value
            elif key in {"Paired", "Trusted", "Connected", "Blocked"}:
                details[key.lower()] = yes_no(value)
            elif key == "Battery Percentage":
                match = re.search(r"\((\d+)\)", value)
                if match:
                    details["battery"] = int(match.group(1))
            elif key == "UUID":
                match = re.search(r"\(([0-9a-fA-F-]{36})\)", value)
                if match:
                    uuid = match.group(1).lower()
                    uuids.add(uuid)
                    if uuid in UUID_CAPABILITIES:
                        capabilities.add(UUID_CAPABILITIES[uuid])
    details["uuids"] = sorted(uuids)
    details["capabilities"] = sorted(capabilities)
    details["supportsA2dp"] = bool(uuids & A2DP_UUIDS)
    return details


def latest_passkey(text: str) -> str | None:
    matches = re.findall(r"\b(\d{6})\b", text)
    return matches[-1] if matches else None


def pairing_prompt_marker(text: str) -> str | None:
    lower = text.lower()
    prompt_patterns = (
        "confirm passkey",
        "authorize service",
        "accept pairing",
        "confirm value",
        "request confirmation",
        "yes/no",
    )
    if not any(pattern in lower for pattern in prompt_patterns):
        return None
    passkey = latest_passkey(text)
    if passkey:
        return f"passkey:{passkey}"
    return lower[-160:]


def yes_no(value: str) -> bool:
    return value.strip().lower() in {"yes", "true", "1", "on"}
