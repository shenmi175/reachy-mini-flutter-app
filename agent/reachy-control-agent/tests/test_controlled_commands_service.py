from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.controlled_commands import (  # noqa: E402
    CommandOutput,
    ControlledCommandRunner,
)
from reachy_control_agent.services.controlled_command_policy import (  # noqa: E402
    validate_bluetoothctl,
    validate_controlled_command,
    validate_systemctl,
)


class ControlledCommandsServiceTests(unittest.TestCase):
    def test_command_output_has_stable_wire_shape(self) -> None:
        output = CommandOutput(["bluealsa-cli", "list-pcms"], 0, stdout="ok")

        self.assertTrue(output.ok)
        self.assertEqual(
            output.as_dict(),
            {
                "argv": ["bluealsa-cli", "list-pcms"],
                "returncode": 0,
                "stdout": "ok",
                "stderr": "",
                "timedOut": False,
            },
        )

    def test_runner_rejects_non_allowlisted_shell_commands(self) -> None:
        runner = ControlledCommandRunner()

        with self.assertRaises(ValueError):
            runner.validate(["bash", "-lc", "rm -rf /"])
        with self.assertRaises(ValueError):
            runner.validate(["cmd.exe", "/c", "del", "*"])

    def test_audio_and_bluetooth_command_allowlist_is_owner_local(self) -> None:
        validate_controlled_command(["bluetoothctl", "devices", "Connected"])
        validate_bluetoothctl(["bluetoothctl", "info", "11:22:33:44:55:66"])
        validate_systemctl(["systemctl", "is-active", "bluealsa.service"])
        validate_systemctl(["systemctl", "is-enabled", "bluealsa.service"])
        validate_controlled_command(["sudo", "-n", "systemctl", "restart", "reachy-mini-daemon.service"])
        validate_controlled_command(["sudo", "-n", "systemctl", "--no-block", "restart", "reachy-control-agent.service"])
        validate_controlled_command([
            "journalctl",
            "-u",
            "reachy-control-agent.service",
            "-u",
            "reachy-mini-daemon.service",
            "-n",
            "40",
            "--no-pager",
            "-o",
            "short-iso",
        ])
        validate_controlled_command([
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
        ])

        with self.assertRaises(ValueError):
            validate_systemctl(["systemctl", "restart", "ssh.service"])
        with self.assertRaises(ValueError):
            validate_systemctl(["systemctl", "restart", "bluealsa.service"])
        with self.assertRaises(ValueError):
            validate_systemctl(["systemctl", "disable", "--now", "bluealsa-aplay.service"])
        with self.assertRaises(ValueError):
            validate_systemctl(["systemctl", "--user", "mask", "--now", "pipewire.service"])
        with self.assertRaises(ValueError):
            validate_controlled_command(["sudo", "-n", "systemctl", "restart", "ssh.service"])
        with self.assertRaises(ValueError):
            validate_controlled_command(["wpctl", "status"])


if __name__ == "__main__":
    unittest.main()
