from __future__ import annotations

import unittest

import httpx

from windows_edge_backend.robot_services import RobotConnectionManager


class RobotConnectionManagerTest(unittest.IsolatedAsyncioTestCase):
    async def test_discovered_route_replaces_stale_local_address(self) -> None:
        created: list[tuple[str, str, httpx.AsyncClient]] = []

        def factory(target: str, local_ipv4: str) -> httpx.AsyncClient:
            client = httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(200)))
            created.append((target, local_ipv4, client))
            return client

        manager = RobotConnectionManager(client_factory=factory, close_grace_seconds=0)
        try:
            changed = await manager.reconcile(
                {
                    "fingerprint": "reachy-1|192.168.1.108|192.168.1.104",
                    "selectedHardwareId": "reachy-1",
                    "robotIpv4": "192.168.1.108",
                    "localIpv4": "192.168.1.104",
                }
            )

            self.assertTrue(changed)
            self.assertEqual({item[0] for item in created}, {"agent", "daemon"})
            self.assertEqual({item[1] for item in created}, {"192.168.1.104"})
            self.assertIsNot(manager.client("agent"), manager.client("daemon"))
            self.assertEqual(manager.public_dict()["connectionGeneration"], 1)
            self.assertEqual(manager.public_dict()["clientLocalIpv4"], "192.168.1.104")
        finally:
            await manager.close()

    async def test_fingerprint_change_rotates_both_target_pools(self) -> None:
        created: list[tuple[str, str, httpx.AsyncClient]] = []

        def factory(target: str, local_ipv4: str) -> httpx.AsyncClient:
            client = httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(200)))
            created.append((target, local_ipv4, client))
            return client

        manager = RobotConnectionManager(client_factory=factory, close_grace_seconds=0)
        try:
            await manager.reconcile(
                {
                    "fingerprint": "first",
                    "selectedHardwareId": "reachy-1",
                    "robotIpv4": "192.168.1.108",
                    "localIpv4": "192.168.1.106",
                }
            )
            old_agent = manager.client("agent")
            await manager.reconcile(
                {
                    "fingerprint": "second",
                    "selectedHardwareId": "reachy-1",
                    "robotIpv4": "192.168.1.109",
                    "localIpv4": "192.168.1.104",
                }
            )

            self.assertIsNot(old_agent, manager.client("agent"))
            self.assertEqual(manager.public_dict()["connectionGeneration"], 2)
            self.assertEqual([item[1] for item in created[-2:]], ["192.168.1.104"] * 2)
        finally:
            await manager.close()

    async def test_connection_reset_invalidates_only_target_pool(self) -> None:
        created: list[tuple[str, str, httpx.AsyncClient]] = []

        def factory(target: str, local_ipv4: str) -> httpx.AsyncClient:
            client = httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(200)))
            created.append((target, local_ipv4, client))
            return client

        manager = RobotConnectionManager(client_factory=factory, close_grace_seconds=0)
        try:
            await manager.reconcile(
                {
                    "fingerprint": "first",
                    "selectedHardwareId": "reachy-1",
                    "robotIpv4": "192.168.1.108",
                    "localIpv4": "192.168.1.104",
                }
            )
            failed_agent = manager.client("agent")
            daemon = manager.client("daemon")
            await manager.invalidate("agent", "Connection reset", client=failed_agent)

            self.assertIsNot(failed_agent, manager.client("agent"))
            self.assertIs(daemon, manager.client("daemon"))
            self.assertEqual(manager.public_dict()["proxyState"], "degraded")
            self.assertEqual(manager.public_dict()["lastProxyError"]["target"], "agent")
        finally:
            await manager.close()


if __name__ == "__main__":
    unittest.main()
