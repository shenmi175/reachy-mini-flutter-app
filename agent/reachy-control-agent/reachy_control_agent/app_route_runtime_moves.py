from __future__ import annotations

from typing import Any

import httpx

from .app_runtime_config import runtime_config
from .clients.daemon import running_moves as running_moves_from_client
from .services.move_catalog_format import (
    categorize_move as categorize_move_from_service,
    humanize_move_name as humanize_move_name_from_service,
    motion_duration_seconds as motion_duration_seconds_from_service,
    move_catalog_notes as move_catalog_notes_from_service,
    move_catalog_stats as move_catalog_stats_from_service,
    move_category_rank as move_category_rank_from_service,
    move_tags as move_tags_from_service,
)
from .services.move_catalog_metadata import (
    build_move_catalog_metadata as build_move_catalog_metadata_from_service,
    discover_recorded_moves as discover_recorded_moves_from_service,
    merge_sim_motion as merge_sim_motion_from_service,
    move_catalog_with_status as move_catalog_with_status_from_service,
    move_item_from_dataset_json as move_item_from_dataset_json_from_service,
)
from .services.move_catalog_model import MoveCatalogSettings
from .services.move_catalog_resources import (
    dataset_for_category as dataset_for_category_from_service,
    dataset_snapshot_dir as dataset_snapshot_dir_from_service,
    find_sim_motion_path as find_sim_motion_path_from_service,
    load_move_simulation as load_move_simulation_from_service,
    model_urdf_root as model_urdf_root_from_service,
    move_audio_path as move_audio_path_from_service,
    move_dataset_json_path as move_dataset_json_path_from_service,
    read_json_object as read_json_object_from_service,
    safe_child_path as safe_child_path_from_service,
    validate_move_name as validate_move_name_from_service,
)


class MoveCatalogRouteRuntimeMixin:
    async def move_catalog(self, client: httpx.AsyncClient) -> dict[str, Any]:
        catalog = self.move_catalog_metadata()
        ok, status = await running_moves_from_client(client, runtime_config(self, "DAEMON_URL"), self.get_json)
        return move_catalog_with_status_from_service(catalog, ok, status)

    def move_catalog_settings(self) -> MoveCatalogSettings:
        return MoveCatalogSettings(
            emotion_dataset=runtime_config(self, "EMOTION_DATASET"),
            dance_dataset=runtime_config(self, "DANCE_DATASET"),
            reference_move_counts=runtime_config(self, "REFERENCE_MOVE_COUNTS"),
            dataset_roots=runtime_config(self, "MOVE_DATASET_ROOTS"),
            sim_motion_roots=runtime_config(self, "SIM_MOTION_ROOTS"),
            urdf_roots=runtime_config(self, "URDF_ROOTS"),
        )

    def move_catalog_metadata(self) -> dict[str, Any]:
        if self.MOVE_CATALOG_CACHE is None:
            self.MOVE_CATALOG_CACHE = self.build_move_catalog_metadata()
        return self.MOVE_CATALOG_CACHE

    def build_move_catalog_metadata(self) -> dict[str, Any]:
        return build_move_catalog_metadata_from_service(self.move_catalog_settings())

    def discover_recorded_moves(self) -> list[dict[str, Any]]:
        return discover_recorded_moves_from_service(self.move_catalog_metadata())

    def move_item_from_dataset_json(self, category: str, dataset: str, json_file: Any) -> dict[str, Any] | None:
        return move_item_from_dataset_json_from_service(category, dataset, json_file, self.move_catalog_settings())

    def merge_sim_motion(self, items_by_id: dict[str, dict[str, Any]], category: str, json_file: Any) -> None:
        merge_sim_motion_from_service(items_by_id, category, json_file, self.move_catalog_settings())

    def dataset_snapshot_dir(self, dataset_name: str) -> Any:
        return dataset_snapshot_dir_from_service(dataset_name, self.move_catalog_settings())

    def load_move_simulation(self, move_type: str, name: str) -> dict[str, Any]:
        return load_move_simulation_from_service(move_type, name, self.move_catalog_settings())

    def find_sim_motion_path(self, category: str, name: str) -> Any:
        return find_sim_motion_path_from_service(category, name, self.move_catalog_settings())

    def move_audio_path(self, category: str, name: str) -> Any:
        return move_audio_path_from_service(category, name, self.move_catalog_settings())

    def move_dataset_json_path(self, category: str, name: str) -> Any:
        return move_dataset_json_path_from_service(category, name, self.move_catalog_settings())

    def model_urdf_root(self) -> Any:
        return model_urdf_root_from_service(self.move_catalog_settings())

    @staticmethod
    def read_json_object(path: Any) -> dict[str, Any] | None:
        return read_json_object_from_service(path)

    @staticmethod
    def validate_move_name(name: str) -> str:
        return validate_move_name_from_service(name)

    @staticmethod
    def humanize_move_name(name: str) -> str:
        return humanize_move_name_from_service(name)

    @staticmethod
    def categorize_move(name: str, category: str) -> str:
        return categorize_move_from_service(name, category)

    @staticmethod
    def move_category_rank(category: str) -> int:
        return move_category_rank_from_service(category)

    @staticmethod
    def move_tags(category: str, classification: str, has_audio: bool, has_preview: bool) -> list[str]:
        return move_tags_from_service(category, classification, has_audio, has_preview)

    @staticmethod
    def motion_duration_seconds(item: dict[str, Any]) -> float | None:
        return motion_duration_seconds_from_service(item)

    def move_catalog_stats(self, items: list[dict[str, Any]]) -> dict[str, Any]:
        return move_catalog_stats_from_service(items, self.move_catalog_settings())

    @staticmethod
    def move_catalog_notes(stats: dict[str, Any]) -> list[str]:
        return move_catalog_notes_from_service(stats)

    @staticmethod
    def safe_child_path(root: Any, path: str) -> Any:
        return safe_child_path_from_service(root, path)

    def dataset_for_category(self, category: str) -> str:
        return dataset_for_category_from_service(category, self.move_catalog_settings())
