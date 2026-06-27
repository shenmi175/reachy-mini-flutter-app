from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.look import LookModesEnvelope, LookStatusEnvelope, look_modes_payload, look_status_payload  # noqa: E402
from reachy_control_agent.schemas.media import CamerasEnvelope, cameras_payload  # noqa: E402
from reachy_control_agent.schemas.moves import MoveSimulationPayload, MovesEnvelope, move_simulation_payload, moves_payload  # noqa: E402


class ResourceSchemasTests(unittest.TestCase):
    def test_look_status_payload_keeps_known_and_extension_fields(self) -> None:
        payload = look_status_payload(
            {
                "available": True,
                "mode": "sway",
                "target": {"yaw": 0.1},
                "customLook": {"source": "test"},
            }
        )

        self.assertTrue(payload["available"])
        self.assertEqual(payload["mode"], "sway")
        self.assertEqual(payload["target"]["yaw"], 0.1)
        self.assertEqual(payload["customLook"]["source"], "test")

    def test_look_modes_payload_keeps_mode_metadata(self) -> None:
        payload = look_modes_payload({"modes": [{"id": "sway", "label": "Sway", "cadence": "slow"}]})

        self.assertEqual(payload["modes"][0]["id"], "sway")
        self.assertEqual(payload["modes"][0]["cadence"], "slow")

    def test_camera_payload_keeps_catalog_fields(self) -> None:
        payload = cameras_payload(
            {
                "cameras": [{"name": "teleop", "streamUrl": "/api/v2/cameras/stream", "producer": "daemon"}],
                "defaultCamera": "teleop",
            }
        )

        self.assertEqual(payload["cameras"][0]["name"], "teleop")
        self.assertEqual(payload["cameras"][0]["producer"], "daemon")
        self.assertEqual(payload["defaultCamera"], "teleop")

    def test_moves_payload_keeps_catalog_and_stats(self) -> None:
        payload = moves_payload(
            {
                "items": [{"id": "emotion:happy", "tags": ["emotion"], "durationMs": 1200}],
                "stats": {"count": 1},
            }
        )

        self.assertEqual(payload["items"][0]["id"], "emotion:happy")
        self.assertEqual(payload["items"][0]["durationMs"], 1200)
        self.assertEqual(payload["stats"]["count"], 1)

    def test_move_simulation_payload_preserves_raw_shape(self) -> None:
        payload = move_simulation_payload({"type": "emotion", "name": "happy"})

        self.assertEqual(payload, {"type": "emotion", "name": "happy"})

    def test_resource_envelopes_use_typed_payloads(self) -> None:
        look_status = LookStatusEnvelope(ok=True, data={"available": True}, meta={"ts": 1, "module": "look"})
        look_modes = LookModesEnvelope(ok=True, data={"modes": [{"id": "sway"}]}, meta={"ts": 1, "module": "look"})
        cameras = CamerasEnvelope(ok=True, data={"cameras": [{"name": "teleop"}]}, meta={"ts": 1, "module": "media"})
        moves = MovesEnvelope(ok=True, data={"items": [{"id": "emotion:happy"}]}, meta={"ts": 1, "module": "moves"})
        sim = MoveSimulationPayload(type="emotion", name="happy")

        self.assertTrue(look_status.data.available)
        self.assertEqual(look_modes.data.modes[0].id, "sway")
        self.assertEqual(cameras.data.cameras[0].name, "teleop")
        self.assertEqual(moves.data.items[0].id, "emotion:happy")
        self.assertEqual(sim.name, "happy")


if __name__ == "__main__":
    unittest.main()
