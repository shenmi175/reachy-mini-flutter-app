from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.app_wiring import build_route_handlers, build_route_services  # noqa: E402


class AppWiringTests(unittest.TestCase):
    def test_route_handlers_read_current_runtime_attributes(self) -> None:
        async def health_v1() -> dict[str, object]:
            return {"version": 1}

        async def health_v2() -> dict[str, object]:
            return {"version": 2}

        runtime = SimpleNamespace(health=health_v1)
        handlers = build_route_handlers(runtime)
        self.assertEqual(asyncio.run(handlers.health()), {"version": 1})

        runtime.health = health_v2
        self.assertEqual(asyncio.run(handlers.health()), {"version": 2})

    def test_route_services_read_current_runtime_services(self) -> None:
        runtime = SimpleNamespace(media_library="media-1", bluetooth_audio="audio-1")
        services = build_route_services(runtime)
        self.assertEqual(services.media_library_provider(), "media-1")
        self.assertEqual(services.bluetooth_audio_provider(), "audio-1")

        runtime.media_library = "media-2"
        runtime.bluetooth_audio = "audio-2"
        self.assertEqual(services.media_library_provider(), "media-2")
        self.assertEqual(services.bluetooth_audio_provider(), "audio-2")


if __name__ == "__main__":
    unittest.main()
