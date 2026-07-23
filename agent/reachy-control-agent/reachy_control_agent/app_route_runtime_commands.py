from __future__ import annotations

import asyncio
from typing import Any

import httpx

from .app_runtime_config import runtime_config
from .services.command_actions import (
    CommandActionDependencies,
    apply_sleep_policy as apply_sleep_policy_from_service,
    current_app_name as current_app_name_from_service,
    deep_standby as deep_standby_from_service,
    resume_robot as resume_robot_from_service,
    stop_processes_by_pattern as stop_processes_by_pattern_from_service,
    stop_running_moves as stop_running_moves_from_service,
)
from .services.command_dispatch import dispatch_command
from .services.command_model import CommandDependencies
from .services.motor_self_test import (
    MotorSelfTestDependencies,
    cancel_motor_self_test as cancel_motor_self_test_from_service,
    run_motor_self_test as run_motor_self_test_from_service,
)
from .services.system_control import restart_agent as restart_agent_from_service
from .services.system_control import restart_daemon as restart_daemon_from_service


def _sleep(runtime: Any) -> Any:
    runtime_asyncio = getattr(runtime, "asyncio", None)
    return getattr(runtime_asyncio, "sleep", asyncio.sleep)


class CommandRouteRuntimeMixin:
    async def run_command(
        self,
        client: httpx.AsyncClient,
        command_id: str,
        params: dict[str, Any],
    ) -> tuple[bool, Any]:
        return await dispatch_command(client, command_id, params, self.command_dependencies())

    async def route_run_command(
        self,
        client: httpx.AsyncClient,
        command_id: str,
        params: dict[str, Any],
    ) -> tuple[bool, Any]:
        return await self.run_command(client, command_id, params)

    def command_action_dependencies(self) -> Any:
        return CommandActionDependencies(
            daemon_url=runtime_config(self, "DAEMON_URL"),
            get_json=self.get_json,
            post_json=self.post_json,
            stop_look_mode=self.stop_look_mode,
            stop_bluetooth_pairing=self.bluetooth_audio.stop_pairing,
            disconnect_bluetooth_devices=self.bluetooth_audio.disconnect_connected_devices,
            process_stopper=self.stop_processes_by_pattern,
            sleep=_sleep(self),
        )

    def command_dependencies(self) -> CommandDependencies:
        return CommandDependencies(
            daemon_url=runtime_config(self, "DAEMON_URL"),
            get_json=self.get_json,
            post_json=self.post_json,
            apply_sleep_policy=self.apply_sleep_policy,
            deep_standby=self.deep_standby,
            resume_robot=self.resume_robot,
            restart_daemon=self.restart_daemon,
            restart_agent=self.restart_agent,
            stop_running_moves=self.stop_running_moves,
            stop_look_mode=self.stop_look_mode,
            look_target=self.look_target_command,
            look_neutral=self.look_neutral_command,
            start_look_mode=self.start_look_mode,
            run_motor_self_test=self.run_motor_self_test,
            cancel_motor_self_test=self.cancel_motor_self_test,
            runtime_mode=self.runtime_mode,
            start_bluetooth_pairing=self.bluetooth_audio.start_pairing,
            stop_bluetooth_pairing=self.bluetooth_audio.stop_pairing,
            bluetooth_device_action=self.bluetooth_audio.device_action,
            set_default_audio_route=self.bluetooth_audio.set_default_audio_route,
            dataset_for_category=self.dataset_for_category,
        )

    def motor_self_test_dependencies(self) -> MotorSelfTestDependencies:
        return MotorSelfTestDependencies(
            daemon_url=runtime_config(self, "DAEMON_URL"),
            get_json=self.get_json,
            post_json=self.post_json,
            runtime_mode=self.runtime_mode,
            error_formatter=self.live_error_message,
            sleep=_sleep(self),
        )

    async def run_motor_self_test(self, client: httpx.AsyncClient) -> dict[str, Any]:
        await self.stop_look_mode("motor_self_test")
        return await run_motor_self_test_from_service(
            client,
            self.MOTOR_SELF_TEST_RUNTIME,
            self.motor_self_test_dependencies(),
        )

    async def cancel_motor_self_test(self, client: httpx.AsyncClient, reason: str) -> dict[str, Any]:
        return await cancel_motor_self_test_from_service(
            client,
            self.MOTOR_SELF_TEST_RUNTIME,
            self.motor_self_test_dependencies(),
            reason,
        )

    async def deep_standby(self, client: httpx.AsyncClient, params: dict[str, Any]) -> tuple[bool, Any]:
        return await deep_standby_from_service(
            client,
            params,
            self.command_action_dependencies(),
            self.apply_sleep_policy,
        )

    async def apply_sleep_policy(self, client: httpx.AsyncClient, params: dict[str, Any]) -> tuple[bool, Any]:
        return await apply_sleep_policy_from_service(client, params, self.command_action_dependencies())

    async def resume_robot(self, client: httpx.AsyncClient, params: dict[str, Any]) -> tuple[bool, Any]:
        return await resume_robot_from_service(client, params, self.command_action_dependencies())

    async def restart_daemon(self, client: httpx.AsyncClient, params: dict[str, Any]) -> tuple[bool, Any]:
        return await restart_daemon_from_service(
            client,
            runtime_config(self, "DAEMON_URL"),
            self.bluetooth_audio.runner,
            self.get_json,
        )

    async def restart_agent(self, client: httpx.AsyncClient, params: dict[str, Any]) -> tuple[bool, Any]:
        return await restart_agent_from_service(self.bluetooth_audio.runner)

    async def stop_running_moves(self, client: httpx.AsyncClient) -> tuple[bool, Any]:
        return await stop_running_moves_from_service(client, self.command_action_dependencies())

    @staticmethod
    def current_app_name(payload: Any) -> str:
        return current_app_name_from_service(payload)

    @staticmethod
    def stop_processes_by_pattern(patterns: list[str]) -> dict[str, Any]:
        return stop_processes_by_pattern_from_service(patterns)
