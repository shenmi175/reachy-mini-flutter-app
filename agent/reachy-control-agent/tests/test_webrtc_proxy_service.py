from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.webrtc_proxy import daemon_webrtc_url  # noqa: E402


class WebRtcProxyServiceTests(unittest.TestCase):
    def test_daemon_webrtc_url_defaults_to_private_daemon_host(self) -> None:
        self.assertEqual(daemon_webrtc_url("http://192.168.2.10:8000"), "ws://192.168.2.10:8443")

    def test_daemon_webrtc_url_uses_secure_scheme_for_https(self) -> None:
        self.assertEqual(daemon_webrtc_url("https://reachy.local:8000"), "wss://reachy.local:8443")

    def test_daemon_webrtc_url_brackets_ipv6_hosts(self) -> None:
        self.assertEqual(daemon_webrtc_url("http://[fd00::10]:8000"), "ws://[fd00::10]:8443")

    def test_daemon_webrtc_url_accepts_explicit_override(self) -> None:
        self.assertEqual(
            daemon_webrtc_url("http://192.168.2.10:8000", "ws://192.168.2.10:9443/signalling"),
            "ws://192.168.2.10:9443/signalling",
        )


if __name__ == "__main__":
    unittest.main()
