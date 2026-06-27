from __future__ import annotations

from pathlib import Path
from typing import Any

from .move_catalog_format import (
    categorize_move,
    humanize_move_name,
    motion_duration_seconds,
    move_catalog_notes,
    move_catalog_stats,
    move_category_rank,
    move_tags,
)
from .move_catalog_model import MoveCatalogSettings
from .move_catalog_resources import (
    dataset_for_category,
    dataset_snapshot_dir,
    find_sim_motion_path,
    read_json_object,
)


def discover_recorded_moves(catalog: dict[str, Any]) -> list[dict[str, Any]]:
    return [dict(item) for item in catalog["items"]]


def move_catalog_with_status(catalog: dict[str, Any], running_ok: bool, running_status: Any) -> dict[str, Any]:
    running = running_status if running_ok and isinstance(running_status, list) else []
    return {
        **catalog,
        "items": [dict(item) for item in catalog["items"]],
        "status": {
            "playing": bool(running),
            "running": running,
        },
    }


def build_move_catalog_metadata(settings: MoveCatalogSettings) -> dict[str, Any]:
    items_by_id: dict[str, dict[str, Any]] = {}
    for category, dataset in (("emotion", settings.emotion_dataset), ("dance", settings.dance_dataset)):
        dataset_dir = dataset_snapshot_dir(dataset, settings)
        if not dataset_dir:
            continue
        for json_file in sorted(dataset_dir.glob("*.json")):
            if json_file.name.startswith("."):
                continue
            item = move_item_from_dataset_json(category, dataset, json_file, settings)
            if item:
                items_by_id[item["id"]] = item

    for category, folder in (("emotion", "emotions"), ("dance", "dances")):
        for sim_root in settings.sim_motion_roots:
            sim_dir = sim_root / folder
            if not sim_dir.exists():
                continue
            for json_file in sorted(sim_dir.glob("*.json")):
                if json_file.name.startswith("."):
                    continue
                merge_sim_motion(items_by_id, category, json_file, settings)

    items = sorted(items_by_id.values(), key=lambda item: (move_category_rank(str(item["category"])), str(item.get("classification") or ""), str(item["name"])))
    stats = move_catalog_stats(items, settings)
    notes = move_catalog_notes(stats)
    return {
        "items": items,
        "stats": stats,
        "categories": sorted({str(item.get("classification")) for item in items if item.get("classification")}),
        "tags": sorted({tag for item in items for tag in item.get("tags", []) if isinstance(tag, str)}),
        "data_note": " ".join(notes),
        "notes": notes,
    }


def move_item_from_dataset_json(category: str, dataset: str, json_file: Path, settings: MoveCatalogSettings) -> dict[str, Any] | None:
    data = read_json_object(json_file)
    if data is None:
        return None
    name = json_file.stem
    classification = categorize_move(name, category)
    duration = motion_duration_seconds(data)
    has_audio = category == "emotion" and json_file.with_suffix(".wav").exists()
    sim_path = find_sim_motion_path(category, name, settings)
    has_dataset_motion = bool(data.get("set_target_data") or data.get("frames"))
    sim_available = bool(sim_path or has_dataset_motion)
    return {
        "id": f"{category}:{name}",
        "move_name": name,
        "name": humanize_move_name(name),
        "category": category,
        "classification": classification,
        "description": str(data.get("description") or ""),
        "duration_seconds": duration,
        "tags": move_tags(category, classification, has_audio, sim_available),
        "dataset": dataset,
        "has_audio": has_audio,
        "audio_available": has_audio,
        "sim_preview_available": sim_available,
        "preview_status": "ready" if sim_path else "dataset" if has_dataset_motion else "missing",
        "source": "agent",
        "availability": "catalog",
        "safety_level": "motion",
    }


def merge_sim_motion(items_by_id: dict[str, dict[str, Any]], category: str, json_file: Path, settings: MoveCatalogSettings) -> None:
    name = json_file.stem
    item_id = f"{category}:{name}"
    data = read_json_object(json_file) or {}
    item = items_by_id.get(item_id)
    if item:
        item["sim_preview_available"] = True
        item["preview_status"] = "ready"
        item["duration_seconds"] = item.get("duration_seconds") or motion_duration_seconds(data)
        item["tags"] = move_tags(category, str(item.get("classification") or categorize_move(name, category)), bool(item.get("has_audio")), True)
        return
    classification = categorize_move(name, category)
    items_by_id[item_id] = {
        "id": item_id,
        "move_name": name,
        "name": humanize_move_name(name),
        "category": category,
        "classification": classification,
        "description": "",
        "duration_seconds": motion_duration_seconds(data),
        "tags": move_tags(category, classification, False, True),
        "dataset": dataset_for_category(category, settings),
        "has_audio": False,
        "audio_available": False,
        "sim_preview_available": True,
        "preview_status": "ready",
        "source": "agent",
        "availability": "detected",
        "safety_level": "motion",
    }
